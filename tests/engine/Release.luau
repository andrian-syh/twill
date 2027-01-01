-- // VARIABLES // --
-- | Services | --
const ReplicatedStorage = game:GetService("ReplicatedStorage")
const ServerScriptService = game:GetService("ServerScriptService")

-- | Modules | --
const Cases = require("@game/ReplicatedStorage/TwillTests/Cases")
const Shared = require("@game/ReplicatedStorage/Twill")
const Twill = require("@game/ServerScriptService/Twill")

-- // INITIALIZATION // --
return {
	["the server half loads and carries the version of the shared one"] = function(test: Cases.Test)
		test.Equal(Twill.Version, Shared.Version, "both halves report one version")
	end,

	["both halves share one copy of a module"] = function(test: Cases.Test)
		test.True(Twill.Release == Shared.Release, "the server reaches the same table")
	end,

	["Link stays in the server half"] = function(test: Cases.Test)
		test.Equal(ReplicatedStorage.Twill:FindFirstChild("Link"), nil, "the shared half has no Link")
		test.True(ServerScriptService.Twill:FindFirstChild("Link"), "the server half has it")
	end,
}
