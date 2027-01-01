-- // VARIABLES // --
-- | Services | --
const Players = game:GetService("Players")

-- | Modules | --
const Cases = require("@game/ReplicatedStorage/TwillTests/Cases")
const Twill = require("@game/ServerScriptService/Twill")

-- // INITIALIZATION // --
return {
	["a player has one bag, open while they are here"] = function(test: Cases.Test)
		for _, player in Players:GetPlayers() do
			const bag = Twill.Scope.Player(player)
			test.True(bag == Twill.Scope.Player(player), "asking again gives the same bag")
			test.True(not bag:IsDestroyed(), "it is open")
		end
	end,

	["a player's character bag closes when the character is replaced"] = function(test: Cases.Test)
		for _, player in Players:GetPlayers() do
			const character = player.Character or player.CharacterAdded:Wait()
			const bag = Twill.Scope.Character(character)

			player:LoadCharacterAsync()
			test.Eventually(function()
				return bag:IsDestroyed()
			end, "the old one closed")
		end
	end,

	["every player and key has an allowance of its own"] = function(test: Cases.Test)
		const allowance = Twill.Limit.PerPlayer(0.01, 1)

		for _, player in Players:GetPlayers() do
			test.True(allowance:Take(player), "the first is covered")
			test.True(not allowance:Take(player), "the second is not")
			test.True(allowance:Take(player, "other"), "another key is")
			test.True(not allowance:Take(player, "other"), "that key runs out too")
		end
	end,

	["someone who is not here has no allowance"] = function(test: Cases.Test)
		const allowance = Twill.Limit.PerPlayer(100)

		test.Raises(function()
			allowance:Take({} :: any)
		end, "Allowance:Take expects a Player")
	end,
}
