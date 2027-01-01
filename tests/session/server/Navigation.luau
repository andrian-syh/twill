-- // VARIABLES // --
-- | Services | --
const Players = game:GetService("Players")

-- | Modules | --
const Cases = require("@game/ReplicatedStorage/TwillTests/Cases")
const Twill = require("@game/ServerScriptService/Twill")

-- // INITIALIZATION // --
return {
	["the character of a player stays theirs, with everything added to it"] = function(test: Cases.Test)
		const player = Players:GetPlayers()[1]
		player:LoadCharacterAsync()
		test.Eventually(function()
			const character = player.Character
			return character and character.PrimaryPart and character.PrimaryPart:GetNetworkOwner() == player
		end, "they own their character")

		const character = player.Character :: Model
		const agent = Twill.Navigation.new(character)
		const added = Instance.new("Part")
		added.CanCollide = false
		added.CFrame = character:GetPivot()
		test.Finally(function()
			agent:Destroy()
			added:Destroy()
		end)
		added.Parent = character
		task.wait(0.2)

		test.True(added:GetNetworkOwnershipAuto(), "a part added later is left alone")
		test.True((character.PrimaryPart :: BasePart):GetNetworkOwner() == player, "and so is the rest")
	end,
}
