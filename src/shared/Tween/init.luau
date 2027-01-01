--[[
	Tween (Twill.Tween) - values that move over time, all of them on one loop.

	The loop runs only while something plays.

		Tween.Play(gui, { Position = UDim2.fromScale(0.5, 0.5) }, { Time = 0.4 })

		const door = Tween.new(model, { Pivot = open }, { Time = 1 }, bag)
		door:Play()

	- Moves properties, "@Attributes", the Pivot and Scale of a model, and fields of a table.
	- Follows a curve when a value is a list: the end, and one or two control points.
	- Gives a property to the newest tween that wants it, and cancels the older one.
	- Stops a tween whose write fails, and leaves the others running.
	- Refuses an instance on the server unless AllowServer says it is meant.

	OnCompleted fires after the last round. OnStopped says why it ended earlier:
	cancelled, gone when the instance left the world, or faulted.
]]

-- // VARIABLES // --
-- | Services | --
const RunService = game:GetService("RunService")

-- | Modules | --
const Bag = require("./Bag")
const Easing = require("@self/Easing")
const Interpolate = require("@self/Interpolate")
const Log = require("./Log")
const Signal = require("./Signal")

-- | Configuration | --
const DEFAULT_TIME = 1
const MOST_CONTROLS = 2
const ATTRIBUTE = "@"
const PIVOT = "Pivot"
const SCALE = "Scale"
const SMALLEST_SCALE = 0.001

-- | Types | --
export type Values = { [string]: any }

--[[
	How values move.

	@field Time -- Seconds for one round, 1 when left out
	@field EasingStyle -- The name of an Enum.EasingStyle, or a function from 0 to 1. "Quad" when left out
	@field EasingDirection -- "In", "Out", "InOut", or "OutIn"; "Out" when left out
	@field DelayTime -- Seconds before it starts, 0 when left out
	@field RepeatCount -- How many times it runs again, 0 when left out. Below zero it never ends
	@field Reverses -- Whether each round also goes back
	@field FPS -- The most steps in a second; every frame when left out
	@field AllowServer -- Whether an instance may move on the server, where each step is sent to every client
]]
export type Options = {
	Time: number?,
	EasingStyle: (string | Easing.Curve)?,
	EasingDirection: string?,
	DelayTime: number?,
	RepeatCount: number?,
	Reverses: boolean?,
	FPS: number?,
	AllowServer: boolean?,
}

--[[
	@field OnCompleted -- Fires after the last round
	@field OnStopped -- Fires when it ends earlier, with "cancelled", "gone", or "faulted"
]]
export type Tween = {
	OnCompleted: Signal.Signal<() -> ()>,
	OnStopped: Signal.Signal<(reason: string) -> ()>,

	Play: (self: Tween) -> Tween,
	Pause: (self: Tween) -> Tween,
	Cancel: (self: Tween) -> Tween,
	Reset: (self: Tween) -> Tween,
	IsPlaying: (self: Tween) -> boolean,
	Destroy: (self: Tween) -> (),
}

type Access = {
	Read: () -> any,
	Write: (value: any) -> (),
}

-- | State Management | --
const Tween = {}

const tween = {}
tween.__index = tween

const logger = Log.new("Twill.Tween")
const active: { any } = {}
const claims: { [any]: { [string]: any } } = {}

local connection: RBXScriptConnection? = nil

-- // FUNCTIONS // --
-- | Private | --
-- [ Loop ] --
--[[
	Takes a tween off the loop, and lets go of what it moves.

	@param self any -- The tween
	@param reason string? -- What to tell listeners, or nothing to stay silent
]]
const function stop(self: any, reason: string?)
	const index = self.Index

	if not index then
		return
	end

	const last = active[#active]
	last.Index = index
	active[index] = last
	active[#active] = nil
	self.Index = nil

	const held = claims[self.Target]

	for name in self.Writers do
		if held[name] == self then
			held[name] = nil
		end
	end

	if next(held) == nil then
		claims[self.Target] = nil
	end

	if #active == 0 and connection then
		connection:Disconnect()
		connection = nil
	end

	if reason then
		self.OnStopped:Fire(reason)
	end
end

--[[
	Forgets how far a tween got.

	@param self any -- The tween
]]
const function rewind(self: any)
	self.Elapsed = 0
	self.Waited = 0
	self.Rested = 0
	self.Rounds = 0
	self.IsReturning = false
end

--[[
	Ends a tween before its time. One made to be forgotten is destroyed.

	@param self any -- The tween
	@param reason string -- What to tell listeners
]]
const function abort(self: any, reason: string)
	rewind(self)
	stop(self, reason)

	if self.IsOnce and not self.Index then
		self:Destroy()
	end
end

--[[
	Ends one way of a round, and either turns, starts another round, or arrives.

	@param self any -- The tween
]]
const function turn(self: any)
	self.Elapsed = 0

	if self.Reverses and not self.IsReturning then
		self.IsReturning = true
		return
	end

	self.IsReturning = false
	self.Waited = 0
	self.Rounds += 1

	if self.Repeats < 0 or self.Rounds <= self.Repeats then
		return
	end

	stop(self)
	rewind(self)
	self.OnCompleted:Fire()

	if self.IsOnce and not self.Index then
		self:Destroy()
	end
end

--[[
	Moves a tween to where it is by now.

	@param self any -- The tween
	@param now number -- The time
]]
const function advance(self: any, now: number)
	if self.IsInstance and self.Target.Parent == nil then
		abort(self, "gone")
		return
	end

	local delta = math.max(now - self.Since, 0)
	self.Since = now

	if self.Waited < self.DelayTime then
		self.Waited += delta

		if self.Waited < self.DelayTime then
			return
		end

		delta = self.Waited - self.DelayTime
	end

	self.Elapsed += delta
	self.Rested += delta

	const progress = math.min(self.Elapsed / self.Time, 1)

	if progress < 1 and self.Rested < self.Interval then
		return
	end

	self.Rested = 0

	const alpha = if self.IsReturning then 1 - progress else progress
	const shaped = if alpha == 0 or alpha == 1 then alpha else self.Ease(alpha)

	if type(shaped) ~= "number" or not math.isfinite(shaped) then
		error(`EasingStyle gave {tostring(shaped)} at {alpha}`, 0)
	end

	for _, write in self.Writers do
		write(shaped)

		if not self.Index then
			return
		end
	end

	if progress == 1 then
		turn(self)
	end
end

--[[
	Moves every tween. A callback can stop, start, or destroy any of them, which can
	bring one here twice; the second time no time has passed for it.
]]
const function step()
	const now = os.clock()

	for index = #active, 1, -1 do
		const self = active[index]

		if not self then
			continue
		end

		const succeeded, problem = pcall(advance, self, now)

		if not succeeded then
			logger:Error(`a tween failed and was stopped: {tostring(problem)}`)
			abort(self, "faulted")
		end
	end
end

-- [ Building ] --
--[[
	Reports whether every number in a value is finite.

	@param value any -- A value of a type that can be moved
	@return boolean -- False also for NaN
]]
const function isFinite(value: any): boolean
	const kind = typeof(value)
	local numbers: { number } = {}

	if kind == "number" then
		numbers = { value }
	elseif kind == "Vector2" then
		numbers = { value.X, value.Y }
	elseif kind == "Vector3" then
		numbers = { value.X, value.Y, value.Z }
	elseif kind == "UDim" then
		numbers = { value.Scale }
	elseif kind == "UDim2" then
		numbers = { value.X.Scale, value.Y.Scale }
	elseif kind == "CFrame" then
		numbers = { value:GetComponents() }
	elseif kind == "Color3" then
		numbers = { value.R, value.G, value.B }
	elseif kind == "NumberRange" then
		numbers = { value.Min, value.Max }
	end

	for _, number in numbers do
		if not math.isfinite(number) then
			return false
		end
	end

	return true
end

--[[
	Finds how to read and write a value.

	@param target any -- The instance or table that has it
	@param name string -- Its name
	@return Access -- What reads and writes it
]]
const function accessTo(target: any, name: string): Access
	const isInstance = typeof(target) == "Instance"

	if isInstance and string.sub(name, 1, 1) == ATTRIBUTE then
		const attribute = string.sub(name, 2)

		return {
			Read = function(): any
				return target:GetAttribute(attribute)
			end,
			Write = function(value: any)
				target:SetAttribute(attribute, value)
			end,
		}
	elseif isInstance and name == PIVOT and target:IsA("PVInstance") then
		return {
			Read = function(): any
				return target:GetPivot()
			end,
			Write = function(value: any)
				target:PivotTo(value)
			end,
		}
	elseif isInstance and name == SCALE and target:IsA("Model") then
		return {
			Read = function(): any
				return target:GetScale()
			end,
			Write = function(value: any)
				target:ScaleTo(value)
			end,
		}
	end

	return {
		Read = function(): any
			return target[name]
		end,
		Write = function(value: any)
			target[name] = value
		end,
	}
end

--[[
	Works out how one value moves, and writes its start back to prove that it can.

	@param target any -- The instance or table that has it
	@param name string -- Its name
	@param destination any -- The end, or a list with the end and control points
	@return (alpha: number) -> () -- What puts it at a point of the way
]]
const function plan(target: any, name: string, destination: any): (alpha: number) -> ()
	const access = accessTo(target, name)
	const isReadable, from = pcall(access.Read)

	if not isReadable or from == nil then
		error(`{tostring(target)} has no '{name}' to move`, 0)
	end

	const points: { any } = if type(destination) == "table" then destination else { destination }

	if #points < 1 or #points > MOST_CONTROLS + 1 then
		error(`'{name}' has {#points} values, and takes the end and one or two control points`, 0)
	end

	for _, point in { from, table.unpack(points) } do
		if typeof(point) ~= typeof(from) then
			error(`'{name}' is a {typeof(from)}, and was given a {typeof(point)}`, 0)
		end

		if not isFinite(point) then
			error(`'{name}' can only move between finite numbers, and was given {tostring(point)}`, 0)
		end
	end

	local path = Interpolate.For(name, from, points[1], { table.unpack(points, 2) })

	if name == SCALE and typeof(target) == "Instance" and (target :: Instance):IsA("Model") then
		if points[1] <= 0 then
			error(`'{name}' of a model has to end above zero, and was given {points[1]}`, 0)
		end

		const smallest = math.min(from, points[1], SMALLEST_SCALE)
		const free = path

		path = function(alpha: number): any
			return math.max(free(alpha), smallest)
		end
	end

	const function write(alpha: number)
		access.Write(path(alpha))
	end

	const isWritable, problem = pcall(write, 0)

	if not isWritable then
		error(`'{name}' of {tostring(target)} cannot be written: {tostring(problem)}`, 0)
	end

	return write
end

--[[
	Reads a number out of the options.

	@param options any -- The options
	@param name string -- Which one
	@param default number -- What it is when left out
	@param isAllowed (value: number) -> boolean -- Whether a finite number will do
	@param expected string -- What it has to be, for the message
	@return number -- The number
]]
const function readNumber(
	options: any,
	name: string,
	default: number,
	isAllowed: (value: number) -> boolean,
	expected: string
): number
	const value = options[name]

	if value == nil then
		return default
	end

	if type(value) ~= "number" or not math.isfinite(value) or not isAllowed(value) then
		error(`{name} is {tostring(value)}, and it has to be {expected}`, 0)
	end

	return value
end

--[[
	Reports whether a number is above zero.

	@param value number -- The number
	@return boolean -- True when it is
]]
const function isPositive(value: number): boolean
	return value > 0
end

--[[
	Makes a tween, or raises what is wrong without naming the caller.

	@param target any -- What has the values
	@param values any -- Where each of them goes
	@param given any -- The options
	@param owner Bag.Bag? -- The bag it belongs to
	@param isOnce boolean -- Whether it is destroyed when it ends
	@return any -- The tween
]]
const function build(target: any, values: any, given: any, owner: Bag.Bag?, isOnce: boolean): any
	const isInstance = typeof(target) == "Instance"
	const options = if given == nil then {} else given

	if not isInstance and type(target) ~= "table" then
		error(`it expects an instance or a table to move, got a {typeof(target)}`, 0)
	elseif type(values) ~= "table" or next(values) == nil then
		error("it expects a table that names what to move", 0)
	elseif type(options) ~= "table" then
		error(`it expects a table of options, got a {typeof(options)}`, 0)
	elseif owner ~= nil and not Bag.Is(owner) then
		error("it expects a bag as the owner, or nothing", 0)
	elseif isInstance and RunService:IsServer() and not options.AllowServer then
		error(
			`{target:GetFullName()} needs AllowServer to move on the server, where every frame is sent to every client`,
			0
		)
	elseif options.Reverses ~= nil and type(options.Reverses) ~= "boolean" then
		error(`Reverses is {tostring(options.Reverses)}, and it has to be true or false`, 0)
	end

	const rate = readNumber(options, "FPS", 0, isPositive, "a number above zero")

	const self = setmetatable({
		Target = target,
		IsInstance = isInstance,
		IsOnce = isOnce,
		Owner = owner,

		OnCompleted = Signal.new(),
		OnStopped = Signal.new(),

		Time = readNumber(options, "Time", DEFAULT_TIME, isPositive, "a number of seconds above zero"),
		Ease = Easing.Get(options.EasingStyle, options.EasingDirection),
		Repeats = readNumber(options, "RepeatCount", 0, function(value: number): boolean
			return value % 1 == 0
		end, "a whole number, or below zero to repeat forever"),
		DelayTime = readNumber(options, "DelayTime", 0, function(value: number): boolean
			return value >= 0
		end, "a number of seconds, zero or more"),
		Interval = if rate > 0 then 1 / rate else 0,
		Reverses = options.Reverses == true,

		Writers = {},
		Since = 0,
		Index = nil,
		Watcher = nil,
		IsDestroyed = false,
	}, tween) :: any

	rewind(self)

	for name, destination in values do
		if type(name) ~= "string" then
			error(`it expects names of what to move, got a {typeof(name)}`, 0)
		end

		self.Writers[name] = plan(target, name, destination)
	end

	if owner then
		owner:Add(self)
	end

	if isInstance then
		self.Watcher = target.Destroying:Connect(function()
			stop(self, "gone")
			self:Destroy()
		end)
	end

	return self
end

-- | Public | --
-- [ Tween ] --
--[[
	Starts the tween, or goes on from where it was paused. Whatever moves the same
	values is cancelled.

	@return Tween -- The tween
	@error Destroyed -- Raised when the tween is destroyed
]]
function tween.Play(self: any): any
	if self.IsDestroyed then
		error("Tween:Play was called on a tween that is destroyed", 2)
	end

	if self.Index then
		return self
	end

	const held = claims[self.Target] or {}
	const losers: { any } = {}
	claims[self.Target] = held

	for name in self.Writers do
		if held[name] and not table.find(losers, held[name]) then
			table.insert(losers, held[name])
		end

		held[name] = self
	end

	table.insert(active, self)
	self.Index = #active
	self.Since = os.clock()

	if not connection then
		const beat = if RunService:IsClient() then RunService.PreRender else RunService.PostSimulation
		connection = beat:Connect(step)
	end

	for _, loser in losers do
		loser:Cancel()
	end

	return self
end

--[[
	Holds the tween where it is. No signal fires.

	@return Tween -- The tween
]]
function tween.Pause(self: any): any
	stop(self)

	return self
end

--[[
	Stops the tween and forgets how far it got. The values stay where they are.

	@return Tween -- The tween
]]
function tween.Cancel(self: any): any
	abort(self, "cancelled")

	return self
end

--[[
	Stops the tween and puts every value back where it was when the tween was made.

	@return Tween -- The tween
]]
function tween.Reset(self: any): any
	stop(self, "cancelled")
	rewind(self)

	for _, write in self.Writers do
		write(0)
	end

	if self.IsOnce and not self.Index then
		self:Destroy()
	end

	return self
end

--[[
	Reports whether the tween plays right now.

	@return boolean -- False also while it is paused
]]
function tween.IsPlaying(self: any): boolean
	return self.Index ~= nil
end

--[[
	Ends the tween for good, without a signal. Does nothing the second time.
]]
function tween.Destroy(self: any)
	if self.IsDestroyed then
		return
	end

	self.IsDestroyed = true
	stop(self)

	if self.Watcher then
		self.Watcher:Disconnect()
	end

	if self.Owner then
		self.Owner:Release(self)
	end

	self.OnCompleted:Destroy()
	self.OnStopped:Destroy()
	self.Writers = {}
end

-- [ Module ] --
--[[
	Makes a tween that waits to be played.

	@param target Instance | Values -- What has the values
	@param values Values -- Where each of them goes, by name
	@param options Options? -- How long it takes, and how it moves
	@param owner Bag.Bag? -- The bag it is destroyed with
	@return Tween -- The tween
	@error Bad arguments -- Raised on a value or an option that cannot be used
]]
function Tween.new(target: Instance | Values, values: Values, options: Options?, owner: Bag.Bag?): Tween
	const succeeded, made = pcall(build, target, values, options, owner, false)

	if not succeeded then
		error(`Tween.new: {made}`, 2)
	end

	return made
end

--[[
	Makes a tween, plays it, and destroys it when it ends.

	@param target Instance | Values -- What has the values
	@param values Values -- Where each of them goes, by name
	@param options Options? -- How long it takes, and how it moves
	@param owner Bag.Bag? -- The bag it is destroyed with
	@return Tween -- The tween
	@error Bad arguments -- Raised on a value or an option that cannot be used
]]
function Tween.Play(target: Instance | Values, values: Values, options: Options?, owner: Bag.Bag?): Tween
	const succeeded, made = pcall(build, target, values, options, owner, true)

	if not succeeded then
		error(`Tween.Play: {made}`, 2)
	end

	return made:Play()
end

--[[
	Returns how many tweens play right now.

	@return number -- The count
]]
function Tween.Active(): number
	return #active
end

--[[
	Reports whether a value is a tween.

	@param value any -- Anything
	@return boolean -- True for what this module made
]]
function Tween.Is(value: any): boolean
	return type(value) == "table" and getmetatable(value :: any) == tween
end

-- // INITIALIZATION // --
return table.freeze(Tween)
