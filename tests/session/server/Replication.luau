-- // VARIABLES // --
-- | Services | --
const Players = game:GetService("Players")
const StudioTestService = game:GetService("StudioTestService")

-- | Modules | --
const Cases = require("@game/ReplicatedStorage/TwillTests/Cases")
const Twill = require("@game/ServerScriptService/Twill")

const Net = Twill.Net
const Replication = Twill.Replication

-- | State Management | --
local ready = 0

-- // FUNCTIONS // --
--[[
	Runs through what the clients watch, step by step. It runs once, for all of them.

	@yields
]]
const function play()
	for step = 1, 40 do
		Replication.Mutate("PlayMoving", function(current: any): any
			current.Step = step
			current.List = table.create(step % 5, step)
			current[`Key{step % 7}`] = if step % 3 == 0 then nil else { Inner = { step } }
			return current
		end)
		task.wait(0.03)
	end

	Replication.SetPath("PlayMoving", "Still", nil)
	Replication.SetPath("PlayMoving", "Finished", true)
	Replication.Set("PlayGone", nil)
	Replication.Set("PlayTypes", { At = Vector3.new(1, 2, 3), Kind = Enum.Material.Neon, Text = "\0removed" })
end

-- // INITIALIZATION // --
Replication.Set("PlayMoving", { Step = 0, Still = { Deep = 1 } })
Replication.Set("PlayGone", { Here = true })
Replication.Set("PlayShared", "for everyone")
Replication.Set("PlayUnsendable", { Function = print })
Replication.Set("PlayFalse", true)

Twill.Watch.Players(function(player: Player)
	Replication.SetFor(player, "PlayOwn", { Name = player.Name, Coins = 0 })
	Replication.SetFor(player, "PlayShared", `for {player.Name}`)
	Replication.SetFor(player, "PlayFalse", false)
	Replication.Freeze(`Frozen{player.Name}`)
	Replication.SetFor(player, `Frozen{player.Name}`, "before")
	Replication.SetThrottle(`Throttled{player.Name}`, 60)
	Replication.SetFor(player, `Throttled{player.Name}`, "before")
end)

Net.Handle(Net.Declare("TestPlay", { Net.Types.String }), function(player: Player, what: string)
	if what == "ready" then
		ready += 1

		if ready == (StudioTestService:GetTestArgs() :: any).Clients then
			task.wait(0.5)
			play()
		end
	elseif what == "own" then
		Replication.SetFor(player, `Frozen{player.Name}`, "after")
		Replication.SetFor(player, `Throttled{player.Name}`, "after")
		Replication.IncrementFor(player, "PlayOwn", "Coins", 5)
		Replication.SetPathFor(player, "PlayOwn", "Items.Sword", true)
		Replication.SetFor(player, "PlayShared", nil)
	elseif what == "unfreeze" then
		Replication.Unfreeze(`Frozen{player.Name}`)
		Replication.SetThrottle(`Throttled{player.Name}`, nil)
	end
end)

return {
	["a player sees their own value, and the shared one without it"] = function(test: Cases.Test)
		const player = Players:GetPlayers()[1]
		test.Equal(Replication.GetFor(player, "PlayOwn.Name"), player.Name, "their own")
		Replication.Set("GetShared", { A = 1 })
		test.Equal(Replication.GetFor(player, "GetShared.A"), 1, "the shared one")
		Replication.SetFor(player, "GetShared", { A = 2 })
		test.Equal(Replication.GetFor(player, "GetShared.A"), 2, "their own hides it")
		test.Equal(Replication.Get("GetShared.A"), 1, "for them alone")
		Replication.MutateFor(player, "GetShared", function(current: any): any
			current.A += 1
			return current
		end)
		test.Equal(Replication.GetFor(player, "GetShared.A"), 3, "it can be changed")
		Replication.SetFor(player, "GetShared", nil)
		test.Equal(Replication.GetFor(player, "GetShared.A"), 1, "and given up")
		Replication.Set("GetShared", nil)
	end,

	["writes in one moment travel as one message"] = function(test: Cases.Test)
		const before = Replication.GetStats().Messages

		for index = 1, 500 do
			Replication.Set("PlayBurst", index)
		end

		test.Eventually(function()
			return Replication.GetStats().Messages > before
		end, "it is sent")
		test.True(Replication.GetStats().Messages - before < 100, "not once for each write")
	end,
}
