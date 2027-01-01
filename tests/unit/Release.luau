-- // VARIABLES // --
-- | Modules | --
const Cases = require("../harness/Cases")
const Release = require("../../src/shared/Release")

-- // INITIALIZATION // --
return {
	["two halves of one release match"] = function(test: Cases.Test)
		test.Equal(Release.Mismatch(Release.Version), nil, "nothing is wrong")
	end,

	["another release is refused with both versions and the fix"] = function(test: Cases.Test)
		const problem = Release.Mismatch("0.0.1") or ""

		test.True(string.find(problem, "0.0.1", 1, true), "the message names the server version")
		test.True(string.find(problem, Release.Version, 1, true), "the message names the shared version")
		test.True(string.find(problem, "same release", 1, true), "the message says what to do")
	end,

	["nobody can change the version at run time"] = function(test: Cases.Test)
		test.Raises(function()
			(Release :: any).Version = "9.9.9"
		end, "readonly")
	end,
}
