--[[
	Lzw (internal to Twill.Compress) - a byte stream made smaller by naming what repeats in it.

	Codes start nine bits wide and grow to sixteen as the dictionary fills, and a
	full dictionary is cleared and rebuilt, so a long stream whose repetition
	changes keeps adapting.

		const packed = Lzw.Compress(bytes)
		const restored = Lzw.Decompress(packed)

	- Compresses a binary string, growing its code width as the dictionary fills.
	- Decompresses one back, following a clear in the stream the same way.
	- Reads a stream that names something it never described as nothing.
	- Stops at a size no honest stream reaches, so a small one cannot fill the memory.

	The codes never change, because text that a game has stored has to stay readable.
]]

-- // VARIABLES // --
-- | Configuration | --
const CLEAR = 256
const STOP = 257
const FIRST = 258
const DICT_LIMIT = 65536

const MIN_WIDTH = 9
const MAX_WIDTH = 16
const START_MAX = 512
const MOST_BYTES = 16 * 1024 * 1024

-- | State Management | --
const Lzw = {}

-- // FUNCTIONS // --
-- | Public | --
--[[
	Compresses a binary string with adaptive-width LZW.

	@param source string -- The bytes to compress
	@return string -- The compressed stream, read back by Decompress
]]
function Lzw.Compress(source: string): string
	const length = #source

	if length == 0 then
		return ""
	end

	const input = buffer.fromstring(source)
	local output = buffer.create(length)
	local capacity = buffer.len(output)
	local cursor = 0

	local pending = 0
	local pendingBits = 0

	const function emit(code: number, width: number)
		pending = bit32.bor(pending, bit32.lshift(code, pendingBits))
		pendingBits += width

		while pendingBits >= 8 do
			if cursor >= capacity then
				const grown = buffer.create(capacity * 2)
				buffer.copy(grown, 0, output, 0, cursor)
				output = grown
				capacity *= 2
			end

			buffer.writeu8(output, cursor, bit32.band(pending, 0xFF))
			cursor += 1
			pending = bit32.rshift(pending, 8)
			pendingBits -= 8
		end
	end

	local dictionary = {}
	local dictSize = FIRST
	local width = MIN_WIDTH
	local maxCode = START_MAX

	emit(CLEAR, width)

	local prefix = buffer.readu8(input, 0)

	for index = 1, length - 1 do
		const char = buffer.readu8(input, index)
		const key = prefix * 256 + char
		const code = dictionary[key]

		if code then
			prefix = code
		else
			emit(prefix, width)

			if dictSize < DICT_LIMIT then
				dictionary[key] = dictSize
				dictSize += 1

				if dictSize > maxCode and width < MAX_WIDTH then
					width += 1
					maxCode *= 2
				end
			else
				emit(CLEAR, width)
				dictionary = {}
				dictSize = FIRST
				width = MIN_WIDTH
				maxCode = START_MAX
			end

			prefix = char
		end
	end

	emit(prefix, width)
	emit(STOP, width)

	if pendingBits > 0 then
		if cursor >= capacity then
			const grown = buffer.create(capacity + 1)
			buffer.copy(grown, 0, output, 0, cursor)
			output = grown
			capacity += 1
		end

		buffer.writeu8(output, cursor, bit32.band(pending, 0xFF))
		cursor += 1
	end

	return buffer.readstring(output, 0, cursor)
end

--[[
	Decompresses a stream produced by Compress back into the original bytes.

	@param source string -- The compressed stream
	@return string -- The original bytes, or an empty string when the stream is empty or cannot be followed
]]
function Lzw.Decompress(source: string): string
	const length = #source

	if length == 0 then
		return ""
	end

	const input = buffer.fromstring(source)
	local pending = 0
	local pendingBits = 0
	local bytePos = 0

	const function take(width: number): number?
		while pendingBits < width do
			if bytePos >= length then
				return nil
			end

			pending = bit32.bor(pending, bit32.lshift(buffer.readu8(input, bytePos), pendingBits))
			bytePos += 1
			pendingBits += 8
		end

		const value = bit32.band(pending, bit32.lshift(1, width) - 1)
		pending = bit32.rshift(pending, width)
		pendingBits -= width

		return value
	end

	local output = buffer.create(length * 4)
	local capacity = buffer.len(output)
	local cursor = 0

	const function put(text: string)
		const textLength = #text

		if cursor + textLength > capacity then
			while cursor + textLength > capacity do
				capacity *= 2
			end

			const grown = buffer.create(capacity)
			buffer.copy(grown, 0, output, 0, cursor)
			output = grown
		end

		buffer.writestring(output, cursor, text)
		cursor += textLength
	end

	local function freshDictionary(): { [number]: string }
		const dictionary = {}

		for index = 0, 255 do
			dictionary[index] = string.char(index)
		end

		return dictionary
	end

	local dictionary = freshDictionary()
	local dictSize = FIRST
	local width = MIN_WIDTH
	local maxCode = START_MAX

	local code = take(width)

	if code == CLEAR then
		code = take(width)
	end

	if not code or code == STOP then
		return ""
	end

	local previous = dictionary[code]

	if not previous then
		return ""
	end

	put(previous)

	while true do
		code = take(width)

		if not code or code == STOP then
			break
		end

		if code == CLEAR then
			dictionary = freshDictionary()
			dictSize = FIRST
			width = MIN_WIDTH
			maxCode = START_MAX

			code = take(width)

			if not code or code == STOP then
				break
			end

			previous = dictionary[code]

			if not previous then
				return ""
			end

			put(previous)

			continue
		end

		const phrase = dictionary[code] or (previous .. string.sub(previous, 1, 1))

		if (code > dictSize and code < DICT_LIMIT) or cursor + #phrase > MOST_BYTES then
			return ""
		end

		put(phrase)

		if dictSize < DICT_LIMIT then
			dictionary[dictSize] = previous .. string.sub(phrase, 1, 1)
			dictSize += 1

			if dictSize >= maxCode and width < MAX_WIDTH then
				width += 1
				maxCode *= 2
			end
		end

		previous = phrase
	end

	return buffer.readstring(output, 0, cursor)
end

-- // INITIALIZATION // --
Lzw.MostBytes = MOST_BYTES

return table.freeze(Lzw)
