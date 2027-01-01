--[[
	Wallet (Twill.Kits.Wallet on the server) - currencies that a player earns and spends.

		Wallet.Configure({
			Currencies = { Coins = {}, Gems = { Max = 100000, Track = true }, Cash = { Big = true } },
		})

		const isPaid, reason = Wallet.Spend(player, "Coins", 250, "Shop")

	- Adds and spends all of an amount or nothing, and says why not.
	- Counts exactly: whole numbers up to 2^53, and of any size for a big currency.
	- Moves an amount from one player to another.
	- Tells about a change once it is certain to stay.
	- Reports a tracked currency to the economy dashboard of Roblox.
	- Checks saved balances for the Validate of Data, and lends its currencies to Trade.

	Nothing here waits. To buy something, spend and give inside one Data.Transact. What a
	player starts with belongs into the template of Data.
]]

-- // VARIABLES // --
-- | Modules | --
const Balances = require("@self/Balances")
const Common = require("./Common")
const Data = require("../Data")
const Link = require("../Link")
const Platform = require("../Platform")

const Shared: any = Link
const BigNumber = Shared.BigNumber
const Signal = Shared.Signal

-- | Configuration | --
const FIELD = Shared["Kits/Fields"].Wallet
const MOST_TRACKED = 5
const OPTIONS = table.freeze({ Currencies = true }) :: any
const FLAGS = { "Big", "Tradeable", "Track" }

-- | Types | --
export type Amount = Balances.Amount
export type Balance = Balances.Balance
export type Definition = Balances.Definition
export type Kind = Balances.Kind

--[[
	The currencies of a game.

	@field Currencies -- Every currency, by name
]]
export type Config = {
	Currencies: { [string]: Definition },
}

--[[
	What OnChanged tells.

	@field Action -- What happened
	@field Currency -- The currency
	@field Amount -- How much, and the new balance for "set"
	@field Balance -- What the player has now
	@field Reason -- What for, when it was given
]]
export type Change = {
	Action: "added" | "spent" | "set",
	Currency: string,
	Amount: Amount,
	Balance: Balance,
	Reason: string?,
}

-- | State Management | --
const Wallet = {}
const rules: Balances.Rules = { Field = FIELD, Currencies = {}, Ceilings = {} }

local isConfigured = false

--[[
	The field of player data that holds the balances, for Replicate and Template of Data.
]]
Wallet.Field = FIELD

--[[
	Fires once a change is certain to stay, with the player and a Change.
]]
Wallet.OnChanged = Signal.new() :: typeof(Link.Signal.new())

-- // FUNCTIONS // --
-- | Private | --
--[[
	Returns an amount as an ordinary number, for the dashboard.

	@param value any -- The amount
	@return number -- About as much
]]
const function roughly(value: any): number
	return if BigNumber.Is(value) then BigNumber.ToNumber(value) else tonumber(value) or 0
end

--[[
	Tells about a change once it is certain to stay.

	@param player Player -- Whose balance changed
	@param change Change -- What changed
]]
const function announce(player: Player, change: Change)
	Data.Defer(player, function()
		Wallet.OnChanged:Fire(player, change)

		if rules.Currencies[change.Currency].Track and change.Action ~= "set" then
			Platform.LogEconomy(
				player,
				change.Action == "added",
				change.Currency,
				roughly(change.Amount),
				roughly(change.Balance),
				change.Reason or "Gameplay"
			)
		end
	end)
end

--[[
	Refuses a reason that is no text.

	@param reason any -- The reason
	@param from string -- The function that was called
	@error Bad reason -- Raised for it
]]
const function expectReason(reason: any, from: string)
	if reason ~= nil and type(reason) ~= "string" then
		error(`Wallet.{from} expects text as the reason, or nothing`, 3)
	end
end

-- | Public | --
--[[
	Names the currencies. Call it once, after Data.Configure.

	@param config Config -- The currencies: whether each is big, its largest balance, and whether it is traded and tracked
	@error Bad config -- Raised for a config that cannot be used, for a second call, and before Data.Configure
]]
function Wallet.Configure(config: Config)
	const given: any = config
	Common.ExpectConfig("Wallet", isConfigured, given, OPTIONS)
	assert(
		type(given.Currencies) == "table" and next(given.Currencies) ~= nil,
		"Currencies of Wallet has to name at least one"
	)
	const ceilings: { [string]: any } = {}
	const currencies: { [string]: Definition } = {}
	local tracked = 0

	for name, definition in given.Currencies do
		assert(
			Common.IsName(name),
			`'{tostring(name)}' cannot name a currency; it needs 1 to 64 characters without a dot`
		)
		assert(type(definition) == "table", `the currency '{name}' has to be a table`)

		for field in definition do
			assert(
				field == "Max" or table.find(FLAGS, field),
				`the currency '{name}' has no option '{tostring(field)}'`
			)
		end

		for _, flag in FLAGS do
			assert(
				definition[flag] == nil or type(definition[flag]) == "boolean",
				`{flag} of the currency '{name}' has to be a boolean`
			)
		end

		const ceiling = if definition.Max == nil then nil else Balances.Read(definition, definition.Max, 1)
		assert(
			definition.Max == nil or ceiling ~= nil,
			`Max of the currency '{name}' has to be a whole number above zero`
		)
		ceilings[name] = if ceiling == nil and not definition.Big then Common.Largest else ceiling
		currencies[name] = table.freeze(table.clone(definition))
		tracked += if definition.Track then 1 else 0
	end

	assert(tracked <= MOST_TRACKED, `Roblox tracks at most {MOST_TRACKED} currencies, and {tracked} ask for it`)
	rules.Currencies = table.freeze(currencies)
	rules.Ceilings = table.freeze(ceilings)
	isConfigured = true
end

-- [ Changes ] --
--[[
	Adds to a balance.

	@param player Player -- The player
	@param currency string -- The currency
	@param amount Amount -- A whole number above zero; for a big currency also digits or a big number
	@param reason string? -- What for, as the dashboard shows it; "Gameplay" when left out
	@return boolean -- Whether it was added
	@return string? -- "not loaded", "unknown currency", "bad amount", "over limit", or "damaged"
	@error Bad call -- Raised for no player, a reason that is no text, and before Configure
]]
function Wallet.Add(player: Player, currency: string, amount: Amount, reason: string?): (boolean, string?)
	const data = Common.DataOf(player, isConfigured, "Wallet.Add")
	expectReason(reason, "Add")

	if not data then
		return false, "not loaded"
	end

	const isAdded, refusal, balance = Balances.Add(rules, data, currency, amount)

	if isAdded then
		announce(player, { Action = "added", Currency = currency, Amount = amount, Balance = balance, Reason = reason })
	end

	return isAdded, refusal
end

--[[
	Takes from a balance.

	@param player Player -- The player
	@param currency string -- The currency
	@param amount Amount -- A whole number above zero; for a big currency also digits or a big number
	@param reason string? -- What for, as the dashboard shows it; "Gameplay" when left out
	@return boolean -- Whether it was taken
	@return string? -- "not loaded", "unknown currency", "bad amount", "not enough", or "damaged"
	@error Bad call -- Raised for no player, a reason that is no text, and before Configure
]]
function Wallet.Spend(player: Player, currency: string, amount: Amount, reason: string?): (boolean, string?)
	const data = Common.DataOf(player, isConfigured, "Wallet.Spend")
	expectReason(reason, "Spend")

	if not data then
		return false, "not loaded"
	end

	const isSpent, refusal, balance = Balances.Spend(rules, data, currency, amount)

	if isSpent then
		announce(player, { Action = "spent", Currency = currency, Amount = amount, Balance = balance, Reason = reason })
	end

	return isSpent, refusal
end

--[[
	Gives a balance a value, for a tool or a repair. The dashboard does not hear of it.

	@param player Player -- The player
	@param currency string -- The currency
	@param balance Amount -- A whole number of zero or more
	@return boolean -- Whether it was written
	@return string? -- "not loaded", "unknown currency", "bad amount", "over limit", or "damaged"
	@error Bad call -- Raised for no player, and before Configure
]]
function Wallet.Set(player: Player, currency: string, balance: Amount): (boolean, string?)
	const data = Common.DataOf(player, isConfigured, "Wallet.Set")

	if not data then
		return false, "not loaded"
	end

	const isSet, refusal, kept = Balances.Set(rules, data, currency, balance)

	if isSet then
		announce(player, { Action = "set", Currency = currency, Amount = balance, Balance = kept })
	end

	return isSet, refusal
end

--[[
	Moves an amount from one player to another on this server. It cannot be part of a
	transaction, because that could take back only one side.

	@param from Player -- Who gives
	@param to Player -- Who gets
	@param currency string -- The currency
	@param amount Amount -- How much
	@return boolean -- Whether it was moved
	@return string? -- "same player", or what Spend and Add answer
	@error Bad call -- Raised for no player, inside a transaction of either, and before Configure
]]
function Wallet.Transfer(from: Player, to: Player, currency: string, amount: Amount): (boolean, string?)
	const giving = Common.DataOf(from, isConfigured, "Wallet.Transfer")
	const getting = Common.DataOf(to, isConfigured, "Wallet.Transfer")
	assert(
		not Common.IsInTransaction(from) and not Common.IsInTransaction(to),
		"Wallet.Transfer cannot be part of a transaction, which could take back only one side"
	)

	if from == to then
		return false, "same player"
	elseif not giving or not getting then
		return false, "not loaded"
	end

	const isSpent, refusal, left = Balances.Spend(rules, giving, currency, amount)

	if not isSpent then
		return false, refusal
	end

	const isAdded, problem, total = Balances.Add(rules, getting, currency, amount)

	if not isAdded then
		Balances.Add(rules, giving, currency, amount)
		return false, problem
	end

	announce(from, { Action = "spent", Currency = currency, Amount = amount, Balance = left, Reason = "Transfer" })
	announce(to, { Action = "added", Currency = currency, Amount = amount, Balance = total, Reason = "Transfer" })

	return true, nil
end

-- [ Reads ] --
--[[
	Returns a balance.

	@param player Player -- The player
	@param currency string -- The currency
	@return Balance -- The balance, and zero for one that is not there, unknown, or damaged
	@error Bad call -- Raised for no player, and before Configure
]]
function Wallet.Get(player: Player, currency: string): Balance
	return Balances.Get(rules, Common.DataOf(player, isConfigured, "Wallet.Get") or {}, currency)
end

--[[
	Tells whether a balance covers an amount.

	@param player Player -- The player
	@param currency string -- The currency
	@param amount Amount -- The amount
	@return boolean -- Whether it does
	@error Bad call -- Raised for no player, and before Configure
]]
function Wallet.Has(player: Player, currency: string, amount: Amount): boolean
	return Balances.Covers(rules, Common.DataOf(player, isConfigured, "Wallet.Has") or {}, currency, amount)
end

--[[
	Checks the saved balances of some data, for the Validate of Data.

	@param data { [string]: any } -- The data
	@return boolean -- Whether they are sound
	@return string? -- What is wrong, in a sentence for the log
]]
function Wallet.Check(data: { [string]: any }): (boolean, string?)
	return Balances.Check(rules, data)
end

--[[
	Lends a currency to Trade.

	@param currency string -- The currency
	@return Kind -- What the Kinds of Trade take
	@error Unknown currency -- Raised for a name that Configure does not have
]]
function Wallet.Kind(currency: string): Kind
	assert(rules.Currencies[currency], `Wallet has no currency '{tostring(currency)}'`)

	return Balances.Kind(rules, currency)
end

-- // INITIALIZATION // --
return table.freeze(Wallet)
