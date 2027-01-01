--[[
	Wallet (Twill.Kits.Wallet on a client) - shows the currencies of this player.

		Wallet.Observe("Coins", function(balance)
			label.Text = Format.Comma(balance)
		end, bag)

	The server sends them when Replicate of Data names Wallet.Field.
]]

-- // VARIABLES // --
-- | Modules | --
const Bag = require("../Bag")
const Fields = require("./Fields")
const Replication = require("../Replication")

-- | Configuration | --
const PATH = `{Fields.Key}.{Fields.Wallet}`

-- | State Management | --
const Wallet = {}

--[[
	The field of player data that holds the balances.
]]
Wallet.Field = Fields.Wallet

-- // FUNCTIONS // --
-- | Public | --
--[[
	Returns a balance.

	@param currency string -- The currency
	@return any -- A number, or a big number for a big currency. Zero when there is none
]]
function Wallet.Get(currency: string): any
	const balance = Replication.Get(`{PATH}.{currency}`)

	return if balance == nil then 0 else balance
end

--[[
	Runs a callback with a balance now, when it is known, and whenever it changes.

	@param currency string -- The currency
	@param callback (balance: any) -> () -- Receives the balance
	@param owner Bag? -- Stops it when it closes
	@return Connection -- Stops it as well
]]
function Wallet.Observe(currency: string, callback: (balance: any) -> (), owner: Bag.Bag?): Replication.Connection
	assert(type(callback) == "function", "Wallet.Observe expects a callback")

	return Replication.Observe(`{PATH}.{currency}`, function(balance: any)
		callback(if balance == nil then 0 else balance)
	end, owner)
end

-- // INITIALIZATION // --
return table.freeze(Wallet)
