-- // VARIABLES // --
-- | Modules | --
const Cases = require("../harness/Cases")
const Serialize = require("../../src/shared/Serialize")

-- // INITIALIZATION // --
return {
	["what storage keeps has no fault"] = function(test: Cases.Test)
		const shared = { Coins = 1 }
		const fine: { any } = {
			5,
			"text",
			"a\0b",
			true,
			{},
			{ 1, 2, 3 },
			{ Coins = 1, Name = "Ayu" },
			{ Stats = { Wins = 1 }, Bag = { "a", { Id = "b" } } },
			{ A = shared, B = shared },
		}

		for index, value in fine do
			const path, reason = Serialize.FindUnstorable(value)
			test.Equal(path, nil, `{index} is fine, got {reason}`)
		end

		test.Equal(Serialize.FindUnstorable(nil), nil, "nothing is fine")
	end,

	["what storage loses is found, with where and why"] = function(test: Cases.Test)
		const loop: any = {}
		loop.Again = loop

		const faults: { { any } } = {
			{ { Bad = 0 / 0 }, "Bad", "not a finite number" },
			{ { Bad = -math.huge }, "Bad", "not a finite number" },
			{ { Bad = "a\255b" }, "Bad", "text that is not valid UTF-8" },
			{ { Bad = print }, "Bad", "function" },
			{ { A = { B = { print } } }, "A.B.1", "function" },
			{ { Bag = { [1] = 1, [2] = 2, Name = "x" } }, "Bag", "both named and numbered keys" },
			{ { Bag = { [1] = "a", [3] = "b" } }, "Bag", "gaps in its numbering" },
			{ { Bag = { [true] = "x" } }, "Bag", "a boolean key" },
			{ { Bag = { [0] = "x" } }, "Bag", "an index that is not a whole number from one" },
			{ { Bag = { [1.5] = "x" } }, "Bag", "an index that is not a whole number from one" },
			{ { Bag = { [math.huge] = "x" } }, "Bag", "an index that is not a whole number from one" },
			{ { Bag = { ["a\255b"] = 1 } }, "Bag", "a key that is not valid UTF-8" },
			{ { Bag = loop }, "Bag.Again", "a table that contains itself" },
		}

		for _, fault in faults do
			const path, reason = Serialize.FindUnstorable(fault[1])
			test.Equal(path, fault[2], `where, for {fault[3]}`)
			test.Equal(reason, fault[3], "why")
		end

		test.Equal(Serialize.FindUnstorable(0 / 0, "Coins"), "Coins", "the path starts where it is told")
	end,

	["plain data goes through as a copy"] = function(test: Cases.Test)
		const value = { Name = "Ayu", Bag = { 1, 2 } }
		const encoded = Serialize.Encode(value)
		const decoded = Serialize.Decode(encoded)

		test.Equal(encoded, value, "encoding changes nothing")
		test.Equal(decoded, value, "decoding changes nothing")
		encoded.Bag[1] = 9
		test.Equal(value.Bag[1], 1, "the copy is its own")
		test.Equal(Serialize.Decode(5), 5, "a value that is no table stays")
	end,

	["a table that contains itself is refused instead of overflowing"] = function(test: Cases.Test)
		const loop: any = {}
		loop.Again = loop
		test.Raises(function()
			Serialize.Encode({ Bag = loop })
		end, "Serialize.Encode was given a table that contains itself")
	end,

	["a marker of a type nobody knows stays as it is"] = function(test: Cases.Test)
		const unknown = { __twillType = "Vector9", V = { 1 } }
		test.Equal(Serialize.Decode(unknown), unknown, "nothing is lost")
	end,
}
