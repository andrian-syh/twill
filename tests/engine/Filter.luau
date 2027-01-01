-- // VARIABLES // --
-- | Modules | --
const Cases = require("@game/ReplicatedStorage/TwillTests/Cases")
const Platform = require("@game/ServerScriptService/Twill/Platform")
const Twill = require("@game/ServerScriptService/Twill")

const Filter = Twill.Filter

-- // FUNCTIONS // --
--[[
	Answers for the filter of Roblox until the case ends.

	@param test Cases.Test -- The case
	@param answer (text: string, from: number, to: number?) -> any -- What it says
]]
const function answerWith(test: Cases.Test, answer: (text: string, from: number, to: number?) -> any)
	const before = Platform.FilterTextAsync
	Platform.FilterTextAsync = answer
	test.Finally(function()
		Platform.FilterTextAsync = before
	end)
end

-- // INITIALIZATION // --
return {
	["the filtered text comes back, for everybody or for one"] = function(test: Cases.Test)
		answerWith(test, function(text: string, from: number, to: number?): any
			task.wait()
			return `{string.gsub(text, "bad", "###")}|{from}|{to or "all"}`
		end)
		test.Equal(Filter.ForBroadcastAsync("a bad word", 5), "a ### word|5|all", "for everybody")
		test.Equal(Filter.ForUserAsync("a bad word", 5, 6), "a ### word|5|6", "for one")
	end,

	["a text passes only when nothing was changed"] = function(test: Cases.Test)
		answerWith(test, function(text: string): any
			return (string.gsub(text, "bad", "###"))
		end)
		test.True(Filter.IsCleanAsync("good", 5) and not Filter.IsCleanAsync("bad", 5), "it is compared")
	end,

	["without an answer nothing is shown"] = function(test: Cases.Test)
		for _, answer in { "raise", 5, false } :: { any } do
			answerWith(test, function(): any
				return if answer == "raise" then error("deliberate", 0) else answer
			end)
			test.Equal(Filter.ForBroadcastAsync("text", 5), nil, "for everybody")
			test.Equal(Filter.ForUserAsync("text", 5, 6), nil, "for one")
			test.Equal(Filter.IsCleanAsync("text", 5), false, "and nothing passes")
		end
	end,

	["an empty text needs no answer"] = function(test: Cases.Test)
		answerWith(test, function(): any
			error("it is never asked")
		end)
		test.Equal(Filter.ForBroadcastAsync("", 5), "", "it stays empty")
		test.True(Filter.IsCleanAsync("", 5), "and passes")
	end,

	["wrong arguments are refused by name"] = function(test: Cases.Test)
		const all: any = Filter

		for _, name in { "ForBroadcastAsync", "ForUserAsync", "IsCleanAsync" } do
			test.Raises(function()
				all[name](5, 1, 1)
			end, `Filter.{name} expects a text`)

			for _, id in { "1", 1.5, 0 / 0 } :: { any } do
				test.Raises(function()
					all[name]("text", id, 1)
				end, `Filter.{name} expects a user id`)
			end
		end

		test.Raises(function()
			all.ForUserAsync("text", 1)
		end, "Filter.ForUserAsync expects a user id")
	end,
}
