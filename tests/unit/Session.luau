-- // VARIABLES // --
-- | Modules | --
const Cases = require("../harness/Cases")
const Session = require("../../src/server/Store/Session")

-- | Configuration | --
const HERE = { Place = 1, Job = "here", Id = "a" }
const LATER = { Place = 1, Job = "here", Id = "b" }
const THERE = { Place = 1, Job = "there", Id = "c" }
const ELSEWHERE = { Place = 2, Job = "here", Id = "d" }

-- // FUNCTIONS // --
--[[
	Makes what is stored about a key.

	@param holder any -- Who holds it
	@param claim any -- Who asked for it
	@return any -- The facts
]]
const function newMeta(holder: any, claim: any): any
	return { Created = 0, Loads = 5, Updated = 1000, Session = holder, Claim = claim }
end

-- // INITIALIZATION // --
return {
	["who gets a key, for every way to ask"] = function(test: Cases.Test)
		const cases: { { any } } = {
			{ nil, nil, "claim", 1000, "taken" },
			{ nil, THERE, "wait", 1000, "taken" },
			{ HERE, nil, "wait", 1000, "ours" },
			{ THERE, nil, "claim", 1000, "claimed" },
			{ THERE, nil, "wait", 1000, "waiting" },
			{ THERE, nil, "steal", 1000, "waiting" },
			{ THERE, HERE, "wait", 1000, "waiting" },
			{ THERE, HERE, "steal", 1000, "taken" },
			{ THERE, ELSEWHERE, "steal", 1000, "waiting" },
			{ THERE, nil, "force", 1000, "taken" },
			{ THERE, nil, "wait", 1630, "waiting" },
			{ THERE, nil, "wait", 1631, "taken" },
			{ ELSEWHERE, nil, "wait", 1000, "waiting" },
		}

		for index, case in cases do
			const meta = newMeta(case[1], case[2])
			const outcome = Session.Take(meta, LATER, case[4], case[3], 630)
			test.Equal(outcome, case[5], `case {index}`)

			if outcome == "taken" or outcome == "ours" then
				test.True(meta.Session == LATER and meta.Claim == nil, `case {index} names the new holder`)
				test.Equal(meta.Loads, 6, `case {index} counts`)
				test.Equal(meta.Updated, case[4], `case {index} writes down when`)
			else
				test.True(meta.Session == case[1] and meta.Loads == 5, `case {index} leaves the holder`)
				test.True(meta.Claim == (if outcome == "claimed" then LATER else case[2]), `case {index} and the claim`)
			end
		end
	end,

	["a holder that never wrote is not taken for gone"] = function(test: Cases.Test)
		const meta = newMeta(THERE, nil)
		meta.Updated = 0
		test.Equal(Session.Take(meta, HERE, 1e9, "wait", 630), "waiting", "nobody knows since when")
	end,

	["only the claim of another server asks for a key"] = function(test: Cases.Test)
		test.True(Session.IsWanted(newMeta(HERE, THERE), HERE), "somebody waits")
		test.True(not Session.IsWanted(newMeta(HERE, nil), HERE), "nobody does")
		test.True(not Session.IsWanted(newMeta(HERE, LATER), HERE), "this server itself does not count")
	end,

	["only the holder may write, and only in its own turn"] = function(test: Cases.Test)
		test.True(Session.Owns(newMeta(HERE), HERE, 5, false), "the holder")
		test.True(not Session.Owns(newMeta(HERE), HERE, 4, false), "not after it was taken again")
		test.True(not Session.Owns(newMeta(THERE), HERE, 5, true), "nobody else")
		test.True(not Session.Owns(newMeta(nil), HERE, 5, false), "not after it was given up")
		test.True(Session.Owns(newMeta(nil), HERE, 5, true), "except to give it up again")
		test.True(not Session.Owns(newMeta(nil), HERE, 4, true), "and not when somebody had it meanwhile")
		const meta = newMeta(HERE, THERE)
		Session.Release(meta)
		test.True(meta.Session == nil and meta.Claim == nil and meta.Loads == 5, "a key that is given up is free")
	end,
}
