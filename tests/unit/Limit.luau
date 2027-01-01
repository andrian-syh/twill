-- // VARIABLES // --
-- | Modules | --
const Cases = require("../harness/Cases")
const Limit = require("../../src/shared/Limit")

-- | Configuration | --
const BAD_NUMBERS: { any } = { 0, -1, 0 / 0, math.huge, "1" }

-- // INITIALIZATION // --
return {
	["a bucket spends its burst, refuses, and earns it back"] = function(test: Cases.Test)
		const bucket = Limit.new(20, 3)

		for index = 1, 3 do
			test.True(bucket:Take(), `take {index} is covered`)
		end

		test.True(not bucket:Take(), "the fourth is refused")
		task.wait(0.1)
		test.True(bucket:Take(), "time earned one back")
	end,

	["a bucket never holds more than its burst"] = function(test: Cases.Test)
		const bucket = Limit.new(1000, 2)

		task.wait(0.05)
		test.True(bucket:Take(2), "the burst is there")
		test.True(not bucket:Take(2), "no more than the burst was saved up")
	end,

	["a rate below one allows the first call and refuses the next"] = function(test: Cases.Test)
		const bucket = Limit.new(0.25)

		test.True(bucket:Take(), "the first passes")
		test.True(not bucket:Take(), "the second waits")
	end,

	["a take it cannot cover spends nothing"] = function(test: Cases.Test)
		const bucket = Limit.new(0.1, 5)

		test.True(bucket:Take(4), "four are covered")
		test.True(not bucket:Take(4), "four more are not")
		test.True(bucket:Take(1), "the last one is still there")
	end,

	["an amount can never fill a bucket or break it"] = function(test: Cases.Test)
		const bucket: any = Limit.new(0.1, 1)
		bucket:Take()

		for _, amount in BAD_NUMBERS do
			test.Raises(function()
				bucket:Take(amount)
			end, "Bucket:Take expects an amount above zero")
		end

		test.True(not bucket:Take(), "it is still empty")
	end,

	["a rate, burst, or interval no clock could keep is refused"] = function(test: Cases.Test)
		for _, number in BAD_NUMBERS do
			test.Raises(function()
				Limit.new(number)
			end, "Limit.new expects a rate above zero")
			test.Raises(function()
				Limit.new(1, number)
			end, "Limit.new expects a burst above zero")
			test.Raises(function()
				Limit.PerPlayer(number)
			end, "Limit.PerPlayer expects a rate above zero")
			test.Raises(function()
				Limit.Throttle(number)
			end, "Limit.Throttle expects an interval above zero")
		end
	end,

	["a throttle speaks at once, stays quiet, then tells how many it held back"] = function(test: Cases.Test)
		const speak = Limit.Throttle(0.1)

		test.Equal(speak("a"), 1, "the first is told, however new the server is")
		test.Equal(speak("a"), nil, "the second is held back")
		test.Equal(speak("a"), nil, "the third is held back")
		task.wait(0.12)
		test.Equal(speak("a"), 3, "the next counts them")
	end,

	["a throttle keeps every key and part of a key apart"] = function(test: Cases.Test)
		const speak = Limit.Throttle(60)

		test.Equal(speak("a"), 1, "a key")
		test.Equal(speak("b"), 1, "another key")
		test.Equal(speak("a", "x"), 1, "a part of the first")
		test.Equal(speak("a", false), 1, "false is a part too")
		test.Equal(speak("a", "x"), nil, "the same part again is quiet")
	end,

	["a throttle without a key counts everything together"] = function(test: Cases.Test)
		const speak: any = Limit.Throttle(60)

		test.Equal(speak(), 1, "the first is told")
		test.Equal(speak(nil), nil, "the second is held back")
	end,
}
