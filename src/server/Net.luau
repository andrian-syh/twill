--[[
	Net (Twill.Net on the server) - serves remotes, and decides which calls get through.

		Net.Handle(Buy, function(player, itemId)
			return grant(player, itemId)
		end, {
			Rate = 4,
			Reject = function()
				return false
			end,
		})

	- Takes in only so many bytes from a player, before it reads any of them.
	- Checks the remote, the rank, the rate, the types, the Schema, and Validate, cheapest first.
	- Answers every question, also one that was refused, raised, or took too long.
	- Runs each call in a thread of its own, so that a slow one holds up no other.

	Everything else is the Net of the shared half.
]]

-- // VARIABLES // --
-- | Services | --
const Players = game:GetService("Players")
const RunService = game:GetService("RunService")

-- | Modules | --
const Link = require("./Link")

const Shared: any = Link

const Authorization = Shared.Authorization
const Codec = Shared["Net/Codec"]
const Hub = Shared["Net/Hub"]
const Limit = Shared.Limit
const Log = Shared.Log
const Message = Shared["Net/Message"]
const Schema = Shared.Schema
const SharedNet = Shared.Net
const Signal = Shared.Signal
const Stats = Shared["Net/Stats"]

-- | Configuration | --
const DEFAULT_RATE = 20
const REPORT_SECONDS = 5
const BYTES_PER_SECOND = 8000
const MOST_BYTES = 24000
const MESSAGE_BYTES = 40
const INSTANCE_BYTES = 16
const ANSWER_SECONDS = 10
const MOST_QUESTIONS = 16
const NUMBERS = "(numbers)"
const REPLIES = "(replies)"
const OPTIONS = table.freeze({
	MinimumRank = true,
	Rate = true,
	Schema = true,
	Validate = true,
	Reject = true,
}) :: { [any]: boolean }

-- | Types | --
--[[
	What a call has to pass, in the order it is checked.

	@field MinimumRank -- The rank of Authorization that a player needs
	@field Rate -- Calls a second that one player may make, 20 when left out
	@field Schema -- A rule for each argument, as Schema.Check takes it
	@field Validate -- Says whether the call may go on. Only true lets it
	@field Reject -- Returns the answer of a refused question. Every question needs one
]]
export type Options = {
	Rate: number?,
	MinimumRank: number?,
	Schema: { any }?,
	Validate: ((player: Player, ...any) -> boolean)?,
	Reject: ((player: Player, ...any) -> ...any)?,
}

export type Remote = typeof(Link.Net.Get(""))

export type Net = {
	Types: typeof(Link.Net.Types),
	Declare: typeof(Link.Net.Declare),
	DeclareUnreliable: typeof(Link.Net.DeclareUnreliable),
	Get: typeof(Link.Net.Get),
	List: typeof(Link.Net.List),
	IsReady: typeof(Link.Net.IsReady),
	OnReady: typeof(Link.Net.OnReady),
	WaitForReady: typeof(Link.Net.WaitForReady),
	GetStats: typeof(Link.Net.GetStats),
	ResetStats: typeof(Link.Net.ResetStats),
	Handle: (remote: Remote, handler: (player: Player, ...any) -> ...any, options: Options?) -> (),
	IsHandled: (remote: Remote) -> boolean,
}

type Peer = {
	Reliable: any,
	Unreliable: any,
	Budget: any,
	Questions: number,
}

-- | State Management | --
const Net = {}

const logger = Log.new("Twill.Net")
const speak = Limit.Throttle(REPORT_SECONDS)
const peers: { [Player]: Peer } = {}
const channels: { [boolean]: any } = {}

local lastId = Hub.FirstId - 1

-- // FUNCTIONS // --
-- | Private | --
--[[
	Reports a refused call, at most once in a while for each player and remote.

	@param player Player? -- Who called
	@param about string -- The remote, or what else it is about
	@param problem string -- Why it was refused
]]
const function report(player: Player?, about: string, problem: string)
	const count = speak(player or "server", about)

	if count then
		logger:Warn(`{if player then `'{player.Name}': ` else ""}{about}: {problem} ({count} time(s))`)
	end
end

-- [ Sending ] --
--[[
	Sends what gathered for a player.

	@param player Player -- Who it is for
	@param isUnreliable boolean -- Which outbox
]]
const function flush(player: Player, isUnreliable: boolean)
	const peer = peers[player]
	const box = if isUnreliable then peer.Unreliable else peer.Reliable

	if box.Calls == 0 then
		return
	end

	const payload, refs = Message.Take(box)
	const channel = channels[isUnreliable]
	const hasSent, problem = pcall(channel.FireClient, channel, player, payload, refs)

	if hasSent then
		Stats.Message("Sent", buffer.len(payload), if refs then #refs else 0)
	else
		Stats.Refused("Unsent")
		report(player, "network", `the engine refused to send a message: {tostring(problem)}`)
	end
end

--[[
	Puts a call into the message of this frame for a player.

	@param player Player -- Who it is for
	@param peer Peer -- What is kept for them
	@param id number -- The number of the remote
	@param name string -- What to count it as
	@param isUnreliable boolean -- Which outbox
	@param body any -- The call
]]
const function enqueue(player: Player, peer: Peer, id: number, name: string, isUnreliable: boolean, body: any)
	const box = if isUnreliable then peer.Unreliable else peer.Reliable
	const most = if isUnreliable then Hub.MostUnreliable else Hub.MostDownstream

	if box.Calls >= Hub.MostCalls or (box.Calls > 0 and box.At + body.At + 16 > most) then
		flush(player, isUnreliable)
	end

	Stats.Call("Sent", name, Message.Append(box, id, body))
end

--[[
	Tells a player the number of a remote. An empty name ends the numbers of the start.

	@param player Player -- Who to tell
	@param peer Peer -- What is kept for them
	@param remote any? -- The remote
]]
const function tellNumber(player: Player, peer: Peer, remote: any?)
	const body = Message.Body(false)

	if remote then
		Codec.Write(Hub.Numbering, body, remote.Name, remote.Id, remote.Fingerprint)
	else
		Codec.Write(Hub.Numbering, body, "", 0, 0)
	end

	enqueue(player, peer, Hub.NumberId, NUMBERS, false, body)
	Message.Free(body)
end

--[[
	Returns what is kept for a player, and makes it on first use. The numbers of the
	remotes come before anything else that is sent to them.

	@param player any -- The player
	@return Peer? -- Nothing for somebody who is not here
]]
const function peerOf(player: any): Peer?
	const known = peers[player]

	if known then
		return known
	elseif typeof(player) ~= "Instance" or player.Parent ~= Players or not (player :: Instance):IsA("Player") then
		return nil
	end

	const peer: Peer = {
		Reliable = Message.Outbox(),
		Unreliable = Message.Outbox(),
		Budget = Limit.new(BYTES_PER_SECOND, MOST_BYTES),
		Questions = 0,
	}
	peers[player] = peer

	for _, remote in Hub.Remotes do
		if remote.Id then
			tellNumber(player, peer, remote)
		end
	end

	tellNumber(player, peer, nil)

	return peer
end

--[[
	Answers a question. An answer that cannot be written becomes a refusal without one,
	so that nobody waits for nothing.

	@param player Player -- Who asked
	@param remote any -- The remote
	@param question number -- The number of the question
	@param status number -- Whether it was answered or refused
	@param ... any -- The answer
]]
const function answer(player: Player, remote: any, question: number, status: number, ...: any)
	const peer = peerOf(player)

	if not peer then
		return
	end

	const body = Message.Body(false)
	const succeeded, problem = pcall(function(...: any)
		Codec.Write(Hub.Answer, body, question, remote.Id, status)

		if status ~= Hub.Empty then
			Codec.Write(remote.Response, body, ...)
		end
	end, ...)

	if succeeded then
		enqueue(player, peer, Hub.AnswerId, REPLIES, false, body)
		Message.Free(body)
		return
	end

	Stats.Refused("Unwritable", remote.Name)
	logger:Error(`the answer of '{remote.Name}' could not be written: {Message.Explain(body, problem)}`)
	Message.Free(body)
	answer(player, remote, question, Hub.Empty)
end

-- [ Serving ] --
--[[
	Refuses a call whose arguments were read, and lets Reject say what the caller hears.

	@param player Player -- Who called
	@param remote any -- The remote
	@param question number? -- The number of the question, when it was one
	@param values { any } -- The arguments
	@yields
]]
const function reject(player: Player, remote: any, question: number?, values: { any })
	if not question then
		return
	end

	const results = table.pack(pcall(remote.Serving.Reject, player, table.unpack(values, 1, #remote.Arguments)))

	if results[1] then
		answer(player, remote, question, Hub.Refused, table.unpack(results, 2, results.n))
	else
		logger:Error(`Reject of '{remote.Name}' failed: {tostring(results[2])}`)
		answer(player, remote, question, Hub.Empty)
	end
end

--[[
	Checks the arguments of a call against its Schema and Validate.

	@param player Player -- Who called
	@param remote any -- The remote
	@param values { any } -- The arguments
	@return boolean -- False when the call is refused
	@yields
]]
const function isAllowed(player: Player, remote: any, values: { any }): boolean
	const serving = remote.Serving

	for index, rule in serving.Schema or {} do
		const isValid, problem = Schema.Check(values[index], rule)

		if not isValid then
			Stats.Refused("Schema", remote.Name)
			report(player, remote.Name, `argument {index}: {problem}`)
			return false
		end
	end

	if not serving.Validate then
		return true
	end

	const succeeded, verdict = pcall(serving.Validate, player, table.unpack(values, 1, #remote.Arguments))

	if not succeeded then
		logger:Error(`Validate of '{remote.Name}' failed: {tostring(verdict)}`)
	end

	if succeeded and verdict == true then
		return true
	end

	Stats.Refused("Validate", remote.Name)

	return false
end

--[[
	Runs the handler of a question, and answers in time whatever the handler does.

	@param player Player -- Who asked
	@param remote any -- The remote
	@param question number -- The number of the question
	@param values { any } -- The arguments
	@yields
]]
const function serveQuestion(player: Player, remote: any, question: number, values: { any })
	const peer = peerOf(player)

	if not peer then
		return
	elseif peer.Questions >= MOST_QUESTIONS then
		Stats.Refused("Busy", remote.Name)
		report(player, remote.Name, `{MOST_QUESTIONS} of their questions are open already`)
		reject(player, remote, question, values)
		return
	end

	peer.Questions += 1
	local isAnswered = false

	const timer = task.delay(ANSWER_SECONDS, function()
		isAnswered = true
		Stats.Refused("Deadline", remote.Name)
		report(player, remote.Name, `the handler took longer than {ANSWER_SECONDS} seconds`)
		reject(player, remote, question, values)
	end)

	const isAdmitted = isAllowed(player, remote, values)
	const results = if isAdmitted and not isAnswered
		then table.pack(pcall(remote.Serving.Handler, player, table.unpack(values, 1, #remote.Arguments)))
		else nil
	peer.Questions -= 1

	if results and not results[1] then
		Stats.Refused("Error", remote.Name)
		logger:Error(`the handler of '{remote.Name}' failed: {tostring(results[2])}`)
	end

	if isAnswered then
		return
	end

	isAnswered = true
	task.cancel(timer)

	if results and results[1] then
		answer(player, remote, question, Hub.Answered, table.unpack(results, 2, results.n))
	else
		reject(player, remote, question, values)
	end
end

--[[
	Runs the handler of a call that nobody waits for.

	@param player Player -- Who called
	@param remote any -- The remote
	@param values { any } -- The arguments
	@yields
]]
const function serveCall(player: Player, remote: any, values: { any })
	if not isAllowed(player, remote, values) then
		return
	end

	const succeeded, problem = pcall(remote.Serving.Handler, player, table.unpack(values, 1, #remote.Arguments))

	if not succeeded then
		Stats.Refused("Error", remote.Name)
		logger:Error(`the handler of '{remote.Name}' failed: {tostring(problem)}`)
	end
end

--[[
	Says why a call is refused before its arguments are read.

	@param player Player -- Who called
	@param remote any -- The remote
	@param isUnreliable boolean -- What it came on
	@return string? -- The reason, or nothing when it may be read
	@return string -- The reason in words
]]
const function refusalOf(player: Player, remote: any, isUnreliable: boolean): (string?, string)
	if remote.IsUnreliable ~= isUnreliable then
		return "Channel", "it came on the wrong channel"
	elseif not remote.Serving then
		return "Unserved", "nothing handles it"
	elseif remote.Serving.MinimumRank and not Authorization.AtLeast(player, remote.Serving.MinimumRank) then
		return "Rank", "their rank is too low"
	elseif not remote.Serving.Allowance:Take(player) then
		return "Rate", "it is called too often"
	end

	return nil, ""
end

--[[
	Takes one call in.

	@param player Player -- Who called
	@param id number -- The number of the remote
	@param reader any -- The call
	@param bytes number -- How long it is
	@param isUnreliable boolean -- What it came on
	@error Unreadable -- Raised when the bytes are not such a call
]]
const function hearCall(player: Player, id: number, reader: any, bytes: number, isUnreliable: boolean)
	const remote = Hub.ById[id]
	Stats.Call("Received", if remote then remote.Name else nil, bytes)

	if not remote then
		Stats.Refused("Unknown")
		report(player, "network", "a call names no remote")
		return
	end

	const question = if remote.Response then Hub.Answer[1].Read(reader) else nil
	const reason, problem = refusalOf(player, remote, isUnreliable)

	if reason then
		Stats.Refused(reason, remote.Name)
		report(player, remote.Name, problem)

		if question then
			answer(player, remote, question, Hub.Empty)
		end

		return
	end

	const hasRead, values: any = pcall(Codec.Read, remote.Arguments, reader)

	if not hasRead then
		if question then
			answer(player, remote, question, Hub.Empty)
		end

		error(values, 0)
	end

	if question then
		task.spawn(serveQuestion, player, remote, question, values)
	else
		task.spawn(serveCall, player, remote, values)
	end
end

--[[
	Takes a message in. What it costs is taken off the budget of the player first.

	@param player Player -- Who sent it
	@param payload any -- The bytes
	@param refs any -- The instances
	@param isUnreliable boolean -- What it came on
]]
const function hear(player: Player, payload: any, refs: any, isUnreliable: boolean)
	const peer = peerOf(player)
	const reader, instances = Message.Open(payload, refs, true)

	if not peer then
		return
	elseif not reader then
		Stats.Refused("Malformed")
		report(player, "network", "a message is none")
		return
	end

	const bytes = buffer.len(payload)
	Stats.Message("Received", bytes, instances)

	if not peer.Budget:Take(MESSAGE_BYTES + bytes + instances * INSTANCE_BYTES) then
		Stats.Refused("Budget")
		report(player, "network", "they send more than they may")
		return
	end

	for _ = 0, Hub.MostCalls do
		const isCall, id: any, length = pcall(Message.Next, reader)

		if isCall and not id then
			return
		elseif not isCall then
			Stats.Refused("Malformed")
			report(player, "network", `a message is damaged: {id}`)
			return
		end

		const hasRead, problem = pcall(hearCall, player, id, reader, length, isUnreliable)

		if not hasRead then
			const remote = Hub.ById[id]
			Stats.Refused("Unreadable", if remote then remote.Name else nil)
			report(player, if remote then remote.Name else "network", `a call could not be read: {tostring(problem)}`)
		end
	end

	Stats.Refused("Malformed")
	report(player, "network", `a message has more than {Hub.MostCalls} calls`)
end

-- [ Side ] --
const side = {}

side.OnReady = Signal.new()

--[[
	Numbers a new remote, and tells everybody.

	@param remote any -- The remote
]]
function side.Declared(remote: any)
	lastId += 1
	remote.Id = lastId
	Hub.ById[lastId] = remote

	for player, peer in peers do
		tellNumber(player, peer, remote)
	end
end

--[[
	Sends a call to players. It is written once, however many there are.

	@param remote any -- The remote
	@param target any -- A player, or a list of them
	@param ... any -- The arguments
	@return boolean -- False when somebody will never receive it
]]
function side.Send(remote: any, target: any, ...: any): boolean
	const body = Message.Body(false)
	const hasWritten, problem = pcall(Codec.Write, remote.Arguments, body, ...)
	const isTooLong = remote.IsUnreliable and body.At + 16 > Hub.MostUnreliable

	if not hasWritten or isTooLong then
		Stats.Refused(if hasWritten then "Oversize" else "Unwritable", remote.Name)
		report(
			nil,
			remote.Name,
			if hasWritten
				then `a call has {body.At} bytes, and {Hub.MostUnreliable} fit into an unreliable message`
				else `a call could not be written: {Message.Explain(body, problem)}`
		)
		Message.Free(body)
		return false
	end

	local isForAll = true

	for _, player in if type(target) == "table" then target else { target } do
		const peer = peerOf(player)

		if peer then
			enqueue(player, peer, remote.Id, remote.Name, remote.IsUnreliable, body)
		else
			isForAll = false
		end
	end

	Message.Free(body)

	return isForAll
end

--[[
	Never asks, because a server cannot wait for a client.

	@error Always -- Raised every time
]]
function side.AskAsync(): string
	error("a server never asks a client", 2)
end

-- | Public | --
--[[
	Serves a remote. Every call passes the checks before the handler runs.

	@param remote Remote -- The remote
	@param handler (player: Player, ...any) -> ...any -- Receives who called and the arguments, and returns the answer
	@param options Options? -- The checks, and what a refused caller hears
	@error Bad arguments -- Raised for a remote that is served already, an option that cannot be used, or a question without Reject
]]
function Net.Handle(remote: any, handler: (player: Player, ...any) -> ...any, options: Options?)
	const given: any = if options == nil then {} else options

	assert(type(remote) == "table" and Hub.Remotes[remote.Name] == remote, "Net.Handle expects a remote")
	assert(type(handler) == "function", `Net.Handle expects a function to handle '{remote.Name}'`)
	assert(not remote.Serving, `'{remote.Name}' has a handler already`)
	assert(type(given) == "table", "Net.Handle expects a table of options")

	for name in given do
		assert(OPTIONS[name], `Net.Handle has no option '{tostring(name)}'`)
	end

	const rate = if given.Rate == nil then DEFAULT_RATE else given.Rate

	assert(
		type(rate) == "number" and rate > 0 and rate < math.huge,
		`Rate of '{remote.Name}' has to be a number above zero`
	)
	assert(
		given.MinimumRank == nil or (type(given.MinimumRank) == "number" and math.isfinite(given.MinimumRank)),
		`MinimumRank of '{remote.Name}' has to be a number`
	)
	assert(given.Schema == nil or type(given.Schema) == "table", `Schema of '{remote.Name}' has to be a list of rules`)

	for _, name in { "Validate", "Reject" } do
		assert(given[name] == nil or type(given[name]) == "function", `{name} of '{remote.Name}' has to be a function`)
	end

	assert(
		(remote.Response ~= nil) == (given.Reject ~= nil),
		if remote.Response
			then `'{remote.Name}' answers, so it needs a Reject that says what a refused caller hears`
			else `'{remote.Name}' was declared without an answer, so Reject would never be heard`
	)

	for index in given.Schema or {} do
		assert(
			type(index) == "number" and remote.Arguments[index],
			`Schema of '{remote.Name}' has a rule for argument {tostring(index)}, and there is none`
		)
	end

	remote.Serving = {
		Handler = handler,
		Allowance = Limit.PerPlayer(rate),
		MinimumRank = given.MinimumRank,
		Schema = given.Schema,
		Validate = given.Validate,
		Reject = given.Reject,
	}
end

--[[
	Reports whether a remote has a handler.

	@param remote Remote -- The remote
	@return boolean -- True when it is served
	@error Not a remote -- Raised for anything else
]]
function Net.IsHandled(remote: any): boolean
	assert(type(remote) == "table" and Hub.Remotes[remote.Name] == remote, "Net.IsHandled expects a remote")

	return remote.Serving ~= nil
end

-- // INITIALIZATION // --
for isUnreliable, name in { [false] = Hub.Reliable, [true] = Hub.Unreliable } :: { [boolean]: string } do
	const channel: any = Instance.new(if isUnreliable then "UnreliableRemoteEvent" else "RemoteEvent")
	channel.Name = name
	channel.OnServerEvent:Connect(function(player: Player, payload: any, refs: any)
		hear(player, payload, refs, isUnreliable)
	end)
	channels[isUnreliable] = channel
end

Hub.Side = side
Hub.IsReady = true

for _, remote in Hub.Remotes do
	side.Declared(remote)
end

Players.PlayerAdded:Connect(peerOf :: any)

for _, player in Players:GetPlayers() do
	peerOf(player)
end

RunService.Heartbeat:Connect(function()
	for player in peers do
		if player.Parent == Players then
			flush(player, false)
			flush(player, true)
		else
			peers[player] = nil
		end
	end
end)

for _, channel in channels do
	channel.Parent = Hub.Home
end

return (table.freeze(setmetatable(Net, { __index = SharedNet })) :: any) :: Net
