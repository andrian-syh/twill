--[[
	lune run session [Standard | Full | Solo]

	Builds the test place, opens it in a Studio of its own, and plays the specs with
	a real server and real clients. The place you have open is not touched. Leave the
	new windows alone while it runs.

	- Standard: a server and two clients.
	- Full: Standard, then the same with three clients, backwards, with deferred
	  signals, on a poor network. It writes tests/proof.json, which a release needs.
	- Solo: one client in one window, for a computer without the memory for more. It
	  proves nothing about other players.
]]

-- // VARIABLES // --
-- | Modules | --
const fs = require("@lune/fs")
const process = require("@lune/process")
const serde = require("@lune/serde")
const task = require("@lune/task")

const Project = require("./lib/Project")

-- | Configuration | --
const OUTPUT = "build"
const PROJECT = `{OUTPUT}/session.project.json`
const PLACE = `{OUTPUT}/session.rbxl`
const SCRIPT = `{OUTPUT}/session.luau`
const LOG = `{OUTPUT}/session.log`
const PROOF = "tests/proof.json"
const MARK = "TWILL_RESULT "
const CLOSING_SECONDS = 60

const USUAL = { Clients = 2 }
const HARSH = { Clients = 3, IsReversed = true, IsDeferred = true, Delay = 100, Loss = 0.5 }
const LEVELS: { [string]: { any } } = {
	Solo = { { Clients = 1 } },
	Standard = { USUAL },
	Full = { USUAL, HARSH },
}

-- // FUNCTIONS // --
-- | Private | --
--[[
	Finds the newest Studio. TWILL_STUDIO names it when it is in another place.

	@return string -- The path of the executable
]]
const function findStudio(): string
	const named = process.env.TWILL_STUDIO

	if named then
		return named
	end

	if process.os == "macos" then
		return "/Applications/RobloxStudio.app/Contents/MacOS/RobloxStudio"
	end

	const versions = `{process.env.LOCALAPPDATA}/Roblox/Versions`

	local newest: string? = nil
	local newestAt = 0

	for _, name in if fs.isDir(versions) then fs.readDir(versions) else {} do
		const candidate = `{versions}/{name}/RobloxStudioBeta.exe`

		if not fs.isFile(candidate) then
			continue
		end

		const changedAt = fs.metadata(candidate).modifiedAt
		const seconds = if changedAt then changedAt.unixTimestamp else 0

		if not newest or seconds > newestAt then
			newest = candidate
			newestAt = seconds
		end
	end

	return assert(newest, "Studio was not found; set TWILL_STUDIO to its path")
end

--[[
	Counts the windows of Studio on this computer.

	@return number -- How many there are
	@yields
]]
const function countWindows(): number
	const isWindows = process.os == "windows"
	const _, output = Project.Run(
		if isWindows then "tasklist" else "pgrep",
		if isWindows then { "/NH", "/FI", "IMAGENAME eq RobloxStudioBeta.exe" } else { "-x", "RobloxStudio" }
	)
	const _, count = string.gsub(output, if isWindows then "RobloxStudioBeta%.exe" else "%d+", "")

	return count
end

--[[
	Waits until the windows of the last session are gone, because those of two sessions
	at once do not fit into the memory of most computers.

	@param others number -- How many windows were open before this command
	@error Still open -- Raised when some of them stay
	@yields
]]
const function awaitClosed(others: number)
	const deadline = os.clock() + CLOSING_SECONDS

	while countWindows() > others do
		assert(os.clock() < deadline, "windows of the last session are still open; close them and start again")
		task.wait(1)
	end
end

--[[
	Builds the test place. Whether signals are deferred is part of the place, and no
	script can change it.

	@param isDeferred boolean -- Whether signals reach their listeners later
]]
const function buildPlace(isDeferred: boolean)
	const inherited = string.gsub(fs.readFile("default.project.json"), '"%$path": "', '"$path": "../')
	const project = serde.decode("json", inherited)

	project.tree.Workspace = {
		["$className"] = "Workspace",
		["$properties"] = { SignalBehavior = if isDeferred then "Deferred" else "Immediate" },
	}
	fs.writeFile(PROJECT, serde.encode("json", project))
	Project.Must("rojo", { "build", PROJECT, "--output", PLACE })
end

--[[
	Plays one session in a Studio of its own, so that it starts without the memory
	of the one before.

	@param studio string -- The path of the executable
	@param source string -- The script that opens the session
	@param session any -- The clients, the order, and the network
	@return any -- How many cases passed, and the failures
]]
const function play(studio: string, source: string, session: any): any
	const here = string.gsub(process.cwd, "[/\\]$", "")
	const opener = string.gsub(source, '"__SESSION__"', function()
		return `[==[{serde.encode("json", session)}]==]`
	end)
	buildPlace(session.IsDeferred == true)
	fs.writeFile(SCRIPT, opener)

	if fs.isFile(LOG) then
		fs.removeFile(LOG)
	end

	Project.Run(studio, {
		"--task",
		"RunScript",
		"--localPlaceFile",
		`{here}/{PLACE}`,
		"--runScriptFile",
		`{here}/{SCRIPT}`,
		"--outputFile",
		`{here}/{LOG}`,
		"--quitAfterExecution",
	})

	const log = if fs.isFile(LOG) then fs.readFile(LOG) else ""
	local encoded: string? = nil

	for found in string.gmatch(log, `{MARK}(\{"[^\r\n]+)`) do
		encoded = found
	end

	assert(encoded, `Studio gave no result for {session.Clients} client(s); read {LOG}`)

	return serde.decode("json", encoded)
end

-- // INITIALIZATION // --
const level = process.args[1] or "Standard"
const sessions = LEVELS[level]
assert(sessions, `there is no level {level}; use Standard, Full, or Solo`)

const studio = findStudio()
const sources = Project.Fingerprint()
const others = countWindows()

fs.writeDir(OUTPUT)
const source = fs.readFile("tests/runner/Open.luau")
const total = { Passed = 0, Failures = {} :: { string } }

print(`{level}: Studio opens {#sessions} time(s); leave its windows alone`)

for _, session in sessions do
	const report = play(studio, source, session)
	awaitClosed(others)
	total.Passed += report.Passed
	print(`{session.Clients} client(s): {report.Passed} passed, {#report.Failures} failed`)

	for _, failure in report.Failures do
		table.insert(total.Failures, failure)
		print(`FAILED  {session.Clients} client(s): {failure}`)
	end
end

const isGreen = #total.Failures == 0 and total.Passed > 0
const verdict = if isGreen then level else "Not proven"
print(`{verdict}: {total.Passed} passed, {#total.Failures} failed, sources {string.sub(sources, 1, 12)}`)

if isGreen and level == "Full" then
	const proof = { Level = level, Version = Project.Version(), Passed = total.Passed, Sources = sources }
	fs.writeFile(PROOF, `{serde.encode("json", proof, true)}\n`)
end

process.exit(if isGreen then 0 else 1)
