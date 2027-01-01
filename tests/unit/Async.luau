-- // VARIABLES // --
-- | Modules | --
const Async = require("../../src/shared/Async")
const Bag = require("../../src/shared/Bag")
const Cases = require("../harness/Cases")

-- // INITIALIZATION // --
return {
	["a call that ends in time answers with everything it returned"] = function(test: Cases.Test)
		const quick = table.pack(Async.Timeout(1, function(...: any)
			return ...
		end, 1, nil, 3, nil))
		const slow = table.pack(Async.Timeout(1, function(value: number)
			task.wait(0.02)
			return value * 2
		end, 21))

		test.Equal(quick.n, 5, "every value came back, also nothing at the end")
		test.Equal({ quick[1], quick[2], quick[4] }, { true, 1, 3 }, "in their places")
		test.Equal(slow, table.pack(true, 42), "a call that waits answers too")
	end,

	["a call past its deadline is stopped where it stands"] = function(test: Cases.Test)
		local hasGoneOn = false
		const start = os.clock()
		const isFine, reason = Async.Timeout(0.03, function()
			task.wait(0.1)
			hasGoneOn = true
		end)

		test.Equal(isFine, false, "it did not finish")
		test.Equal(reason, Async.TimedOut, "the reason is the timeout")
		test.True(os.clock() - start < 0.09, "the answer came at the deadline")
		task.wait(0.12)
		test.True(not hasGoneOn, "it was stopped")
	end,

	["a call that raises answers with its error"] = function(test: Cases.Test)
		const isFine, reason = Async.Timeout(1, function()
			error("deliberate", 0)
		end)

		test.Equal(isFine, false, "it failed")
		test.Equal(reason, "deliberate", "the error came back as it was")
	end,

	["calls run together, and answer in their order"] = function(test: Cases.Test)
		const start = os.clock()
		const isFine, outcomes = Async.All({
			function()
				task.wait(0.05)
				return "a"
			end,
			function()
				return "b", nil
			end,
			function()
				task.wait(0.05)
				return "c"
			end,
		})

		test.True(isFine, "all went through")
		test.Equal(outcomes[1], table.pack(true, "a"), "the first")
		test.Equal(outcomes[2].n, 3, "the second keeps its nothing")
		test.Equal(outcomes[3][2], "c", "the third")
		test.True(os.clock() - start < 0.095, "they did not wait for each other")
	end,

	["one failing or late call leaves the answers of the others"] = function(test: Cases.Test)
		const isFine, outcomes = Async.All({
			function()
				return 1
			end,
			function()
				error("deliberate", 0)
			end,
			function()
				task.wait(5)
			end,
		}, 0.03)

		test.Equal(isFine, false, "not all went through")
		test.Equal(outcomes[1], table.pack(true, 1), "the good one")
		test.Equal(outcomes[2], table.pack(false, "deliberate"), "the failing one")
		test.Equal(outcomes[3], table.pack(false, Async.TimedOut), "the late one")

		const isEmptyFine, none = Async.All({})
		test.True(isEmptyFine and #none == 0, "nothing to run is fine at once")
	end,

	["a failing call is tried again until it works"] = function(test: Cases.Test)
		local tries = 0
		const isFine, total = Async.Retry(function(start: number)
			tries += 1
			assert(tries == 3, "deliberate")
			return start + tries
		end, { Attempts = 5, Delay = 0.005 }, 10)

		test.True(isFine, "it went through")
		test.Equal(total, 13, "with the answer of the third try")

		const answer = table.pack(Async.Retry(function()
			return 1, nil
		end))
		test.Equal(answer.n, 3, "with nothing at the end kept")
	end,

	["a call that never works ends with its last error"] = function(test: Cases.Test)
		local tries = 0
		const isFine, reason = Async.Retry(function()
			tries += 1
			error(`try {tries}`, 0)
		end, { Attempts = 2, Delay = 0.005 })

		test.Equal(isFine, false, "it failed")
		test.Equal(reason, "try 2", "after exactly its tries")
	end,

	["a failure judged final, or judged badly, is not tried again"] = function(test: Cases.Test)
		for _, judge in
			{
				function()
					return false
				end,
				function()
					error("deliberate")
				end,
			} :: { any }
		do
			local tries = 0
			Async.Retry(function()
				tries += 1
				error("final", 0)
			end, { Attempts = 5, Delay = 0.005, ShouldRetry = judge })
			test.Equal(tries, 1, "one try")
		end
	end,

	["a closed owner stops the tries"] = function(test: Cases.Test)
		const bag = Bag.new()
		local tries = 0

		const function attempt()
			tries += 1
			bag:Destroy()
			error("deliberate", 0)
		end

		const isFine, reason = Async.Retry(attempt, { Attempts = 5, Delay = 0.005, Owner = bag })
		test.Equal(isFine, false, "it did not go through")
		test.Equal(reason, Async.Cancelled, "the reason is the owner")
		test.Equal(tries, 1, "no try after it closed")

		Async.Retry(attempt, { Owner = bag })
		test.Equal(tries, 1, "no first try either")
	end,

	["arguments nobody could use are refused"] = function(test: Cases.Test)
		for _, seconds in { -1, 0 / 0, math.huge, "1" } :: { any } do
			test.Raises(function()
				Async.Timeout(seconds, print)
			end, "Async.Timeout expects a number of seconds")
			test.Raises(function()
				Async.All({ print }, seconds)
			end, "Async.All expects a number of seconds")
		end

		test.Raises(function()
			Async.All({ print, 5 } :: any)
		end, "position 2")

		const refused: { [string]: any } = {
			Attempts = { Attempts = 1.5 },
			Delay = { Delay = 0 / 0 },
			Growth = { Growth = 0.5 },
			Ceiling = { Delay = 5, Ceiling = 1 },
			ShouldRetry = { ShouldRetry = true },
			Owner = { Owner = {} },
		}

		for field, options in refused do
			test.Raises(function()
				Async.Retry(print, options)
			end, `expects {field}`)
		end
	end,

	["an option nobody knows is refused by name"] = function(test: Cases.Test)
		test.Raises(function()
			Async.Retry(print, { Attempt = 5 } :: any)
		end, "Async.Retry has no option 'Attempt'")
	end,
}
