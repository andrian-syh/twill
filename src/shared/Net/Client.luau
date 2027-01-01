--[[
	Client (internal to Twill.Net) - how a client sends, asks, and hears.

	The server numbers every remote and tells each client the numbers first. A call
	that is made before its number is known waits for it, already written, so that a
	table that changes meanwhile does not change the call.

	A question waits a little longer than the server gives its handler, so that a slow
	handler ends in the refusal of the server and not in silence.
]]

-- // VARIABLES // --
-- | Services | --
const RunService = game:GetService("RunService")

-- | Modules | --
const Codec = require("./Codec")
const Hub = require("./Hub")
const Limit = require("../Limit")
const Log = require("../Log")
const Message = require("./Message")
const Signal = require("../Signal")
const Stats = require("./Stats")

-- | Configuration | --
const SEND_SECONDS = 1 / 60
const REPORT_SECONDS = 5
const ANSWER_SECONDS = 12
const NUMBER_SECONDS = 30
const MOST_HELD = 64
const MOST_QUESTIONS = 256
const LAST_QUESTION = 65535
const REPLIES = "(replies)"

-- | Types | --
type Question = {
	Remote: any,
	Settle: (outcome: string, ...any) -> (),
}

type Entry = {
	Id: number,
	Fingerprint: number,
}

-- | State Management | --
const Client = {}

const logger = Log.new("Twill.Net")
const speak = Limit.Throttle(REPORT_SECONDS)
const numbers: { [string]: Entry } = {}
const questions: { [number]: Question } = {}
const boxes: { [boolean]: Message.Outbox } = { [true] = Message.Outbox(), [false] = Message.Outbox() }

local channels: { [boolean]: any } = {}
local open = 0
local lastQuestion = 0
local sinceSent = 0

Client.OnReady = Signal.new()

-- // FUNCTIONS // --
-- | Private | --
--[[
	Reports a problem, at most once in a while for each kind.

	@param key any -- What the problem is about
	@param problem string -- The problem
]]
const function report(key: any, problem: string)
	const count = speak(key)

	if count then
		logger:Warn(`{problem} ({count} time(s))`)
	end
end

-- [ Sending ] --
--[[
	Sends what gathered in an outbox.

	@param isUnreliable boolean -- Which outbox
]]
const function flush(isUnreliable: boolean)
	const box = boxes[isUnreliable]
	const channel = channels[isUnreliable]

	if box.Calls == 0 or not channel then
		return
	end

	const payload, refs = Message.Take(box)
	const hasSent, problem = pcall(channel.FireServer, channel, payload, refs)

	if hasSent then
		Stats.Message("Sent", buffer.len(payload), if refs then #refs else 0)
	else
		Stats.Refused("Unsent")
		report("send", `the engine refused to send a message: {tostring(problem)}`)
	end
end

--[[
	Puts a call into the message of this frame.

	@param remote any -- The remote, which has a number
	@param body Codec.Writer -- The call
]]
const function enqueue(remote: any, body: Codec.Writer)
	const box = boxes[remote.IsUnreliable]
	const most = if remote.IsUnreliable then Hub.MostUnreliable else Hub.MostUpstream

	if box.Calls >= Hub.MostCalls or box.At + body.At + 16 > most then
		flush(remote.IsUnreliable)
	end

	Stats.Call("Sent", remote.Name, Message.Append(box, remote.Id, body))
end

--[[
	Writes a call, and refuses one that cannot be written or is too long.

	@param remote any -- The remote
	@param question number? -- The number of the question it asks
	@param ... any -- The arguments
	@return Codec.Writer? -- The call, or nothing
]]
const function write(remote: any, question: number?, ...: any): Codec.Writer?
	const body = Message.Body(true)
	const most = if remote.IsUnreliable then Hub.MostUnreliable else Hub.MostUpstream
	const succeeded, problem = pcall(function(...: any)
		if question then
			Hub.Answer[1].Write(body, question)
		end

		Codec.Write(remote.Arguments, body, ...)
	end, ...)

	if succeeded and body.At + 16 <= most then
		return body
	end

	Stats.Refused(if succeeded then "Oversize" else "Unwritable", remote.Name)
	report(
		remote,
		if succeeded
			then `a call of '{remote.Name}' has {body.At} bytes, and {most} fit into a message`
			else `a call of '{remote.Name}' could not be written: {Message.Explain(body, problem)}`
	)
	Message.Free(body)

	return nil
end

-- [ Numbers ] --
--[[
	Gives a remote the number that the server gave it, and sends what waited.

	@param remote any -- The remote
]]
const function settleNumber(remote: any)
	const entry = numbers[remote.Name]

	if not entry or remote.Id then
		return
	end

	if entry.Fingerprint ~= remote.Fingerprint then
		if not remote.IsRefused then
			remote.IsRefused = true
			remote.Held = {}
			logger:Error(
				`'{remote.Name}' is declared here as {remote.Signature}, and in another way on the server; its calls are not sent`
			)
		end

		return
	end

	const held = remote.Held
	remote.Id = entry.Id
	remote.Held = {}
	Hub.ById[entry.Id] = remote

	for _, body in held do
		enqueue(remote, body)
	end

	remote.OnNumbered:Fire()
end

-- [ Receiving ] --
--[[
	Learns the number of a remote. An empty name ends the numbers of the start.

	@param reader Codec.Reader -- The call
]]
const function learn(reader: Codec.Reader)
	const values = Codec.Read(Hub.Numbering, reader)
	const name: string = values[1]

	if name == "" then
		Hub.IsReady = true
		Client.OnReady:Fire()
		return
	end

	numbers[name] = { Id = values[2], Fingerprint = values[3] }

	if Hub.Remotes[name] then
		settleNumber(Hub.Remotes[name])
	end
end

--[[
	Hands an answer to who asked. One that nobody waits for is dropped.

	@param reader Codec.Reader -- The call
]]
const function hearAnswer(reader: Codec.Reader)
	const values = Codec.Read(Hub.Answer, reader)
	const question = questions[values[1]]

	if not question or question.Remote.Id ~= values[2] then
		return
	end

	const outcome = if values[3] == Hub.Answered then "Answered" else "Refused"

	if values[3] == Hub.Empty then
		question.Settle(outcome)
		return
	end

	const response: { Codec.Codec } = question.Remote.Response
	const hasRead, answer: any = pcall(Codec.Read, response, reader)

	if hasRead then
		question.Settle(outcome, table.unpack(answer, 1, #response))
	else
		question.Settle("Refused")
		error(answer, 0)
	end
end

--[[
	Reads one call and hands it to its listeners.

	@param id number -- The number of the remote
	@param reader Codec.Reader -- The call
	@param bytes number -- How long it is
]]
const function hearCall(id: number, reader: Codec.Reader, bytes: number)
	if id == Hub.NumberId then
		learn(reader)
		return
	elseif id == Hub.AnswerId then
		Stats.Call("Received", REPLIES, bytes)
		hearAnswer(reader)
		return
	end

	const remote = Hub.ById[id]
	Stats.Call("Received", if remote then remote.Name else nil, bytes)

	if not remote then
		Stats.Refused("Unknown")
		report("unknown", "the server called a remote that is not declared here")
		return
	end

	const values = Codec.Read(remote.Arguments, reader)
	remote.OnCalled:Fire(table.unpack(values, 1, #remote.Arguments))
end

--[[
	Reads a message. A call that cannot be read costs only itself.

	@param payload any -- The bytes
	@param refs any -- The instances
]]
const function hear(payload: any, refs: any)
	const reader, instances = Message.Open(payload, refs, false)

	if not reader then
		Stats.Refused("Malformed")
		return
	end

	Stats.Message("Received", buffer.len(payload), instances)

	while true do
		const isCall, id: any, bytes = pcall(Message.Next, reader)

		if not isCall then
			Stats.Refused("Malformed")
			report("malformed", `a message of the server is damaged: {id}`)
			return
		elseif not id then
			return
		end

		const hasRead, problem = pcall(hearCall, id, reader, bytes)

		if not hasRead then
			const remote = Hub.ById[id]
			Stats.Refused("Unreadable", if remote then remote.Name else nil)
			report(id, `a call of the server could not be read: {tostring(problem)}`)
		end
	end
end

--[[
	Takes the two remotes of the server into use, once both are here.
]]
const function connect()
	const reliable: any = Hub.Home:FindFirstChild(Hub.Reliable)
	const unreliable: any = Hub.Home:FindFirstChild(Hub.Unreliable)

	if channels[true] or not reliable or not unreliable then
		return
	end

	channels = { [false] = reliable, [true] = unreliable }
	reliable.OnClientEvent:Connect(hear)
	unreliable.OnClientEvent:Connect(hear)
end

-- | Public | --
--[[
	Takes a new remote in, and says so when the server never numbers it.

	@param remote any -- The remote
]]
function Client.Declared(remote: any)
	settleNumber(remote)

	if not remote.Id then
		task.delay(NUMBER_SECONDS, function()
			if not remote.Id and not remote.IsRefused then
				logger:Warn(`'{remote.Name}' is declared here and not on the server, so its calls are never sent`)
			end
		end)
	end
end

--[[
	Sends a call to the server, or keeps it until the remote has a number.

	@param remote any -- The remote
	@param _target any -- Nobody, because a client reaches the server only
	@param ... any -- The arguments
	@return boolean -- False when the call will never arrive
]]
function Client.Send(remote: any, _target: any, ...: any): boolean
	const body = write(remote, nil, ...)

	if not body then
		return false
	end

	if remote.Id then
		enqueue(remote, body)
		Message.Free(body)
		return true
	end

	if remote.IsRefused or remote.IsUnreliable then
		Message.Free(body)
		return false
	end

	if #remote.Held >= MOST_HELD then
		table.remove(remote.Held, 1)
		report(remote, `'{remote.Name}' was called more than {MOST_HELD} times before the network was up`)
	end

	table.insert(remote.Held, Message.Copy(body))
	Message.Free(body)

	return true
end

--[[
	Asks the server and waits for the answer.

	@param remote any -- The remote
	@param ... any -- The arguments
	@return string -- Answered, Refused, TimedOut, or Unsent
	@return ...any -- What the server answered
	@yields
]]
function Client.AskAsync(remote: any, ...: any): (string, ...any)
	if not remote.Id and not remote.IsRefused then
		remote.OnNumbered:Wait(ANSWER_SECONDS)
	end

	if not remote.Id then
		return "Unsent"
	elseif open >= MOST_QUESTIONS then
		report("questions", `{MOST_QUESTIONS} questions wait for an answer already, so another was not sent`)
		return "Unsent"
	end

	repeat
		lastQuestion = lastQuestion % LAST_QUESTION + 1
	until not questions[lastQuestion]

	const number = lastQuestion
	const body = write(remote, number, ...)

	if not body then
		return "Unsent"
	end

	const settled = Signal.new()
	open += 1
	questions[number] = {
		Remote = remote,
		Settle = function(...: any)
			questions[number] = nil
			open -= 1
			settled:Fire(...)
		end,
	}

	const timer = task.delay(ANSWER_SECONDS, function()
		if questions[number] then
			questions[number].Settle("TimedOut")
		end
	end)

	enqueue(remote, body)
	Message.Free(body)

	return (function(...: any): (string, ...any)
		if coroutine.status(timer) == "suspended" then
			task.cancel(timer)
		end

		return ...
	end)(settled:Wait())
end

-- // INITIALIZATION // --
connect()
Hub.Home.ChildAdded:Connect(connect)

RunService.Heartbeat:Connect(function(delta: number)
	sinceSent += delta

	if sinceSent >= SEND_SECONDS then
		sinceSent %= SEND_SECONDS
		flush(false)
		flush(true)
	end
end)

return table.freeze(Client)
