--[[
	Release (internal to Twill) - tells which release a half of Twill comes from.

	Twill is two modules, and both have to come from one release. The server half
	asks here before it does anything else.

		const problem = Release.Mismatch(SERVER_VERSION)
		assert(not problem, problem)

	- Carries the version of the shared half.
	- Explains what to do when the other half comes from another release.
]]

-- // VARIABLES // --
-- | Configuration | --
const VERSION = "1.0.0"

-- | State Management | --
const Release = {}

Release.Version = VERSION

-- // FUNCTIONS // --
-- | Public | --
--[[
	Compares the version of the server half with this one.

	@param server string -- The version the server half carries
	@return string? -- What is wrong and how to fix it, or nil when both match
]]
function Release.Mismatch(server: string): string?
	if server == VERSION then
		return nil
	end

	return `[Twill] the shared half is {VERSION} but the server half is {server}; install both halves from the same release`
end

-- // INITIALIZATION // --
return table.freeze(Release)
