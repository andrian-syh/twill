--[[
	Lifecycle (Twill.Lifecycle) - finds the services of a game, starts them in order, and tells them who plays.

	Every ModuleScript directly inside the folders given to Start is a service. All
	of its fields are optional.

		MyService.Priority = 50
		MyService.Critical = true

		function MyService.Init() end
		function MyService.Start() end
		function MyService.OnPlayerReady(player, data, bag) end
		function MyService.OnPlayerRemoving(player) end

	- Orders services by Priority, lowest first, and then by name.
	- Finishes every Init before the first Start.
	- Holds a player back until the gate lets them in.
	- Tells a service about a leaving player only when it was told of their arrival.
	- Refuses every player when a Critical service cannot start.

	The hooks take no self. A client gets Init and Start only, because there a new
	player is somebody else.
]]

-- // VARIABLES // --
-- | Services | --
const Players = game:GetService("Players")
const RunService = game:GetService("RunService")

-- | Modules | --
const Format = require("./Format")
const Log = require("./Log")
const Registry = require("./Scope/Registry")
const Scope = require("./Scope")

-- | Configuration | --
const DEFAULT_PRIORITY = 100
const SLOW_SECONDS = 10
const HOOKS = table.freeze({ "Init", "Start", "OnPlayerReady", "OnPlayerRemoving" })

-- | Types | --
--[[
	What a service can have. Everything is optional.

	@field Priority -- Lower numbers boot first, 100 when left out
	@field Critical -- Whether every player is turned away when this service cannot start
	@field Init -- Runs once, before any service starts
	@field Start -- Runs once, after every Init has ended
	@field OnPlayerReady -- Runs for each player, with their data and a bag that closes when they leave. Server only
	@field OnPlayerRemoving -- Runs when a player leaves who was ready. Server only
]]
export type Service = {
	Priority: number?,
	Critical: boolean?,

	Init: (() -> ())?,
	Start: (() -> ())?,
	OnPlayerReady: ((player: Player, data: any, bag: Scope.Bag) -> ())?,
	OnPlayerRemoving: ((player: Player) -> ())?,
}

export type PlayerGate = (player: Player, release: (data: any) -> ()) -> ()

type Entry = {
	Name: string,
	Priority: number,
	IsCritical: boolean,
	Service: Service,
}

type Arrival = {
	Reached: number,
	IsReleased: boolean,
	IsOver: boolean,
}

-- | State Management | --
const Lifecycle = {}

const logger = Log.new("Twill.Lifecycle")
const ordered: { Entry } = {}
const services: { [string]: Service } = {}
const arrivals: { [Player]: Arrival } = {}

local playerGate: PlayerGate? = nil
local hasStarted = false
local failure: string? = nil

-- // FUNCTIONS // --
-- | Private | --
-- [ Boot ] --
--[[
	Gives up on this side. A server turns every player away, now and later. Only the
	first reason counts.

	@param reason string -- What went wrong
]]
const function giveUp(reason: string)
	if failure then
		return
	end

	failure = reason

	if not RunService:IsServer() then
		logger:Error(`the boot failed: {reason}`)
		return
	end

	logger:Error(`players are refused: {reason}`)

	const function refuse(player: Player)
		player:Kick(`This server failed to start.\n\n{reason}\n\nPlease rejoin.`)
	end

	Scope.Framework():Connect(Players.PlayerAdded, refuse)

	for _, player in Players:GetPlayers() do
		refuse(player)
	end
end

--[[
	Calls a hook of a service, when it has one. A hook that raises is reported, and
	the services after it go on.

	@param entry Entry -- The service
	@param name string -- The hook
	@param ... any -- What to call it with
	@return boolean -- False when the hook raised
	@yields
]]
const function callHook(entry: Entry, name: string, ...: any): boolean
	const hook = (entry.Service :: any)[name]

	if hook == nil then
		return true
	end

	const succeeded, problem = pcall(hook, ...)

	if not succeeded then
		logger:Error(`'{entry.Name}' failed in {name}: {tostring(problem)}`)
	end

	return succeeded
end

--[[
	Runs one step of the boot for a service, and names it when it holds up the boot.

	@param entry Entry -- The service
	@param name string -- Init or Start
	@param isBlocking boolean -- Whether the services after it wait for it
	@yields
]]
const function bootStep(entry: Entry, name: string, isBlocking: boolean)
	const reminder = if isBlocking
		then task.delay(SLOW_SECONDS, function()
			logger:Warn(`'{entry.Name}' is still in {name}, and every service waits for it`)
		end)
		else nil
	const succeeded = callHook(entry, name)

	if reminder then
		task.cancel(reminder)
	end

	if not succeeded and entry.IsCritical then
		giveUp(`Critical service '{entry.Name}' failed {name}.`)
	end
end

--[[
	Adds a service to the boot, and reports a field that cannot be used.

	@param name string -- The service
	@param service any -- What its module returned
]]
const function enlist(name: string, service: any)
	for _, hook in HOOKS do
		if service[hook] ~= nil and type(service[hook]) ~= "function" then
			logger:Error(`{hook} of '{name}' is a {typeof(service[hook])} and not a function`)
		end
	end

	local priority: any = service.Priority

	if priority == nil then
		priority = DEFAULT_PRIORITY
	elseif type(priority) ~= "number" or not math.isfinite(priority) then
		logger:Error(`Priority of '{name}' is {tostring(priority)} and not a number; it boots at {DEFAULT_PRIORITY}`)
		priority = DEFAULT_PRIORITY
	end

	const isCritical = service.Critical == true
	services[name] = service
	table.insert(ordered, { Name = name, Priority = priority, IsCritical = isCritical, Service = service })
end

--[[
	Loads the services of a folder. What cannot be one is reported and left out.

	@param folder Instance -- The folder
]]
const function collect(folder: Instance)
	for _, child in folder:GetChildren() do
		if child:IsA("Folder") then
			logger:Warn(`{child:GetFullName()} is a folder; pass it to Start as well to boot what is inside it`)
		end

		if not child:IsA("ModuleScript") then
			continue
		end

		if services[child.Name] then
			logger:Warn(`{child:GetFullName()} has the name of another service, and is left out`)
			continue
		end

		const hasLoaded, problem = pcall(function()
			const service: any = (require :: any)(child)

			if type(service) == "table" then
				enlist(child.Name, service)
			end
		end)

		if not hasLoaded then
			logger:Error(`{child:GetFullName()} did not load: {tostring(problem)}`)
		end
	end
end

-- [ Players ] --
--[[
	Tells every service that a player is in, one after the other. It stops when the
	player leaves meanwhile, so that nobody is told of someone who is gone.

	@param player Player -- Who is in
	@param arrival Arrival -- How far the telling got
	@param data any -- What the gate let them in with
	@yields
]]
const function announce(player: Player, arrival: Arrival, data: any)
	for index, entry in ordered do
		if failure or arrival.IsOver or player.Parent ~= Players then
			return
		end

		arrival.Reached = index
		callHook(entry, "OnPlayerReady", player, data, Scope.Player(player))
	end
end

--[[
	Takes a player to the gate, and in when it lets them.

	@param player Player -- Who has joined
	@yields
]]
const function welcome(player: Player)
	if failure or arrivals[player] or player.Parent ~= Players then
		return
	end

	const arrival: Arrival = { Reached = 0, IsReleased = false, IsOver = false }
	arrivals[player] = arrival

	const function release(data: any)
		if arrival.IsReleased then
			return
		end

		arrival.IsReleased = true
		announce(player, arrival, data)
	end

	if not playerGate then
		release(nil)
		return
	end

	const succeeded, problem = pcall(playerGate, player, release)

	if succeeded then
		return
	end

	logger:Error(`the player gate failed: {tostring(problem)}`)

	if not arrival.IsReleased and not arrival.IsOver then
		player:Kick("This server failed to load your session. Please rejoin.")
	end
end

--[[
	Tells the services that heard of a player that they leave, in the opposite order,
	and closes the bag of the player after the last one.

	@param player Player -- Who leaves
	@yields
]]
const function dismiss(player: Player)
	const arrival = arrivals[player]
	arrivals[player] = nil

	if arrival then
		arrival.IsOver = true

		for index = arrival.Reached, 1, -1 do
			callHook(ordered[index], "OnPlayerRemoving", player)
		end
	end

	Registry.Leave(player)
end

-- | Public | --
--[[
	Sets what holds a joining player back until everything they need is there.
	Install it in Init, because players who are in already were never held.

	@param gate PlayerGate? -- Calls release to let the player in; nothing removes the gate
	@error Client -- Raised on a client, where no player is held
]]
function Lifecycle.SetPlayerGate(gate: PlayerGate?)
	assert(RunService:IsServer(), "Lifecycle.SetPlayerGate is server only")
	assert(gate == nil or type(gate) == "function", "Lifecycle.SetPlayerGate expects a function or nothing")

	if hasStarted and next(arrivals) then
		logger:Warn("the player gate was set after players came in, and they were not held")
	end

	playerGate = gate
end

--[[
	Returns a service by its name.

	@param name string -- The name of its module
	@return T -- The service
	@error Unknown -- Raised when no service has that name
]]
function Lifecycle.Get<T>(name: string): T
	const service: any = services[name]

	if not service then
		error(
			`Lifecycle.Get has no service named '{tostring(name)}'{if hasStarted
				then ""
				else ", and Start has not run yet"}`,
			2
		)
	end

	return service
end

--[[
	Returns why this side gave up.

	@return string? -- The reason, or nothing when it did not
]]
function Lifecycle.GetFailure(): string?
	return failure
end

--[[
	Returns the services in the order they boot.

	@return { string } -- Their names, in a new list
]]
function Lifecycle.GetBootOrder(): { string }
	const names: { string } = {}

	for _, entry in ordered do
		table.insert(names, entry.Name)
	end

	return names
end

--[[
	Boots every service, and then lets the players in. A second call does nothing.

	@param folders Instance | { Instance } -- Where the services are
	@error Not a folder -- Raised for anything that is no instance, before a service is loaded
	@yields
]]
function Lifecycle.Start(folders: Instance | { Instance })
	const list: { any } = if type(folders) == "table" then folders else { folders }

	assert(#list > 0, "Lifecycle.Start expects a folder, or a list of them")

	for _, folder in list do
		assert(typeof(folder) == "Instance", `Lifecycle.Start expects folders, got a {typeof(folder)}`)
	end

	if hasStarted then
		logger:Warn("Start was called again, and did nothing")
		return
	end

	hasStarted = true

	for _, folder in list do
		collect(folder)
	end

	table.sort(ordered, function(first: Entry, second: Entry): boolean
		if first.Priority ~= second.Priority then
			return first.Priority < second.Priority
		end

		return first.Name < second.Name
	end)

	for _, entry in ordered do
		bootStep(entry, "Init", true)
	end

	for _, entry in ordered do
		task.spawn(bootStep, entry, "Start", false)
	end

	if RunService:IsServer() then
		Registry.ClosesPlayers = false
		Scope.Framework():Connect(Players.PlayerAdded, welcome)
		Scope.Framework():Connect(Players.PlayerRemoving, dismiss)

		for _, player in Players:GetPlayers() do
			task.spawn(welcome, player)
		end
	end

	logger:Info(`booted {Format.Plural(#ordered, "service")}`)
end

-- // INITIALIZATION // --
return table.freeze(Lifecycle)
