-- // VARIABLES // --
-- | Modules | --
const Cases = require("../harness/Cases")

const task = require("@lune/task")

-- | Configuration | --
const SCHEDULER: Cases.Scheduler = {
	Clock = os.clock,
	Wait = task.wait,
	Spawn = task.spawn,
	Cancel = task.cancel,
}

-- // FUNCTIONS // --
-- | Private | --
--[[
	Runs one case on its own and returns its report.

	@param case (test: Cases.Test) -> () -- The case
	@param options Cases.Options? -- How to run it
	@return Cases.Report -- The report of that single case
	@yields
]]
const function runOne(case: (test: Cases.Test) -> (), options: Cases.Options?): Cases.Report
	return Cases.Run(SCHEDULER, { Inner = { ["a case"] = case } }, options)
end

-- // INITIALIZATION // --
return {
	["a case that checks nothing fails"] = function(test: Cases.Test)
		const report = runOne(function() end)

		test.Equal(report.Passed, 0, "it does not count as passed")
		test.Equal(report.Failures, { "Inner: a case: the case checks nothing" }, "the reason is named")
	end,

	["a failed check names the promise"] = function(test: Cases.Test)
		const report = runOne(function(inner: Cases.Test)
			inner.Equal(1, 2, "one is two")
		end)

		test.Equal(report.Failures, { "Inner: a case: one is two: expected 2, got 1" }, "both values are shown")
	end,

	["a case that hangs is ended"] = function(test: Cases.Test)
		const report = runOne(function(inner: Cases.Test)
			inner.True(true, "checked something")
			coroutine.yield()
		end, { Seconds = 0.1 })

		test.Equal(#report.Failures, 1, "it fails")
		test.True(string.find(report.Failures[1], "still running", 1, true), "the reason is the time")
	end,

	["a spec without cases fails"] = function(test: Cases.Test)
		const report = Cases.Run(SCHEDULER, { Empty = {} })

		test.Equal(report.Failures, { "Empty: the spec holds no cases" }, "the spec is named")
	end,

	["cases run by name, and backwards when asked"] = function(test: Cases.Test)
		const order: { string } = {}
		const function note(name: string): (inner: Cases.Test) -> ()
			return function(inner: Cases.Test)
				table.insert(order, name)
				inner.True(true, "ran")
			end
		end
		const specs = { One = { b = note("b"), a = note("a") }, Two = { c = note("c") } }

		Cases.Run(SCHEDULER, specs)
		Cases.Run(SCHEDULER, specs, { IsReversed = true })

		test.Equal(table.concat(order, " "), "a b c c b a", "the second run mirrors the first")
	end,

	["cleanups run last to first, also after a failure"] = function(test: Cases.Test)
		const order: { string } = {}

		runOne(function(inner: Cases.Test)
			inner.Finally(function()
				table.insert(order, "first")
			end)
			inner.Finally(function()
				table.insert(order, "second")
			end)
			inner.True(false, "fails on purpose")
		end)

		test.Equal(order, { "second", "first" }, "nothing is left behind")
	end,

	["a cleanup that fails is reported"] = function(test: Cases.Test)
		const report = runOne(function(inner: Cases.Test)
			inner.True(true, "checked something")
			inner.Finally(function()
				error("stuck", 0)
			end)
		end)

		test.Equal(report.Failures, { "Inner: a case: the cleanup failed: stuck" }, "the case does not pass")
	end,

	["tables are compared by what they hold"] = function(test: Cases.Test)
		const report = runOne(function(inner: Cases.Test)
			inner.Equal({ a = { 1, 2 } }, { a = { 1, 2 } }, "same content")
			inner.Equal({ a = 1 }, { a = 1, b = 2 }, "a missing key")
		end)

		test.Equal(#report.Failures, 1, "only the missing key fails")
		test.True(string.find(report.Failures[1], "a missing key", 1, true), "and it is the one named")
	end,

	["a check that fails inside a callback nobody hears still fails the case"] = function(test: Cases.Test)
		const report = Cases.Run(SCHEDULER, {
			Spec = {
				swallowed = function(inner: Cases.Test)
					pcall(function()
						inner.True(false, "deliberate")
					end)
				end,
			},
		})

		test.Equal(report.Passed, 0, "it did not pass")
		test.True(string.find(report.Failures[1] or "", "deliberate", 1, true), "the failure is named")
	end,

	["a long value is cut in the report"] = function(test: Cases.Test)
		const report = runOne(function(inner: Cases.Test)
			inner.Equal(string.rep("a", 1e6), { string.rep("b", 1e6) }, "they are the same")
		end)

		test.True(#report.Failures[1] < 1000, `the report holds {#report.Failures[1]} bytes`)
	end,
}
