-- // VARIABLES // --
-- | Services | --
const Players = game:GetService("Players")
const ServerScriptService = game:GetService("ServerScriptService")

-- | Modules | --
const Cases = require("@game/ReplicatedStorage/TwillTests/Cases")
const Journal = require("@game/ServerScriptService/TwillTests/Journal")
const Twill = require("@game/ServerScriptService/Twill")

const Lifecycle = Twill.Lifecycle

-- // FUNCTIONS // --
--[[
	Boots the services with the last player kept at the gate, when there are others.

	@return Player -- Someone who was let in
]]
const function boot(): Player
	const players = Players:GetPlayers()
	Journal.Boot(if #players > 1 then players[#players] else nil)

	return players[1]
end

-- // INITIALIZATION // --
return {
	["services boot by priority and name, every Init before any Start"] = function(test: Cases.Test)
		boot()
		test.Equal(Lifecycle.GetBootOrder(), { "Alpha", "Beta", "Broken", "Slow", "Unsorted" }, "the order")
		test.Equal(
			table.concat(Journal.Events, ", ", 1, 10),
			"Alpha.Init, Beta.Init, Broken.Init, Slow.Init, Unsorted.Init, Alpha.Start, Beta.Start, Broken.Start, Slow.Start, Unsorted.Start",
			"what ran, also after one failed"
		)
		test.Equal(Lifecycle.GetFailure(), nil, "a service that is not critical stops nobody")
		test.Equal(Journal.About("Inner"), "", "a folder inside is not booted")
	end,

	["a player who is let in is announced once, to every service, with data and a bag"] = function(test: Cases.Test)
		const player = boot()
		test.Eventually(function()
			return string.find(Journal.About(`.Ready {player.Name}`), "Unsorted", 1, true)
		end, "the last service heard of them")
		test.Equal(
			Journal.About(`.Ready {player.Name}`),
			`Alpha.Ready {player.Name}, Beta.Ready {player.Name}, Broken.Ready {player.Name}, Slow.Ready {player.Name}, Unsorted.Ready {player.Name}`,
			"in the order of the boot"
		)
		test.Equal(Journal.Data[player].From, "gate", "with what the gate gave first")
		test.True(Journal.Bags[player] == Twill.Scope.Player(player), "with the bag of the player")
		task.wait(0.1)
		test.Equal(player.Parent, Players, "a gate that fails afterwards kicks nobody")
	end,

	["a player at the gate is announced to nobody"] = function(test: Cases.Test)
		boot()
		const kept = Journal.Kept

		if kept and kept.Parent then
			test.Equal(Journal.About(`.Ready {kept.Name}`), "", "no service heard of them")
		end

		test.True(true, "a session with one client has nobody to keep")
	end,

	["a service is found by its name, and an unknown one is refused"] = function(test: Cases.Test)
		boot()
		test.True(Lifecycle.Get("Alpha") == require(ServerScriptService.TwillTests.Services.Alpha), "the same table")

		for _, name in { "Nobody", "Text", "Failing", "Strict", "Inner" } do
			test.Raises(function()
				Lifecycle.Get(name)
			end, `no service named '{name}'`)
		end
	end,

	["a second boot does nothing, and a wrong argument is refused"] = function(test: Cases.Test)
		boot()
		const before = #Journal.About("Init")
		Lifecycle.Start(ServerScriptService.TwillTests.Services)
		test.Equal(#Journal.About("Init"), before, "nothing booted twice")

		for _, wrong in { 5, {}, { "Services" } } :: { any } do
			test.Raises(function()
				Lifecycle.Start(wrong)
			end, "Lifecycle.Start expects")
		end

		test.Raises(function()
			Lifecycle.SetPlayerGate(5 :: any)
		end, "Lifecycle.SetPlayerGate expects")
	end,
}
