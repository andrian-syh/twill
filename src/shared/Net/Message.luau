--[[
	Message (internal to Twill.Net) - many calls in one buffer, one after the other.

	A call is the number of its remote, how many instances travel for it, how long it
	is, and its body. A body that cannot be read therefore costs only that call.
]]

-- // VARIABLES // --
-- | Modules | --
const Codec = require("./Codec")
const Stream = require("../Compress/Stream")

-- | Configuration | --
const FIRST_BYTES = 256
const LARGEST_SPARE = 65536

-- | Types | --
export type Outbox = {
	Data: buffer,
	At: number,
	Refs: { Instance },
	Calls: number,
}

-- | State Management | --
const Message = {}

local spare: Codec.Writer? = nil

-- // FUNCTIONS // --
-- | Public | --
--[[
	Starts a body. Hand it to Free when its bytes are copied.

	@param isUpstream boolean -- Whether a client sends it
	@return Codec.Writer -- An empty body
]]
function Message.Body(isUpstream: boolean): Codec.Writer
	const body: Codec.Writer = spare
		or { Data = buffer.create(FIRST_BYTES), At = 0, Refs = {}, IsUpstream = isUpstream }
	spare = nil
	body.At = 0
	body.IsUpstream = isUpstream
	body.Parts = 0
	body.Open = nil
	body.Argument = nil
	body.Field = nil

	return body
end

--[[
	Gives a body back, so that the next call needs no new one.

	@param body Codec.Writer -- The body
]]
function Message.Free(body: Codec.Writer)
	if #body.Refs > 0 then
		body.Refs = {}
	end

	if buffer.len(body.Data) <= LARGEST_SPARE then
		spare = body
	end
end

--[[
	Copies a body, for a call that has to wait.

	@param body Codec.Writer -- The body
	@return Codec.Writer -- A body of its own
]]
function Message.Copy(body: Codec.Writer): Codec.Writer
	const data = buffer.create(body.At)
	buffer.copy(data, 0, body.Data, 0, body.At)

	return { Data = data, At = body.At, Refs = table.clone(body.Refs), IsUpstream = body.IsUpstream }
end

--[[
	Makes an empty outbox.

	@return Outbox -- Where the calls of a frame gather
]]
function Message.Outbox(): Outbox
	return { Data = buffer.create(FIRST_BYTES), At = 0, Refs = {}, Calls = 0 }
end

--[[
	Adds a call to an outbox.

	@param outbox Outbox -- Where to
	@param id number -- The number of the remote
	@param body Codec.Writer -- The body
	@return number -- How many bytes it took
]]
function Message.Append(outbox: Outbox, id: number, body: Codec.Writer): number
	const stream: any = outbox
	const first = outbox.At
	Stream.WriteCount(stream, id)
	Stream.WriteCount(stream, #body.Refs)
	Stream.WriteCount(stream, body.At)

	const at = Stream.Claim(stream, body.At)
	buffer.copy(outbox.Data, at, body.Data, 0, body.At)
	table.move(body.Refs, 1, #body.Refs, #outbox.Refs + 1, outbox.Refs)
	outbox.Calls += 1

	return outbox.At - first
end

--[[
	Empties an outbox into a message. The buffer is a new one, because the engine
	keeps what it is given.

	@param outbox Outbox -- The outbox
	@return buffer -- The bytes
	@return { Instance }? -- The instances, when there are any
]]
function Message.Take(outbox: Outbox): (buffer, { Instance }?)
	const payload = buffer.create(outbox.At)
	buffer.copy(payload, 0, outbox.Data, 0, outbox.At)

	const refs = outbox.Refs
	outbox.At = 0
	outbox.Calls = 0

	if #refs == 0 then
		return payload, nil
	end

	outbox.Refs = {}

	return payload, refs
end

--[[
	Opens what arrived, unless it is no message at all.

	@param payload any -- What came as the bytes
	@param refs any -- What came as the instances
	@param isUpstream boolean -- Whether a client sent it
	@return Codec.Reader? -- What reads it, or nothing
	@return number -- How many instances came along
]]
function Message.Open(payload: any, refs: any, isUpstream: boolean): (Codec.Reader?, number)
	if type(payload) ~= "buffer" or (refs ~= nil and type(refs) ~= "table") then
		return nil, 0
	end

	local count = 0

	for key, value in next, refs or {} do
		if type(key) ~= "number" or typeof(value) ~= "Instance" then
			return nil, 0
		end

		count += 1
	end

	return {
		Data = payload,
		At = 0,
		Size = buffer.len(payload),
		Total = buffer.len(payload),
		Next = 0,
		Refs = refs or {},
		RefsBase = 0,
		RefsNext = 0,
		IsUpstream = isUpstream,
		IsStrict = isUpstream,
	},
		count
end

--[[
	Goes to the next call, whatever was read of the one before.

	@param reader Codec.Reader -- What reads the message
	@return number? -- The number of the remote, or nothing at the end
	@return number -- How many bytes the call takes
	@error Damaged -- Raised when what is left is no call
]]
function Message.Next(reader: Codec.Reader): (number?, number)
	const stream: any = reader
	const first = reader.Next
	reader.At = first
	reader.Size = reader.Total

	if first >= reader.Total then
		return nil, 0
	end

	const id = Stream.ReadCount(stream)
	const refs = Stream.ReadCount(stream)
	const length = Stream.ReadCount(stream)
	Stream.ExpectRoom(stream, length, 1)

	reader.RefsBase = reader.RefsNext
	reader.RefsNext += refs
	reader.Size = reader.At + length
	reader.Next = reader.Size
	reader.Parts = 0
	reader.IsStrict = reader.IsUpstream

	return id, reader.Next - first
end

--[[
	Says what went wrong while a body was written, and where.

	@param body Codec.Writer -- The body
	@param problem any -- What was raised
	@return string -- The problem with its place
]]
function Message.Explain(body: Codec.Writer, problem: any): string
	const argument = if body.Argument then `argument {body.Argument}: ` else ""
	const field = if body.Field then `field '{body.Field}': ` else ""

	return `{argument}{field}{tostring(problem)}`
end

-- // INITIALIZATION // --
return table.freeze(Message)
