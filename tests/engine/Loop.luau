-- // VARIABLES // --
-- | Modules | --
const Cases = require("@game/ReplicatedStorage/TwillTests/Cases")
const Twill = require("@game/ServerScriptService/Twill")

const Bag = Twill.Bag
const Loop = Twill.Loop

-- // INITIALIZATION // --
return {
	["a repeating loop reports the time that passed, until its handle or bag ends it"] = function(test: Cases.Test)
		const bag = Bag.new()
		const elapsed: { number } = {}
		local others = 0

		const handle = Loop.Every(0.05, function(seconds: number)
			table.insert(elapsed, seconds)
		end)
		Loop.Every(0.05, function()
			others += 1
		end, bag)

		test.Eventually(function()
			return #elapsed >= 2 and others >= 2
		end, "both ran twice")

		for _, seconds in elapsed do
			test.True(seconds >= 0.05, `{seconds} seconds is no less than the interval`)
		end

		handle:Destroy()
		bag:Destroy()
		const ran, ranOthers = #elapsed, others
		task.wait(0.15)
		test.Equal(#elapsed, ran, "the handle ended one")
		test.Equal(others, ranOthers, "the bag ended the other")
	end,

	["a staggered walk visits every entry in turn, a few each frame"] = function(test: Cases.Test)
		const bag = Bag.new()
		const visited: { string } = {}
		test.Finally(function()
			bag:Destroy()
		end)

		Loop.Stagger({ "a", "b", "c" }, 2, function(item: string, index: number)
			table.insert(visited, `{item}{index}`)
		end, bag)
		test.Eventually(function()
			return #visited >= 6
		end, "it went around twice")
		test.Equal(table.concat(visited, ",", 1, 6), "a1,b2,c3,a1,b2,c3", "in order, without a gap")
	end,

	["a staggered walk stops the moment it is ended, and never visits nothing"] = function(test: Cases.Test)
		local visits = 0
		local handle: any = nil
		handle = Loop.Stagger({ 1, 2, 3, 4 }, 4, function()
			visits += 1
			handle:Destroy()
		end)
		test.Eventually(function()
			return visits > 0
		end, "it started")
		task.wait(0.05)
		test.Equal(visits, 1, "the rest of that frame was skipped")

		const shrinking = { 1, 2, 3, 4 }
		local wasNothing = false
		const walk = Loop.Stagger(shrinking, 4, function(item: number)
			wasNothing = wasNothing or item == nil
			table.remove(shrinking)
		end)
		test.Eventually(function()
			return #shrinking == 0
		end, "the list ran empty")
		walk:Destroy()
		test.True(not wasNothing, "every visit had an entry")
	end,

	["a destroyed bag starts no loop"] = function(test: Cases.Test)
		const bag = Bag.new()
		local calls = 0

		const function count()
			calls += 1
		end

		bag:Destroy()
		test.Raises(function()
			Loop.Every(0.01, count, bag)
		end, "destroyed")
		test.Raises(function()
			Loop.Stagger({ 1 }, 1, count, bag)
		end, "destroyed")
		task.wait(0.1)
		test.Equal(calls, 0, "nothing runs on")
	end,

	["a callback that has begun is never cut off by its handle"] = function(test: Cases.Test)
		local hasBegun = false
		local hasFinished = false
		const handle = Loop.After(0, function()
			hasBegun = true
			task.wait(0.05)
			hasFinished = true
		end)

		test.Eventually(function()
			return hasBegun
		end, "it began")
		handle:Destroy()
		test.Eventually(function()
			return hasFinished
		end, "it finished")
	end,
}
