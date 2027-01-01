--[[
	Replication (Twill.Replication on a client) - what the server publishes, kept up to date here.

		Replication.Observe("Wallet.Coins", function(coins)
			label.Text = tostring(coins)
		end, bag)

	- Reads what has arrived, and never waits for it.
	- Calls back when a key, or only one field in it, changes.
	- Waits for a key that is not here yet, but not forever.

	What follows the first dot of a name is a path into the value. A client can write
	nothing, and what it reads is the held value itself, so treat it as read only.
]]

-- // VARIABLES // --
-- | Services | --
const RunService = game:GetService("RunService")

-- | Modules | --
const Bag = require("./Bag")
const Delta = require("@self/Delta")
const Log = require("./Log")
const Packets = require("@self/Packets")
const Signal = require("./Signal")

-- | Configuration | --
const WAIT_SECONDS = 10

-- | Types | --
export type Connection = Signal.Connection<(...any) -> ()>

-- | State Management | --
const Replication = {}

const logger = Log.new("Twill.Replication")
const held: { [string]: any } = {}
const signals: { [string]: any } = {}
const isServer = RunService:IsServer()

-- // FUNCTIONS // --
-- | Private | --
--[[
	Reads the name of a key and the path in it.

	@param full any -- The name
	@param from string -- Who asks, for the message
	@return string -- The key
	@return { string } -- The path in it, which can be empty
]]
const function read(full: any, from: string): (string, { string })
	if isServer then
		error(`Replication.{from} of the shared half is for a client; the server half has its own`, 3)
	end

	const steps = Delta.Steps(full)

	if not steps then
		error(`Replication.{from} expects a key, or a path such as Wallet.Coins`, 3)
	end

	return table.remove(steps :: { string }, 1) :: string, steps :: { string }
end

--[[
	Returns the signal of a key.

	@param key string -- The key
	@return any -- Fires with the value, and with what changed in it
]]
const function signalOf(key: string): any
	const known = signals[key]

	if known then
		return known
	end

	const made = Signal.new()
	signals[key] = made

	return made
end

--[[
	Takes in what the server says about a key.

	@param key string -- The key
	@param kind number -- Whether it is the whole value, a change, or the end of it
	@param value any -- The value, or what is new in it
	@param removed any -- The paths to what is gone from it
]]
const function hear(key: string, kind: number, value: any, removed: any)
	if kind == Packets.Change then
		if type(held[key]) ~= "table" then
			logger:Warn(`a change of '{key}' came before its value, and was left out`)
			return
		end

		Delta.Apply(held[key], value, removed)
		signalOf(key):Fire(held[key], value, removed)
		return
	end

	held[key] = if kind == Packets.Whole then value else nil
	signalOf(key):Fire(held[key])
end

-- | Public | --
--[[
	Returns what is known of a key, or of one field in it.

	@param full string -- The key, and a path after a dot
	@return T? -- The value, or nothing when it has not arrived
	@error Bad name -- Raised for a name without a key
]]
function Replication.Get<T>(full: string): T?
	const key, steps = read(full, "Get")

	return Delta.Resolve(held[key], steps)
end

--[[
	Runs a callback with the value now, when it is known, and whenever it changes.

	@param full string -- The key, and a path after a dot
	@param callback (value: T?) -> () -- Receives the value, or nothing when it is gone
	@param owner Bag.Bag? -- The bag it belongs to
	@return Connection -- Ends it
	@error Bad arguments -- Raised for a name without a key, or without a callback
]]
function Replication.Observe<T>(full: string, callback: (value: T?) -> (), owner: Bag.Bag?): Connection
	const key, steps = read(full, "Observe")
	assert(type(callback) == "function", "Replication.Observe expects a callback")
	assert(owner == nil or Bag.Is(owner), "Replication.Observe expects a bag as the owner, or nothing")

	const connection = signalOf(key):Connect(function(value: any, fresh: any, removed: any)
		if #steps == 0 or not removed or Delta.Touches(fresh, removed, steps) then
			callback(Delta.Resolve(value, steps))
		end
	end)

	if owner then
		owner:Add(connection)
	end

	if held[key] ~= nil then
		task.spawn(callback, Delta.Resolve(held[key], steps))
	end

	return connection
end

--[[
	Waits until a key, or one field in it, has a value.

	@param full string -- The key, and a path after a dot
	@param timeout number? -- How long to wait at most, 10 seconds when left out
	@return T? -- The value, or nothing when the time ran out
	@return boolean -- False when the time ran out
	@yields
	@error Bad arguments -- Raised for a name without a key, or a time that is none
]]
function Replication.WaitFor<T>(full: string, timeout: number?): (T?, boolean)
	const key, steps = read(full, "WaitFor")
	const seconds = if timeout == nil then WAIT_SECONDS else timeout
	assert(type(seconds) == "number" and seconds >= 0, "Replication.WaitFor expects a time of zero or more seconds")

	const deadline = os.clock() + seconds
	local value: any = Delta.Resolve(held[key], steps)

	while value == nil do
		const left = deadline - os.clock()

		if left <= 0 then
			return nil, false
		end

		signalOf(key):Wait(left)
		value = Delta.Resolve(held[key], steps)
	end

	return value, true
end

-- // INITIALIZATION // --
if not isServer then
	Packets.State:Connect(hear)
	Packets.Ready:Fire()
end

return table.freeze(Replication)
