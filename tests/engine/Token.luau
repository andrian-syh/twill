-- // VARIABLES // --
-- | Modules | --
const Cases = require("@game/ReplicatedStorage/TwillTests/Cases")
const Digest = require("@game/ServerScriptService/Twill/Digest")
const Twill = require("@game/ServerScriptService/Twill")

const Token = Twill.Token

-- | Configuration | --
const SECRET = "a secret of the specs, long enough"

-- // INITIALIZATION // --
const early: { string } = {}
const refused: { string } = {}
const wrong: { { any } } = {
	{ 5, "expects a table" },
	{ {}, "Secret of Token" },
	{ { Secret = "short" }, "Secret of Token" },
	{ { Secret = SECRET, Key = 1 }, "no option 'Key'" },
}

for index, name in { "Issue", "Read" } do
	early[index] = tostring(select(2, pcall((Token :: any)[name], "a", "b")))
end

for index, case in wrong do
	refused[index] = tostring(select(2, pcall(Token.Configure :: any, case[1])))
end

Token.Configure({ Secret = SECRET })

return {
	["a secret that is too short is refused, and so is a call without one"] = function(test: Cases.Test)
		test.True(string.find(early[1], "Token.Issue was called before", 1, true), early[1])
		test.True(string.find(early[2], "Token.Read was called before", 1, true), early[2])

		for index, case in wrong do
			test.True(string.find(refused[index], case[2], 1, true), refused[index])
		end

		test.Raises(function()
			Token.Configure({ Secret = SECRET })
		end, "was called already")
	end,

	["what goes in comes out"] = function(test: Cases.Test)
		for _, payload in
			{ { Grant = "starter", List = { 1, 2 } }, "text", 5, false, { At = Vector3.new(1, 2, 3) } } :: { any }
		do
			const token = Token.Issue("promo", payload)
			test.Equal({ Token.Read("promo", token) }, { payload }, "without a reason")
		end

		test.Equal({ Token.Read("promo", Token.Issue("promo", nil)) }, {}, "nothing is something to carry too")
	end,

	["whatever was changed is refused"] = function(test: Cases.Test)
		const token = Token.Issue("promo", { Coins = 1 })
		const body, mark = string.match(token, "^(.*)%.(%x+)$")
		test.True(body and #(mark :: string) == 32, "the mark has 32 letters")
		test.Equal(string.sub(Digest.Sign(SECRET, body :: string), 1, 32), mark, "and is the same signature")

		for index = 1, #token do
			const letter = string.sub(token, index, index)
			const other = if letter == "a" then "b" else "a"
			const changed = string.sub(token, 1, index - 1) .. other .. string.sub(token, index + 1)
			const payload, reason = Token.Read("promo", changed)
			test.True(payload == nil and (reason == "forged" or reason == "malformed"), `letter {index}: {reason}`)
		end

		for _, text in
			{ `{body}.{string.sub(mark :: string, 1, 31)}`, `{body}.{mark}0`, `{body}.{string.upper(mark :: string)}` }
		do
			test.Equal(select(2, Token.Read("promo", text)), "forged", "a mark that nearly fits")
		end

		for _, text in { "", "abc", ".", 5, {}, `{body}.` } :: { any } do
			test.Equal({ Token.Read("promo", text) }, { nil, "malformed" } :: { any }, `'{tostring(text)}' is no token`)
		end

		const nonsense = "not packed"
		test.Equal(
			select(2, Token.Read("promo", `{nonsense}.{string.sub(Digest.Sign(SECRET, nonsense), 1, 32)}`)),
			"malformed",
			"signed nonsense"
		)
	end,

	["it is good for one audience, and for its time"] = function(test: Cases.Test)
		const token = Token.Issue("promo", 5)
		test.Equal({ Token.Read("other", token) }, { nil, "wrong audience" } :: { any }, "another audience")
		const short = Token.Issue("promo", 5, 1)
		test.Equal(Token.Read("promo", short), 5, "it is good at first")
		test.Eventually(function()
			return select(2, Token.Read("promo", short)) == "expired"
		end, "and then ends")
		test.Equal(Token.Read("promo", Token.Issue("promo", 5, 3600)), 5, "a longer one goes on")
	end,

	["wrong arguments are refused by name"] = function(test: Cases.Test)
		for _, audience in { "", 5 } :: { any } do
			test.Raises(function()
				Token.Issue(audience, 1)
			end, "Token.Issue expects the audience")
			test.Raises(function()
				Token.Read(audience, "a.b")
			end, "Token.Read expects the audience")
		end

		for _, lifetime in { 0, -1, 0 / 0, math.huge, "5" } :: { any } do
			test.Raises(function()
				Token.Issue("promo", 1, lifetime)
			end, "Token.Issue expects a lifetime")
		end
	end,
}
