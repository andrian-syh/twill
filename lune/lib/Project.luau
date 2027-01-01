--[[
	Project - what every command needs to know about this repository.

	- Lists the Luau files of a folder.
	- Runs a tool, and stops with its output when it fails.
	- Condenses the sources into one hash that changes when any of them does.
]]

-- // VARIABLES // --
-- | Modules | --
const fs = require("@lune/fs")
const process = require("@lune/process")
const serde = require("@lune/serde")

-- | Configuration | --
const VERSION_FILE = "src/shared/Release.luau"
const VERSION_PATTERN = 'const VERSION = "([^"]+)"'

-- | State Management | --
const Project = {}

-- // FUNCTIONS // --
-- | Public | --
--[[
	Lists the Luau files under a folder, with forward slashes and in a fixed order.

	@param folder string -- Where to look
	@param skipsPackages boolean? -- Whether to leave out the code of others
	@return { string } -- The paths
]]
function Project.LuauFiles(folder: string, skipsPackages: boolean?): { string }
	const found: { string } = {}

	const function visit(path: string)
		for _, name in fs.readDir(path) do
			const child = `{path}/{name}`

			if skipsPackages and name == "Packages" then
				continue
			end

			if fs.isDir(child) then
				visit(child)
			elseif string.match(name, "%.luau$") then
				table.insert(found, child)
			end
		end
	end

	if fs.isDir(folder) then
		visit(folder)
	end

	table.sort(found)

	return found
end

--[[
	Returns the version constant a Luau file carries.

	@param path string? -- The file; the shared half when left out
	@return string -- The version
]]
function Project.Version(path: string?): string
	const file = path or VERSION_FILE
	const version = string.match(fs.readFile(file), VERSION_PATTERN)
	assert(version, `{file} carries no VERSION`)

	return version
end

--[[
	Runs a tool and returns what it printed.

	@param program string -- The tool, found through PATH
	@param arguments { string } -- Its arguments
	@param usesShell boolean? -- Whether the tool is a script that needs a shell
	@return boolean -- Whether it succeeded
	@return string -- Everything it printed
	@yields
]]
function Project.Run(program: string, arguments: { string }, usesShell: boolean?): (boolean, string)
	const ran, result = pcall(process.exec, program, arguments, { shell = if usesShell then true else nil })

	if not ran then
		return false, `{program} could not be started; run "rokit install" first ({tostring(result)})`
	end

	return result.ok, result.stdout .. result.stderr
end

--[[
	Runs a tool that has to succeed.

	@param program string -- The tool, found through PATH
	@param arguments { string } -- Its arguments
	@return string -- Everything it printed
	@error Failed tool -- Raised with the output of the tool
	@yields
]]
function Project.Must(program: string, arguments: { string }): string
	const succeeded, output = Project.Run(program, arguments)

	if not succeeded then
		error(`{program} failed:\n{output}`, 0)
	end

	return output
end

--[[
	Condenses the sources and tests, so a proof can name what it was made from.

	@return string -- A SHA-256 in hexadecimal
]]
function Project.Fingerprint(): string
	const parts: { string } = {}

	for _, folder in { "src", "tests" } do
		for _, path in Project.LuauFiles(folder) do
			const source = string.gsub(fs.readFile(path), "\r\n", "\n")
			table.insert(parts, `{path}\n{source}`)
		end
	end

	return serde.hash("sha256", table.concat(parts, "\0"))
end

-- // INITIALIZATION // --
return table.freeze(Project)
