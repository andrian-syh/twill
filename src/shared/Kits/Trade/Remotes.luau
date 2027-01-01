--[[
	Remotes - what the two sides of Trade say to each other.
]]

-- // VARIABLES // --
-- | Modules | --
const Net = require("../../Net")

const Types = Net.Types

-- | Configuration | --
const MOST_ENTRIES = 32
const LONGEST_KIND = 32
const LONGEST_ID = 64
const ENTRY = Types.Struct({
	Kind = Types.String(LONGEST_KIND),
	Id = Types.String(LONGEST_ID),
	Amount = Types.NumberVarU,
})

-- // INITIALIZATION // --
return table.freeze({
	Key = "TwillTrade",
	MostEntries = MOST_ENTRIES,
	LongestKind = LONGEST_KIND,

	Request = Net.Declare("TwillTradeRequest", { Types.NumberF64 }),
	Respond = Net.Declare("TwillTradeRespond", { Types.NumberF64, Types.Boolean }),
	Offer = Net.Declare("TwillTradeOffer", { Types.Array(ENTRY, MOST_ENTRIES) }),
	Ready = Net.Declare("TwillTradeReady", { Types.Boolean, Types.NumberVarU }),
	Confirm = Net.Declare("TwillTradeConfirm", { Types.NumberVarU }),
	Cancel = Net.Declare("TwillTradeCancel"),
})
