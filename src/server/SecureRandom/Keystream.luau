--[[
	Keystream (internal to Twill.SecureRandom) - bytes that come out of a key, and that
	nobody can tell from chance without it.

	It is the keyed mode of BLAKE3 for a message of four bytes, written from the
	specification, https://github.com/BLAKE3-team/BLAKE3-specs. Such a message fits into
	one block, so the tree of BLAKE3 is not here.

	FLAGS joins CHUNK_START, CHUNK_END, ROOT, and KEYED_HASH. PLACES says where the order of
	the message puts its first word in each of the seven rounds; the other words are zero.
	QUARTERS holds the words that are mixed together, the columns first and then the
	diagonals.
]]

-- // VARIABLES // --
-- | Configuration | --
const BLOCK_BYTES = 64
const KEY_BYTES = 32
const MESSAGE_BYTES = 4
const START = { 0x6A09E667, 0xBB67AE85, 0x3C6EF372, 0xA54FF53A }
const FLAGS = 1 + 2 + 8 + 16
const PLACES = { 1, 6, 12, 10, 13, 11, 4 }
const QUARTERS = {
	{ 1, 5, 9, 13 },
	{ 2, 6, 10, 14 },
	{ 3, 7, 11, 15 },
	{ 4, 8, 12, 16 },
	{ 1, 6, 11, 16 },
	{ 2, 7, 12, 13 },
	{ 3, 8, 9, 14 },
	{ 4, 5, 10, 15 },
}

-- | State Management | --
const Keystream = {}

-- // FUNCTIONS // --
-- | Private | --
--[[
	Mixes a key and a message into one block.

	@param key buffer -- The key
	@param message number -- The message, a word of 32 bits
	@param index number -- Which block of the stream, from 0
	@param target buffer -- Where the block goes
	@param at number -- Where in it
]]
const function writeBlock(key: buffer, message: number, index: number, target: buffer, at: number)
	const state: { number } = table.create(16, 0)

	for place = 1, 8 do
		state[place] = buffer.readu32(key, (place - 1) * 4)
	end

	table.move(START, 1, 4, 9, state)
	state[13] = index
	state[15] = MESSAGE_BYTES
	state[16] = FLAGS

	for _, place in PLACES do
		for quarter, words in QUARTERS do
			const one, two, three, four = words[1], words[2], words[3], words[4]
			local a, b, c, d = state[one], state[two], state[three], state[four]

			a = bit32.bor(a + b + (if place == quarter * 2 - 1 then message else 0), 0)
			d = bit32.rrotate(bit32.bxor(d, a), 16)
			c = bit32.bor(c + d, 0)
			b = bit32.rrotate(bit32.bxor(b, c), 12)
			a = bit32.bor(a + b + (if place == quarter * 2 then message else 0), 0)
			d = bit32.rrotate(bit32.bxor(d, a), 8)
			c = bit32.bor(c + d, 0)
			b = bit32.rrotate(bit32.bxor(b, c), 7)

			state[one], state[two], state[three], state[four] = a, b, c, d
		end
	end

	for place = 1, 8 do
		const offset = at + (place - 1) * 4
		buffer.writeu32(target, offset, bit32.bxor(state[place], state[place + 8]))
		buffer.writeu32(target, offset + 32, bit32.bxor(state[place + 8], buffer.readu32(key, (place - 1) * 4)))
	end
end

-- | Public | --
--[[
	Returns the stream of a key and a message. A longer one begins with the shorter one.

	@param key buffer -- The key, of 32 bytes
	@param message number -- The message, a whole number below 2^32
	@param blocks number -- How many blocks of 64 bytes
	@return buffer -- The bytes
]]
function Keystream.Read(key: buffer, message: number, blocks: number): buffer
	assert(buffer.len(key) == KEY_BYTES, "a key has 32 bytes")
	const stream = buffer.create(blocks * BLOCK_BYTES)

	for index = 0, blocks - 1 do
		writeBlock(key, message, index, stream, index * BLOCK_BYTES)
	end

	return stream
end

-- // INITIALIZATION // --
return table.freeze(Keystream)
