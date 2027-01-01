-- // VARIABLES // --
-- | Services | --
const Players = game:GetService("Players")

-- | Modules | --
const Cases = require("@game/ReplicatedStorage/TwillTests/Cases")

-- // INITIALIZATION // --
return {
	["every client the session asked for is here"] = function(test: Cases.Test)
		test.Equal(#Players:GetPlayers(), test.Clients, "the players match the plan")
	end,
}
