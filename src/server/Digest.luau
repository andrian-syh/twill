--[[
	Digest - the SHA-256 of a text, plain or with a key, written as hex.
]]

-- // VARIABLES // --
-- | Services | --
const EncodingService = game:GetService("EncodingService")

-- | Configuration | --
const BLOCK_BYTES = 64
const INNER = 0x36
const OUTER = 0x5C

-- | State Management | --
const Digest = {}

-- // FUNCTIONS // --
-- | Private | --
--[[
	Mixes a byte into every byte of a key.

	@param key string -- The key, as long as a block
	@param byte number -- The byte
	@return string -- The mixed key
]]
const function mix(key: string, byte: number): string
	return (
		string.gsub(key, "[%z\1-\255]", function(letter: string): string
			return string.char(bit32.bxor(string.byte(letter), byte))
		end)
	)
end

-- | Public | --
--[[
	Hashes a text.

	@param text string -- The text
	@return string -- The 32 bytes of its hash
]]
function Digest.Bytes(text: string): string
	return EncodingService:ComputeStringHash(text, Enum.HashAlgorithm.Sha256)
end

--[[
	Writes bytes as hex.

	@param bytes string -- The bytes
	@return string -- Two small letters or digits for each
]]
function Digest.ToHex(bytes: string): string
	return (
		string.gsub(bytes, "[%z\1-\255]", function(letter: string): string
			return string.format("%02x", string.byte(letter))
		end)
	)
end

--[[
	Hashes a text.

	@param text string -- The text
	@return string -- Its hash, as hex
]]
function Digest.Hash(text: string): string
	return Digest.ToHex(Digest.Bytes(text))
end

--[[
	Signs a text, as HMAC does.

	@param key string -- What only the signer knows
	@param text string -- The text
	@return string -- The signature, as hex
]]
function Digest.Sign(key: string, text: string): string
	const short = if #key > BLOCK_BYTES then Digest.Bytes(key) else key
	const block = short .. string.rep("\0", BLOCK_BYTES - #short)

	return Digest.ToHex(Digest.Bytes(mix(block, OUTER) .. Digest.Bytes(mix(block, INNER) .. text)))
end

-- // INITIALIZATION // --
return table.freeze(Digest)
