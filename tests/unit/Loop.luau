-- // VARIABLES // --
-- | Modules | --
const Bag = require("../../src/shared/Bag")
const Cases = require("../harness/Cases")
const Loop = require("../../src/shared/Loop")

-- // INITIALIZATION // --
return {
	["a delayed callback runs once, and leaves its bag"] = function(test: Cases.Test)
		const bag = Bag.new()
		local calls = 0
		local held = -1

		Loop.After(0.02, function()
			calls += 1
			held = bag:Count()
		end, bag)
		test.Equal(bag:Count(), 1, "the wait is held")
		test.Eventually(function()
			return calls == 1
		end, "it ran")
		test.Equal(held, 0, "the entry was gone before it ran")
		task.wait(0.05)
		test.Equal(calls, 1, "it ran no second time")
	end,

	["a delay ends with its handle or its bag"] = function(test: Cases.Test)
		const bag = Bag.new()
		local calls = 0

		const function count()
			calls += 1
		end

		const byHandle = Loop.After(0.03, count, bag)
		const alone = Loop.After(0.03, count)
		Loop.After(0.03, count, bag)

		byHandle:Destroy()
		byHandle:Destroy()
		alone:Destroy()
		test.Equal(bag:Count(), 1, "the handle took its entry out")
		bag:Destroy()
		task.wait(0.06)
		test.Equal(calls, 0, "none of them ran")
	end,

	["a callback can end its own delay"] = function(test: Cases.Test)
		local hasFinished = false
		local handle: any = nil

		handle = Loop.After(0.01, function()
			handle:Destroy()
			task.wait()
			hasFinished = true
		end)
		test.Eventually(function()
			return hasFinished
		end, "it was not cut off")
	end,

	["waiting answers true at once, true later, or false in time"] = function(test: Cases.Test)
		local asked = 0

		test.True(
			Loop.WaitUntil(function()
				return true
			end, 0),
			"already true"
		)
		test.True(
			Loop.WaitUntil(function()
				asked += 1
				return asked == 3
			end, 5, 0.01),
			"true on the third ask"
		)

		const start = os.clock()
		test.Equal(
			Loop.WaitUntil(function()
				return false
			end, 0.05, 60),
			false,
			"never true"
		)
		test.True(os.clock() - start < 1, "a long poll does not outlast the time")
	end,

	["numbers no clock could keep are refused"] = function(test: Cases.Test)
		const function never(): boolean
			return false
		end

		for _, bad in { -1, 0 / 0, "1" } :: { any } do
			test.Raises(function()
				Loop.After(bad, never)
			end, "Loop.After expects a delay")
			test.Raises(function()
				Loop.WaitUntil(never, bad)
			end, "Loop.WaitUntil expects a timeout")
			test.Raises(function()
				Loop.WaitUntil(never, 1, bad)
			end, "Loop.WaitUntil expects a poll")
			test.Raises(function()
				Loop.Every(bad, never)
			end, "Loop.Every expects an interval above zero")
			test.Raises(function()
				Loop.Stagger({}, bad, never)
			end, "Loop.Stagger expects at least one entry")
		end

		test.Raises(function()
			Loop.Every(0, never)
		end, "Loop.Every expects an interval above zero")
		test.Raises(function()
			Loop.Stagger({}, 0, never)
		end, "Loop.Stagger expects at least one entry")
		test.Raises(function()
			Loop.After(1, nil :: any)
		end, "Loop.After expects a callback")
	end,

	["a destroyed bag starts no delay"] = function(test: Cases.Test)
		const bag = Bag.new()
		local hasRun = false

		bag:Destroy()
		test.Raises(function()
			Loop.After(0, function()
				hasRun = true
			end, bag)
		end, "destroyed")
		task.wait(0.03)
		test.True(not hasRun, "nothing ran")
	end,

	["a callback that has begun is never cut off by its handle"] = function(test: Cases.Test)
		local hasFinished = false
		local hasBegun = false
		const handle = Loop.After(0, function()
			hasBegun = true
			task.wait(0.03)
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
