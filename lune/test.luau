--[[
	lune run test [spec]

	Runs the unit specs without Studio, by name and then backwards. A case that
	passes in one order only depends on something it should not.

	The modules get the task library that the engine has as a global, and an error
	in a thread they start fails the run, also when no case noticed it. What they
	warn about is shown only for a failed run, because many cases fail on purpose.
]]

-- // VARIABLES // --
-- | Modules | --
const fs = require("@lune/fs")
const process = require("@lune/process")
const task = require("@lune/task")

const Cases = require("../tests/harness/Cases")

-- | Configuration | --
const FOLDER = "tests/unit"
const SCHEDULER: Cases.Scheduler = {
	Clock = os.clock,
	Wait = task.wait,
	Spawn = task.spawn,
	Cancel = task.cancel,
}

-- | State Management | --
const strays: { string } = {}
const watched: any = table.clone(task)

-- // FUNCTIONS // --
--[[
	Makes a way to start a thread remember the error the thread ends with.

	@param start (...any) -> thread -- Starts a thread
	@param place number -- Which argument holds the function to run
	@return (...any) -> thread -- Does the same, and remembers
]]
const function watch(start: (...any) -> thread, place: number): (...any) -> thread
	return function(...: any): thread
		const arguments = table.pack(...)
		const run = arguments[place]

		if type(run) == "function" then
			arguments[place] = function(...: any)
				const succeeded, problem = xpcall(run, debug.traceback, ...)

				if not succeeded then
					table.insert(strays, tostring(problem))
				end
			end
		end

		return start(table.unpack(arguments, 1, arguments.n))
	end
end

-- // INITIALIZATION // --
const wanted = process.args[1]
const specs: { [string]: Cases.Spec } = {}
const warnings: { string } = {}
const globals = (getfenv :: any)(0)
local isGreen = true

for _, name in { "spawn", "defer", "delay" } do
	watched[name] = watch((task :: any)[name], if name == "delay" then 2 else 1)
end

globals.task = watched
globals.warn = function(...: any)
	const parts = table.pack(...)

	for index = 1, parts.n do
		parts[index] = tostring(parts[index])
	end

	table.insert(warnings, table.concat(parts, " "))
end

for _, file in fs.readDir(FOLDER) do
	const name = string.match(file, "^(.+)%.luau$")

	if name and (not wanted or wanted == name) then
		specs[name] = (require :: any)(`../{FOLDER}/{name}`)
	end
end

if next(specs) == nil then
	print(`FAILED  there is no spec {wanted or ""} in {FOLDER}`)
	process.exit(1)
end

for _, isReversed in { false, true } do
	const report = Cases.Run(SCHEDULER, specs, { IsReversed = isReversed })
	isGreen = isGreen and #report.Failures == 0

	for _, failure in report.Failures do
		print(`FAILED  {failure}`)
	end

	print(`{if isReversed then "backwards" else "by name"}: {report.Passed} passed, {#report.Failures} failed`)
end

for _, stray in strays do
	isGreen = false
	print(`FAILED  a thread nobody listens to: {stray}`)
end

if not isGreen then
	print(`\nwarnings of the run:\n{table.concat(warnings, "\n")}`)
end

process.exit(if isGreen then 0 else 1)
