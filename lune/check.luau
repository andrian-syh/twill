--[[
	lune run check [fix]

	Checks format, lint, types, the Roblox Optimum rules, and the rules of this
	repository. With fix it formats the files first.
]]

-- // VARIABLES // --
-- | Modules | --
const fs = require("@lune/fs")
const net = require("@lune/net")
const process = require("@lune/process")
const serde = require("@lune/serde")
const task = require("@lune/task")

const Project = require("./lib/Project")
const Reference = require("./lib/Reference")

-- | Configuration | --
const FOLDERS = { "src", "tests", "lune" }
const CACHE = ".cache"
const DEFINITIONS = {
	Path = `{CACHE}/globalTypes-1.71.0.d.luau`,
	Url = "https://raw.githubusercontent.com/JohnnyMorganz/luau-lsp/1.71.0/scripts/globalTypes.d.luau",
	Hash = "e722cb7e0c4f50402f29c1d60d45fa9be107a5166627b0d3fa503c307df4069f",
}
const OPTIMUM = "roblox-optimum@2.2.1"
const LINK = "src/server/Link.luau"
const SERVER_CONTAINERS = { "ServerScriptService", "ServerStorage" }

-- | State Management | --
const findings: { string } = {}
local running = 0

-- // FUNCTIONS // --
-- | Private | --
--[[
	Removes comments, so a rule reads code only.

	@param source string -- The source of a script
	@return string -- The same source without comments
]]
const function codeOf(source: string): string
	const withoutBlocks = string.gsub(source, "%-%-%[%[.-%]%]", "")

	return (string.gsub(withoutBlocks, "%-%-[^\n]*", ""))
end

--[[
	Starts a tool beside the others, and keeps its output when it finds something.

	@param label string -- What the step is called
	@param program string -- The tool
	@param arguments { string } -- Its arguments
	@param usesShell boolean? -- Whether the tool needs a shell
	@yields
]]
const function step(label: string, program: string, arguments: { string }, usesShell: boolean?)
	running += 1

	task.spawn(function()
		const succeeded, output = Project.Run(program, arguments, usesShell)
		print(`{if succeeded then "ok     " else "FAILED "} {label}`)

		if not succeeded then
			table.insert(findings, `{label}\n{output}`)
		end

		running -= 1
	end)
end

--[[
	Checks the borders between the two halves.
]]
const function checkBorders()
	for _, path in Project.LuauFiles("src") do
		const code = codeOf(fs.readFile(path))

		if path ~= LINK and string.find(code, "@game", 1, true) then
			table.insert(findings, `{path}: only {LINK} may require through @game`)
		end

		if string.match(path, "^src/shared/") then
			for _, container in SERVER_CONTAINERS do
				if string.find(code, container, 1, true) then
					table.insert(findings, `{path}: replicated code names {container}`)
				end
			end
		end
	end
end

--[[
	Checks that every file which carries the version carries the same one.
]]
const function checkVersions()
	const version = Project.Version()
	const server = Project.Version("src/server/init.luau")

	if server ~= version then
		table.insert(findings, `src/server/init.luau is {server}, and src/shared/Release.luau is {version}`)
	end

	for _, half in { "shared", "server" } do
		const path = `packages/{half}/wally.toml`
		const manifest = serde.decode("toml", fs.readFile(path))

		if manifest.package.version ~= version then
			table.insert(findings, `{path} is {manifest.package.version}, and the source is {version}`)
		end

		const link = manifest.dependencies and manifest.dependencies.Twill

		if half == "server" and link ~= `andrian-syh/twill@={version}` then
			table.insert(findings, `{path} has to depend on exactly {version} of the shared half`)
		end
	end

	const readme = fs.readFile("README.md")

	for _, name in
		{
			`Twill-v{version}.rbxm`,
			`Twill-Starter-v{version}.rbxl`,
			`"andrian-syh/twill@{version}"`,
			`"andrian-syh/twill-server@{version}"`,
		}
	do
		if not string.find(readme, name, 1, true) then
			table.insert(findings, `README.md does not name {name}`)
		end
	end
end

--[[
	Downloads the engine types once, and refuses a file that is not the pinned one.

	@return string -- Where the types are
	@yields
]]
const function engineTypes(): string
	if not fs.isFile(DEFINITIONS.Path) then
		const response = net.request(DEFINITIONS.Url)
		assert(response.ok, `the engine types could not be downloaded: {response.statusCode}`)
		assert(serde.hash("sha256", response.body) == DEFINITIONS.Hash, "the engine types are not the pinned file")

		fs.writeDir(CACHE)
		fs.writeFile(DEFINITIONS.Path, response.body)
	end

	return DEFINITIONS.Path
end

-- // INITIALIZATION // --
if process.args[1] == "fix" then
	Project.Must("stylua", FOLDERS)
end

step("format", "stylua", { "--check", table.unpack(FOLDERS) })
step("lint", "selene", { "src", "tests" })

fs.writeDir(CACHE)
Project.Must(
	"rojo",
	{ "sourcemap", "default.project.json", "--include-non-scripts", "--output", `{CACHE}/sourcemap.json` }
)
step("types", "luau-lsp", {
	"analyze",
	"--ignore=src/*/Packages/**",
	"--platform=roblox",
	`--sourcemap={CACHE}/sourcemap.json`,
	`--definitions:@roblox={engineTypes()}`,
	"src",
	"tests/engine",
	"tests/harness",
	"tests/runner",
	"tests/leaving",
	"tests/services",
	"tests/session",
})

const optimum = { "--yes", OPTIMUM, "--check" }
for _, folder in { "src", "tests" } do
	const files = Project.LuauFiles(folder, true)
	table.move(files, 1, #files, #optimum + 1, optimum)
end
step("Roblox Optimum", "npx", optimum, true)

while running > 0 do
	task.wait()
end

const before = #findings
checkBorders()
checkVersions()
const _, undescribed = Reference.Read()
table.move(undescribed, 1, #undescribed, #findings + 1, findings)
print(`{if #findings == before then "ok     " else "FAILED "} rules of this repository`)

for _, finding in findings do
	print(`\n{finding}`)
end

process.exit(if #findings == 0 then 0 else 1)
