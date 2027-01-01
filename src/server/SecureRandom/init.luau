--[[
	SecureRandom (Twill.SecureRandom) - draws nobody can predict, and draws anybody can check.

		const round = SecureRandom.Commit()
		announce(round.Commitment)
		const prize = round:Pick(prizes)
		announce(round:Reveal())

	- Draws bytes, whole numbers, fractions, and text, and picks from a list.
	- Opens a round that is promised before it draws and revealed afterwards.
	- Draws a revealed round again, in the same order, and checks it against its promise.

	A round is keyed BLAKE3 over its seed, so others can work it out as well. For draws
	with weights, give a round to Chance. Bytes come from the random ids of Roblox, and
	nobody can predict them as long as nobody can predict those.
]]

-- // VARIABLES // --
-- | Services | --
const HttpService = game:GetService("HttpService")

-- | Modules | --
const Digest = require("./Digest")
const Keystream = require("@self/Keystream")
const Pool = require("@self/Pool")

-- | Configuration | --
const SEED_BYTES = 32
const SEED_IDS = 8
const WORDS = 2 ^ 32
const HIGH_WORDS = 2 ^ 21
const FRACTIONS = 2 ^ 53
const LETTERS = "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789"

-- | Types | --
--[[
	@field Commitment -- What to publish before the draws
]]
export type Round = {
	Commitment: string,
	Int: (self: Round, min: number, max: number) -> number,
	NextNumber: (self: Round) -> number,
	Pick: <T>(self: Round, list: { T }) -> T,
	Reveal: (self: Round) -> string,
}

-- | State Management | --
const SecureRandom = {}

const round = {}
round.__index = round

-- // FUNCTIONS // --
-- | Private | --
--[[
	Returns how many whole numbers two bounds hold.

	@param min any -- The lowest
	@param max any -- The highest
	@param from string -- The function that was called
	@return number -- How many
	@error Bad bounds -- Raised for bounds that are not whole, are the wrong way round, or hold too many
]]
const function spanOf(min: any, max: any, from: string): number
	for _, bound in { min or false, max or false } :: { any } do
		if type(bound) ~= "number" or bound % 1 ~= 0 or math.abs(bound) > FRACTIONS then
			error(`{from} expects whole numbers as its bounds`, 3)
		end
	end

	if max < min then
		error(`{from} expects the lowest bound first, and got {min} and {max}`, 3)
	elseif max - min >= WORDS then
		error(`{from} draws from at most {WORDS} numbers`, 3)
	end

	return max - min + 1
end

--[[
	Returns the length of a list.

	@param list any -- The list
	@param from string -- The function that was called
	@return number -- How many it holds
	@error Bad list -- Raised for anything but a list without gaps
]]
const function lengthOf(list: any, from: string): number
	local count = 0

	for key in if type(list) == "table" then list else { [false] = true } :: any do
		count += if type(key) == "number" then 1 else math.huge
	end

	if count == math.huge or count ~= #list then
		error(`{from} expects a list without gaps`, 3)
	end

	return count
end

--[[
	Returns a whole number below a span, each as likely as the others.

	@param span number -- The span
	@param draw () -> number -- Gives a word of 32 bits
	@return number -- From 0 to one below the span
]]
const function below(span: number, draw: () -> number): number
	const unfair = WORDS % span
	local word = draw()

	while word < unfair do
		word = draw()
	end

	return word % span
end

--[[
	Makes the seed of the pool. What nobody can guess are the random ids of Roblox, of
	122 bits each; the rest only keeps two servers apart.

	@param key buffer -- The key of the pool so far
	@return buffer -- The seed, of 32 bytes
]]
const function gatherSeed(key: buffer): buffer
	const parts: { string } = { buffer.tostring(key), game.JobId, tostring(game.PlaceId) }

	for _ = 1, SEED_IDS do
		table.insert(parts, HttpService:GenerateGUID(false))
		table.insert(parts, string.format("%.17g", os.clock()))
	end

	table.insert(parts, tostring(DateTime.now().UnixTimestampMillis))
	table.insert(parts, string.format("%.17g", Random.new():NextNumber()))
	table.insert(parts, tostring(parts))

	return buffer.fromstring(Digest.Bytes(table.concat(parts, "|")))
end

const pool = Pool.new(gatherSeed)

--[[
	Returns a word that nobody can predict.

	@return number -- The word
]]
const function drawWord(): number
	return pool:Word()
end

--[[
	Returns a fraction with all 53 bits that a number holds.

	@param draw () -> number -- Gives a word of 32 bits
	@return number -- From 0 up to 1, and never 1
]]
const function fraction(draw: () -> number): number
	const high = draw() % HIGH_WORDS

	return (high * WORDS + draw()) / FRACTIONS
end

--[[
	Returns the next word of a round.

	@param self any -- The round
	@return number -- The word
]]
const function nextWord(self: any): number
	if self.At + 4 > buffer.len(self.Block) then
		self.Index += 1
		self.Block = Keystream.Read(self.Seed, self.Index, 1)
		self.At = 0
	end

	const word = buffer.readu32(self.Block, self.At)
	self.At += 4

	return word
end

--[[
	Reads a seed that was revealed.

	@param seed any -- The seed, as hex
	@return buffer? -- Its bytes, or nothing when it is no seed
]]
const function readSeed(seed: any): buffer?
	if type(seed) ~= "string" or #seed ~= SEED_BYTES * 2 or string.find(seed, "%X") then
		return nil
	end

	const bytes = buffer.create(SEED_BYTES)

	for index = 0, SEED_BYTES - 1 do
		buffer.writeu8(bytes, index, tonumber(string.sub(seed, index * 2 + 1, index * 2 + 2), 16) :: number)
	end

	return bytes
end

--[[
	Makes a round.

	@param seed buffer -- What its draws come from
	@return Round -- The round
]]
const function newRound(seed: buffer): Round
	return setmetatable({
		Commitment = Digest.Hash(buffer.tostring(seed)),
		Seed = seed,
		Index = 0,
		Block = buffer.create(0),
		At = 0,
	}, round) :: any
end

-- | Public | --
-- [ Round ] --
--[[
	Draws a whole number of this round.

	@param min number -- The lowest
	@param max number -- The highest
	@return number -- One from both and between them
	@error Bad bounds -- Raised for bounds that cannot be used
]]
function round.Int(self: any, min: number, max: number): number
	return min + below(spanOf(min, max, "Round:Int"), function(): number
		return nextWord(self)
	end)
end

--[[
	Draws a fraction of this round, which is what Chance asks a round for.

	@return number -- From 0 up to 1, and never 1
]]
function round.NextNumber(self: any): number
	return fraction(function(): number
		return nextWord(self)
	end)
end

--[[
	Picks from a list with this round.

	@param list { any } -- The list
	@return any -- One of them, each as likely as the others
	@error Bad list -- Raised for an empty list, and for anything but a list
]]
function round.Pick(self: any, list: { any }): any
	assert(lengthOf(list, "Round:Pick") > 0, "Round:Pick expects a list with something in it")

	return list[round.Int(self, 1, #list)]
end

--[[
	Returns the seed of this round. Whoever has it knows every draw, so publish it only
	when the round is over.

	@return string -- The seed, as hex
]]
function round.Reveal(self: any): string
	return Digest.ToHex(buffer.tostring(self.Seed))
end

-- [ Draws ] --
--[[
	Draws bytes.

	@param count number -- How many
	@return buffer -- The bytes
	@error Bad count -- Raised for anything but a whole number of 0 or more
]]
function SecureRandom.Bytes(count: number): buffer
	assert(
		type(count) == "number" and count >= 0 and count % 1 == 0,
		"SecureRandom.Bytes expects a whole number of bytes"
	)

	return pool:Take(count)
end

--[[
	Draws a whole number.

	@param min number -- The lowest
	@param max number -- The highest
	@return number -- One from both and between them
	@error Bad bounds -- Raised for bounds that cannot be used
]]
function SecureRandom.Int(min: number, max: number): number
	return min + below(spanOf(min, max, "SecureRandom.Int"), drawWord)
end

--[[
	Draws a fraction.

	@param min number? -- The lowest, 0 when left out
	@param max number? -- The highest, 1 when left out
	@return number -- One between them
	@error Bad bounds -- Raised when a bound is not finite, or the lowest is above the highest
]]
function SecureRandom.Number(min: number?, max: number?): number
	const low = if min == nil then 0 else min
	const high = if max == nil then 1 else max
	assert(
		type(low) == "number" and type(high) == "number" and high >= low and math.isfinite(high - low),
		"SecureRandom.Number expects two finite numbers, the lowest first"
	)

	return low + fraction(drawWord) * (high - low)
end

--[[
	Picks from a list.

	@param list { T } -- The list
	@return T -- One of them, each as likely as the others
	@error Bad list -- Raised for an empty list, and for anything but a list
]]
function SecureRandom.Pick<T>(list: { T }): T
	assert(lengthOf(list, "SecureRandom.Pick") > 0, "SecureRandom.Pick expects a list with something in it")

	return list[SecureRandom.Int(1, #list)]
end

--[[
	Puts a list into another order, each as likely as the others.

	@param list { T } -- The list, which is changed
	@return { T } -- The same list
	@error Bad list -- Raised for anything but a list
]]
function SecureRandom.Shuffle<T>(list: { T }): { T }
	for index = lengthOf(list, "SecureRandom.Shuffle"), 2, -1 do
		const other = SecureRandom.Int(1, index)
		list[index], list[other] = list[other], list[index]
	end

	return list
end

--[[
	Makes text of letters and digits that nobody can guess.

	@param length number -- How many characters
	@return string -- The text
	@error Bad length -- Raised for anything but a whole number above zero
]]
function SecureRandom.Id(length: number): string
	assert(
		type(length) == "number" and length > 0 and length % 1 == 0,
		"SecureRandom.Id expects a whole number of characters above zero"
	)

	const letters: { string } = table.create(length) :: any

	for index = 1, length do
		const at = SecureRandom.Int(1, #LETTERS)
		letters[index] = string.sub(LETTERS, at, at)
	end

	return table.concat(letters)
end

-- [ Rounds ] --
--[[
	Opens a round. Publish its Commitment before it draws.

	@return Round -- The round
]]
function SecureRandom.Commit(): Round
	return newRound(pool:Take(SEED_BYTES))
end

--[[
	Opens a round again that was revealed. It draws the same, in the same order.

	@param seed string -- What the round revealed
	@return Round -- The round
	@error Bad seed -- Raised for text that is no seed
]]
function SecureRandom.Replay(seed: string): Round
	return newRound(assert(readSeed(seed), "SecureRandom.Replay expects the seed that a round revealed"))
end

--[[
	Tells whether a seed is the one that was promised.

	@param commitment string -- What was published before the draws
	@param seed string -- What was revealed after them
	@return boolean -- Whether they belong together
]]
function SecureRandom.Verify(commitment: string, seed: string): boolean
	const bytes = readSeed(seed)

	return bytes ~= nil and Digest.Hash(buffer.tostring(bytes)) == commitment
end

-- // INITIALIZATION // --
return table.freeze(SecureRandom)
