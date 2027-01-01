--[[
	Serializer (internal to Twill.Compress) - a value written to bytes, and read back from them.

	Every value becomes a one-byte tag and then its own bytes. Text that a game
	has stored has to stay readable, so no tag is ever given another meaning.

	- Writes each text once, and refers back to it afterwards.
	- Writes nothing for a table that contains itself, or is nested too deep.
	- Reads a damaged stream as nothing, and never past its end.
]]

-- // VARIABLES // --
-- | Modules | --
const Log = require("../Log")

const Layouts = require("./Layouts")
const Stream = require("./Stream")

-- | Configuration | --
const FIRST_BYTES = 256
const DEEPEST = 96
const TINY_TAG = 64
const TINY_MOST = 31
const INT32_LEAST = -2147483648
const INT32_MOST = 2147483647
const NIL_TAG = 0
const FALSE_TAG = 1
const TRUE_TAG = 2
const POSITIVE_TAG = 3
const NEGATIVE_TAG = 4
const DOUBLE_TAG = 5
const TEXT_TAG = 6
const TABLE_TAG = 7
const TABLE_END_TAG = 8
const TEXT_AGAIN_TAG = 32
const ARRAY_TAG = 33

-- | State Management | --
const Serializer = {}

const logger = Log.new("Twill.Compress")
const layoutByTag: { [number]: Layouts.Layout } = {}
const warned: { [string]: boolean } = {}

-- // FUNCTIONS // --
-- | Private | --
--[[
	Warns about each kind of loss once, because one large value can lose many parts.

	@param message string -- What was lost
]]
const function warnOnce(message: string)
	if warned[message] then
		return
	end

	warned[message] = true
	logger:Warn(message)
end

--[[
	Writes a number in the shortest form that keeps it.

	@param writer Stream.Writer -- The stream
	@param value number -- The number
]]
const function writeNumber(writer: Stream.Writer, value: number)
	if value % 1 ~= 0 or value < INT32_LEAST or value > INT32_MOST then
		Stream.WriteByte(writer, DOUBLE_TAG)
		Stream.WriteDouble(writer, value)
	elseif value >= 0 and value <= TINY_MOST then
		Stream.WriteByte(writer, TINY_TAG + value)
	else
		Stream.WriteByte(writer, if value < 0 then NEGATIVE_TAG else POSITIVE_TAG)
		Stream.WriteCount(writer, math.abs(value))
	end
end

--[[
	Writes a text, or where the same text was written before.

	@param writer Stream.Writer -- The stream
	@param value string -- The text
]]
const function writeKnownText(writer: Stream.Writer, value: string)
	const place = writer.Texts[value]

	if place then
		Stream.WriteByte(writer, TEXT_AGAIN_TAG)
		Stream.WriteCount(writer, place)
		return
	end

	writer.TextCount += 1
	writer.Texts[value] = writer.TextCount
	Stream.WriteByte(writer, TEXT_TAG)
	Stream.WriteText(writer, value)
end

--[[
	Writes any value.

	@param writer Stream.Writer -- The stream
	@param value any -- The value
	@param depth number -- How many tables are around it
]]
local function writeValue(writer: Stream.Writer, value: any, depth: number)
	const kind = typeof(value)

	if value == nil then
		Stream.WriteByte(writer, NIL_TAG)
	elseif kind == "number" then
		writeNumber(writer, value)
	elseif kind == "string" then
		writeKnownText(writer, value)
	elseif kind == "boolean" then
		Stream.WriteByte(writer, if value then TRUE_TAG else FALSE_TAG)
	elseif Layouts[kind] then
		Stream.WriteByte(writer, Layouts[kind].Tag)
		Layouts[kind].Write(writer, value)
	elseif kind ~= "table" then
		warnOnce(`a {kind} cannot be packed, and reads back as nothing`)
		Stream.WriteByte(writer, NIL_TAG)
	elseif writer.Open[value] or depth >= DEEPEST then
		warnOnce("a table that contains itself, or is nested too deep, reads back as nothing")
		Stream.WriteByte(writer, NIL_TAG)
	else
		writer.Open[value] = true

		local count = 0
		local isList = true

		for key in value do
			count += 1
			isList = isList and type(key) == "number"
		end

		if count > 0 and isList and count == #value then
			Stream.WriteByte(writer, ARRAY_TAG)
			Stream.WriteCount(writer, count)

			for index = 1, count do
				writeValue(writer, value[index], depth + 1)
			end
		else
			Stream.WriteByte(writer, TABLE_TAG)

			for key, entry in value do
				writeValue(writer, key, depth + 1)
				writeValue(writer, entry, depth + 1)
			end

			Stream.WriteByte(writer, TABLE_END_TAG)
		end

		writer.Open[value] = nil
	end
end

--[[
	Reads the value that comes next.

	@param reader Stream.Reader -- The stream
	@param depth number -- How many tables are around it
	@return any -- The value
	@error Damaged -- Raised when the stream describes nothing that could have been written
]]
local function readValue(reader: Stream.Reader, depth: number): any
	const tag = Stream.ReadByte(reader)

	if tag >= TINY_TAG and tag <= TINY_TAG + TINY_MOST then
		return tag - TINY_TAG
	elseif tag == NIL_TAG then
		return nil
	elseif tag == TRUE_TAG or tag == FALSE_TAG then
		return tag == TRUE_TAG
	elseif tag == POSITIVE_TAG then
		return Stream.ReadCount(reader)
	elseif tag == NEGATIVE_TAG then
		return -Stream.ReadCount(reader)
	elseif tag == DOUBLE_TAG then
		return Stream.ReadDouble(reader)
	elseif tag == TEXT_TAG then
		const text = Stream.ReadText(reader)
		table.insert(reader.Texts, text)

		return text
	elseif tag == TEXT_AGAIN_TAG then
		return reader.Texts[Stream.ReadCount(reader)] or error("it refers to a text it does not hold", 0)
	elseif layoutByTag[tag] then
		return layoutByTag[tag].Read(reader)
	elseif tag ~= ARRAY_TAG and tag ~= TABLE_TAG then
		error(`it holds the unknown tag {tag}`, 0)
	elseif depth >= DEEPEST then
		error("it is nested too deep", 0)
	end

	if tag == ARRAY_TAG then
		const count = Stream.ReadCount(reader)
		Stream.ExpectRoom(reader, count, 1)

		const list: { any } = table.create(count) :: any

		for index = 1, count do
			list[index] = readValue(reader, depth + 1)
		end

		return list
	end

	const held: { [any]: any } = {}

	while true do
		const at = Stream.Pass(reader, 1)

		if buffer.readu8(reader.Data, at) == TABLE_END_TAG then
			return held
		end

		reader.At = at
		const key = readValue(reader, depth + 1)
		const value = readValue(reader, depth + 1)

		if key ~= nil then
			held[key] = value
		end
	end
end

-- | Public | --
--[[
	Writes a value to bytes.

	@param value any -- The value
	@return string -- The bytes
]]
function Serializer.Encode(value: any): string
	const writer: Stream.Writer = {
		Data = buffer.create(FIRST_BYTES),
		At = 0,
		Texts = {},
		TextCount = 0,
		Open = {},
	}
	writeValue(writer, value, 0)

	return buffer.readstring(writer.Data, 0, writer.At)
end

--[[
	Reads a value from bytes.

	@param bytes string -- The bytes
	@return any -- The value, or nothing when the bytes are damaged
]]
function Serializer.Decode(bytes: string): any
	const reader: Stream.Reader = {
		Data = buffer.fromstring(bytes),
		At = 0,
		Size = #bytes,
		Texts = {},
	}
	const hasRead, value = pcall(readValue, reader, 0)

	return if hasRead and reader.At == reader.Size then value else nil
end

-- // INITIALIZATION // --
for _, layout in Layouts do
	layoutByTag[layout.Tag] = layout
end

return table.freeze(Serializer)
