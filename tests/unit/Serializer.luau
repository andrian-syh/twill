-- // VARIABLES // --
-- | Modules | --
const Cases = require("../harness/Cases")
const Serializer = require("../../src/shared/Compress/Serializer")

-- // FUNCTIONS // --
--[[
	Writes a value and returns its bytes as hexadecimal digits.

	@param value any -- The value
	@return string -- Two digits for each byte
]]
const function digitsOf(value: any): string
	return (
		string.gsub(Serializer.Encode(value), ".", function(byte: string)
			return string.format("%02x", string.byte(byte))
		end)
	)
end

-- // INITIALIZATION // --
return {
	["plain values come back as they were"] = function(test: Cases.Test)
		const values: { any } = {
			true,
			false,
			0,
			31,
			32,
			-1234,
			2147483647,
			-2147483648,
			2147483648,
			-2147483649,
			3.14159265358979,
			1e-300,
			math.huge,
			"",
			"a\0b",
			string.rep("long", 5000),
			{},
			{ 1, 2, 3 },
			{ Coins = 5, Name = "Ayu" },
			{ [1] = 1, [2] = 2, Name = "mixed" },
			{ [1] = "a", [5] = "gap" },
			{ [true] = false, [0.5] = "half" },
			{ "same", "same", { "same" } },
			{ A = { B = { C = { 1, 2, { D = true } } } } },
		}

		for index, value in values do
			test.Equal(Serializer.Decode(Serializer.Encode(value)), value, `value {index}`)
		end

		test.Equal(Serializer.Decode(Serializer.Encode(nil)), nil, "nothing")

		const back = Serializer.Decode(Serializer.Encode(0 / 0))
		test.True(back ~= back, "NaN stays NaN")
	end,

	["a list with a gap keeps the names beside it"] = function(test: Cases.Test)
		const mixed: any = { 1, nil, 3 }
		mixed.Name = "x"
		const back = Serializer.Decode(Serializer.Encode(mixed))
		test.Equal(back, mixed, "every key is there")
	end,

	["the bytes of stored text never change"] = function(test: Cases.Test)
		const expected: { { any } } = {
			{ 0, "40" },
			{ 31, "5f" },
			{ 32, "0320" },
			{ -1, "0401" },
			{ -1234, "04d209" },
			{ 2147483647, "03ffffffff07" },
			{ -2147483648, "048080808008" },
			{ 2147483648, "05000000000000e041" },
			{ 3.5, "050000000000000c40" },
			{ "a\0b", "0603610062" },
			{ { "same", "same" }, "2102060473616d652001" },
			{ { Coins = 5 }, "070605436f696e734508" },
			{ {}, "0708" },
			{ { { 1 }, { true, false } }, "210221014121020201" },
		}

		for _, pair in expected do
			test.Equal(digitsOf(pair[1]), pair[2], `for {tostring(pair[1])}`)
		end
	end,

	["a table that contains itself, or goes too deep, loses only that branch"] = function(test: Cases.Test)
		const loop: any = { Name = "loop" }
		loop.Again = loop
		test.Equal(Serializer.Decode(Serializer.Encode(loop)), { Name = "loop" }, "the loop is left out")

		const shared = { 1 }
		test.Equal(
			Serializer.Decode(Serializer.Encode({ shared, shared })),
			{ { 1 }, { 1 } },
			"one table twice is no loop"
		)

		local deep: any = {}

		for _ = 1, 200 do
			deep = { deep }
		end

		test.True(Serializer.Decode(Serializer.Encode(deep)), "the rest of a deep one is read")
	end,

	["a damaged stream reads as nothing"] = function(test: Cases.Test)
		const damaged = {
			"",
			string.char(200, 1, 2),
			string.char(6, 255, 255, 255, 255, 15),
			string.char(3, 255, 255, 255, 255, 255, 255),
			string.char(7),
			string.char(7, 6, 3, 65),
			string.char(7, 6, 1, 65),
			string.char(33, 0x80, 0x89, 122),
			string.char(33, 3, 65),
			string.char(32, 9),
			string.char(64, 64),
			string.char(33, 2, 32, 9, 65),
			string.rep(string.char(7), 200),
			string.rep(string.char(33, 1), 200) .. string.char(64),
		}

		for index, bytes in damaged do
			test.Equal(Serializer.Decode(bytes), nil, `stream {index}`)
		end
	end,

	["a claim the stream cannot hold costs no memory"] = function(test: Cases.Test)
		const before = gcinfo()

		for _ = 1, 20 do
			Serializer.Decode(string.char(33, 0x80, 0x89, 122))
		end

		test.True(gcinfo() - before < 5000, `{gcinfo() - before} KB were taken for five bytes each`)
	end,

	["a stream cut short or changed anywhere never raises, and a cut is never read"] = function(test: Cases.Test)
		const bytes = Serializer.Encode({ Name = "Ayu", Bag = { 1, 500, -3, 2.5, "Ayu" }, Flags = { true, false } })

		for length = 0, #bytes - 1 do
			test.Equal(Serializer.Decode(string.sub(bytes, 1, length)), nil, `cut at {length}`)
		end

		for at = 1, #bytes do
			for byte = 0, 255, 5 do
				test.True(
					pcall(
						Serializer.Decode,
						string.sub(bytes, 1, at - 1) .. string.char(byte) .. string.sub(bytes, at + 1)
					),
					`byte {byte} at {at}`
				)
			end
		end
	end,
}
