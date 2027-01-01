--[[
	Seal - holds the secret of Token, and signs with it.
]]

-- // VARIABLES // --
-- | Modules | --
const Digest = require("../Digest")

-- | Configuration | --
const MARK_LETTERS = 32

-- | State Management | --
const Seal = {}

local secret: string? = nil

-- // FUNCTIONS // --
-- | Public | --
--[[
	Sets the secret.

	@param text string -- The secret
]]
function Seal.Set(text: string)
	secret = text
end

--[[
	Tells whether there is a secret.

	@return boolean -- Whether there is
]]
function Seal.IsSet(): boolean
	return secret ~= nil
end

--[[
	Signs a text.

	@param text string -- The text
	@return string -- The mark
]]
function Seal.Mark(text: string): string
	return string.sub(Digest.Sign(secret :: string, text), 1, MARK_LETTERS)
end

--[[
	Tells whether a mark belongs to a text. It takes as long for a mark that is nearly
	right as for one that is not.

	@param text string -- The text
	@param mark string -- The mark
	@return boolean -- Whether it does
]]
function Seal.Fits(text: string, mark: string): boolean
	const right = Seal.Mark(text)
	local difference = bit32.bxor(#mark, #right)

	for index = 1, #right do
		difference = bit32.bor(difference, bit32.bxor(string.byte(right, index), string.byte(mark, index) or 0))
	end

	return difference == 0
end

-- // INITIALIZATION // --
return table.freeze(Seal)
