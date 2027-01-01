--[[
	Compress (Twill.Compress) - makes large data small enough to store or send.

	The result is text, so a DataStore, a remote, and JSON all take it. It is never longer than
	the plain form.

		const packed = Compress.Encode(bigTable)
		const original = Compress.Decode(packed)

	- Takes any value, also Roblox values, without Serialize.
	- Returns nil for text that is damaged, cut short, or not from Encode.

	Some values lose detail: a color keeps 8 bits for each channel, a CFrame single precision,
	and a DateTime whole seconds. An instance is kept as its path. Use Serialize for data that
	a person has to read in storage.
]]

-- // VARIABLES // --
-- | Services | --
const EncodingService = game:GetService("EncodingService")
const HttpService = game:GetService("HttpService")

-- | Modules | --
const Serialize = require("./Serialize")

const Lzw = require("@self/Lzw")
const Serializer = require("@self/Serializer")

-- | Configuration | --
const LENGTH_BYTES = 4
const PACKED_TAG = "~"

const FLAG_RAW = 1
const FLAG_LZW = 3
const FLAG_ZSTD = 4
const COMPRESS_THRESHOLD = 128

-- | State Management | --
const Compress = {}

-- // FUNCTIONS // --
-- | Private | --
--[[
	Serializes a value and compresses it when that is smaller, tagged with which.
	Below the threshold the compressor cannot win, so it is not run at all.

	@param value any -- The value to pack
	@return string -- A flag byte and the bytes it names
]]
const function pack(value: any): string
	const raw = Serializer.Encode(value)

	if #raw < COMPRESS_THRESHOLD or #raw > Lzw.MostBytes then
		return string.char(FLAG_RAW) .. raw
	end

	const compressed = Lzw.Compress(raw)

	if #compressed < #raw then
		return string.char(FLAG_LZW) .. compressed
	end

	return string.char(FLAG_RAW) .. raw
end

--[[
	Reads a stream the engine compressed, unless it would grow past any honest size.

	@param payload string -- The stream
	@return string -- The bytes, or nothing in them
]]
const function inflate(payload: string): string
	const packed = buffer.fromstring(payload)
	const algorithm = Enum.CompressionAlgorithm.Zstd
	const size = EncodingService:GetDecompressedBufferSize(packed, algorithm)

	if not size or size > Lzw.MostBytes then
		return ""
	end

	return buffer.tostring(EncodingService:DecompressBuffer(packed, algorithm))
end

--[[
	Reads back what pack wrote, decompressing first when the flag says it must.

	@param binary string -- A flag byte and its bytes
	@return any -- The value, or nil when the flag is unknown
]]
const function unpack(binary: string): any
	const flag = string.byte(binary, 1)
	const payload = string.sub(binary, 2)

	if flag == FLAG_RAW then
		return Serializer.Decode(payload)
	elseif flag == FLAG_LZW then
		return Serializer.Decode(Lzw.Decompress(payload))
	elseif flag == FLAG_ZSTD then
		const hasRead, bytes = pcall(inflate, payload)

		return if hasRead then Serializer.Decode(bytes) else nil
	end

	return nil
end

--[[
	Puts a byte count in front of a payload, so one cut short can be told apart.

	@param binary string -- The payload to measure
	@return string -- The payload with its own length in front of it
]]
const function frame(binary: string): string
	const length = #binary
	const out = buffer.create(LENGTH_BYTES + length)

	buffer.writeu32(out, 0, length)
	buffer.writestring(out, LENGTH_BYTES, binary)

	return buffer.readstring(out, 0, LENGTH_BYTES + length)
end

--[[
	Takes the payload back out, refusing one that is not the length it claims.

	@param framed string -- The framed payload
	@return string? -- The payload, or nil when it is not the length it claims
]]
const function unframe(framed: string): string?
	if #framed < LENGTH_BYTES then
		return nil
	end

	const declared = buffer.readu32(buffer.fromstring(framed), 0)

	if declared ~= #framed - LENGTH_BYTES then
		return nil
	end

	return string.sub(framed, LENGTH_BYTES + 1)
end

--[[
	Reads the binary behind packed text.

	@param text string -- The text after its marker
	@return string? -- The binary, or nothing when it is no such text
]]
const function fromText(text: string): string?
	const hasRead, decoded = pcall(EncodingService.Base64Decode, EncodingService, buffer.fromstring(text))

	return if hasRead then buffer.tostring(decoded) else nil
end

-- | Public | --
--[[
	Turns a value into short text. Some values lose detail.

	@param value any -- Anything; what cannot be represented travels as nil
	@return string -- Text safe to store and to send
]]
function Compress.Encode(value: any): string
	const packed = `{PACKED_TAG}{buffer.tostring(EncodingService:Base64Encode(buffer.fromstring(frame(pack(value)))))}`

	if Serialize.FindUnstorable(value) then
		return packed
	end

	const succeeded, plain = pcall(HttpService.JSONEncode, HttpService, value)

	if succeeded and #plain <= #packed then
		return plain
	end

	return packed
end

--[[
	Returns the value that Encode was given, or nothing for text that it cannot read.

	@param text string -- Text from the encoder
	@return any -- The original value, or nil when the text cannot be read
]]
function Compress.Decode(text: string): any
	if type(text) ~= "string" or text == "" then
		return nil
	end

	if string.sub(text, 1, 1) ~= PACKED_TAG then
		const readable, plain = pcall(HttpService.JSONDecode, HttpService, text)

		return if readable then plain else nil
	end

	const framed = fromText(string.sub(text, 2))

	if not framed then
		return nil
	end

	const binary = unframe(framed)

	if not binary or binary == "" then
		return nil
	end

	return unpack(binary)
end

-- // INITIALIZATION // --
return table.freeze(Compress)
