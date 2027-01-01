-- // VARIABLES // --
-- | Modules | --
const Cases = require("@game/ReplicatedStorage/TwillTests/Cases")
const Twill = require("@game/ReplicatedStorage/Twill")

const Replication = Twill.Replication

-- // INITIALIZATION // --
return {
	["the listed fields of their data arrive, and no others"] = function(test: Cases.Test)
		const coins, isHere = Replication.WaitFor("Data.Coins", 25)
		test.True(isHere and type(coins) == "number", "a listed field")
		test.True(type(Replication.Get("Data.Stats.Wins")) == "number", "a listed table")
		test.Equal(Replication.Get("Data.Owned"), nil, "nothing that is not listed")
		test.Equal(Replication.Get("Data.__twillVersion"), nil, "nor what belongs to Twill")
	end,
}
