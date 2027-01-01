--[[
	CrossServer (Twill.CrossServer) - messages and memory that every server of the game shares.

		CrossServer.PublishAsync("Announcements", { Text = "Double coins" })
		CrossServer.SubscribeAsync("Announcements", announce, bag)

		const lobbies = CrossServer.Map("Lobbies")
		lobbies:SetAsync(code, { Host = player.UserId }, 600)

	- Sends a message to every server that listens to a topic.
	- Keeps values in memory for a while, and changes one without losing what others wrote.
	- Counts what this server uses, waits a little when nothing is left, and tries again.
	- Tells whether a call went through, and never raises for a failure of Roblox.

	A message can get lost, so nothing that matters may depend on one. The allowance of
	memory belongs to the whole game, and this server knows only what it used itself.
]]

-- // VARIABLES // --
-- | Services | --
const HttpService = game:GetService("HttpService")
const Players = game:GetService("Players")

-- | Modules | --
const Link = require("./Link")
const Platform = require("./Platform")
const Prompt = require("./Store/Prompt")

const Shared: any = Link
const Async = Shared.Async
const Bag = Shared.Bag
const Log = Shared.Log
const Serialize = Shared.Serialize

-- | Configuration | --
const MINUTE = 60
const PUBLISH_BASE = 600
const PUBLISH_PER_PLAYER = 240
const LISTEN_BASE = 20
const LISTEN_PER_PLAYER = 8
const SUBSCRIBE_REQUESTS = 240
const MEMORY_BASE = 1000
const MEMORY_PER_PLAYER = 120
const MOST_MESSAGE_BYTES = 1024
const LONGEST_TOPIC = 80
const LONGEST_KEY = 128
const LONGEST_EXPIRY = 3888000
const ROOM_SECONDS = 5
const ROOM_POLL = 0.25
const ATTEMPTS = 3
const FINAL = table.freeze({
	"ItemValueSizeTooLarge",
	"InvalidRequest",
	"KeyNameLengthTooLong",
	"DataStructureMemoryOverLimit",
})

-- | Types | --
--[[
	Calls of the last minute, and how many Roblox allows this server.

	@field Publish -- Messages that were sent
	@field PublishLimit -- How many it may send
	@field Subscribe -- Topics it asked to listen to
	@field SubscribeLimit -- How many times it may ask
	@field Listening -- Topics it listens to right now
	@field ListeningLimit -- How many it may listen to
	@field Memory -- Requests to memory
	@field MemoryLimit -- How many it may make. The whole game shares this allowance
]]
export type Usage = {
	Publish: number,
	PublishLimit: number,
	Subscribe: number,
	SubscribeLimit: number,
	Listening: number,
	ListeningLimit: number,
	Memory: number,
	MemoryLimit: number,
}

--[[
	@field Connected -- False once it has ended
]]
export type Connection = {
	Connected: boolean,
	Disconnect: (self: Connection) -> (),
}

--[[
	@field Name -- The name it was opened with
]]
export type SharedMap = {
	Name: string,
	GetAsync: (self: SharedMap, key: string) -> (boolean, any),
	SetAsync: (self: SharedMap, key: string, value: any, expiry: number) -> boolean,
	UpdateAsync: (self: SharedMap, key: string, transform: (current: any) -> any, expiry: number) -> (boolean, any),
	RemoveAsync: (self: SharedMap, key: string) -> boolean,
}

type Kind = "Publish" | "Subscribe" | "Memory"

-- | State Management | --
const CrossServer = {}
const logger = Log.new("Twill.CrossServer")

const map = {}
map.__index = map

const spent: { [Kind]: { number } } = { Publish = {}, Subscribe = {}, Memory = {} }

local listening = 0

-- // FUNCTIONS // --
-- | Private | --
-- [ Arguments ] --
--[[
	Refuses anything but text of a length.

	@param value any -- What was given
	@param longest number -- The most bytes
	@param what string -- What it should be
	@param from string -- The function that was called
	@error Bad text -- Raised when it is none
]]
const function expectText(value: any, longest: number, what: string, from: string)
	if type(value) ~= "string" or value == "" or #value > longest or not utf8.len(value) then
		error(`{from} expects {what} of 1 to {longest} characters`, 3)
	end
end

--[[
	Refuses a value that cannot be sent.

	@param value any -- The value
	@param from string -- The function that was called
	@error Bad value -- Raised with the place in it that is wrong
]]
const function expectValue(value: any, from: string)
	const place, problem = Serialize.FindUnstorable(value, "value")

	if value == nil then
		error(`{from} expects a value`, 3)
	elseif place then
		error(`{from} cannot send '{place}', which holds {problem}`, 3)
	end
end

--[[
	Refuses a time that memory cannot keep something for.

	@param seconds any -- The time
	@param from string -- The function that was called
	@error Bad time -- Raised when it is none
]]
const function expectExpiry(seconds: any, from: string)
	if type(seconds) ~= "number" or seconds % 1 ~= 0 or seconds < 1 or seconds > LONGEST_EXPIRY then
		error(`{from} expects a whole number of seconds from 1 to {LONGEST_EXPIRY}`, 3)
	end
end

-- [ Allowance ] --
--[[
	Returns how much this server may use in a minute.

	@param kind Kind -- Of what
	@return number -- How much
]]
const function limitOf(kind: Kind): number
	const present = #Players:GetPlayers()

	if kind == "Subscribe" then
		return SUBSCRIBE_REQUESTS
	end

	return if kind == "Publish"
		then PUBLISH_BASE + PUBLISH_PER_PLAYER * present
		else MEMORY_BASE + MEMORY_PER_PLAYER * present
end

--[[
	Returns how much was used in the last minute, and forgets what is older.

	@param kind Kind -- Of what
	@return number -- How much
]]
const function usedOf(kind: Kind): number
	const uses = spent[kind]
	const since = os.clock() - MINUTE
	local old = 0

	while old < #uses and uses[old + 1] <= since do
		old += 1
	end

	if old > 0 then
		spent[kind] = table.move(uses, old + 1, #uses, 1, {})
	end

	return #spent[kind]
end

--[[
	Uses some of an allowance, and waits a little when there is none.

	@param kind Kind -- Of what
	@param units number -- How much
	@error Used up -- Raised when nothing gets free in time
	@yields
]]
const function spendAsync(kind: Kind, units: number)
	const deadline = os.clock() + ROOM_SECONDS

	while usedOf(kind) + units > limitOf(kind) do
		if os.clock() >= deadline then
			error("this server has used up its allowance of the minute", 0)
		end

		task.wait(ROOM_POLL)
	end

	for _ = 1, units do
		table.insert(spent[kind], os.clock())
	end
end

--[[
	Tells whether a failure can pass.

	@param problem string -- What Roblox said
	@return boolean -- False when the same call would fail again
]]
const function canPass(problem: string): boolean
	for _, name in FINAL do
		if string.find(problem, name, 1, true) then
			return false
		end
	end

	return true
end

--[[
	Makes a call within an allowance, again when it fails.

	@param kind Kind -- The allowance
	@param units number -- What a try costs
	@param about string -- What it is about, for the log
	@param work () -> ...any -- The call
	@return boolean -- Whether it went through
	@return any -- What it returned, or what went wrong
	@yields
]]
const function requestAsync(kind: Kind, units: number, about: string, work: () -> ...any): (boolean, any)
	const succeeded, result = Async.Retry(function(): any
		spendAsync(kind, units)
		return (work())
	end, { Attempts = ATTEMPTS, ShouldRetry = canPass })

	if not succeeded then
		logger:Warn(`{about}: {result}`)
	end

	return succeeded, result
end

-- | Public | --
-- [ Messages ] --
--[[
	Sends a message to every server that listens, this one included.

	@param topic string -- The topic
	@param message any -- The message, of 1024 bytes at most as JSON
	@return boolean -- Whether Roblox took it, which does not say that it arrives
	@error Bad arguments -- Raised for a topic or a message that cannot be sent
	@yields
]]
function CrossServer.PublishAsync(topic: string, message: any): boolean
	expectText(topic, LONGEST_TOPIC, "a topic", "CrossServer.PublishAsync")
	expectValue(message, "CrossServer.PublishAsync")
	const bytes = #HttpService:JSONEncode(message)
	assert(
		bytes <= MOST_MESSAGE_BYTES,
		`CrossServer.PublishAsync sends at most {MOST_MESSAGE_BYTES} bytes, and got {bytes}`
	)

	return (
		requestAsync("Publish", 1, `a message to '{topic}' was not sent`, function()
			Platform.PublishAsync(topic, message)
		end)
	)
end

--[[
	Listens to a topic.

	@param topic string -- The topic
	@param callback (data: any, sent: number) -> () -- Receives each message, and when it was sent
	@param owner Bag? -- Stops the listening when it closes
	@return Connection? -- Stops it as well, or nothing when Roblox did not let this server listen
	@error Bad arguments -- Raised when an argument cannot be used
	@yields
]]
function CrossServer.SubscribeAsync(
	topic: string,
	callback: (data: any, sent: number) -> (),
	owner: typeof(Link.Bag.new())?
): Connection?
	expectText(topic, LONGEST_TOPIC, "a topic", "CrossServer.SubscribeAsync")
	assert(type(callback) == "function", "CrossServer.SubscribeAsync expects a function")
	assert(owner == nil or Bag.Is(owner), "CrossServer.SubscribeAsync expects a bag as the owner, or nothing")

	if listening >= LISTEN_BASE + LISTEN_PER_PLAYER * #Players:GetPlayers() then
		logger:Warn(`'{topic}' is not heard, because this server listens to {listening} topics already`)
		return nil
	end

	local source: any = nil
	const connection: any = { Connected = true }

	function connection.Disconnect()
		if not connection.Connected then
			return
		end

		connection.Connected = false
		listening -= 1

		if source then
			source:Disconnect()
		end

		if owner then
			owner:Release(connection)
		end
	end

	listening += 1

	if owner then
		owner:Add(connection)
	end

	const succeeded, result = requestAsync("Subscribe", 1, `'{topic}' is not heard`, function(): any
		return Platform.SubscribeAsync(topic, function(packet: any)
			if not connection.Connected then
				return
			end

			const isHandled, problem = pcall(callback, packet.Data, packet.Sent)

			if not isHandled then
				logger:Error(`a listener of '{topic}' failed: {tostring(problem)}`)
			end
		end)
	end)

	if succeeded and connection.Connected then
		source = result
		return connection
	end

	if succeeded then
		result:Disconnect()
	end

	connection.Disconnect()

	return nil
end

-- [ Memory ] --
--[[
	Reads a key.

	@param key string -- The key
	@return boolean -- Whether memory answered
	@return any -- What it holds, nothing when it holds nothing, or what went wrong
	@error Bad key -- Raised for a key that is not valid
	@yields
]]
function map.GetAsync(self: any, key: string): (boolean, any)
	expectText(key, LONGEST_KEY, "a key", "SharedMap:GetAsync")

	return requestAsync("Memory", 1, `'{key}' of '{self.Name}' was not read`, function(): any
		return self.Backing:GetAsync(key)
	end)
end

--[[
	Writes a key, over whatever it holds.

	@param key string -- The key
	@param value any -- The value
	@param expiry number -- After how many seconds it is forgotten
	@return boolean -- Whether it is written
	@error Bad arguments -- Raised when an argument cannot be used
	@yields
]]
function map.SetAsync(self: any, key: string, value: any, expiry: number): boolean
	expectText(key, LONGEST_KEY, "a key", "SharedMap:SetAsync")
	expectValue(value, "SharedMap:SetAsync")
	expectExpiry(expiry, "SharedMap:SetAsync")

	return (
		requestAsync("Memory", 1, `'{key}' of '{self.Name}' was not written`, function()
			self.Backing:SetAsync(key, value, expiry)
		end)
	)
end

--[[
	Changes a key from what it holds. The function can run more than once, and has to
	return at once.

	@param key string -- The key
	@param transform (current: any) -> any -- Returns what to write, or nothing to leave it
	@param expiry number -- After how many seconds it is forgotten
	@return boolean -- Whether memory answered and the function did not fail
	@return any -- What it holds now, or what went wrong
	@error Bad arguments -- Raised when an argument cannot be used
	@yields
]]
function map.UpdateAsync(self: any, key: string, transform: (current: any) -> any, expiry: number): (boolean, any)
	expectText(key, LONGEST_KEY, "a key", "SharedMap:UpdateAsync")
	assert(type(transform) == "function", "SharedMap:UpdateAsync expects a function")
	expectExpiry(expiry, "SharedMap:UpdateAsync")
	local fault: string? = nil

	const succeeded, result = requestAsync("Memory", 2, `'{key}' of '{self.Name}' was not changed`, function(): any
		return self.Backing:UpdateAsync(key, function(current: any): any
			const hasRun, value = Prompt.Call(transform, current)
			const place, problem = Serialize.FindUnstorable(if hasRun then value else nil, "value")
			fault = if not hasRun then tostring(value) elseif place then `'{place}' holds {problem}` else nil

			return if fault then nil else value
		end, expiry)
	end)

	if succeeded and fault then
		logger:Error(`the change of '{key}' in '{self.Name}' failed: {fault}`)
		return false, fault
	end

	return succeeded, result
end

--[[
	Forgets a key.

	@param key string -- The key
	@return boolean -- Whether it is gone
	@error Bad key -- Raised for a key that is not valid
	@yields
]]
function map.RemoveAsync(self: any, key: string): boolean
	expectText(key, LONGEST_KEY, "a key", "SharedMap:RemoveAsync")

	return (
		requestAsync("Memory", 1, `'{key}' of '{self.Name}' was not removed`, function()
			self.Backing:RemoveAsync(key)
		end)
	)
end

--[[
	Opens a map in memory, the same one on every server.

	@param name string -- Its name
	@return SharedMap -- The map
	@error Bad name -- Raised for a name that is not valid
]]
function CrossServer.Map(name: string): SharedMap
	expectText(name, LONGEST_KEY, "a name", "CrossServer.Map")

	return setmetatable({ Name = name, Backing = Platform.OpenMap(name) }, map) :: any
end

-- [ Allowance ] --
--[[
	Returns what this server used in the last minute, and what it may use.

	@return Usage -- The counts and their limits
]]
function CrossServer.Usage(): Usage
	return {
		Publish = usedOf("Publish"),
		PublishLimit = limitOf("Publish"),
		Subscribe = usedOf("Subscribe"),
		SubscribeLimit = limitOf("Subscribe"),
		Listening = listening,
		ListeningLimit = LISTEN_BASE + LISTEN_PER_PLAYER * #Players:GetPlayers(),
		Memory = usedOf("Memory"),
		MemoryLimit = limitOf("Memory"),
	}
end

-- // INITIALIZATION // --
return table.freeze(CrossServer)
