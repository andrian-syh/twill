--[[
	Pool (internal to Twill.SecureRandom) - a stock of bytes that nobody can predict.

	Each refill makes the next key as well, and bytes are wiped when they are taken. So
	whoever reads the memory of a server later learns nothing about earlier draws.
]]

-- // VARIABLES // --
-- | Modules | --
const Keystream = require("./Keystream")

-- | Configuration | --
const KEY_BYTES = 32
const WORD_BYTES = 4
const REFILL_BLOCKS = 16
const REFILLS_PER_SEED = 1024

-- | Types | --
--[[
	@field Take -- Returns that many bytes
	@field Word -- Returns a whole number below 2^32
]]
export type Pool = {
	Take: (self: Pool, count: number) -> buffer,
	Word: (self: Pool) -> number,
}

-- | State Management | --
const Pool = {}

const pool = {}
pool.__index = pool

-- // FUNCTIONS // --
-- | Private | --
--[[
	Makes new bytes, and the key of the bytes after them.

	@param self any -- The pool
]]
const function refill(self: any)
	if self.Refills % REFILLS_PER_SEED == 0 then
		self.Key = self.Seed(self.Key)
	end

	const stream = Keystream.Read(self.Key, 0, REFILL_BLOCKS)
	self.Key = buffer.create(KEY_BYTES)
	buffer.copy(self.Key, 0, stream, 0, KEY_BYTES)
	buffer.fill(stream, 0, 0, KEY_BYTES)
	self.Stock = stream
	self.At = KEY_BYTES
	self.Refills += 1
end

-- | Public | --
--[[
	Takes bytes.

	@param count number -- How many
	@return buffer -- The bytes
]]
function pool.Take(self: any, count: number): buffer
	const taken = buffer.create(count)
	local filled = 0

	while filled < count do
		if self.At >= buffer.len(self.Stock) then
			refill(self)
		end

		const size = math.min(count - filled, buffer.len(self.Stock) - self.At)
		buffer.copy(taken, filled, self.Stock, self.At, size)
		buffer.fill(self.Stock, self.At, 0, size)
		self.At += size
		filled += size
	end

	return taken
end

--[[
	Takes a word of 32 bits.

	@return number -- The word
]]
function pool.Word(self: any): number
	if self.At + WORD_BYTES > buffer.len(self.Stock) then
		refill(self)
	end

	const word = buffer.readu32(self.Stock, self.At)
	buffer.writeu32(self.Stock, self.At, 0)
	self.At += WORD_BYTES

	return word
end

--[[
	Opens a pool. It asks for a seed at the first draw, and again from time to time.

	@param seed (key: buffer) -> buffer -- Returns 32 bytes made from the key so far and from something new
	@return Pool -- The pool
]]
function Pool.new(seed: (key: buffer) -> buffer): Pool
	return setmetatable({
		Seed = seed,
		Key = buffer.create(KEY_BYTES),
		Stock = buffer.create(0),
		At = 0,
		Refills = 0,
	}, pool) :: any
end

-- // INITIALIZATION // --
return table.freeze(Pool)
