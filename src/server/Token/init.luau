--[[
	Token (Twill.Token) - text that carries something, and proves that this game wrote it.

		Token.Configure({ Secret = secret })
		const code = Token.Issue("promo", { Grant = "starter" }, 7 * 86400)
		const payload, reason = Token.Read("promo", code)

	- Signs what it carries, what it is for, and how long it lasts.
	- Tells why a token is not good, and gives nothing of it then.

	Anybody who has a token can read it, and can use it until it ends. Write down who used
	it when it should work once. Every server that reads a token needs the same secret:
	make one with SecureRandom.Id(64), and keep it out of code that replicates.
]]

-- // VARIABLES // --
-- | Modules | --
const Seal = require("@self/Seal")
const Shared: any = require("./Link")

const Compress = Shared.Compress

-- | Configuration | --
const SHORTEST_SECRET = 32

-- | Types | --
--[[
	What tokens are signed with.

	@field Secret -- Text of 32 characters or more. Every server that reads the tokens needs the same one
]]
export type Config = {
	Secret: string,
}

export type Reason = "malformed" | "forged" | "expired" | "wrong audience"

-- | State Management | --
const Token = {}

-- // FUNCTIONS // --
-- | Private | --
--[[
	Refuses a call before Configure, and one without an audience.

	@param audience any -- The audience
	@param from string -- The function that was called
	@error Bad call -- Raised for either
]]
const function expectAudience(audience: any, from: string)
	if not Seal.IsSet() then
		error(`Token.{from} was called before Token.Configure`, 3)
	elseif type(audience) ~= "string" or audience == "" then
		error(`Token.{from} expects the audience of the token as text`, 3)
	end
end

-- | Public | --
--[[
	Sets the secret that every token is signed with. Call it once, in Init.

	@param config Config -- The secret
	@error Bad config -- Raised for a secret under 32 characters, another option, and a second call
]]
function Token.Configure(config: Config)
	const given: any = config
	assert(not Seal.IsSet(), "Token.Configure was called already")
	assert(type(given) == "table", "Token.Configure expects a table")

	for field in given do
		assert(field == "Secret", `Token.Configure has no option '{tostring(field)}'`)
	end

	assert(
		type(given.Secret) == "string" and #given.Secret >= SHORTEST_SECRET,
		`Secret of Token has to be text of {SHORTEST_SECRET} characters or more`
	)
	Seal.Set(given.Secret)
end

--[[
	Writes a token.

	@param audience string -- What it is for. Only a reader that names the same one takes it
	@param payload any -- What it carries, which anybody can read
	@param lifetime number? -- How many seconds it is good, or nothing for ever
	@return string -- The token
	@error Bad arguments -- Raised when an argument cannot be used, and before Configure
]]
function Token.Issue(audience: string, payload: any, lifetime: number?): string
	expectAudience(audience, "Issue")
	assert(
		lifetime == nil or (type(lifetime) == "number" and lifetime > 0 and lifetime < math.huge),
		"Token.Issue expects a lifetime above zero seconds, or nothing"
	)

	const body = Compress.Encode({
		A = audience,
		P = payload,
		E = if lifetime then os.time() + lifetime else nil,
	})

	return `{body}.{Seal.Mark(body)}`
end

--[[
	Reads a token, which may come from anybody.

	@param audience string -- What it has to be for
	@param token string -- The token
	@return any -- What it carries, or nothing when there is a reason
	@return Reason? -- Why it is not good, or nothing when it is
	@error Bad audience -- Raised when it is no text, and before Configure
]]
function Token.Read(audience: string, token: string): (any, Reason?)
	expectAudience(audience, "Read")
	const body, mark = string.match(if type(token) == "string" then token else "", "^(.*)%.(%x+)$")

	if not body or not mark then
		return nil, "malformed"
	elseif not Seal.Fits(body, mark) then
		return nil, "forged"
	end

	const held = Compress.Decode(body)

	if type(held) ~= "table" then
		return nil, "malformed"
	elseif held.A ~= audience then
		return nil, "wrong audience"
	elseif held.E and os.time() > held.E then
		return nil, "expired"
	end

	return held.P, nil
end

-- // INITIALIZATION // --
return table.freeze(Token)
