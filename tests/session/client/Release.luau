-- // VARIABLES // --
-- | Services | --
const ServerScriptService = game:GetService("ServerScriptService")

-- | Modules | --
const Cases = require("@game/ReplicatedStorage/TwillTests/Cases")
const Twill = require("@game/ReplicatedStorage/Twill")

-- // INITIALIZATION // --
return {
	["a client loads the shared half"] = function(test: Cases.Test)
		test.True(#Twill.Version > 0, "it carries a version")
	end,

	["a client never sees the server half"] = function(test: Cases.Test)
		test.Equal(ServerScriptService:FindFirstChild("Twill"), nil, "the container is empty here")
	end,
}
