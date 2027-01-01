--[[
	lune run release [tag]

	Checks that everything of a release fits together, builds it, and writes its notes to
	build/notes.md. The release workflow runs this for a tag. Without a tag it is a
	rehearsal: it says what is still missing for the tag, and fails for everything else.
]]

-- // VARIABLES // --
-- | Modules | --
const fs = require("@lune/fs")
const process = require("@lune/process")
const serde = require("@lune/serde")

const Project = require("./lib/Project")

-- | Configuration | --
const PROOF = "tests/proof.json"
const NOTES = "build/notes.md"

-- // FUNCTIONS // --
--[[
	Returns what the changelog says about a version.

	@param version string -- The version
	@return string -- The entry, without its heading
	@return string? -- The date of the entry, or nothing without one
	@error No entry -- Raised when the version has none, or an empty one
]]
const function entryOf(version: string): (string, string?)
	const text = string.gsub(fs.readFile("CHANGELOG.md"), "\r\n", "\n")
	const heading = `\n## [{version}]`
	const from = string.find(text, heading, 1, true)
	assert(from, `CHANGELOG.md has no entry for {version}`)

	const line, rest = string.match(string.sub(text, from + 1), "^([^\n]*)\n(.*)$")
	const before = string.find(rest :: string, "\n## %[") or string.find(rest :: string, "\n%[[^\n]*%]: ")
	const entry = string.match(string.sub(rest :: string, 1, (before or 0) - 1), "^%s*(.-)%s*$") :: string
	assert(entry ~= "", `the entry for {version} in CHANGELOG.md is empty`)

	return entry, string.match(line :: string, "%] %- (%d%d%d%d%-%d%d%-%d%d)$")
end

-- // INITIALIZATION // --
const version = Project.Version()
const tag = process.args[1]
const entry, date = entryOf(version)
const proof = serde.decode("json", fs.readFile(PROOF))
const sources = Project.Fingerprint()

assert(tag == nil or tag == `v{version}`, `the tag is {tag}, and the sources are v{version}`)
assert(tag == nil or date, `the entry for {version} in CHANGELOG.md has no date, such as "- 2027-01-31"`)
assert(proof.Level == "Full" and proof.Version == version, `{PROOF} is no proof of level Full for {version}`)
assert(
	proof.Sources == sources,
	`{PROOF} was made from other sources ({string.sub(proof.Sources, 1, 12)}, and these are {string.sub(sources, 1, 12)}); run "lune run session Full"`
)

print(Project.Must("lune", { "run", "build" }))
fs.writeFile(NOTES, `{entry}\n`)
print(`{NOTES} holds the notes of {version}, and {proof.Passed} checks of level Full stand behind it`)

if not tag then
	print(if date then "ready for the tag" else "before the tag, the entry in CHANGELOG.md needs its date")
end
