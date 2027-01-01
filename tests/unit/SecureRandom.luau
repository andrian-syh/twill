-- // VARIABLES // --
-- | Modules | --
const Cases = require("../harness/Cases")
const Keystream = require("../../src/server/SecureRandom/Keystream")
const Pool = require("../../src/server/SecureRandom/Pool")

-- | Configuration | --
const KEY = "whats the Elvish word for friend"
const OFFICIAL = "7671dde590c95d5ac9616651ff5aa0a27bee5913a348e053b8aa9108917fe070"
	.. "116c0acff3f0d1fa97ab38d813fd46506089118147d83393019b068a55d64625"
	.. "1ecf81105f798d76a10ae413f3d925787d6216a7eb444e510fd56916f1d753a5"
	.. "544ecf0072134a146b2615b42f50c179f56b8fae0788008e3e27c67482349e24"
	.. "9cb86a"
const STOCK_BYTES = 992

-- // FUNCTIONS // --
--[[
	Writes bytes as hex.

	@param bytes buffer -- The bytes
	@return string -- Two letters or digits for each
]]
const function hexOf(bytes: buffer): string
	return (
		string.gsub(buffer.tostring(bytes), "[%z\1-\255]", function(letter: string): string
			return string.format("%02x", string.byte(letter))
		end)
	)
end

--[[
	Opens a pool with known seeds.

	@param first string -- What its first seed begins with
	@return Pool.Pool -- The pool
	@return { string } -- The keys it gave when it asked for a seed
]]
const function newPool(first: string): (Pool.Pool, { string })
	const asked: { string } = {}

	return Pool.new(function(key: buffer): buffer
		table.insert(asked, hexOf(key))
		const seed = buffer.create(32)
		buffer.writestring(seed, 0, `{first}{#asked}`)

		return seed
	end),
		asked
end

-- // INITIALIZATION // --
return {
	["the stream is the one that BLAKE3 publishes for its tests"] = function(test: Cases.Test)
		const key = buffer.fromstring(KEY)
		const stream = hexOf(Keystream.Read(key, 0x03020100, 3))
		test.Equal(string.sub(stream, 1, #OFFICIAL), OFFICIAL, "the keyed hash of the bytes 0, 1, 2, 3")
		test.Equal(hexOf(Keystream.Read(key, 0x03020100, 1)), string.sub(stream, 1, 128), "a shorter one is its start")
		test.True(hexOf(Keystream.Read(key, 0xFFFFFFFF, 1)) ~= hexOf(Keystream.Read(key, 0, 1)), "the message counts")
		test.Raises(function()
			Keystream.Read(buffer.create(31), 0, 1)
		end, "a key has 32 bytes")
	end,

	["a pool gives every byte once, in any portion"] = function(test: Cases.Test)
		const whole = hexOf((newPool("a")):Take(5000))
		const parts: { string } = {}
		const other = newPool("a")
		local left = 5000
		local size = 0

		while left > 0 do
			const portion = math.min(size, left)
			table.insert(parts, hexOf(other:Take(portion)))
			left -= portion
			size = (size + 7) % 41
		end

		test.Equal(table.concat(parts), whole, "the portions make the same whole")
		test.True(hexOf((newPool("b")):Take(5000)) ~= whole, "another seed gives another one")

		const seen: { [string]: boolean } = {}
		local repeated = 0

		for at = 1, #whole, 32 do
			const piece = string.sub(whole, at, at + 31)
			repeated += if seen[piece] then 1 else 0
			seen[piece] = true
		end

		test.Equal(repeated, 0, "nothing comes twice")

		const words = newPool("a")
		test.Equal(words:Word(), buffer.readu32((newPool("a")):Take(4), 0), "a word is the next four bytes")
		test.Equal(buffer.len(words:Take(0)), 0, "no bytes")
	end,

	["what was taken is gone from the pool, and so is the key that made it"] = function(test: Cases.Test)
		const pool: any = newPool("a")
		const taken = pool:Take(40)
		pool:Word()
		const stock = buffer.tostring(pool.Stock)
		test.True(not string.find(stock, buffer.tostring(taken), 1, true), "the bytes are wiped")
		test.Equal(string.sub(stock, 1, 76), string.rep("\0", 76), "with the key and the word")
		const key = buffer.tostring(pool.Key)
		pool:Take(STOCK_BYTES)
		test.True(buffer.tostring(pool.Key) ~= key, "a refill changes the key")
		test.True(
			not string.find(buffer.tostring(pool.Stock), buffer.tostring(pool.Key), 1, true),
			"which is not in it"
		)
	end,

	["a pool asks for a new seed from time to time, and hands over the key it had"] = function(test: Cases.Test)
		const pool, asked = newPool("a")
		test.Equal(#asked, 0, "not before the first draw")
		pool:Word()
		test.Equal(asked, { string.rep("00", 32) }, "then once")
		pool:Take(STOCK_BYTES * 1023)
		test.Equal(#asked, 1, "and not for a while")
		pool:Take(STOCK_BYTES)
		test.Equal(#asked, 2, "until enough was taken")
		test.True(asked[2] ~= asked[1], "with the key it had, so that a poor seed takes nothing away")
	end,

	["its bits are even"] = function(test: Cases.Test)
		const pool = newPool("a")
		const ones = table.create(32, 0)

		for _ = 1, 20000 do
			const word = pool:Word()

			for bit = 1, 32 do
				ones[bit] += bit32.extract(word, bit - 1)
			end
		end

		for bit, count in ones do
			test.True(math.abs(count - 10000) < 400, `bit {bit} was set {count} times of 20000`)
		end
	end,
}
