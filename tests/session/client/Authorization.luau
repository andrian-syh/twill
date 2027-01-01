-- // VARIABLES // --
-- | Services | --
const Players = game:GetService("Players")

-- | Modules | --
const Cases = require("@game/ReplicatedStorage/TwillTests/Cases")
const Remotes = require("@game/ReplicatedStorage/TwillTests/Remotes")
const Twill = require("@game/ReplicatedStorage/Twill")

const Authorization = Twill.Authorization

-- | Configuration | --
const RESOLVED = 20
const NEEDED = 50
const PATIENT = 15

-- // INITIALIZATION // --
return {
	["a rank reaches its player, and opens only what it may"] = function(test: Cases.Test)
		const player = Players.LocalPlayer :: Player
		test.Eventually(function()
			return Authorization.GetRank(player) == RESOLVED
		end, "the rank that was decided", PATIENT)
		local changes = 0
		const connection = Authorization.OnChanged(player):Connect(function()
			changes += 1
		end)
		test.Finally(function()
			connection:Disconnect()
		end)
		test.Equal(Remotes.Ranked:AskAsync(), "Refused", "it is too low")

		for _, broken in { "99", 0 / 0, math.huge, true } :: { any } do
			player:SetAttribute("TwillRank", broken)
			test.Equal(Authorization.GetRank(player), 0, `{tostring(broken)} reads as the lowest rank`)
		end

		player:SetAttribute("TwillRank", nil)
		test.Equal(Authorization.GetRank(player), 0, "so does none")
		player:SetAttribute("TwillRank", 1000)
		test.Equal(Remotes.Ranked:AskAsync(), "Refused", "a rank that a client gives itself means nothing")
		changes = 0

		for _, case in { { NEEDED - 0.5, "Refused" }, { NEEDED, "Answered" }, { 0, "Refused" } } :: { { any } } do
			Remotes.SetRank:Fire(case[1])
			test.Eventually(function()
				return Authorization.GetRank(player) == case[1]
			end, `the rank {case[1]} comes`, PATIENT)
			test.Equal(Remotes.Ranked:AskAsync(), case[2], `and is {case[2]}`)
			test.Equal(Authorization.AtLeast(player, NEEDED), case[1] >= NEEDED, "as it reads here")
		end

		test.True(changes >= 3, "each change is told")
		Remotes.SetRank:Fire(RESOLVED)
		test.Eventually(function()
			return Authorization.GetRank(player) == RESOLVED
		end, "it is as it was", PATIENT)
	end,
}
