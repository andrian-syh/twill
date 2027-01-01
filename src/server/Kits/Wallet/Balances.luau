--[[
	Balances - the rules of Wallet, over plain tables.

	Each change checks everything, and then writes once. A reason is a fixed code.
]]

-- // VARIABLES // --
-- | Modules | --
const Common = require("../Common")
const Shared: any = require("../../Link")

const BigNumber = Shared.BigNumber

-- | Configuration | --
const LARGEST = 2 ^ 53
const MOST_DIGITS = 1000

-- | Types | --
export type Data = { [string]: any }
export type Amount = any
export type Balance = any

--[[
	What a currency is.

	@field Big -- Whether it can grow past 2^53. Its balances are big numbers
	@field Max -- The largest balance, 2^53 when left out, and no limit for a big one
	@field Tradeable -- false keeps it out of trades
	@field Track -- Whether the economy dashboard of Roblox hears of it. Five currencies can
]]
export type Definition = {
	Big: boolean?,
	Max: Amount?,
	Tradeable: boolean?,
	Track: boolean?,
}

export type Rules = {
	Field: string,
	Currencies: { [string]: Definition },
	Ceilings: { [string]: Balance },
}

export type Kind = Common.Kind

-- | State Management | --
const Balances = {}
const ZERO = table.freeze(BigNumber.new(0))

-- // FUNCTIONS // --
-- | Private | --
--[[
	Tells whether a value is a whole number that is counted exactly.

	@param value any -- The value
	@param least number -- The lowest one that counts
	@return boolean -- Whether it is
]]
const function isWhole(value: any, least: number): boolean
	return type(value) == "number" and value % 1 == 0 and value >= least and value <= LARGEST
end

--[[
	Tells whether a value is a big number of zero or more.

	@param value any -- The value
	@return boolean -- Whether it is
]]
const function isBig(value: any): boolean
	return BigNumber.Is(value) and not BigNumber.LessThan(value, ZERO)
end

--[[
	Returns what is saved of a currency.

	@param rules Rules -- The rules
	@param data Data -- The data
	@param currency string -- The currency
	@return Balance? -- The balance, or nothing when it is damaged
]]
const function heldOf(rules: Rules, data: Data, currency: string): Balance?
	const wallet = data[rules.Field]
	const saved = if type(wallet) == "table" then wallet[currency] else nil
	const isSound = wallet == nil or type(wallet) == "table"
	const usesBig = rules.Currencies[currency].Big == true

	if not isSound then
		return nil
	elseif saved == nil then
		return if usesBig then ZERO else 0
	elseif isWhole(saved, 0) then
		return if usesBig then BigNumber.new(saved) else saved
	end

	return if usesBig and isBig(saved) then saved else nil
end

--[[
	Writes a balance.

	@param rules Rules -- The rules
	@param data Data -- The data
	@param currency string -- The currency
	@param balance Balance -- The balance
]]
const function write(rules: Rules, data: Data, currency: string, balance: Balance)
	const wallet = data[rules.Field] or {}
	wallet[currency] = balance
	data[rules.Field] = wallet
end

--[[
	Tells whether an amount of a currency is more than another one.

	@param definition Definition -- The currency
	@param first any -- The amount
	@param second any -- The other one
	@return boolean -- Whether it is
]]
const function isMore(definition: Definition, first: any, second: any): boolean
	return if definition.Big then BigNumber.LessThan(second, first) else first > second
end

--[[
	Tells whether adding to a balance would pass its ceiling.

	@param definition Definition -- The currency
	@param balance any -- The balance
	@param amount any -- What is added
	@param ceiling any -- The ceiling, or nothing
	@return boolean -- Whether it would
]]
const function passes(definition: Definition, balance: any, amount: any, ceiling: any): boolean
	if ceiling == nil then
		return false
	end

	return if definition.Big
		then BigNumber.LessThan(ceiling, BigNumber.Add(balance, amount))
		else amount > ceiling - balance
end

-- | Public | --
-- [ Amounts ] --
--[[
	Reads an amount of a currency.

	@param definition Definition -- The currency
	@param value any -- The amount: a whole number, and for a big currency also digits or a big number
	@param least number -- 1 for an amount, and 0 for a balance
	@return Balance? -- The amount, or nothing when it is none
]]
function Balances.Read(definition: Definition, value: any, least: number): Balance?
	if not definition.Big then
		return if isWhole(value, least) then value else nil
	end

	const isDigits = type(value) == "string" and #value <= MOST_DIGITS and string.find(value, "^%d+$") ~= nil
	const big = if isDigits or isWhole(value, 0) then BigNumber.new(value) elseif isBig(value) then value else nil

	return if big and not (least > 0 and BigNumber.Equals(big, ZERO)) then big else nil
end

-- [ Changes ] --
--[[
	Adds to a balance.

	@param rules Rules -- The rules
	@param data Data -- The data
	@param currency string -- The currency
	@param amount Amount -- What to add
	@return boolean -- Whether it was added
	@return string? -- Why not
	@return Balance? -- The balance after it
]]
function Balances.Add(rules: Rules, data: Data, currency: string, amount: Amount): (boolean, string?, Balance?)
	const definition = rules.Currencies[currency]

	if not definition then
		return false, "unknown currency", nil
	end

	const adding = Balances.Read(definition, amount, 1)
	const held = heldOf(rules, data, currency)

	if adding == nil then
		return false, "bad amount", nil
	elseif held == nil then
		return false, "damaged", nil
	elseif passes(definition, held, adding, rules.Ceilings[currency]) then
		return false, "over limit", nil
	end

	const total = if definition.Big then BigNumber.Add(held, adding) else held + adding
	write(rules, data, currency, total)

	return true, nil, total
end

--[[
	Takes from a balance.

	@param rules Rules -- The rules
	@param data Data -- The data
	@param currency string -- The currency
	@param amount Amount -- What to take
	@return boolean -- Whether it was taken
	@return string? -- Why not
	@return Balance? -- The balance after it
]]
function Balances.Spend(rules: Rules, data: Data, currency: string, amount: Amount): (boolean, string?, Balance?)
	const definition = rules.Currencies[currency]

	if not definition then
		return false, "unknown currency", nil
	end

	const spending = Balances.Read(definition, amount, 1)
	const held = heldOf(rules, data, currency)

	if spending == nil then
		return false, "bad amount", nil
	elseif held == nil then
		return false, "damaged", nil
	elseif isMore(definition, spending, held) then
		return false, "not enough", nil
	end

	const left = if definition.Big then BigNumber.Subtract(held, spending) else held - spending
	write(rules, data, currency, left)

	return true, nil, left
end

--[[
	Gives a balance a value, also one that is damaged.

	@param rules Rules -- The rules
	@param data Data -- The data
	@param currency string -- The currency
	@param balance Amount -- The value
	@return boolean -- Whether it was written
	@return string? -- Why not
	@return Balance? -- The balance after it
]]
function Balances.Set(rules: Rules, data: Data, currency: string, balance: Amount): (boolean, string?, Balance?)
	const definition = rules.Currencies[currency]

	if not definition then
		return false, "unknown currency", nil
	end

	const wanted = Balances.Read(definition, balance, 0)
	const ceiling = rules.Ceilings[currency]

	if wanted == nil then
		return false, "bad amount", nil
	elseif data[rules.Field] ~= nil and type(data[rules.Field]) ~= "table" then
		return false, "damaged", nil
	elseif ceiling ~= nil and isMore(definition, wanted, ceiling) then
		return false, "over limit", nil
	end

	const kept = if definition.Big then BigNumber.Add(wanted, ZERO) else wanted
	write(rules, data, currency, kept)

	return true, nil, kept
end

-- [ Reads ] --
--[[
	Returns a balance.

	@param rules Rules -- The rules
	@param data Data -- The data
	@param currency string -- The currency
	@return Balance -- The balance, and zero for one that is not there, unknown, or damaged
]]
function Balances.Get(rules: Rules, data: Data, currency: string): Balance
	const definition = rules.Currencies[currency]

	if not definition then
		return 0
	elseif definition.Big then
		return BigNumber.Add(heldOf(rules, data, currency) or ZERO, ZERO)
	end

	return heldOf(rules, data, currency) or 0
end

--[[
	Tells whether a balance covers an amount.

	@param rules Rules -- The rules
	@param data Data -- The data
	@param currency string -- The currency
	@param amount Amount -- The amount
	@return boolean -- Whether it does
]]
function Balances.Covers(rules: Rules, data: Data, currency: string, amount: Amount): boolean
	const definition = rules.Currencies[currency]

	if not definition then
		return false
	end

	const needed = Balances.Read(definition, amount, 1)
	const held = heldOf(rules, data, currency)

	return needed ~= nil and held ~= nil and not isMore(definition, needed, held)
end

--[[
	Checks every saved balance.

	@param rules Rules -- The rules
	@param data Data -- The data
	@return boolean -- Whether all of them are sound
	@return string? -- Which one is not, in a sentence
]]
function Balances.Check(rules: Rules, data: Data): (boolean, string?)
	const wallet = data[rules.Field]

	if wallet ~= nil and type(wallet) ~= "table" then
		return false, `'{rules.Field}' is a {type(wallet)} and not a table`
	end

	for currency, saved in wallet or {} do
		if type(currency) ~= "string" or not (isWhole(saved, 0) or isBig(saved)) then
			return false, `'{rules.Field}.{tostring(currency)}' is no balance`
		end
	end

	return true, nil
end

-- [ Trading ] --
--[[
	Makes a currency something that players can trade.

	@param rules Rules -- The rules
	@param currency string -- The currency
	@return Kind -- How a trade counts, takes, and gives it
]]
function Balances.Kind(rules: Rules, currency: string): Kind
	return (
		table.freeze({
			Named = false,
			Single = false,

			Has = function(data: Data, _id: string, amount: number): boolean
				return rules.Currencies[currency].Tradeable ~= false and Balances.Covers(rules, data, currency, amount)
			end,

			Take = function(data: Data, _id: string, amount: number): any
				const isTaken, reason = Balances.Spend(rules, data, currency, amount)

				if not isTaken then
					error(reason, 0)
				end

				return amount
			end,

			Give = function(data: Data, _id: string, amount: number)
				const isGiven, reason = Balances.Add(rules, data, currency, amount)

				if not isGiven then
					error(reason, 0)
				end
			end,
		}) :: any
	) :: Kind
end

-- // INITIALIZATION // --
return table.freeze(Balances)
