-- // VARIABLES // --
-- | Modules | --
const Cases = require("../harness/Cases")
const Chance = require("../../src/shared/Chance")

-- // FUNCTIONS // --
--[[
	Makes a source that answers from a list, and then starts over.

	@param values { number } -- What it answers
	@return Chance.Source -- The source
]]
const function sourceOf(values: { number }): Chance.Source
	local index = 0

	return {
		NextNumber = function(): number
			index = index % #values + 1
			return values[index]
		end,
	}
end

--[[
	Makes a source that goes evenly through the range from zero to one.

	@param steps number -- In how many steps
	@return Chance.Source -- The source
]]
const function evenly(steps: number): Chance.Source
	const values: { number } = {}

	for step = 1, steps do
		values[step] = (step - 0.5) / steps
	end

	return sourceOf(values)
end

-- // INITIALIZATION // --
return {
	["entries are held, replaced, removed, and cleared"] = function(test: Cases.Test)
		const chance = Chance.new(evenly(1)) :: Chance.Chance<string>

		test.True(chance:IsEmpty() and chance:Next() == nil, "an empty one draws nothing")
		chance:AddItem("common", 75)
		chance:AddItem("rare", 25)
		test.Equal(chance:GetTotalWeight(), 100, "weights add up")
		test.Equal(chance:GetProbability("common"), 0.75, "a weight becomes a share")
		test.True(chance:Contains("rare") and not chance:Contains("mythic"), "it knows what it holds")
		test.Equal(chance:GetWeight("mythic"), nil, "a stranger has no weight")
		test.Equal(chance:GetProbability("mythic"), nil, "a stranger has no odds")

		chance:AddItem("common", 25)
		test.Equal(chance:GetTotalWeight(), 50, "adding again replaces")
		chance:RemoveItem("common")
		chance:RemoveItem("mythic")
		test.Equal(chance:GetWeights(), { rare = 25 }, "only the other is left")
		chance:Clear()
		test.True(chance:IsEmpty() and chance:GetTotalWeight() == 0, "clearing leaves nothing")
	end,

	["entries come up as often as their share"] = function(test: Cases.Test)
		const chance = Chance.new(evenly(1000)) :: Chance.Chance<string>
		const drawn: { [any]: number } = {}

		chance:AddItem("never", 0)
		chance:AddItem("half", 5)
		chance:AddItem("most", 4)
		chance:AddItem("rare", 1)

		for _ = 1, 1000 do
			const item = chance:Next() :: string
			drawn[item] = (drawn[item] or 0) + 1
		end

		test.Equal(drawn, { half = 500, most = 400, rare = 100 }, "exactly, over an even source")
	end,

	["the ends of the range draw an entry that has a weight"] = function(test: Cases.Test)
		const chance = Chance.new(sourceOf({ 0, 1, 5 })) :: Chance.Chance<string>
		chance:AddItem("never", 0)
		chance:AddItem("a", 1)
		chance:AddItem("b", 1)
		chance:AddItem("neither", 0)

		test.Equal(chance:Next(), "a", "at zero")
		test.Equal(chance:Next(), "b", "at one")
		test.Equal(chance:Next(), "b", "past the end")
	end,

	["the same numbers draw the same entries, in the order they were added"] = function(test: Cases.Test)
		const items: { any } = {}

		for index = 1, 50 do
			items[index] = {}
		end

		const function draw(): { any }
			const chance = Chance.new(evenly(17)) :: Chance.Chance<any>
			const drawn: { any } = {}

			for index, item in items do
				chance:AddItem(item, index)
			end

			chance:AddItem(items[1], 40)

			for index = 1, 17 do
				drawn[index] = table.find(items, chance:Next())
			end

			return drawn
		end

		const first = draw()
		test.Equal(draw(), first, "a replay lands the same")
		test.Equal(first[1], 1, "a replaced entry kept its place")

		for index = 2, #first do
			test.True(first[index] >= first[index - 1], "later numbers land on later entries")
		end
	end,

	["luck moves an entry by its exponent"] = function(test: Cases.Test)
		const chance = Chance.new(evenly(1)) :: Chance.Chance<string>
		chance:AddItem("plain", 100)
		chance:AddItem("lucky", 10, 1)
		chance:AddItem("unlucky", 10, -1)

		test.Equal(chance:GetWeights(3), { plain = 100, lucky = 40, unlucky = 2.5 }, "at a luck of three")
		test.Equal(chance:GetWeights(), { plain = 100, lucky = 10, unlucky = 10 }, "without luck")
		test.Equal(chance:GetTotalWeight(3), 142.5, "the total follows the luck")
		test.Equal(chance:GetTotalWeight(), 120, "and goes back")

		local share = 0

		for item, probability in chance:GetProbabilities(3) do
			share += probability
			test.Equal(chance:GetProbability(item, 3), probability, `both ways agree on {item}`)
		end

		test.True(math.abs(share - 1) < 1e-9, "the odds add up to one")
	end,

	["entries worth nothing draw nothing and have no odds"] = function(test: Cases.Test)
		const chance = Chance.new(evenly(1)) :: Chance.Chance<string>
		chance:AddItem("a", 0)

		test.Equal(chance:Next(), nil, "nothing is drawn")
		test.Equal(chance:GetProbability("a"), 0, "no chance")
		test.Equal(chance:GetProbabilities(), {}, "no odds to list")
	end,

	["what would break the odds is refused"] = function(test: Cases.Test)
		const chance: any = Chance.new(evenly(1))

		for _, weight in { -1, math.huge, 0 / 0, "10" } :: { any } do
			test.Raises(function()
				chance:AddItem("bad", weight)
			end, "Chance expects a weight")
		end

		for _, exponent in { math.huge, 0 / 0, "1" } :: { any } do
			test.Raises(function()
				chance:AddItem("bad", 1, exponent)
			end, "Chance expects a luck exponent")
		end

		for _, item in { 0 / 0 } :: { any } do
			test.Raises(function()
				chance:AddItem(item, 1)
			end, "Chance expects an item")
		end

		test.Raises(function()
			chance:AddItem(nil, 1)
		end, "Chance expects an item")
		test.True(chance:IsEmpty(), "nothing refused is held")
		chance:AddItem("fine", 0, 0)

		for _, luck in { -1, -2, 0 / 0, math.huge, "1" } :: { any } do
			for _, method in { "Next", "GetTotalWeight", "GetWeights", "GetProbabilities" } do
				test.Raises(function()
					chance[method](chance, luck)
				end, "Chance expects a luck factor above -1")
			end
		end

		chance:AddItem("a", 1e308)
		chance:AddItem("b", 1e308)
		test.Raises(function()
			chance:Next()
		end, "weights this large")

		for _, source in { 5, {} } :: { any } do
			test.Raises(function()
				Chance.new(source)
			end, "Chance.new expects")
		end
	end,

	["an entry without weight never breaks the others, whatever its luck"] = function(test: Cases.Test)
		const chance = Chance.new(evenly(1)) :: Chance.Chance<string>
		chance:AddItem("off", 0, 1e6)
		chance:AddItem("on", 1)

		test.Equal(chance:GetWeight("off", 9), 0, "it weighs nothing")
		test.Equal(chance:Next(9), "on", "the other is drawn")
	end,
}
