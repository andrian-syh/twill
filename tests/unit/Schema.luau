-- // VARIABLES // --
-- | Modules | --
const Cases = require("../harness/Cases")
const Schema = require("../../src/shared/Schema")

-- | Configuration | --
const NAN = 0 / 0
const PROFILE = {
	"object",
	{
		Name = { "string", 1, 5 },
		Items = { "array", { "object", { Count = { "integer", 0 } } } },
		Note = { "optional", "string" },
	},
}

-- // INITIALIZATION // --
return {
	["values that satisfy their rule pass without a reason"] = function(test: Cases.Test)
		const passing: { { any } } = {
			{ "text", "string" },
			{ "", "string" },
			{ 7, "integer" },
			{ -7, "integer" },
			{ 1.5, "number" },
			{ 0, { "number", 0, 10 } },
			{ 10, { "number", 0, 10 } },
			{ 10 ^ 9, { "number", 0 } },
			{ "abc", { "string", 1, 3 } },
			{ "blue", { "enum", "red", "blue" } },
			{ true, "boolean" },
			{ print, "function" },
			{ {}, "table" },
			{ {}, { "array", "number" } },
			{ { 1, 2 }, { "array", "number" } },
			{ { Name = "Ayu", Items = { { Count = 1 } }, Extra = true }, PROFILE },
		}

		for _, pair in passing do
			const isFine, reason = Schema.Check(pair[1], pair[2])
			test.True(isFine, `{tostring(pair[1])} passes, got: {reason}`)
			test.Equal(reason, nil, "there is no reason")
			test.True(Schema.Validate(pair[1], pair[2]), "Validate agrees")
		end

		test.True(Schema.Validate(nil, { "optional", "number" }), "nothing passes an optional rule")
		test.True(Schema.Validate(nil, "nil"), "nothing is of kind nil")
	end,

	["values that do not satisfy their rule fail with where and why"] = function(test: Cases.Test)
		const gapped: any = { 1, nil, 3 }
		gapped.Extra = 1
		const failing: { { any } } = {
			{ 5, "string", "value should be a string" },
			{ 7.5, "integer", "whole number" },
			{ NAN, "number", "real number" },
			{ NAN, { "number", 0, 10 }, "real number" },
			{ math.huge, "integer", "real whole number" },
			{ -math.huge, "number", "real number" },
			{ -1, { "number", 0, 10 }, "below" },
			{ 11, { "number", 0, 10 }, "above" },
			{ "", { "string", 1 }, "too short" },
			{ "abcd", { "string", 1, 3 }, "too long" },
			{ "green", { "enum", "red", "blue" }, "allowed values" },
			{ "x", { "optional", "number" }, "should be a number" },
			{ { a = 1 }, { "array", "number" }, "should be an array" },
			{ { [1] = 1, a = 2 }, { "array", "number" }, "should be an array" },
			{ { [1] = 1, [3] = 1 }, { "array", "number" }, "should be an array" },
			{ gapped, { "array", { "optional", "number" } }, "should be an array" },
			{ { 1, "x" }, { "array", "number" }, "value[2] should be a number" },
			{ 5, PROFILE, "should be a table" },
			{ { Name = "Ayu" }, PROFILE, "value.Items should be an array" },
			{ { Name = "Ayu", Items = { { Count = 0.5 } } }, PROFILE, "value.Items[1].Count" },
		}

		for _, entry in failing do
			const isFine, reason = Schema.Check(entry[1], entry[2])
			test.Equal(isFine, false, `{tostring(entry[1])} fails`)
			test.True(string.find(reason or "", entry[3], 1, true), `the reason holds '{entry[3]}', got: {reason}`)
			test.True(not Schema.Validate(entry[1], entry[2]), "Validate agrees")
		end
	end,

	["a rule that makes no sense fails every value, and never raises"] = function(test: Cases.Test)
		const rules: { any } = {
			42,
			{},
			{ 5 },
			{ "object" },
			{ "object", "string" },
			{ "array" },
			{ "number", "low" },
			{ "number", 0, {} },
			{ "number", NAN },
			{ "number", 0, NAN },
			{ "string", 0, NAN },
			{ "optional" },
			"nubmer",
		}

		for index, rule in rules do
			for _, value in { 1, "x", { 1 } } :: { any } do
				test.Equal(Schema.Check(value, rule), false, `rule {index} fails {tostring(value)}`)
			end
		end

		test.Equal(Schema.Check(1, nil :: any), false, "no rule at all fails")
	end,

	["a rule that holds itself ends, however deep the value goes"] = function(test: Cases.Test)
		const rule: any = { "array" }
		const value: any = {}
		rule[2] = rule
		value[1] = value

		const isFine, reason = Schema.Check(value, rule)
		test.Equal(isFine, false, "it fails")
		test.True(string.find(reason or "", "too deep", 1, true), `it says why: {reason}`)
		test.True(#(reason or "") < 1000, "the reason stays readable")
	end,

	["a value that raises when it is read fails instead"] = function(test: Cases.Test)
		const trap = setmetatable({}, {
			__index = function()
				error("deliberate")
			end,
		})

		const isFine, reason = Schema.Check(trap, { "object", { Coins = "number" } })
		test.Equal(isFine, false, "it fails")
		test.Equal(type(reason), "string", "with a reason")
		test.Equal(Schema.Validate(trap, { "object", { Coins = "number" } }), false, "Validate agrees")
	end,
}
