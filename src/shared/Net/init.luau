--[[
	Net (Twill.Net) - remotes that both sides declare, and that carry only what they declare.

		-- In a module both sides require
		const Types = Net.Types
		const Buy = Net.Declare("Buy", { Types.String(32) }, { Types.Boolean })

		-- On a client
		const outcome, hasBought = Buy:AskAsync("Sword")

		-- On the server, through the server half
		Net.Handle(Buy, onBuy, { Rate = 4, Reject = onRefused })

	- Sends the calls of a frame as one message.
	- Refuses a remote that the two sides declare in different ways.
	- Keeps a call that is made before the network is up, and sends it then.
	- Counts what this side sent, received, and refused.

	A client cannot see how the server checks its calls, because that code is in the
	server half.
]]

-- // VARIABLES // --
-- | Services | --
const RunService = game:GetService("RunService")

-- | Modules | --
const Bag = require("./Bag")
const Codec = require("@self/Codec")
const Hub = require("@self/Hub")
const Signal = require("./Signal")
const Stats = require("@self/Stats")
const Types = require("@self/Types")

-- | Configuration | --
const MOST_REMOTES = 65535
const MOST_NAME = 200
const READY_SECONDS = 30
const CALL_SECONDS = 10

-- | Types | --
export type Token = Types.Token
export type Stats = Stats.Snapshot
export type RemoteStats = Stats.RemoteStats
export type Traffic = Stats.Traffic
export type Reason = Stats.Reason
export type Outcome = "Answered" | "Refused" | "TimedOut" | "Unsent"
export type Connection = Signal.Connection<(...any) -> ()>

--[[
	@field Name -- The name it was declared with
]]
export type Remote = {
	Name: string,

	Fire: (self: Remote, ...any) -> boolean,
	FireClient: (self: Remote, to: Player | { Player }, ...any) -> boolean,
	AskAsync: (self: Remote, ...any) -> (Outcome, ...any),
	Connect: (self: Remote, callback: (...any) -> ()) -> Connection,
	Once: (self: Remote, callback: (...any) -> ()) -> Connection,
	Wait: (self: Remote, timeout: number?) -> ...any,
}

-- | State Management | --
const Net = {}

const remote = {}
remote.__index = remote

const isServer = RunService:IsServer()
local declared = 0

--[[
	What the arguments of a remote can be.
]]
Net.Types = Types

-- // FUNCTIONS // --
-- | Private | --
--[[
	Returns how this side sends, and loads it the first time.

	@return Hub.Side -- This side
	@error No server half -- Raised on a server that never loaded the server half
]]
const function side(): Hub.Side
	if not Hub.Side then
		if isServer then
			assert(
				Hub.LoadServer,
				"Twill.Net needs the server half on a server; require that one before a remote is used"
			)()
		else
			Hub.Side = require("@self/Client") :: any
		end
	end

	return Hub.Side :: Hub.Side
end

--[[
	Refuses a method on the side that has no use for it.

	@param onServer boolean -- The side it is for
	@param name string -- The method
	@param hint string -- What to use instead
]]
const function expectSide(onServer: boolean, name: string, hint: string)
	if isServer ~= onServer then
		error(`Remote:{name} is for {if onServer then "the server" else "a client"} only; {hint}`, 3)
	end
end

--[[
	Condenses the way a remote is declared into a number, so the two sides can compare it.

	@param text string -- The way it is declared
	@return number -- The number
]]
const function fingerprintOf(text: string): number
	local hash = 5381

	for index = 1, #text do
		hash = (hash * 33 + string.byte(text, index)) % 4294967296
	end

	return hash
end

--[[
	Makes the codecs of a list of types.

	@param name string -- The remote, for the message
	@param tokens any -- The types
	@return { Codec.Codec } -- Their codecs
	@return string -- How they read
]]
const function compile(name: string, tokens: any): ({ Codec.Codec }, string)
	assert(type(tokens) == "table", `Net.Declare expects the types of '{name}' in a list`)

	const codecs: { Codec.Codec } = {}
	const shown: { string } = {}

	for index, token in ipairs(tokens) do
		const succeeded, codec: any = pcall(Codec.Compile, token)
		assert(succeeded, `type {index} of '{name}' cannot be used: {tostring(codec)}`)
		codecs[index] = codec
		shown[index] = codec.Name
	end

	local count = 0

	for _ in tokens do
		count += 1
	end

	assert(count == #codecs, `Net.Declare expects the types of '{name}' in a list without gaps`)

	return codecs, table.concat(shown, ", ")
end

--[[
	Declares a remote, or returns the one that is declared in the same way.

	@param name string -- Its name
	@param arguments { Token }? -- The types of its arguments
	@param response { Token }? -- The types of its answer
	@param isUnreliable boolean -- Whether a call may be lost
	@return Remote -- The remote
]]
const function declare(name: string, arguments: { Token }?, response: { Token }?, isUnreliable: boolean): Remote
	assert(
		type(name) == "string" and #name >= 1 and #name <= MOST_NAME and utf8.len(name) ~= nil,
		`Net.Declare expects a name of 1 to {MOST_NAME} bytes`
	)

	const codecs, taken = compile(name, arguments or {})
	const answers, given = if response then compile(name, response) else nil, ""
	const signature = `{if isUnreliable then "unreliable " else ""}({taken}){if response then ` -> ({given})` else ""}`
	const existing = Hub.Remotes[name]

	if existing then
		assert(
			existing.Signature == signature,
			`'{name}' is declared as {existing.Signature} already, and cannot be declared as {signature} too`
		)

		return existing
	end

	for index, codec in codecs do
		assert(
			not codec.HasPlayer,
			`argument {index} of '{name}' cannot be a Player; the handler receives who called, and Types.Instance("Player") names somebody else`
		)
	end

	assert(declared < MOST_REMOTES - Hub.FirstId, `Net cannot hold more than {MOST_REMOTES - Hub.FirstId} remotes`)
	declared += 1

	const made: any = setmetatable({
		Name = name,
		Signature = signature,
		Fingerprint = fingerprintOf(signature),
		IsUnreliable = isUnreliable,
		Arguments = codecs,
		Response = answers,
		Held = {},
		OnCalled = Signal.new(),
		OnNumbered = Signal.new(),
	}, remote)
	Hub.Remotes[name] = made

	if Hub.Side or not isServer then
		side().Declared(made)
	end

	return made
end

-- | Public | --
-- [ Remote ] --
--[[
	Calls the server.

	@param ... any -- The arguments
	@return boolean -- False when the call will never arrive
	@error Server -- Raised on the server
]]
function remote.Fire(self: any, ...: any): boolean
	expectSide(false, "Fire", "the server uses FireClient")

	return side().Send(self, nil, ...)
end

--[[
	Calls one player, or several with one message written once.

	@param to Player | { Player } -- Who to call
	@param ... any -- The arguments
	@return boolean -- False when somebody will never receive it
	@error Client -- Raised on a client
]]
function remote.FireClient(self: any, to: Player | { Player }, ...: any): boolean
	expectSide(true, "FireClient", "a client uses Fire")
	assert(typeof(to) == "Instance" or type(to) == "table", "Remote:FireClient expects a player, or a list of players")

	return side().Send(self, to, ...)
end

--[[
	Asks the server and waits for its answer.

	@param ... any -- The arguments
	@return Outcome -- Answered, Refused, TimedOut, or Unsent
	@return ...any -- What the server answered, also when it refused
	@yields
	@error Not a question -- Raised for a remote that was declared without an answer, and on the server
]]
function remote.AskAsync(self: any, ...: any): (Outcome, ...any)
	expectSide(false, "AskAsync", "a server never waits for a client")
	assert(self.Response, `'{self.Name}' was declared without an answer, so it cannot be asked`)

	const send: any = side()

	return send.AskAsync(self, ...)
end

--[[
	Runs a callback for every call of the server.

	@param callback (...any) -> () -- Receives the arguments
	@return Connection -- Ends it
	@error Server -- Raised on the server
]]
function remote.Connect(self: any, callback: (...any) -> ()): Connection
	expectSide(false, "Connect", "the server uses Net.Handle")
	side()

	return self.OnCalled:Connect(callback)
end

--[[
	Runs a callback for the next call of the server.

	@param callback (...any) -> () -- Receives the arguments
	@return Connection -- Ends it early
	@error Server -- Raised on the server
]]
function remote.Once(self: any, callback: (...any) -> ()): Connection
	expectSide(false, "Once", "the server uses Net.Handle")
	side()

	return self.OnCalled:Once(callback)
end

--[[
	Waits for the next call of the server.

	@param timeout number? -- How long to wait at most, 10 seconds when left out
	@return ...any -- The arguments, or nothing when the time ran out
	@yields
	@error Server -- Raised on the server
]]
function remote.Wait(self: any, timeout: number?): ...any
	expectSide(false, "Wait", "the server uses Net.Handle")
	side()

	return self.OnCalled:Wait(timeout or CALL_SECONDS)
end

-- [ Module ] --
--[[
	Declares a remote. Declaring it again in the same way returns the same one.

	@param name string -- Its name, the same on both sides
	@param args { Token }? -- The types of its arguments; none when left out
	@param response { Token }? -- The types of its answer, when it can be asked
	@return Remote -- The remote
	@error Bad declaration -- Raised for a type that cannot be used, or a name that is declared in another way
]]
function Net.Declare(name: string, args: { Token }?, response: { Token }?): Remote
	return declare(name, args, response, false)
end

--[[
	Declares a remote whose calls may get lost, and never hold up others.

	@param name string -- Its name, the same on both sides
	@param args { Token }? -- The types of its arguments; none when left out
	@return Remote -- The remote
	@error Bad declaration -- Raised for a type that cannot be used, or a name that is declared in another way
]]
function Net.DeclareUnreliable(name: string, args: { Token }?): Remote
	return declare(name, args, nil, true)
end

--[[
	Returns a remote that is declared already.

	@param name string -- Its name
	@return Remote -- The remote
	@error Unknown -- Raised when no remote has that name
]]
function Net.Get(name: string): Remote
	const found = Hub.Remotes[name]

	if not found then
		error(`Net.Get has no remote named '{tostring(name)}'`, 2)
	end

	return found
end

--[[
	Returns every remote and how it is declared.

	@return { [string]: string } -- The numbers and types by name
]]
function Net.List(): { [string]: string }
	const listed: { [string]: string } = {}

	for name, entry in Hub.Remotes do
		listed[name] = `#{entry.Id or "?"} {entry.Signature}`
	end

	return listed
end

--[[
	Reports whether this side is connected.

	@return boolean -- False on a client that has not heard of the server yet
]]
function Net.IsReady(): boolean
	side()

	return Hub.IsReady
end

--[[
	Runs a callback once this side is connected, at once when it is already.

	@param callback () -> () -- What to run
	@param owner Bag.Bag? -- The bag it belongs to
	@return Connection -- Ends the wait
	@error Missing callback -- Raised when no callback is given
]]
function Net.OnReady(callback: () -> (), owner: Bag.Bag?): Connection
	assert(type(callback) == "function", "Net.OnReady expects a callback")
	assert(owner == nil or Bag.Is(owner), "Net.OnReady expects a bag as the owner, or nothing")

	const signal: any = (side() :: any).OnReady
	const connection = signal:Once(callback)

	if owner then
		owner:Add(connection)
	end

	if Hub.IsReady then
		connection:Disconnect()
		task.spawn(callback)
	end

	return connection
end

--[[
	Waits until this side is connected.

	@param timeout number? -- How long to wait at most, 30 seconds when left out
	@return boolean -- False when the time ran out
	@yields
]]
function Net.WaitForReady(timeout: number?): boolean
	const signal: any = (side() :: any).OnReady

	if not Hub.IsReady then
		signal:Wait(timeout or READY_SECONDS)
	end

	return Hub.IsReady
end

--[[
	Returns what this side sent, received, and refused.

	@return Stats -- A copy of the counts
]]
function Net.GetStats(): Stats
	return Stats.Snapshot()
end

--[[
	Starts every count again.
]]
function Net.ResetStats()
	Stats.Reset()
end

-- // INITIALIZATION // --
if not isServer then
	side()
end

return table.freeze(Net)
