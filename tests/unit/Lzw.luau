-- // VARIABLES // --
-- | Modules | --
const Cases = require("../harness/Cases")
const Lzw = require("../../src/shared/Compress/Lzw")

-- // FUNCTIONS // --
--[[
	Reads a text of hexadecimal digits as bytes.

	@param digits string -- Two digits for each byte
	@return string -- The bytes
]]
const function bytesOf(digits: string): string
	return (string.gsub(digits, "%x%x", function(pair: string)
		return string.char(tonumber(pair, 16) :: number)
	end))
end

--[[
	Packs codes the way the coder does, nine bits each.

	@param codes { number } -- The codes
	@return string -- The stream
]]
const function streamOf(codes: { number }): string
	const bits: { string } = {}

	for _, code in codes do
		for place = 0, 8 do
			table.insert(bits, tostring(bit32.extract(code, place)))
		end
	end

	while #bits % 8 ~= 0 do
		table.insert(bits, "0")
	end

	return (
		string.gsub(table.concat(bits), "%d%d%d%d%d%d%d%d", function(byte: string)
			return string.char(tonumber(string.reverse(byte), 2) :: number)
		end)
	)
end

-- // INITIALIZATION // --
return {
	["bytes come back as they were, also past every change of width"] = function(test: Cases.Test)
		const parts: { string } = {}
		local seed = 3

		for _ = 1, 200000 do
			seed = (seed * 1103515245 + 12345) % 2 ^ 31
			table.insert(parts, string.char(seed // 65536 % 256))
		end

		const noise = table.concat(parts)
		const samples = {
			"",
			"a",
			"\0\255\0",
			"abababababab",
			string.rep("the same words again ", 400),
			noise,
			noise .. string.rep("then it repeats ", 5000) .. noise,
		}

		for index, sample in samples do
			test.True(Lzw.Decompress(Lzw.Compress(sample)) == sample, `sample {index} is the same`)
		end

		test.True(#Lzw.Compress(samples[5]) < #samples[5] / 5, "what repeats gets small")
	end,

	["the bytes of a stored stream never change"] = function(test: Cases.Test)
		test.True(Lzw.Compress("abababababab") == bytesOf("00c388114870a0c180"), "a repeating text")
		test.True(Lzw.Compress("a") == bytesOf("00c30404"), "a single byte")
	end,

	["a stream that names what it never described reads as nothing"] = function(test: Cases.Test)
		const clear, stop, a = 256, 257, string.byte("a")

		test.Equal(Lzw.Decompress(streamOf({ clear, a, a, stop })), "aa", "an honest one is read")
		test.Equal(Lzw.Decompress(streamOf({ clear, 300, stop })), "", "at the start")
		test.Equal(Lzw.Decompress(streamOf({ clear, a, 300, stop })), "", "after a code")
		test.Equal(Lzw.Decompress(streamOf({ clear, a, clear, 300, 300 })), "", "after a reset")
	end,

	["a small stream never grows past an honest size"] = function(test: Cases.Test)
		const most = string.rep("a", Lzw.MostBytes)

		test.True(#Lzw.Decompress(Lzw.Compress(most)) == #most, "the largest is read")
		test.Equal(Lzw.Decompress(Lzw.Compress(most .. "a")), "", "one byte more is not")
	end,

	["a stream damaged anywhere never raises"] = function(test: Cases.Test)
		const packed = Lzw.Compress(string.rep("some words that repeat, some that do not 12345 ", 20))
		local survived = 0

		for at = 1, #packed do
			for _, byte in { 0, 127, 255 } do
				const damaged = string.sub(packed, 1, at - 1) .. string.char(byte) .. string.sub(packed, at + 1)

				if pcall(Lzw.Decompress, damaged) and pcall(Lzw.Decompress, string.sub(damaged, 1, at)) then
					survived += 1
				end
			end
		end

		test.Equal(survived, #packed * 3, "every one was read or refused")
	end,
}
