-- // VARIABLES // --
-- | Modules | --
const Cases = require("@game/ReplicatedStorage/TwillTests/Cases")
const Gate = require("@game/ReplicatedStorage/Twill/Admin/Gate")
const Twill = require("@game/ServerScriptService/Twill")
const Values = require("@game/ReplicatedStorage/Twill/Admin/Values")

const Arguments = Twill.Admin.Arguments
const BigNumber = Twill.BigNumber
const Console = Twill.Admin.Console

-- // FUNCTIONS // --
--[[
	Makes the context of a command that writes its lines down.

	@return any -- The context
	@return { string } -- The lines
]]
const function newContext(): (any, { string })
	const lines: { string } = {}

	return {
		Executor = { Name = "Someone", UserId = 5 },
		Reply = function(_, message: string)
			table.insert(lines, message)
		end,
	},
		lines
end

--[[
	Makes a table with so many fields.

	@param count number -- How many
	@return { [string]: number } -- The table
]]
const function newFields(count: number): { [string]: number }
	const fields: { [string]: number } = {}

	for index = 1, count do
		fields[`Field{index}`] = index
	end

	return fields
end

-- // INITIALIZATION // --
return {
	["what is typed is read as what it means"] = function(test: Cases.Test)
		const huge = "123456789012345678901234567890"

		for text, value in
			{
				["500"] = 500,
				["-1.5"] = -1.5,
				["true"] = true,
				["gold"] = "gold",
				['"500"'] = "500",
				["9007199254740992"] = 9007199254740992,
				['{"A":[1,2]}'] = { A = { 1, 2 } },
				["null"] = "null",
			} :: { [string]: any }
		do
			test.Equal(Values.Read(text), value, text)
		end

		for text, digits in
			{
				["big:500"] = "500",
				[huge] = huge,
				["9007199254740993"] = "9007199254740993",
				["-99999999999999999999999"] = "-99999999999999999999999",
			}
		do
			const value = Values.Read(text)
			test.True(BigNumber.Is(value) and BigNumber.ToString(value) == digits, `{text} is a big number`)
		end

		for _, text in { "", "big:gold", "big:", "big:1.5" } do
			const value, problem = Values.Read(text)
			test.True(value == nil and problem, `'{text}' is no value`)
		end
	end,

	["a length of time is read whole, or not at all"] = function(test: Cases.Test)
		for text, seconds in
			{ ["30s"] = 30, ["1h30m"] = 5400, ["7D"] = 604800, ["1mo"] = 2629744, perm = -1, Permanent = -1 } :: { [string]: number }
		do
			test.Equal(Values.ReadSeconds(text), seconds, text)
		end

		for _, text in { "", "5", "h", "5x", "1h 30m", "0s", "-5m", "5h!" } do
			test.Equal(Values.ReadSeconds(text), nil, `'{text}' is none`)
		end
	end,

	["a command needs the highest rank that any of its names has"] = function(test: Cases.Test)
		const rules = { MinimumRank = 50, Commands = { ban = 90, b = 95, greet = 10 }, Own = {} }
		test.Equal(Gate.RankFor(rules, "Ban", nil), 90, "its name, however it is written")
		test.Equal(Gate.RankFor(rules, "ban", { "B" }), 95, "or another name, when that is higher")
		test.Equal(Gate.RankFor(rules, "moderation", { "ban" }), 90, "also when only that has one")
		test.Equal(Gate.RankFor(rules, "greet", { "hello" }), 10, "it can be lower than the usual one")
		test.Equal(Gate.RankFor(rules, "other", {}), 50, "which all others need")
	end,

	["the first argument decides what follows"] = function(test: Cases.Test)
		const amount, reason = { Name = "amount" }, { Name = "reason" }
		const following = Arguments.Following({ give = { amount, reason }, clear = {} })
		local first: any = nil
		const context = {
			GetArgument = function(_, place: number): any
				test.Equal(place, 1, "it asks for the first one")
				return first
			end,
		}

		const function choose(text: string)
			first = {
				RawValue = text,
				GetValue = function(): any
					return if text == "nonsense" then nil else text
				end,
			}
		end

		test.Equal(following(1)(context), nil, "nothing before it is there")
		choose("give")
		test.True(following(1)(context) == amount and following(2)(context) == reason, "what give takes")
		test.Equal(following(3)(context), nil, "and no more")

		for _, text in { "clear", "nonsense", "" } do
			choose(text)
			test.Equal(following(1)(context), nil, `'{text}' takes nothing`)
		end

		test.Raises(function()
			Arguments.Following(5 :: any)
		end, "Arguments.Following expects")
	end,

	["a value is shown as it can be typed again"] = function(test: Cases.Test)
		for _, value in { 5, "a b", 'say "hi"', true, "line\nbreak" } :: { any } do
			test.Equal(Values.Read(Console.Readable(value)), value, Console.Readable(value))
		end

		const big = BigNumber.new("1750")
		test.Equal(Console.Readable(big), "big:1750", "a big number is not shortened")
		test.True(BigNumber.Equals(Values.Read("big:1750"), big), "and comes back")
	end,

	["a small value is shown in rows, a larger one as JSON, and a huge one not at all"] = function(test: Cases.Test)
		const context, lines = newContext()
		Console.Value(context, newFields(5))
		test.Equal(#lines, 5, "a row for each part")
		table.clear(lines)
		Console.Value(context, newFields(60))
		test.True(#lines == 62 and string.find(lines[1], "{", 1, true) and string.find(lines[62], "}", 1, true), "JSON")
		table.clear(lines)
		Console.Value(context, newFields(500))
		test.Equal(#lines, 1, "only that it is too much")
		table.clear(lines)
		Console.Value(context, { List = { 1, 2 }, Empty = {}, Big = BigNumber.new("5") }, "Stats")
		test.Equal(#lines, 4, "a table inside is looked into")

		for index, part in { "Stats.Big", "Stats.Empty", "Stats.List.1", "Stats.List.2" } do
			test.True(string.find(lines[index], part, 1, true), `{part} has its path`)
		end

		table.clear(lines)
		Console.Value(context, 5)
		test.True(#lines == 1 and string.find(lines[1], "5", 1, true), "a value alone")
	end,

	["a label and a value never run into each other, and are shown as they are"] = function(test: Cases.Test)
		const context, lines = newContext()
		Console.Field(context, "a label that is long", "<b>&")
		test.True(string.find(lines[1], "a label that is long </font>&lt;b&gt;&amp;", 1, true), lines[1])
		Console.Field(context, "short", "x")
		test.True(string.find(lines[2], "short    </font>x", 1, true), lines[2])
	end,

	["a command of the server answers with its summary, and writes no lines"] = function(test: Cases.Test)
		const context, lines = newContext()
		test.Equal(Console.Finish(context, "done"), "", "a person has read the lines")
		test.Equal(Console.Refuse(context, "no"), "", "also of a refusal")
		test.Equal(lines, { "no" }, "which is a line")
		const server: any = {}
		Console.Line(server, "line", Console.Done)
		Console.Field(server, "label", "value")
		test.Equal(Console.Finish(server, "done"), "done", "the server has not")
		test.Equal(Console.Refuse(server, "no"), "no", "so it is told")
	end,
}
