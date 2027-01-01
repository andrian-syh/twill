--[[
	Cases - runs specs and reports what failed.

	A spec is a table of cases, named after the promise each one checks. The same
	runner works in Lune and in the engine, so the caller hands it a clock and a
	scheduler.

		return {
			["a bucket refuses once it is empty"] = function(test)
				test.True(not bucket:Take(), "the third take is refused")
			end,
		}

	- Fails a case that checks nothing, so an empty one never looks green.
	- Ends a case that hangs, and goes on with the next.
	- Runs the specs and cases by name, or in the opposite order.
	- Runs what a case left for the end, also when the case failed.
]]

-- // VARIABLES // --
-- | Configuration | --
const CASE_SECONDS = 30
const LEAST_ASKED = 20
const PATIENCE = 5
const LONGEST_TEXT = 200
const NOTHING_CHECKED = "the case checks nothing"

-- | Types | --
export type Scheduler = {
	Clock: () -> number,
	Wait: (seconds: number?) -> any,
	Spawn: (callback: () -> ()) -> thread,
	Cancel: (thread: thread) -> (),
}

export type Test = {
	True: (value: any, promise: string) -> (),
	Equal: (actual: any, expected: any, promise: string) -> (),
	Raises: (callback: () -> (), fragment: string) -> (),
	Eventually: (condition: () -> any, promise: string, seconds: number?) -> (),
	Finally: (cleanup: () -> ()) -> (),
	[string]: any,
}

export type Spec = { [string]: (test: Test) -> () }

export type Options = {
	IsReversed: boolean?,
	Extras: { [string]: any }?,
	Seconds: number?,
}

export type Report = {
	Passed: number,
	Failures: { string },
}

-- | State Management | --
const Cases = {}

-- // FUNCTIONS // --
-- | Private | --
--[[
	Reports whether two values hold the same, looking inside tables.

	@param first any -- One value
	@param second any -- The other value
	@return boolean -- True when nothing differs
]]
const function isSame(first: any, second: any): boolean
	if type(first) ~= "table" or type(second) ~= "table" then
		return first == second
	end

	for key, value in first do
		if not isSame(value, second[key]) then
			return false
		end
	end

	for key in second do
		if first[key] == nil then
			return false
		end
	end

	return true
end

--[[
	Writes a value for a person, with the entries of a table, cut when it is long.

	@param value any -- What to write
	@return string -- Its text
]]
const function show(value: any): string
	local text = tostring(value)

	if type(value) == "table" then
		const entries: { string } = {}

		for key, entry in value do
			table.insert(entries, `{tostring(key)} = {string.sub(tostring(entry), 1, LONGEST_TEXT)}`)
		end

		table.sort(entries)
		text = `\{ {table.concat(entries, ", ")} \}`
	end

	return if #text > LONGEST_TEXT then `{string.sub(text, 1, LONGEST_TEXT)}... ({#text} bytes)` else text
end

--[[
	Lists the keys of a table in the order they run.

	@param named { [string]: any } -- Anything keyed by name
	@param isReversed boolean -- Whether the last name comes first
	@return { string } -- The names in order
]]
const function inOrder(named: { [string]: any }, isReversed: boolean): { string }
	const names: { string } = {}

	for name in named do
		table.insert(names, name)
	end

	table.sort(names, function(first: string, second: string): boolean
		return if isReversed then first > second else first < second
	end)

	return names
end

--[[
	Makes what a case receives, and tells how often it checked something.

	@param scheduler Scheduler -- The clock and threads of this environment
	@param extras { [string]: any } -- What this environment adds for a case
	@return Test -- The checks, each of which raises when it fails
	@return () -> number -- How many checks were made
	@return () -> string? -- The first check that failed, also when nobody heard its error
	@return () -> string? -- Runs what was left for the end, and returns its first fault
]]
const function newTest(
	scheduler: Scheduler,
	extras: { [string]: any }
): (Test, () -> number, () -> string?, () -> string?)
	const test: any = table.clone(extras)
	const cleanups: { () -> () } = {}
	local checks = 0
	local broken: string? = nil

	function test.True(value: any, promise: string)
		checks += 1

		if not value then
			broken = broken or promise
			error(promise, 0)
		end
	end

	function test.Equal(actual: any, expected: any, promise: string)
		test.True(isSame(actual, expected), `{promise}: expected {show(expected)}, got {show(actual)}`)
	end

	function test.Raises(callback: () -> (), fragment: string)
		const succeeded, fault = pcall(callback)

		test.True(not succeeded, `expected an error with '{fragment}', and none was raised`)
		test.True(
			string.find(tostring(fault), fragment, 1, true),
			`expected an error with '{fragment}', got: {tostring(fault)}`
		)
	end

	function test.Eventually(condition: () -> any, promise: string, seconds: number?)
		const deadline = scheduler.Clock() + (seconds or PATIENCE)
		local isMet = condition()
		local asked = 0

		while not isMet and (scheduler.Clock() < deadline or asked < LEAST_ASKED) do
			scheduler.Wait()
			isMet = condition()
			asked += 1
		end

		test.True(isMet, `{promise}: not in time`)
	end

	function test.Finally(cleanup: () -> ())
		table.insert(cleanups, cleanup)
	end

	return test,
		function(): number
			return checks
		end,
		function(): string?
			return broken
		end,
		function(): string?
			local first: string? = nil

			for index = #cleanups, 1, -1 do
				const succeeded, fault = pcall(cleanups[index])

				if not succeeded then
					first = first or `the cleanup failed: {tostring(fault)}`
				end
			end

			return first
		end
end

--[[
	Runs one case, and never lets it hold up the rest.

	@param scheduler Scheduler -- The clock and threads of this environment
	@param case (test: Test) -> () -- The case
	@param options Options -- What to add for the case, and how long it may take
	@return string? -- Why it failed, or nil when it passed
	@yields
]]
const function runCase(scheduler: Scheduler, case: (test: Test) -> (), options: Options): string?
	const test, countChecks, brokenCheck, cleanUp = newTest(scheduler, options.Extras or {})
	const seconds = options.Seconds or CASE_SECONDS
	const deadline = scheduler.Clock() + seconds
	local isDone = false
	local fault: string? = nil

	const thread = scheduler.Spawn(function()
		const succeeded, problem = pcall(case, test)

		if not succeeded then
			fault = tostring(problem)
		end

		isDone = true
	end)

	while not isDone and scheduler.Clock() < deadline do
		scheduler.Wait()
	end

	if not isDone then
		scheduler.Cancel(thread)
		fault = `still running after {seconds} seconds`
	elseif not fault and countChecks() == 0 then
		fault = NOTHING_CHECKED
	end

	const leftover = cleanUp()

	return fault or brokenCheck() or leftover
end

-- | Public | --
--[[
	Runs every case of every spec, one at a time.

	@param scheduler Scheduler -- The clock and threads of this environment
	@param specs { [string]: Spec } -- The specs by name
	@param options Options? -- The order, the extras for a case, and the time limit
	@return Report -- How many cases passed, and one line for each that failed
	@yields
]]
function Cases.Run(scheduler: Scheduler, specs: { [string]: Spec }, options: Options?): Report
	const chosen: Options = options or {}
	const isReversed = chosen.IsReversed == true
	const report: Report = { Passed = 0, Failures = {} }

	for _, specName in inOrder(specs, isReversed) do
		const spec = specs[specName]

		if type(spec) ~= "table" or next(spec) == nil then
			table.insert(report.Failures, `{specName}: the spec holds no cases`)
			continue
		end

		for _, caseName in inOrder(spec, isReversed) do
			const fault = runCase(scheduler, spec[caseName], chosen)

			if fault then
				table.insert(report.Failures, `{specName}: {caseName}: {fault}`)
			else
				report.Passed += 1
			end
		end
	end

	return report
end

-- // INITIALIZATION // --
return table.freeze(Cases)
