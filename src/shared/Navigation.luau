--[[
	Navigation (Twill.Navigation) - agents that walk somewhere, all of them on one loop.

		const agent = Navigation.new(npc, nil, bag)
		agent.OnArrived:Connect(onThere)
		agent:GoTo(workspace.Target)

	- Walks to a point, a part, or a model, without yielding.
	- Works out only a few routes at once, across every agent.
	- Asks for a new route when something blocks the way ahead.
	- Gives up on an agent that no longer gets nearer.
	- Keeps the parts of an agent in the simulation of the server.
	- Shows the route, when Visualize is set.

	Move states where to head for, and is called again and again on the way. A
	humanoid needs none; anything else brings its own.

	OnFailed says why: unreachable, too far, stuck, gone, or faulted. OnCancelled
	fires on every GoTo and Stop, and when the agent is destroyed.
]]

-- // VARIABLES // --
-- | Services | --
const PathfindingService = game:GetService("PathfindingService")
const Players = game:GetService("Players")
const RunService = game:GetService("RunService")
const Workspace = game:GetService("Workspace")

-- | Modules | --
const Bag = require("./Bag")
const Log = require("./Log")
const Signal = require("./Signal")

-- | Configuration | --
const TICK_SECONDS = 0.1
const DEFAULT_ARRIVAL = 3
const DEFAULT_REPATH = 0.5
const DEFAULT_PATIENCE = 3
const DEFAULT_BUDGET = 4
const LEAST_GAP = 2
const LEAST_PROGRESS = 0.5
const FURTHEST = 3000

const MARKER_FOLDER = "TwillNavigation"
const MARKER_SIZE = Vector3.one * 0.6
const MARKER_WALK = Color3.fromRGB(80, 200, 120)
const MARKER_JUMP = Color3.fromRGB(240, 200, 60)
const MARKER_GOAL = Color3.fromRGB(230, 90, 90)

const WALK = Enum.PathWaypointAction.Walk
const JUMP = Enum.PathWaypointAction.Jump
const REFUSALS = table.freeze({
	[Enum.PathStatus.NoPath] = true,
	[Enum.PathStatus.FailStartNotEmpty] = true,
	[Enum.PathStatus.FailFinishNotEmpty] = true,
})

-- | Types | --
export type Target = Vector3 | BasePart | Model

export type Reason = "unreachable" | "too far" | "stuck" | "gone" | "faulted"

--[[
	How an agent walks.

	@field Agent -- The agent parameters of PathfindingService:CreatePath
	@field Move -- Moves the model toward a point. A humanoid needs none
	@field Jump -- Makes the model jump. A humanoid needs none
	@field Arrival -- How near counts as there, in studs; 3 when left out
	@field Repath -- The least time between two routes in seconds, 0.5 when left out
	@field Patience -- Seconds without getting nearer before it gives up, 3 when left out
	@field Visualize -- Whether the route is shown in the world
]]
export type Options = {
	Agent: { [string]: any }?,
	Move: ((position: Vector3) -> ())?,
	Jump: (() -> ())?,
	Arrival: number?,
	Repath: number?,
	Patience: number?,
	Visualize: boolean?,
}

--[[
	Routes of all agents together.

	@field Computed -- Routes that were worked out
	@field Refused -- Requests that failed or found no way
	@field Waiting -- Agents that wait for a route
	@field Working -- Routes being worked out now
	@field Listed -- Agents that walk now
]]
export type Stats = {
	Computed: number,
	Refused: number,
	Waiting: number,
	Working: number,
	Listed: number,
}

--[[
	@field Model -- What walks
	@field Goal -- Where it is going, or nothing
	@field Route -- The points on the way
	@field Index -- Which of them it is heading for
	@field Moving -- Whether it is on its way
	@field Partial -- Whether the route ends before the goal
	@field OnArrived -- Fires at the end of the route, with whether it ended before the goal
	@field OnFailed -- Fires when it gives up, with the reason
	@field OnCancelled -- Fires when it stops for another GoTo, for Stop, or for Destroy
]]
export type Agent = {
	Model: Model,
	Goal: Target?,
	Route: { PathWaypoint },
	Index: number,
	Moving: boolean,
	Partial: boolean,

	OnArrived: Signal.Signal<(partial: boolean) -> ()>,
	OnFailed: Signal.Signal<(reason: Reason) -> ()>,
	OnCancelled: Signal.Signal<() -> ()>,

	GoTo: (self: Agent, target: Target) -> (),
	Stop: (self: Agent) -> (),
	Destroy: (self: Agent) -> (),
}

-- | State Management | --
const Navigation = {}

const agent = {}
agent.__index = agent

const logger = Log.new("Twill.Navigation")
const walking: { [any]: boolean } = {}
const waiting: { any } = {}

local connection: RBXScriptConnection? = nil
local sinceTick = 0
local budget = DEFAULT_BUDGET
local working = 0
local computed = 0
local refused = 0

-- // FUNCTIONS // --
-- | Private | --
-- [ Helpers ] --
--[[
	Reads where a target is.

	@param target any -- What was given
	@return Vector3? -- Its position, or nothing when it has none that can be used
]]
const function positionOf(target: any): Vector3?
	local position: Vector3? = nil

	if typeof(target) == "Vector3" then
		position = target
	elseif typeof(target) == "Instance" and (target :: Instance):IsA("PVInstance") then
		position = (target :: PVInstance):GetPivot().Position
	end

	return if position and math.isfinite(position.Magnitude) then position else nil
end

--[[
	Gives the server the simulation of a part, unless a player wears the model.

	@param model Model -- The agent
	@param part Instance -- Something inside it
]]
const function claim(model: Model, part: Instance)
	if part:IsA("BasePart") and part:CanSetNetworkOwnership() and not Players:GetPlayerFromCharacter(model) then
		part:SetNetworkOwner(nil)
	end
end

--[[
	Shows the route of an agent.

	@param self any -- The agent
]]
const function draw(self: any)
	self.Markers:Clean()

	if not self.Visualize then
		return
	end

	local folder = Workspace:FindFirstChild(MARKER_FOLDER)

	if not folder then
		const made = Instance.new("Folder")
		made.Name = MARKER_FOLDER
		made.Parent = Workspace
		folder = made
	end

	for index, waypoint in self.Route do
		const marker = Instance.new("Part")
		marker.Anchored = true
		marker.CanCollide = false
		marker.CanQuery = false
		marker.CanTouch = false
		marker.CastShadow = false
		marker.Shape = Enum.PartType.Ball
		marker.Material = Enum.Material.Neon
		marker.Size = MARKER_SIZE
		marker.Position = waypoint.Position
		marker.Color = if index == #self.Route
			then MARKER_GOAL
			elseif waypoint.Action == JUMP then MARKER_JUMP
			else MARKER_WALK
		marker.Parent = folder
		self.Markers:Add(marker)
	end
end

--[[
	Drops waypoints that are close to the next one that stays. The first and the last stay, and
	so does every one that asks for more than walking.

	@param waypoints { PathWaypoint } -- What the engine worked out
	@return { PathWaypoint } -- The route
	@return { number } -- Which waypoint of the engine each of them was
]]
const function thin(waypoints: { PathWaypoint }): ({ PathWaypoint }, { number })
	const route: { PathWaypoint } = {}
	const origins: { number } = {}

	for index = #waypoints, 1, -1 do
		const waypoint = waypoints[index]
		const following = route[1]
		const isClose = following and (waypoint.Position - following.Position).Magnitude < LEAST_GAP

		if index == 1 or not isClose or waypoint.Action ~= WALK then
			table.insert(route, 1, waypoint)
			table.insert(origins, 1, index)
		end
	end

	return route, origins
end

-- [ Walking ] --
--[[
	Ends whatever an agent was doing, also a route that is still being worked out.

	@param self any -- The agent
]]
const function rest(self: any)
	self.Generation += 1
	self.Moving = false
	self.Index = 0
	self.IsBlocked = false
	walking[self] = nil
	self.Markers:Clean()

	const at = table.find(waiting, self)

	if at then
		table.remove(waiting, at)
	end
end

--[[
	Tells a model to stay where it is, without waiting for a Move that takes time.

	@param self any -- The agent
]]
const function halt(self: any)
	if not self.Model.Parent then
		return
	end

	task.spawn(function()
		const succeeded, problem = pcall(self.Move, self.Model:GetPivot().Position)

		if not succeeded then
			logger:Error(`an agent could not be stopped: {tostring(problem)}`)
		end
	end)
end

--[[
	Ends a journey that did not arrive.

	@param self any -- The agent
	@param reason Reason -- What to tell listeners
]]
const function fail(self: any, reason: Reason)
	rest(self)

	if reason == "stuck" or reason == "unreachable" then
		halt(self)
	end

	if not self.IsDestroyed then
		self.OnFailed:Fire(reason)
	end
end

--[[
	Heads for the next waypoint, or arrives after the last one.

	@param self any -- The agent
	@param now number -- The time
]]
const function proceed(self: any, now: number)
	const following = self.Route[self.Index + 1]

	if not following then
		const partial = self.Partial
		rest(self)
		self.OnArrived:Fire(partial)
		return
	end

	self.Index += 1
	self.Closest = math.huge
	self.Since = now

	const generation = self.Generation

	if following.Action == JUMP and self.Jump then
		(self :: any).Jump()
	end

	if self.Generation == generation then
		self.Move(following.Position)
	end
end

--[[
	Moves an agent on, and gives up when it no longer gets nearer.

	@param self any -- The agent
	@param now number -- The time
]]
const function advance(self: any, now: number)
	if not self.Model.Parent then
		fail(self, "gone")
		return
	end

	const target = self.Route[self.Index].Position
	const offset = self.Model:GetPivot().Position - target
	const distance = math.sqrt(offset.X * offset.X + offset.Z * offset.Z)

	if distance <= self.Arrival then
		proceed(self, now)
		return
	end

	if distance < self.Closest - LEAST_PROGRESS then
		self.Closest = distance
		self.Since = now
	elseif now - self.Since > self.Patience then
		fail(self, "stuck")
		return
	end

	self.Move(target)
end

--[[
	Runs a step of an agent. One that raises stops that agent only.

	@param self any -- The agent
	@param move (self: any, now: number) -> () -- The step
]]
const function guard(self: any, move: (self: any, now: number) -> ())
	const generation = self.Generation
	const succeeded, problem = pcall(move, self, os.clock())

	if succeeded then
		return
	end

	logger:Error(`an agent failed while it moved: {tostring(problem)}`)

	if self.Generation == generation then
		fail(self, "faulted")
	end
end

-- [ Routes ] --
--[[
	Works out the route to the goal of an agent. The engine finds none for an agent
	that is there already, so that one gets an empty route.

	@param self any -- The agent
	@return Reason? -- Why there is none
	@return { PathWaypoint } -- What the engine worked out
	@yields
]]
const function findRoute(self: any): (Reason?, { PathWaypoint })
	const goal = positionOf(self.Goal)
	const start = positionOf(self.Model)

	if not self.Model.Parent then
		return "gone", {}
	elseif not goal or not start then
		return "unreachable", {}
	elseif (goal - start).Magnitude > FURTHEST then
		return "too far", {}
	end

	const path: Path = self.Path
	const succeeded, problem = pcall(path.ComputeAsync, path, start, goal)

	if not succeeded then
		logger:Warn(`a route could not be worked out: {tostring(problem)}`)
		return "unreachable", {}
	elseif not self.Model.Parent then
		return "gone", {}
	end

	const waypoints = path:GetWaypoints()

	if not REFUSALS[path.Status] and #waypoints > 0 then
		return nil, waypoints
	end

	return if (goal - start).Magnitude <= self.Arrival then nil else "unreachable", {}
end

--[[
	Works out a route and starts on it, unless the agent was told otherwise meanwhile.

	@param self any -- The agent
	@yields
]]
const function pursue(self: any)
	const generation = self.Generation
	working += 1
	self.IsWorking = true
	self.LastRequest = os.clock()

	const succeeded, reason: any, waypoints: any = pcall(findRoute, self)
	working -= 1
	self.IsWorking = false

	if not succeeded then
		logger:Error(`a route request failed: {tostring(reason)}`)
	end

	if self.Generation ~= generation then
		return
	end

	if not succeeded or reason then
		refused += 1
		fail(self, if succeeded then reason else "faulted")
		return
	end

	computed += 1
	self.Route, self.Origins = thin(waypoints)
	self.Partial = #waypoints > 0 and self.Path.Status ~= Enum.PathStatus.Success
	self.Index = 1
	self.Moving = true
	walking[self] = true
	draw(self)

	if RunService:IsServer() then
		for _, part in self.Model:GetDescendants() do
			claim(self.Model, part)
		end
	end

	guard(self, proceed)
end

--[[
	Starts as many of the waiting requests as the budget allows. An agent has only
	one at a time, because they share its path.
]]
const function drain()
	local index = 1

	while working < budget and index <= #waiting do
		if waiting[index].IsWorking then
			index += 1
		else
			task.spawn(pursue, table.remove(waiting, index))
		end
	end
end

--[[
	Moves every agent once, and stops the loop when nobody needs it.

	@param delta number -- Seconds since the last frame
]]
const function step(delta: number)
	sinceTick += delta

	if sinceTick < TICK_SECONDS then
		return
	end

	sinceTick = 0

	const now = os.clock()

	for self in table.clone(walking) do
		if not self.Moving then
			continue
		end

		if self.IsBlocked and now - self.LastRequest >= self.Repath and not table.find(waiting, self) then
			self.IsBlocked = false
			table.insert(waiting, self)
		end

		task.spawn(guard, self, advance)
	end

	drain()

	if connection and next(walking) == nil and #waiting == 0 and working == 0 then
		connection:Disconnect()
		connection = nil
	end
end

-- | Public | --
-- [ Agent ] --
--[[
	Sends the agent somewhere, instead of where it was going. A part or a model is
	where it is when the route is worked out; ask again to follow one that moves.

	@param target Target -- Where to
	@error Bad target -- Raised for anything else, and on a destroyed agent
]]
function agent.GoTo(self: any, target: Target)
	assert(not self.IsDestroyed, "Agent:GoTo was called on an agent that is destroyed")
	assert(positionOf(target), "Agent:GoTo expects a finite Vector3, a part, or a model")

	rest(self)
	self.Goal = target
	self.Partial = false
	table.insert(waiting, self)

	if not connection then
		sinceTick = 0
		connection = RunService.Heartbeat:Connect(step)
	end

	self.OnCancelled:Fire()
end

--[[
	Stops the agent where it is.
]]
function agent.Stop(self: any)
	if self.IsDestroyed then
		return
	end

	rest(self)
	halt(self)

	if not self.IsDestroyed then
		self.OnCancelled:Fire()
	end
end

--[[
	Stops the agent for good. The model stays. Does nothing the second time.
]]
function agent.Destroy(self: any)
	if self.IsDestroyed then
		return
	end

	const wasMoving = self.Moving
	self.IsDestroyed = true
	rest(self)

	if wasMoving then
		halt(self)
	end

	if self.Owner then
		self.Owner:Release(self)
	end

	self.OnCancelled:Fire()
	self.Bag:Destroy()
end

-- [ Module ] --
--[[
	Reads a number out of the options.

	@param value any -- What was given
	@param default number -- What it is when left out
	@param name string -- Its name, for the message
	@return number -- The number
]]
const function readNumber(value: any, default: number, name: string): number
	const number = if value == nil then default else value
	assert(
		type(number) == "number" and number >= 0 and (number > 0 or name == "Repath") and number < math.huge,
		`Navigation.new expects {name} to be a number {if name == "Repath" then "of zero or more" else "above zero"}`
	)

	return number
end

--[[
	Makes an agent that walks a model. It is destroyed with the model.

	@param model Model -- What walks
	@param options Options? -- How it walks
	@param owner Bag.Bag? -- The bag it is destroyed with
	@return Agent -- The agent, standing still
	@error Bad arguments -- Raised on an option that cannot be used, or when nothing can move the model
]]
function Navigation.new(model: Model, options: Options?, owner: Bag.Bag?): Agent
	assert(typeof(model) == "Instance" and model:IsA("Model"), "Navigation.new expects a model")
	assert(options == nil or type(options) == "table", "Navigation.new expects a table of options")
	assert(owner == nil or Bag.Is(owner), "Navigation.new expects a bag as the owner, or nothing")

	const given: any = options or {}
	const humanoid = model:FindFirstChildOfClass("Humanoid")
	const move = given.Move
		or if humanoid
			then function(position: Vector3)
				humanoid:MoveTo(position)
			end
			else nil
	const jump = given.Jump
		or if humanoid
			then function()
				if humanoid.FloorMaterial ~= Enum.Material.Air then
					humanoid.Jump = true
				end
			end
			else nil

	assert(type(move) == "function", "Navigation.new expects a model with a Humanoid, or a Move function")
	assert(jump == nil or type(jump) == "function", "Navigation.new expects Jump to be a function")

	const bag = Bag.new()
	const self = setmetatable({
		Model = model,
		Goal = nil,
		Route = {},
		Index = 0,
		Moving = false,
		Partial = false,

		OnArrived = bag:Add(Signal.new()),
		OnFailed = bag:Add(Signal.new()),
		OnCancelled = bag:Add(Signal.new()),

		Move = move,
		Jump = jump,
		Arrival = readNumber(given.Arrival, DEFAULT_ARRIVAL, "Arrival"),
		Repath = readNumber(given.Repath, DEFAULT_REPATH, "Repath"),
		Patience = readNumber(given.Patience, DEFAULT_PATIENCE, "Patience"),
		Visualize = given.Visualize == true,

		Owner = owner,
		Bag = bag,
		Markers = bag:Extend(),
		Path = PathfindingService:CreatePath(given.Agent),
		Origins = {},
		Generation = 0,
		Closest = math.huge,
		Since = 0,
		LastRequest = 0,
		IsBlocked = false,
		IsWorking = false,
		IsDestroyed = false,
	}, agent) :: any

	if owner then
		owner:Add(self)
	end

	bag:Add(self.Path)
	bag:Connect(self.Path.Blocked, function(at: number)
		if self.Moving and at >= self.Origins[self.Index] then
			self.IsBlocked = true
		end
	end)
	bag:Connect(model.Destroying, function()
		self:Destroy()
	end)

	if RunService:IsServer() then
		for _, part in model:GetDescendants() do
			claim(model, part)
		end

		bag:Connect(model.DescendantAdded, function(part: Instance)
			claim(model, part)
		end)
	end

	return self
end

--[[
	Sets how many routes may be worked out at once, for all agents together. It is 4 without this.

	@param limit number -- A whole number of one or more
	@error Bad limit -- Raised for anything else
]]
function Navigation.SetBudget(limit: number)
	assert(
		type(limit) == "number" and limit >= 1 and limit % 1 == 0,
		"Navigation.SetBudget expects a whole number of one or more"
	)
	budget = limit
end

--[[
	Returns what was worked out so far, and what goes on right now.

	@return Stats -- The counts
]]
function Navigation.GetStats(): Stats
	local listed = 0

	for _ in walking do
		listed += 1
	end

	return {
		Computed = computed,
		Refused = refused,
		Waiting = #waiting,
		Working = working,
		Listed = listed,
	}
end

-- // INITIALIZATION // --
return table.freeze(Navigation)
