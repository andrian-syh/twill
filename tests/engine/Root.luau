-- // VARIABLES // --
-- | Modules | --
const Cases = require("@game/ReplicatedStorage/TwillTests/Cases")
const Shared = require("@game/ReplicatedStorage/Twill")
const Twill = require("@game/ServerScriptService/Twill")

-- | Configuration | --
const NAMES = {
	"Async",
	"Bag",
	"BigNumber",
	"Chance",
	"Compress",
	"Error",
	"Format",
	"Lifecycle",
	"Limit",
	"Log",
	"Loop",
	"Navigation",
	"Pool",
	"Schema",
	"Scope",
	"Serialize",
	"Signal",
	"Tree",
	"Tween",
	"Watch",
}

const SERVER_NAMES = {
	"Board",
	"CrossServer",
	"Data",
	"Filter",
	"Leaderstats",
	"LiveConfig",
	"Monetization",
	"SecureRandom",
	"Store",
	"Teleport",
	"Token",
}

-- // INITIALIZATION // --
return {
	["both roots hand out one copy of each module"] = function(test: Cases.Test)
		for _, name in NAMES do
			test.True((Shared :: any)[name], `{name} loads`)
			test.Equal((Twill :: any)[name], (Shared :: any)[name], `{name} is the same table`)
		end
	end,

	["what only the server has is refused on the shared half"] = function(test: Cases.Test)
		for _, name in SERVER_NAMES do
			test.True((Twill :: any)[name], `{name} loads`)
			test.Raises(function()
				return (Shared :: any)[name]
			end, `'{name}'`)
		end

		for _, name in { "Admin", "Kits" } do
			test.True((Twill :: any)[name] ~= (Shared :: any)[name], `each half has its own {name}`)
		end
	end,

	["only the server half can serve a remote"] = function(test: Cases.Test)
		test.Equal((Shared.Net :: any).Handle, nil, "the shared half has no Handle")
		test.True(Twill.Net.Handle, "the server half has it")
		test.True(Twill.Net.Declare == Shared.Net.Declare, "and everything else of the shared one")
	end,

	["only the server half can give a rank"] = function(test: Cases.Test)
		for _, name in { "Configure", "SetRank", "GetUserRank", "GetGroupStandingAsync", "InGroupAsync" } do
			test.Equal((Shared.Authorization :: any)[name], nil, `the shared half has no {name}`)
			test.True((Twill.Authorization :: any)[name], `the server half has {name}`)
		end

		test.True(Twill.Authorization.GetRank == Shared.Authorization.GetRank, "and reads a rank in the same way")
	end,

	["a name nothing answers to is refused by name, through both roots"] = function(test: Cases.Test)
		for _, root in { Shared, Twill } :: { any } do
			for _, name in { "Nothing", "Release2", "TwillShop" } do
				test.Raises(function()
					return root[name]
				end, `'{name}'`)
			end
		end
	end,

	["nobody can change a root"] = function(test: Cases.Test)
		for _, root in { Shared, Twill } :: { any } do
			test.Raises(function()
				root.Bag = {}
			end, "readonly")
		end
	end,
}
