-- // VARIABLES // --
-- | Modules | --
const Cases = require("../harness/Cases")
const Delta = require("../../src/shared/Replication/Delta")

-- | Configuration | --
const KEYS = { "a", "b", "c", 1, 2, 3, "removed", true }
const SCALARS = { 0, 1, "x", "", true, false, "removed" }

-- // FUNCTIONS // --
--[[
	Makes numbers that look random and are the same in every run.

	@param seed number -- Where to start
	@return (most: number) -> number -- Gives a whole number from one to the most
]]
const function newDice(seed: number): (most: number) -> number
	local state = seed

	return function(most: number): number
		state = (state * 1103515245 + 12345) % 2147483648

		return state // 65536 % most + 1
	end
end

--[[
	Changes a table in a few places.

	@param held { [any]: any } -- The table
	@param dice (most: number) -> number -- The numbers
	@param depth number -- How many tables are around it
]]
local function shake(held: { [any]: any }, dice: (most: number) -> number, depth: number)
	for _ = 1, dice(4) do
		const key = KEYS[dice(#KEYS)]
		const act = dice(5)

		if act == 1 then
			held[key] = nil
		elseif act <= 3 or depth >= 4 then
			held[key] = SCALARS[dice(#SCALARS)]
		else
			if type(held[key]) ~= "table" then
				held[key] = {}
			end

			shake(held[key], dice, depth + 1)
		end
	end
end

-- // INITIALIZATION // --
return {
	["a change turns the old table into the new one, whatever happened"] = function(test: Cases.Test)
		const dice = newDice(11)
		const truth: { [any]: any } = {}
		const mirror: { [any]: any } = {}

		for step = 1, 2000 do
			const before = Delta.Copy(truth)
			shake(truth, dice, 1)
			const fresh, removed = Delta.Diff(before, truth)
			Delta.Apply(mirror, Delta.Copy(fresh), Delta.Copy(removed))
			test.Equal(mirror, truth, `step {step}`)
			const again, gone = Delta.Diff(before, before)
			test.True(again == nil and #gone == 0, "a table did not change from itself")
		end
	end,

	["only what changed is in the change"] = function(test: Cases.Test)
		const old = { Coins = 5, Stats = { Wins = 1, Losses = 2 }, List = { 1, 2, 3 }, Same = { 1 } }
		const new = { Coins = 5, Stats = { Wins = 2 }, List = { 1, 9 }, Same = { 1 }, Fresh = { A = {} } }
		const fresh, removed = Delta.Diff(old, new)
		test.Equal(fresh, { Stats = { Wins = 2 }, List = { [2] = 9 }, Fresh = { A = {} } }, "what is new")
		test.Equal(#removed, 2, "what is gone")
		test.True(Delta.Touches(nil, removed, { "Stats", "Losses" }), "a named field")
		test.True(Delta.Touches(nil, removed, { "List", "3" }), "a numbered one")
		const nan = 0 / 0
		test.Equal((Delta.Diff({ A = nan }, { A = nan })), nil, "NaN does not change by itself")
	end,

	["a change is a copy, and never shares a table"] = function(test: Cases.Test)
		const new = { Inner = { Deep = { 1 } } }
		const fresh: any = Delta.Diff({}, new)
		new.Inner.Deep[1] = 99
		test.Equal(fresh, { Inner = { Deep = { 1 } } }, "it keeps what it was")
	end,

	["a table that contains itself is refused, and does not hang"] = function(test: Cases.Test)
		const loop: any = {}
		loop.Loop = loop
		test.Raises(function()
			Delta.Copy(loop)
		end, "contains itself")
		test.Raises(function()
			Delta.Diff({}, { Inner = loop })
		end, "contains itself")
	end,

	["a path finds named and numbered entries"] = function(test: Cases.Test)
		const value = { List = { "a", { Name = "b" } }, ["5"] = "text", [5] = "number", [-1] = "minus", inf = 1 }
		const cases: { [string]: any } = {
			["List.1"] = "a",
			["List.2.Name"] = "b",
			["5"] = "text",
			["-1"] = "minus",
			["inf"] = 1,
		}

		for path, expected in cases do
			test.Equal(Delta.Resolve(value, Delta.Steps(path) :: any), expected, path)
		end

		for _, path in { "List.9", "List.1.Deeper", "Nothing.At.All", "nan", "1e3" } do
			test.Equal(Delta.Resolve(value, Delta.Steps(path) :: any), nil, path)
		end

		for _, wrong in { "", ".", "a.", ".a", "a..b", 5, {} } :: { any } do
			test.Equal(Delta.Steps(wrong), nil, `'{tostring(wrong)}' is no path`)
		end
	end,

	["a write makes the tables on the way, or changes nothing"] = function(test: Cases.Test)
		const held: any = { Coins = 5, List = { "a" } }
		test.True(Delta.Write(held, { "Stats", "Best", "Wins" }, 2), "it makes them")
		test.True(Delta.Write(held, { "List", "2" }, "b"), "a number adds to a list")
		test.Equal(held, { Coins = 5, List = { "a", "b" }, Stats = { Best = { Wins = 2 } } }, "in place")
		test.True(not Delta.Write(held, { "Fresh", "Deep" }, nil) == false, "clearing what is not there is fine")
		test.True(not Delta.Write(held, { "Coins", "Deep" }, 1), "a number cannot be entered")
		test.True(not Delta.Write(held, { "Stats", "Best", "Wins", "Deep", "Deeper" }, 1), "also further in")
		test.Equal(held, { Coins = 5, List = { "a", "b" }, Stats = { Best = { Wins = 2 } } }, "nothing is left behind")
		Delta.Write(held, { "Stats", "nan" }, 1)
		test.Equal(held.Stats.nan, 1, "a word that reads as a number stays a word")
	end,

	["a path is touched by what happens at it, above it, and below it"] = function(test: Cases.Test)
		const fresh = { Stats = { Wins = 2 }, Whole = 5 }
		const removed = { { "Gone", "Here" } }
		const cases: { [string]: boolean } = {
			["Stats"] = true,
			["Stats.Wins"] = true,
			["Stats.Losses"] = false,
			["Whole"] = true,
			["Gone"] = true,
			["Gone.Here"] = true,
			["Gone.Here.Below"] = true,
			["Gone.Other"] = false,
			["Other"] = false,
		}

		for path, expected in cases do
			test.Equal(Delta.Touches(fresh, removed, Delta.Steps(path) :: any), expected, path)
		end

		test.True(Delta.Touches({ Stats = 5 }, {}, { "Stats", "Wins" }), "a table that became a number")
	end,
}
