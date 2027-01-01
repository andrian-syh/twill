--[[
	Limit (Twill.Limit) - how often something may happen, for one caller or for each player.

	An allowance refills at its rate and never holds more than its burst. A rate below one is
	a cooldown: 0.25 permits one call every four seconds. The first call always passes.

		const allowance = Limit.PerPlayer(10)

		if not allowance:Take(player) then
			return
		end

	- Counts for one caller, or for every player apart, and for each key of theirs.
	- Forgets a player when they leave.
	- Tells when to write a log line about refusals, and how many there were.

	A flood of calls would also flood the log. Throttle answers once in an interval, with the
	number of calls since the last answer, so that one line stands for all of them.
]]

-- // VARIABLES // --
-- | Configuration | --
const ONLY = table.freeze({})

-- | Types | --
export type Bucket = {
	Take: (self: Bucket, amount: number?) -> boolean,
}

export type Allowance = {
	Take: (self: Allowance, player: Player, key: any?) -> boolean,
}

export type Throttle = (key: any, subKey: any?) -> number?

type Record = {
	Last: number,
	Since: number,
}

-- | State Management | --
const Limit = {}

const bucket = {}
bucket.__index = bucket

const allowance = {}
allowance.__index = allowance

const allowances: { any } = {}
const throttles: { { [any]: any } } = {}

local isWatching = false

-- // FUNCTIONS // --
-- | Private | --
--[[
	Reports whether a value is a number that is above zero and has an end.

	@param value any -- What was given
	@return boolean -- False also for NaN and infinity
]]
const function isAboveZero(value: any): boolean
	return type(value) == "number" and math.isfinite(value) and value > 0
end

--[[
	Forgets everything counted for a player.

	@param player Player -- Who has left
]]
const function forget(player: Player)
	for _, held in allowances do
		held.Held[player] = nil
	end

	for _, records in throttles do
		records[player] = nil
	end
end

--[[
	Reports whether a key is a player who is gone, and would never be forgotten.

	@param key any -- What is being counted
	@return boolean -- True for a player who has left
]]
const function isGone(key: any): boolean
	return typeof(key) == "Instance" and (key :: Instance):IsA("Player") and not key.Parent
end

--[[
	Forgets every player who leaves, from the first time there is one to forget.
	Outside the engine there is nobody to watch.
]]
const function watchLeaving()
	if isWatching or not game then
		return
	end

	isWatching = true

	game:GetService("Players").PlayerRemoving:Connect(function(player: Player)
		task.defer(forget, player)
	end)
end

-- | Public | --
-- [ Bucket ] --
--[[
	Spends from the allowance, after adding what it earned back since the last call.

	@param amount number? -- How much to spend; one when left out
	@return boolean -- False when there was not enough left to spend
	@error Bad amount -- Raised when the amount is not a number above zero
]]
function bucket.Take(self: any, amount: number?): boolean
	const cost = if amount == nil then 1 else amount
	assert(isAboveZero(cost), "Bucket:Take expects an amount above zero")

	const now = os.clock()

	self.Tokens = math.min(self.Burst, self.Tokens + (now - self.Last) * self.Rate)
	self.Last = now

	if self.Tokens < cost then
		return false
	end

	self.Tokens -= cost

	return true
end

-- [ Allowance ] --
--[[
	Spends one from the allowance of a player. Each key has an allowance of its own. A player who
	has left has nothing to spend.

	@param player Player -- Whose allowance to spend
	@param key any? -- What they are spending it on; a shared one when left out
	@return boolean -- False when that player has nothing left to spend on that key
	@error Not a player -- Raised when given anything else
]]
function allowance.Take(self: any, player: Player, key: any?): boolean
	assert(typeof(player) == "Instance" and player:IsA("Player"), "Allowance:Take expects a Player")

	if not player.Parent then
		return false
	end

	local held = self.Held[player]

	if not held then
		held = {}
		self.Held[player] = held
	end

	const name = if key ~= nil then key else ONLY
	const owned: Bucket = held[name] or Limit.new(self.Rate, self.Burst)
	held[name] = owned

	return owned:Take()
end

-- [ Module ] --
--[[
	Makes an allowance for one caller. It starts full.

	@param rate number -- Units earned back per second; must be above zero
	@param burst number? -- The most it will ever hold; the rate itself when left out
	@return Bucket -- An allowance for one caller
	@error Bad rate -- Raised when the rate is not a number above zero
]]
function Limit.new(rate: number, burst: number?): Bucket
	assert(isAboveZero(rate), "Limit.new expects a rate above zero")
	assert(burst == nil or isAboveZero(burst), "Limit.new expects a burst above zero")

	const ceiling = math.max(burst or rate, 1)

	return setmetatable({
		Rate = rate,
		Burst = ceiling,
		Tokens = ceiling,
		Last = os.clock(),
	}, bucket) :: any
end

--[[
	Makes an allowance for each player, which is forgotten when they leave.

	@param rate number -- Units earned back per second, per player; must be above zero
	@param burst number? -- The most one player's allowance will hold; the rate itself when left out
	@return Allowance -- An allowance covering every player
	@error Bad rate -- Raised when the rate is not a number above zero
]]
function Limit.PerPlayer(rate: number, burst: number?): Allowance
	assert(isAboveZero(rate), "Limit.PerPlayer expects a rate above zero")
	assert(burst == nil or isAboveZero(burst), "Limit.PerPlayer expects a burst above zero")
	watchLeaving()

	const self = setmetatable({
		Rate = rate,
		Burst = burst,
		Held = {},
	}, allowance)

	table.insert(allowances, self)

	return self :: any
end

--[[
	Returns a function that answers once in an interval, with how many calls there were since.
	Between two answers it returns nothing.

	@param interval number -- Seconds of quiet between one report and the next; must be above zero
	@return Throttle -- Takes a key, and a second one inside it; returns the number of calls, or nothing
	@error Bad interval -- Raised when the interval is not a number above zero
]]
function Limit.Throttle(interval: number): Throttle
	assert(isAboveZero(interval), "Limit.Throttle expects an interval above zero")
	watchLeaving()

	const records: { [any]: { [any]: Record } } = {}
	table.insert(throttles, records)

	return function(key: any, subKey: any?): number?
		if isGone(key) then
			return 1
		end

		const owner = if key ~= nil then key else ONLY
		local held = records[owner]

		if not held then
			held = {}
			records[owner] = held
		end

		const name = if subKey ~= nil then subKey else ONLY
		local record = held[name]

		if not record then
			record = { Last = -math.huge, Since = 0 }
			held[name] = record
		end

		record.Since += 1

		const now = os.clock()

		if now - record.Last < interval then
			return nil
		end

		const counted = record.Since

		record.Last = now
		record.Since = 0

		return counted
	end
end

-- // INITIALIZATION // --
return table.freeze(Limit)
