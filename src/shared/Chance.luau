--[[
	Chance (Twill.Chance) - weighted draws, and the odds behind them.

	A weight says how often an entry comes up compared with the others, so weights need not
	add up to anything.

		const pool = Chance.new()

		pool:AddItem("common", 100)
		pool:AddItem("legendary", 1, 2)

		const prize = pool:Next(playerLuck)

	- Draws an entry, with or without luck.
	- Tells how likely each entry is, as a fraction of one.
	- Takes a round of SecureRandom, so that players can check the draw afterwards.

	Luck multiplies a weight by (1 + luck) ^ exponent, and each entry has an exponent of its
	own. Without one, the weight stays as it is. Where a draw costs something, show players
	its odds first.
]]

-- // VARIABLES // --
-- | Types | --
export type Source = Random | {
	NextNumber: (self: any) -> number,
}

export type Chance<T> = {
	AddItem: (self: Chance<T>, item: T, weight: number, luckExponent: number?) -> (),
	RemoveItem: (self: Chance<T>, item: T) -> (),
	Contains: (self: Chance<T>, item: T) -> boolean,
	Clear: (self: Chance<T>) -> (),
	IsEmpty: (self: Chance<T>) -> boolean,

	GetWeight: (self: Chance<T>, item: T, luckFactor: number?) -> number?,
	GetWeights: (self: Chance<T>, luckFactor: number?) -> { [T]: number },
	GetTotalWeight: (self: Chance<T>, luckFactor: number?) -> number,
	GetProbability: (self: Chance<T>, item: T, luckFactor: number?) -> number?,
	GetProbabilities: (self: Chance<T>, luckFactor: number?) -> { [T]: number },

	Next: (self: Chance<T>, luckFactor: number?) -> T?,
}

type Entry = {
	Weight: number,
	LuckExponent: number,
}

-- | State Management | --
const Chance = {}

const pool = {}
pool.__index = pool

-- // FUNCTIONS // --
-- | Private | --
--[[
	Returns the base every exponent is raised over, refusing a luck of -1 or less.

	@param luckFactor number? -- How much luck to apply; none when left out
	@return number -- The base, always above zero
	@error Bad luck -- Raised when the luck factor is not a number above minus one
]]
const function baseOf(luckFactor: number?): number
	const luck = if luckFactor ~= nil then luckFactor else 0
	assert(type(luck) == "number" and luck > -1 and luck < math.huge, "Chance expects a luck factor above -1")

	return 1 + luck
end

--[[
	Returns what one entry is worth once luck is applied. Every reading comes through here.

	@param entry Entry -- The entry to weigh
	@param base number -- The base luck is expressed as
	@return number -- What that entry is worth
]]
const function weigh(entry: Entry, base: number): number
	return if entry.Weight == 0 then 0 else entry.Weight * base ^ entry.LuckExponent
end

-- | Public | --
-- [ Pool ] --
--[[
	Adds an entry, or replaces it when it is there already.

	@param item T -- What to hand back when this entry is drawn
	@param weight number -- How often it should come up; zero or more
	@param luckExponent number? -- How far luck moves it; none when left out
	@error Bad entry -- Raised on a nil item, or a weight or exponent that is not a finite number
]]
function pool.AddItem(self: any, item: any, weight: number, luckExponent: number?)
	assert(item ~= nil and item == item, "Chance expects an item")
	assert(type(weight) == "number" and weight >= 0 and weight < math.huge, "Chance expects a weight of zero or more")

	const exponent = if luckExponent ~= nil then luckExponent else 0
	assert(
		type(exponent) == "number" and math.abs(exponent) < math.huge,
		"Chance expects a luck exponent that is a number"
	)

	if self.Entries[item] == nil then
		table.insert(self.Order, item)
	end

	self.Entries[item] = {
		Weight = weight,
		LuckExponent = exponent,
	}
	self.Dirty = true
end

--[[
	Takes an entry out of the pool, doing nothing when it was never there.

	@param item T -- The entry to take out
]]
function pool.RemoveItem(self: any, item: any)
	if self.Entries[item] ~= nil then
		self.Entries[item] = nil
		table.remove(self.Order, table.find(self.Order, item) :: number)
		self.Dirty = true
	end
end

--[[
	Reports whether the pool holds an entry.

	@param item T -- The entry to look for
	@return boolean -- True when the pool holds it
]]
function pool.Contains(self: any, item: any): boolean
	return self.Entries[item] ~= nil
end

--[[
	Takes every entry out, leaving the pool ready to be filled again.
]]
function pool.Clear(self: any)
	table.clear(self.Entries)
	table.clear(self.Order)
	self.Dirty = true
end

--[[
	Reports whether the pool holds nothing at all.

	@return boolean -- True when there is nothing to draw
]]
function pool.IsEmpty(self: any): boolean
	return next(self.Entries) == nil
end

--[[
	Returns what one entry is worth at the given luck.

	@param item T -- The entry to weigh
	@param luckFactor number? -- How much luck to apply; none when left out
	@return number? -- What it is worth, or nil when the pool does not hold it
	@error Bad luck -- Raised when the luck factor is not a number above minus one
]]
function pool.GetWeight(self: any, item: any, luckFactor: number?): number?
	const entry = self.Entries[item]

	if not entry then
		return nil
	end

	return weigh(entry, baseOf(luckFactor))
end

--[[
	Returns what every entry is worth at the given luck.

	@param luckFactor number? -- How much luck to apply; none when left out
	@return { [T]: number } -- A fresh table, safe to keep
	@error Bad luck -- Raised when the luck factor is not a number above minus one
]]
function pool.GetWeights(self: any, luckFactor: number?): { [any]: number }
	const base = baseOf(luckFactor)
	const weights = {}

	for item, entry in self.Entries do
		weights[item] = weigh(entry, base)
	end

	return weights
end

--[[
	Returns what the whole pool is worth at the given luck.

	@param luckFactor number? -- How much luck to apply; none when left out
	@return number -- What the pool is worth altogether
	@error Bad luck -- Raised when the luck factor is not a number above minus one
	@error Unweighable -- Raised when the entries together are too large to draw from
]]
function pool.GetTotalWeight(self: any, luckFactor: number?): number
	const base = baseOf(luckFactor)

	if not self.Dirty and self.Base == base then
		return self.Total
	end

	local total = 0

	for _, item in self.Order do
		total += weigh(self.Entries[item], base)
	end

	assert(total < math.huge, "Chance cannot draw from weights this large")

	self.Total = total
	self.Base = base
	self.Dirty = false

	return total
end

--[[
	Returns how likely one entry is at the given luck, as a fraction of one.

	@param item T -- The entry to measure
	@param luckFactor number? -- How much luck to apply; none when left out
	@return number? -- How likely it is, or nil when the pool does not hold it
	@error Bad luck -- Raised when the luck factor is not a number above minus one
]]
function pool.GetProbability(self: any, item: any, luckFactor: number?): number?
	const entry = self.Entries[item]

	if not entry then
		return nil
	end

	const total = pool.GetTotalWeight(self, luckFactor)

	if total <= 0 then
		return 0
	end

	return weigh(entry, baseOf(luckFactor)) / total
end

--[[
	Returns how likely every entry is at the given luck.

	@param luckFactor number? -- How much luck to apply; none when left out
	@return { [T]: number } -- A fresh table, empty when there is nothing to draw
	@error Bad luck -- Raised when the luck factor is not a number above minus one
]]
function pool.GetProbabilities(self: any, luckFactor: number?): { [any]: number }
	const total = pool.GetTotalWeight(self, luckFactor)
	const probabilities = {}

	if total <= 0 then
		return probabilities
	end

	const base = baseOf(luckFactor)

	for item, entry in self.Entries do
		probabilities[item] = weigh(entry, base) / total
	end

	return probabilities
end

--[[
	Draws one entry, each as likely as its share of the pool at the given luck.

	@param luckFactor number? -- How much luck to apply; none when left out
	@return T? -- The entry drawn, or nil when there was nothing to draw
	@error Bad luck -- Raised when the luck factor is not a number above minus one
]]
function pool.Next(self: any, luckFactor: number?): any
	const total = pool.GetTotalWeight(self, luckFactor)

	if total <= 0 then
		return nil
	end

	const base = baseOf(luckFactor)
	local drawn = self.Source:NextNumber() * total
	local last: any = nil

	for _, item in self.Order do
		const weight = weigh(self.Entries[item], base)

		if weight > 0 then
			last = item
			drawn -= weight

			if drawn <= 0 then
				return item
			end
		end
	end

	return last
end

--[[
	Returns how the pool reads in the output.

	@return string -- How many entries it holds, and what they weigh unaided
]]
function pool.__tostring(self: any): string
	local count = 0
	local weight = 0

	for _, entry in self.Entries do
		count += 1
		weight += entry.Weight
	end

	return `Chance<{count} entries, {weight} weight>`
end

-- [ Module ] --
--[[
	Makes a pool without entries.

	@param source Source? -- Where draws come from; an ordinary generator when left out
	@return Chance<T> -- An empty pool
	@error Bad source -- Raised when the source cannot be drawn from
]]
function Chance.new<T>(source: Source?): Chance<T>
	assert(
		source == nil
			or typeof(source) == "Random"
			or (type(source) == "table" and type((source :: any).NextNumber) == "function"),
		"Chance.new expects a Random or a Twill round"
	)

	return setmetatable({
		Source = source or Random.new(),
		Entries = {},
		Order = {},

		Total = 0,
		Base = 0,
		Dirty = true,
	}, pool) :: any
end

-- // INITIALIZATION // --
return table.freeze(Chance)
