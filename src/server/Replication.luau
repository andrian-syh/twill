--[[
	Replication (Twill.Replication on the server) - state that players see, sent when it changes.

		Replication.Set("Round", { Number = 1, Left = 30 })
		Replication.SetPath("Round", "Left", 29)
		Replication.SetFor(player, "Wallet", { Coins = 250 })

	- Sends a key to everyone, or to one player only.
	- Sends what changed, ten times a second at most, however often it is written.
	- Refuses a write that the validator of its key does not take, whichever way it is written.
	- Holds a key back while it is frozen, and sends all of it afterwards.

	A player with a value of their own under a key sees that one, and everyone else the
	shared one. A name has no dot, because what follows a dot is a path into the value.
]]

-- // VARIABLES // --
-- | Services | --
const Players = game:GetService("Players")
const RunService = game:GetService("RunService")

-- | Modules | --
const Net = require("./Net")
const Shared: any = require("./Link")

const Delta = Shared["Replication/Delta"]
const Limit = Shared.Limit
const Log = Shared.Log
const Packets = Shared["Replication/Packets"]
const Signal = Shared.Signal

-- | Configuration | --
const SEND_SECONDS = 0.1
const REPORT_SECONDS = 5

-- | Types | --
type Viewer = {
	Own: { [string]: any },
	Seen: { [string]: any },
	Dirty: { [string]: boolean },
	SentAt: { [string]: number },
	IsReady: boolean,
}

type Rules = {
	Validator: ((value: any) -> boolean)?,
	Throttle: number?,
	IsFrozen: boolean?,
	Changed: any,
}

-- | State Management | --
const Replication = {}

const logger = Log.new("Twill.Replication")
const speak = Limit.Throttle(REPORT_SECONDS)
const shared: { [string]: any } = {}
const viewers: { [Player]: Viewer } = {}
const rules: { [string]: Rules } = {}

local sent = 0
local sinceSent = 0

-- // FUNCTIONS // --
-- | Private | --
-- [ Arguments ] --
--[[
	Refuses something that is no name of a key.

	@param key any -- What was given
	@param from string -- Who asks, for the message
]]
const function expectKey(key: any, from: string)
	if type(key) ~= "string" or key == "" or string.find(key, ".", 1, true) or not utf8.len(key) then
		error(`Replication.{from} expects a key, which is text without a dot`, 3)
	end
end

--[[
	Reads a path.

	@param path any -- What was given
	@param from string -- Who asks, for the message
	@return { string } -- Its steps
]]
const function expectPath(path: any, from: string): { string }
	const steps = Delta.Steps(path)

	if not steps then
		error(`Replication.{from} expects a path such as Coins, or Stats.Wins`, 3)
	end

	return steps
end

--[[
	Returns the rules of a key.

	@param key string -- The key
	@return Rules -- Its rules, which can be changed
]]
const function rulesOf(key: string): Rules
	const known = rules[key]

	if known then
		return known
	end

	const made: Rules = { Changed = Signal.new() }
	rules[key] = made

	return made
end

--[[
	Returns what is kept for a player, and makes it on first use.

	@param player any -- The player
	@param from string -- Who asks, for the message
	@return Viewer? -- Nothing for a player who is not here
]]
const function viewerOf(player: any, from: string): Viewer?
	if typeof(player) ~= "Instance" or not (player :: Instance):IsA("Player") then
		error(`Replication.{from} expects a player`, 3)
	end

	if viewers[player] or player.Parent ~= Players then
		return viewers[player]
	end

	const viewer: Viewer = { Own = {}, Seen = {}, Dirty = {}, SentAt = {}, IsReady = false }
	viewers[player] = viewer

	return viewer
end

-- [ Writing ] --
--[[
	Asks the validator of a key about a value. Clearing a key is always allowed.

	@param key string -- The key
	@param value any -- The value
	@return boolean -- False when it is refused
]]
const function isValid(key: string, value: any): boolean
	const validator = if rules[key] then rules[key].Validator else nil

	if not validator or value == nil then
		return true
	end

	const succeeded, verdict = pcall(validator, value)

	if not succeeded then
		logger:Error(`the validator of '{key}' failed: {tostring(verdict)}`)
	elseif verdict ~= true then
		logger:Warn(`the validator of '{key}' refused a write`)
	end

	return succeeded and verdict == true
end

--[[
	Puts a value under a key, and has it sent.

	@param viewer Viewer? -- Whose own key it is, or nobody for a shared one
	@param player Player? -- The same player
	@param key string -- The key
	@param value any -- The value
]]
const function publish(viewer: Viewer?, player: Player?, key: string, value: any)
	if viewer then
		viewer.Own[key] = value
		viewer.Dirty[key] = true
	else
		shared[key] = value

		for _, other in viewers do
			other.Dirty[key] = true
		end
	end

	if rules[key] then
		rules[key].Changed:Fire(value, player)
	end
end

--[[
	Writes one field of a key. A key with a validator is changed in a copy first, so
	that a refusal leaves nothing behind.

	@param viewer Viewer? -- Whose own key it is, or nobody for a shared one
	@param player Player? -- The same player
	@param key string -- The key
	@param steps { string } -- The path to the field
	@param value any -- The value
	@return boolean -- False when it cannot be written
]]
const function writePath(viewer: Viewer?, player: Player?, key: string, steps: { string }, value: any): boolean
	const current = (if viewer then viewer.Own else shared)[key]

	if current ~= nil and type(current) ~= "table" then
		return false
	end

	const isGuarded = rules[key] ~= nil and rules[key].Validator ~= nil
	const target = if current == nil then {} elseif isGuarded then Delta.Copy(current) else current

	if not Delta.Write(target, steps, value) or not isValid(key, target) then
		return false
	end

	publish(viewer, player, key, target)

	return true
end

--[[
	Adds to a number in a key.

	@param viewer Viewer? -- Whose own key it is, or nobody for a shared one
	@param player Player? -- The same player
	@param key string -- The key
	@param steps { string } -- The path to the number
	@param amount number -- What to add
	@return number? -- What it is now, or nothing when it is no number or was refused
]]
const function add(viewer: Viewer?, player: Player?, key: string, steps: { string }, amount: number): number?
	const current = Delta.Resolve((if viewer then viewer.Own else shared)[key], steps)

	if current ~= nil and type(current) ~= "number" then
		return nil
	end

	const total = (current or 0) + amount

	return if writePath(viewer, player, key, steps, total) then total else nil
end

--[[
	Replaces a key with what a function makes of it.

	@param viewer Viewer? -- Whose own key it is, or nobody for a shared one
	@param player Player? -- The same player
	@param key string -- The key
	@param transform any -- Receives the value, and returns the next
	@param from string -- Who asks, for the message
]]
const function transformKey(viewer: Viewer?, player: Player?, key: string, transform: any, from: string)
	const current = (if viewer then viewer.Own else shared)[key]
	const isGuarded = rules[key] ~= nil and rules[key].Validator ~= nil
	const value = transform(if isGuarded then Delta.Copy(current) else current)

	if value == nil then
		error(`Replication.{from} expects its function to return the value of '{key}'; Set clears a key`, 3)
	end

	if isValid(key, value) then
		publish(viewer, player, key, value)
	end
end

-- [ Sending ] --
--[[
	Sends a player what changed under a key since they last heard of it.

	@param player Player -- The player
	@param viewer Viewer -- What is kept for them
	@param key string -- The key
]]
const function send(player: Player, viewer: Viewer, key: string)
	const own = viewer.Own[key]
	const value = if own ~= nil then own else shared[key]
	const seen = viewer.Seen[key]
	local hasSent = true

	if value == nil then
		if seen == nil then
			return
		end

		hasSent = Packets.State:FireClient(player, key, Packets.Gone, nil, nil)
	elseif type(value) == "table" and type(seen) == "table" then
		const fresh, removed = Delta.Diff(seen, value)

		if not fresh and #removed == 0 then
			return
		end

		hasSent = Packets.State:FireClient(player, key, Packets.Change, fresh, removed)
	elseif value ~= seen then
		hasSent = Packets.State:FireClient(player, key, Packets.Whole, value, nil)
	else
		return
	end

	if not hasSent then
		error("it cannot be sent; it goes again when it is written next", 0)
	end

	viewer.Seen[key] = Delta.Copy(value)
	sent += 1
end

--[[
	Sends a player every key that was written.

	@param player Player -- The player
	@param viewer Viewer -- What is kept for them
	@param now number -- The time
	@param isFirst boolean -- Whether they hear of everything for the first time
]]
const function sendAll(player: Player, viewer: Viewer, now: number, isFirst: boolean)
	for key in viewer.Dirty do
		const rule = rules[key]

		if rule and not isFirst then
			if rule.IsFrozen or (rule.Throttle and now - (viewer.SentAt[key] or -math.huge) < rule.Throttle) then
				continue
			end
		end

		viewer.Dirty[key] = nil
		viewer.SentAt[key] = now

		const succeeded, problem = pcall(send, player, viewer, key)
		const count = if succeeded then nil else speak(player, key)

		if count then
			logger:Error(`'{key}' did not reach {player.Name}: {tostring(problem)} ({count} time(s))`)
		end
	end
end

--[[
	Sends a player everything, once their client listens.

	@param player Player -- The player
]]
const function start(player: Player)
	const viewer = viewerOf(player, "Ready")

	if not viewer or viewer.IsReady then
		return
	end

	viewer.IsReady = true

	for key in shared do
		viewer.Dirty[key] = true
	end

	sendAll(player, viewer, os.clock(), true)
end

-- | Public | --
-- [ Shared keys ] --
--[[
	Publishes a value to everyone.

	@param key string -- The key
	@param value any -- The value; nothing clears the key
	@error Bad key -- Raised for a name that is not valid
]]
function Replication.Set(key: string, value: any)
	expectKey(key, "Set")

	if isValid(key, value) then
		publish(nil, nil, key, value)
	end
end

--[[
	Writes one field of a shared key, and makes the tables on the way.

	@param key string -- The key
	@param path string -- The path to the field
	@param value any -- The value; nothing clears the field
	@return boolean -- False when something on the way is no table, or the validator refused
	@error Bad arguments -- Raised for a key or path that is not valid
]]
function Replication.SetPath(key: string, path: string, value: any): boolean
	expectKey(key, "SetPath")

	return writePath(nil, nil, key, expectPath(path, "SetPath"), value)
end

--[[
	Adds to a number in a shared key. One that is not there counts as zero.

	@param key string -- The key
	@param path string -- The path to the number
	@param amount number -- What to add
	@return number? -- What it is now, or nothing when it is no number or was refused
	@error Bad arguments -- Raised for a key, path, or amount that is not valid
]]
function Replication.Increment(key: string, path: string, amount: number): number?
	expectKey(key, "Increment")
	assert(type(amount) == "number" and math.isfinite(amount), "Replication.Increment expects a finite number to add")

	return add(nil, nil, key, expectPath(path, "Increment"), amount)
end

--[[
	Replaces a shared key with what a function makes of it. The function must not wait.

	@param key string -- The key
	@param transform (current: T?) -> T -- Receives the value, and returns the next
	@error Bad arguments -- Raised for a key that is not valid, or a function that returns nothing
]]
function Replication.Mutate<T>(key: string, transform: (current: T?) -> T)
	expectKey(key, "Mutate")
	assert(type(transform) == "function", "Replication.Mutate expects a function")
	transformKey(nil, nil, key, transform, "Mutate")
end

--[[
	Returns a shared key, or one field in it.

	@param full string -- The key, and a path after a dot
	@return T? -- The value itself, so treat it as read only
	@error Bad name -- Raised for a name without a key
]]
function Replication.Get<T>(full: string): T?
	const steps = expectPath(full, "Get")

	return Delta.Resolve(shared, steps)
end

-- [ Keys of a player ] --
--[[
	Publishes a value to one player. It does nothing for a player who has left.

	@param player Player -- The player
	@param key string -- The key
	@param value any -- The value; nothing clears the key, and the shared one shows again
	@error Bad arguments -- Raised for a player or key that is not valid
]]
function Replication.SetFor(player: Player, key: string, value: any)
	const viewer = viewerOf(player, "SetFor")
	expectKey(key, "SetFor")

	if viewer and isValid(key, value) then
		publish(viewer, player, key, value)
	end
end

--[[
	Writes one field of a key of a player.

	@param player Player -- The player
	@param key string -- The key
	@param path string -- The path to the field
	@param value any -- The value; nothing clears the field
	@return boolean -- False when the player has left, something on the way is no table, or the validator refused
	@error Bad arguments -- Raised for a player, key, or path that is not valid
]]
function Replication.SetPathFor(player: Player, key: string, path: string, value: any): boolean
	const viewer = viewerOf(player, "SetPathFor")
	expectKey(key, "SetPathFor")
	const steps = expectPath(path, "SetPathFor")

	return viewer ~= nil and writePath(viewer, player, key, steps, value)
end

--[[
	Adds to a number in a key of a player. One that is not there counts as zero.

	@param player Player -- The player
	@param key string -- The key
	@param path string -- The path to the number
	@param amount number -- What to add
	@return number? -- What it is now, or nothing when the player has left, it is no number, or it was refused
	@error Bad arguments -- Raised for a player, key, path, or amount that is not valid
]]
function Replication.IncrementFor(player: Player, key: string, path: string, amount: number): number?
	const viewer = viewerOf(player, "IncrementFor")
	expectKey(key, "IncrementFor")
	const steps = expectPath(path, "IncrementFor")
	assert(
		type(amount) == "number" and math.isfinite(amount),
		"Replication.IncrementFor expects a finite number to add"
	)

	return if viewer then add(viewer, player, key, steps, amount) else nil
end

--[[
	Replaces a key of a player with what a function makes of it. The function must not
	wait, and does not run for a player who has left.

	@param player Player -- The player
	@param key string -- The key
	@param transform (current: T?) -> T -- Receives the value, and returns the next
	@error Bad arguments -- Raised for a player or key that is not valid, or a function that returns nothing
]]
function Replication.MutateFor<T>(player: Player, key: string, transform: (current: T?) -> T)
	const viewer = viewerOf(player, "MutateFor")
	expectKey(key, "MutateFor")
	assert(type(transform) == "function", "Replication.MutateFor expects a function")

	if viewer then
		transformKey(viewer, player, key, transform, "MutateFor")
	end
end

--[[
	Returns what a player sees under a key, or in one field of it.

	@param player Player -- The player
	@param full string -- The key, and a path after a dot
	@return T? -- The value itself, so treat it as read only
	@error Bad arguments -- Raised for a player or name that is not valid
]]
function Replication.GetFor<T>(player: Player, full: string): T?
	const viewer = viewerOf(player, "GetFor")
	const steps = expectPath(full, "GetFor")
	const own = if viewer then viewer.Own[steps[1]] else nil

	return if not viewer then nil else Delta.Resolve(if own ~= nil then viewer.Own else shared, steps)
end

-- [ Rules ] --
--[[
	Sets what checks every write to a key, shared or of a player.

	@param key string -- The key
	@param validator ((value: any) -> boolean)? -- Receives the whole value; nothing removes it
	@error Bad arguments -- Raised for a key or validator that is not valid
]]
function Replication.SetValidator(key: string, validator: ((value: any) -> boolean)?)
	expectKey(key, "SetValidator")
	assert(validator == nil or type(validator) == "function", "Replication.SetValidator expects a function, or nothing")
	rulesOf(key).Validator = validator
end

--[[
	Sets how long a key waits between two messages. Nothing is lost, only later.

	@param key string -- The key
	@param interval number? -- Seconds; nothing removes the wait
	@error Bad arguments -- Raised for a key or time that is not valid
]]
function Replication.SetThrottle(key: string, interval: number?)
	expectKey(key, "SetThrottle")
	assert(
		interval == nil or (type(interval) == "number" and interval >= 0 and interval < math.huge),
		"Replication.SetThrottle expects zero or more seconds, or nothing"
	)
	rulesOf(key).Throttle = interval
end

--[[
	Holds a key back. It can still be written. A player who joins gets it as it is.

	@param key string -- The key
	@error Bad key -- Raised for a name that is not valid
]]
function Replication.Freeze(key: string)
	expectKey(key, "Freeze")
	rulesOf(key).IsFrozen = true
end

--[[
	Sends a key again, with everything that was written meanwhile.

	@param key string -- The key
	@error Bad key -- Raised for a name that is not valid
]]
function Replication.Unfreeze(key: string)
	expectKey(key, "Unfreeze")
	rulesOf(key).IsFrozen = nil
end

--[[
	Returns the signal of a key. It fires on every write, also when nothing changed.

	@param key string -- The key
	@return Signal -- Fires with the value, and the player whose own key it is
	@error Bad key -- Raised for a name that is not valid
]]
function Replication.OnChanged(key: string): typeof(require("./Link").Signal.new())
	expectKey(key, "OnChanged")

	return rulesOf(key).Changed
end

--[[
	Returns how much was sent since the server started.

	@return { Messages: number, Keys: number } -- Each key counts as a message
]]
function Replication.GetStats(): { Messages: number, Keys: number }
	return { Messages = sent, Keys = sent }
end

-- // INITIALIZATION // --
Net.Handle(Packets.Ready, start)

RunService.Heartbeat:Connect(function(delta: number)
	sinceSent += delta

	if sinceSent < SEND_SECONDS then
		return
	end

	sinceSent = 0
	const now = os.clock()

	for player, viewer in viewers do
		if player.Parent ~= Players then
			viewers[player] = nil
		elseif viewer.IsReady and next(viewer.Dirty) ~= nil then
			sendAll(player, viewer, now, false)
		end
	end
end)

return table.freeze(Replication)
