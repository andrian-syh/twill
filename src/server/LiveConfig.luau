--[[
	LiveConfig (Twill.LiveConfig) - the configs of the experience, with a default for each.

		LiveConfig.Configure({ Defaults = { BossHealth = 500, IsEventOn = false } })
		const health = LiveConfig.Get("BossHealth")
		LiveConfig.Observe("IsEventOn", setEvent, bag)

	- Answers at once, with the default as long as nothing else has come.
	- Leaves out a value of another type than its default.
	- Takes a change while the server runs, and tells whoever watches the key.
	- Knows the values that Roblox chose for one player, as in an experiment.
	- Goes on asking when configs cannot be reached.

	A key without a default raises, so a wrong name shows at once. A table cannot be changed.
]]

-- // VARIABLES // --
-- | Services | --
const Players = game:GetService("Players")

-- | Modules | --
const Link = require("./Link")
const Platform = require("./Platform")

const Shared: any = Link
const Bag = Shared.Bag
const Delta = Shared["Replication/Delta"]
const Log = Shared.Log
const Scope = Shared.Scope
const Signal = Shared.Signal
const Watch = Shared.Watch

-- | Configuration | --
const FIRST_WAIT = 5
const LONGEST_WAIT = 60
const OPTIONS: { [any]: boolean } = table.freeze({ Defaults = true, Refresh = true, PerPlayer = true }) :: any

-- | Types | --
--[[
	What is asked for.

	@field Defaults -- Every key and the value it has until the configs come. Its type is the only one that is taken
	@field Refresh -- "Auto" takes a change at once, and "Manual" waits for LiveConfig.Refresh. "Auto" when left out
	@field PerPlayer -- Whether the values of each player are loaded when they join, as an experiment needs
]]
export type Options = {
	Defaults: { [string]: any },
	Refresh: ("Auto" | "Manual")?,
	PerPlayer: boolean?,
}

export type Connection = typeof(Link.Signal.new():Connect(function() end))

type Values = { [string]: any }

type Source = {
	Snapshot: any,
	Values: Values,
}

-- | State Management | --
const LiveConfig = {}
const logger = Log.new("Twill.LiveConfig")

const personal: { [Player]: Source } = {}
const loading: { [Player]: any } = {}
const signals: { [string]: any } = {}
const reported: { [string]: string } = {}

local defaults: Values? = nil
local isAutomatic = true
local general: Source? = nil

-- // FUNCTIONS // --
-- | Private | --
--[[
	Makes a value that nobody can change.

	@param value any -- The value
	@return any -- A copy of it
]]
const function fix(value: any): any
	const copy = Delta.Copy(value)

	const function freeze(held: any)
		if type(held) == "table" then
			for _, inner in held do
				freeze(inner)
			end

			table.freeze(held)
		end
	end

	freeze(copy)

	return copy
end

--[[
	Tells whether two values hold the same.

	@param first any -- One value
	@param second any -- The other
	@return boolean -- Whether they do
]]
const function isSame(first: any, second: any): boolean
	if type(first) ~= "table" or type(second) ~= "table" then
		return first == second
	end

	const fresh, removed = Delta.Diff(first, second)

	return fresh == nil and #removed == 0
end

--[[
	Refuses a call before Configure.

	@param from string -- The function that was called
	@return Values -- The defaults
	@error Too early -- Raised before Configure
]]
const function expectReady(from: string): Values
	return defaults or error(`LiveConfig.{from} was called before LiveConfig.Configure`, 3)
end

--[[
	Refuses a key without a default.

	@param key any -- The key
	@param from string -- The function that was called
	@return Values -- The defaults
	@error Bad key -- Raised when it has none, and before Configure
]]
const function expectKey(key: any, from: string): Values
	const known = defaults or error(`LiveConfig.{from} was called before LiveConfig.Configure`, 3)

	if type(key) ~= "string" or known[key] == nil then
		error(`LiveConfig.{from} has no default for '{tostring(key)}'`, 3)
	end

	return known
end

--[[
	Reads what a snapshot says for every key that has a default.

	@param snapshot any -- The snapshot
	@return Values -- A value for each
]]
const function read(snapshot: any): Values
	const values: Values = {}

	for key, default in defaults :: Values do
		const succeeded, value = pcall(snapshot.GetValue, snapshot, key)
		const isUsable = succeeded and typeof(value) == typeof(default)
		values[key] = if isUsable then fix(value) else default

		if succeeded and value ~= nil and not isUsable and reported[key] ~= typeof(value) then
			reported[key] = typeof(value)
			logger:Warn(`'{key}' came as a {typeof(value)}, and its default is a {typeof(default)}, which stays`)
		end
	end

	return values
end

--[[
	Asks for a snapshot.

	@param player Player? -- Whose, or nothing for everybody's
	@return any -- The snapshot, or nothing
	@return string -- What went wrong
	@yields
]]
const function fetchAsync(player: Player?): (any, string)
	const succeeded, snapshot: any = pcall(Platform.GetConfigAsync, player)

	if not succeeded then
		return nil, tostring(snapshot)
	elseif not snapshot or snapshot.Error == Enum.ConfigSnapshotErrorState.LoadFailed then
		return nil, "they did not load"
	end

	return snapshot, ""
end

--[[
	Tells everybody who watches a key that it changed.

	@param before Values -- What the keys held
	@param after Values -- What they hold
]]
const function announce(before: Values, after: Values)
	for key, signal in signals do
		if not isSame(before[key], after[key]) then
			signal:Fire(after[key])
		end
	end
end

--[[
	Takes what is new.

	@param source Source -- Where the values come from
]]
const function renew(source: Source)
	const succeeded, problem = pcall(source.Snapshot.Refresh, source.Snapshot)

	if not succeeded or source.Snapshot.Error == Enum.ConfigSnapshotErrorState.LoadFailed then
		logger:Warn(`the configs stay as they are, because they did not refresh: {tostring(problem)}`)
		return
	end

	const before = source.Values
	source.Values = read(source.Snapshot)

	if source == general then
		announce(before, source.Values)
	end
end

--[[
	Takes what is new whenever there is something, unless the game does that.

	@param source Source -- Where the values come from
	@return any -- The connection
]]
const function follow(source: Source): any
	const connection = source.Snapshot.UpdateAvailable:Connect(function()
		if isAutomatic then
			renew(source)
		end
	end)

	if isAutomatic and source.Snapshot.Outdated then
		renew(source)
	end

	return connection
end

--[[
	Asks for the configs of everybody until they come.

	@param known Values -- The defaults
	@yields
]]
const function loadAsync(known: Values)
	local pause = FIRST_WAIT
	local isReported = false

	while true do
		const snapshot, problem = fetchAsync(nil)

		if snapshot then
			const source: Source = { Snapshot = snapshot, Values = read(snapshot) }
			general = source
			announce(known, source.Values)
			follow(source)
			return
		elseif not isReported then
			isReported = true
			logger:Warn(`the defaults stand in until the configs come: {problem}`)
		end

		task.wait(pause)
		pause = math.min(pause * 2, LONGEST_WAIT)
	end
end

-- | Public | --
--[[
	Names every key and its default, and begins to ask for the configs. Call it once, in Init.

	@param options Options -- The defaults, whether changes are taken at once, and whether each player has their own
	@error Bad options -- Raised for options that cannot be used, and for a second call
]]
function LiveConfig.Configure(options: Options)
	const given: any = options
	assert(not defaults, "LiveConfig.Configure was called already")
	assert(type(given) == "table", "LiveConfig.Configure expects a table")

	for field in given do
		assert(OPTIONS[field], `LiveConfig.Configure has no option '{tostring(field)}'`)
	end

	assert(type(given.Defaults) == "table", "Defaults of LiveConfig has to be a table")
	assert(
		given.Refresh == nil or given.Refresh == "Auto" or given.Refresh == "Manual",
		'Refresh of LiveConfig has to be "Auto" or "Manual"'
	)
	assert(given.PerPlayer == nil or type(given.PerPlayer) == "boolean", "PerPlayer of LiveConfig has to be a boolean")

	for key in given.Defaults do
		assert(type(key) == "string" and key ~= "", "Defaults of LiveConfig has to name every key with text")
	end

	const known = fix(given.Defaults)
	defaults = known
	isAutomatic = given.Refresh ~= "Manual"
	task.spawn(loadAsync, known)

	if given.PerPlayer then
		Watch.Players(function(player: Player)
			LiveConfig.LoadForAsync(player)
		end)
	end
end

--[[
	Tells whether the configs have come.

	@return boolean -- False while the defaults stand in
]]
function LiveConfig.IsLive(): boolean
	return general ~= nil
end

--[[
	Returns the defaults.

	@return { [string]: any } -- The default of each key
	@error Too early -- Raised before Configure
]]
function LiveConfig.Defaults(): { [string]: any }
	return expectReady("Defaults")
end

--[[
	Returns the value of a key.

	@param key string -- The key
	@return any -- Its value, or its default
	@error Bad key -- Raised for a key without a default, and before Configure
]]
function LiveConfig.Get(key: string): any
	const known = expectKey(key, "Get")

	return (if general then general.Values else known)[key]
end

--[[
	Returns the value of a key for one player.

	@param player Player -- The player
	@param key string -- The key
	@return any -- Their value, or everybody's while theirs has not come
	@error Bad arguments -- Raised for no player, a key without a default, and before Configure
]]
function LiveConfig.GetFor(player: Player, key: string): any
	const known = expectKey(key, "GetFor")
	assert(typeof(player) == "Instance" and player:IsA("Player"), "LiveConfig.GetFor expects a player")
	const source = personal[player] or general

	return (if source then source.Values else known)[key]
end

--[[
	Loads the values of one player, unless they are loaded. With PerPlayer this happens
	when they join.

	@param player Player -- The player
	@return boolean -- Whether theirs are here
	@error Bad player -- Raised when it is no player, and before Configure
	@yields
]]
function LiveConfig.LoadForAsync(player: Player): boolean
	expectReady("LoadForAsync")
	assert(typeof(player) == "Instance" and player:IsA("Player"), "LiveConfig.LoadForAsync expects a player")

	if personal[player] then
		return true
	elseif loading[player] then
		loading[player]:Wait()
		return personal[player] ~= nil
	end

	const finished = Signal.new()
	loading[player] = finished
	const snapshot, problem = fetchAsync(player)
	loading[player] = nil

	if not snapshot then
		logger:Warn(`{player.Name} has the configs of everybody, because theirs did not come: {problem}`)
	elseif player.Parent == Players then
		const source: Source = { Snapshot = snapshot, Values = read(snapshot) }
		personal[player] = source
		const bag = Scope.Player(player)
		bag:Add(function()
			personal[player] = nil
		end)
		bag:Add(follow(source))
	end

	finished:Fire()

	return personal[player] ~= nil
end

--[[
	Takes what is new, for everybody and for each player. Only Refresh = "Manual" needs it.

	@error Too early -- Raised before Configure
]]
function LiveConfig.Refresh()
	expectReady("Refresh")

	if general then
		renew(general)
	end

	for _, source in personal do
		renew(source)
	end
end

--[[
	Runs a callback with the value of a key now, and whenever it changes.

	@param key string -- The key
	@param callback (value: any) -> () -- Receives the value
	@param owner Bag? -- Stops the watching when it closes
	@return Connection -- Stops it as well
	@error Bad arguments -- Raised when an argument cannot be used, and before Configure
]]
function LiveConfig.Observe(key: string, callback: (value: any) -> (), owner: typeof(Link.Bag.new())?): Connection
	expectKey(key, "Observe")
	assert(type(callback) == "function", "LiveConfig.Observe expects a function")
	assert(owner == nil or Bag.Is(owner), "LiveConfig.Observe expects a bag as the owner, or nothing")

	const signal = signals[key] or Signal.new()
	signals[key] = signal
	const connection = signal:Connect(callback)

	if owner then
		owner:Add(connection)
	end

	task.spawn(callback, LiveConfig.Get(key))

	return connection
end

-- // INITIALIZATION // --
return table.freeze(LiveConfig)
