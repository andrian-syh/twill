--[[
	Stream (internal to Twill.Compress) - bytes written one after the other, and read back in that order.

	- Grows as it is written.
	- Refuses to read past its end, or to believe a count it cannot hold.
]]

-- // VARIABLES // --
-- | Configuration | --
const VARINT_BYTES = 5

-- | Types | --
export type Writer = {
	Data: buffer,
	At: number,
	Texts: { [string]: number },
	TextCount: number,
	Open: { [any]: boolean },
}

export type Reader = {
	Data: buffer,
	At: number,
	Size: number,
	Texts: { string },
}

-- | State Management | --
const Stream = {}

-- // FUNCTIONS // --
-- | Public | --
--[[
	Makes room for more bytes, and returns where they go.

	@param writer Writer -- The stream
	@param bytes number -- How many are coming
	@return number -- Where the first one goes
]]
function Stream.Claim(writer: Writer, bytes: number): number
	const at = writer.At
	const needed = at + bytes
	local size = buffer.len(writer.Data)

	if needed > size then
		while size < needed do
			size *= 2
		end

		const grown = buffer.create(size)
		buffer.copy(grown, 0, writer.Data, 0, at)
		writer.Data = grown
	end

	writer.At = needed

	return at
end

--[[
	Writes one byte.

	@param writer Writer -- The stream
	@param value number -- The byte
]]
function Stream.WriteByte(writer: Writer, value: number)
	const at = Stream.Claim(writer, 1)
	buffer.writeu8(writer.Data, at, value)
end

--[[
	Writes a whole number of zero or more, short when it is small.

	@param writer Writer -- The stream
	@param value number -- The number
]]
function Stream.WriteCount(writer: Writer, value: number)
	local left = value

	while left >= 0x80 do
		Stream.WriteByte(writer, left % 0x80 + 0x80)
		left //= 0x80
	end

	Stream.WriteByte(writer, left)
end

--[[
	Writes a whole number that can be below zero.

	@param writer Writer -- The stream
	@param value number -- The number
]]
function Stream.WriteOffset(writer: Writer, value: number)
	Stream.WriteCount(writer, if value < 0 then -value * 2 - 1 else value * 2)
end

--[[
	Writes numbers in single precision, one after the other.

	@param writer Writer -- The stream
	@param ... number -- The numbers
]]
function Stream.WriteSingles(writer: Writer, ...: number)
	for index = 1, select("#", ...) do
		const at = Stream.Claim(writer, 4)
		buffer.writef32(writer.Data, at, (select(index, ...)))
	end
end

--[[
	Writes a number in double precision.

	@param writer Writer -- The stream
	@param value number -- The number
]]
function Stream.WriteDouble(writer: Writer, value: number)
	const at = Stream.Claim(writer, 8)
	buffer.writef64(writer.Data, at, value)
end

--[[
	Writes signed numbers of two bytes each.

	@param writer Writer -- The stream
	@param ... number -- The numbers
]]
function Stream.WriteShorts(writer: Writer, ...: number)
	for index = 1, select("#", ...) do
		const at = Stream.Claim(writer, 2)
		buffer.writei16(writer.Data, at, (select(index, ...)))
	end
end

--[[
	Writes a text with its length.

	@param writer Writer -- The stream
	@param value string -- The text
]]
function Stream.WriteText(writer: Writer, value: string)
	Stream.WriteCount(writer, #value)
	const at = Stream.Claim(writer, #value)
	buffer.writestring(writer.Data, at, value)
end

--[[
	Moves past bytes that have to be there, and returns where they began.

	@param reader Reader -- The stream
	@param bytes number -- How many are needed
	@return number -- Where the first one is
	@error Too short -- Raised when the stream ends before that
]]
function Stream.Pass(reader: Reader, bytes: number): number
	const at = reader.At

	if at + bytes > reader.Size then
		error("it ends too early", 0)
	end

	reader.At = at + bytes

	return at
end

--[[
	Refuses a count that the rest of the stream could never hold, before anything is
	made for it.

	@param reader Reader -- The stream
	@param count number -- What the stream claims
	@param bytes number -- The least one of them takes
	@error Too short -- Raised when the claim cannot be true
]]
function Stream.ExpectRoom(reader: Reader, count: number, bytes: number)
	if count * bytes > reader.Size - reader.At then
		error("it claims more than it holds", 0)
	end
end

--[[
	Reads one byte.

	@param reader Reader -- The stream
	@return number -- The byte
]]
function Stream.ReadByte(reader: Reader): number
	return buffer.readu8(reader.Data, Stream.Pass(reader, 1))
end

--[[
	Reads a whole number of zero or more.

	@param reader Reader -- The stream
	@return number -- The number
	@error Too long -- Raised when it goes on past its longest form
]]
function Stream.ReadCount(reader: Reader): number
	local value = 0
	local scale = 1

	for _ = 1, VARINT_BYTES do
		const byte = Stream.ReadByte(reader)
		value += byte % 0x80 * scale

		if byte < 0x80 then
			return value
		end

		scale *= 0x80
	end

	error("a number never ends", 0)
end

--[[
	Reads a whole number that can be below zero.

	@param reader Reader -- The stream
	@return number -- The number
]]
function Stream.ReadOffset(reader: Reader): number
	const folded = Stream.ReadCount(reader)

	return if folded % 2 == 1 then -(folded + 1) / 2 else folded / 2
end

--[[
	Reads a number in single precision.

	@param reader Reader -- The stream
	@return number -- The number
]]
function Stream.ReadSingle(reader: Reader): number
	return buffer.readf32(reader.Data, Stream.Pass(reader, 4))
end

--[[
	Reads a number in double precision.

	@param reader Reader -- The stream
	@return number -- The number
]]
function Stream.ReadDouble(reader: Reader): number
	return buffer.readf64(reader.Data, Stream.Pass(reader, 8))
end

--[[
	Reads a signed number of two bytes.

	@param reader Reader -- The stream
	@return number -- The number
]]
function Stream.ReadShort(reader: Reader): number
	return buffer.readi16(reader.Data, Stream.Pass(reader, 2))
end

--[[
	Reads a text.

	@param reader Reader -- The stream
	@return string -- The text
]]
function Stream.ReadText(reader: Reader): string
	const length = Stream.ReadCount(reader)

	return buffer.readstring(reader.Data, Stream.Pass(reader, length), length)
end

-- // INITIALIZATION // --
return table.freeze(Stream)
