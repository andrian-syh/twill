-- // VARIABLES // --
-- | Services | --
const Players = game:GetService("Players")

-- | Modules | --
const Cases = require("@game/ReplicatedStorage/TwillTests/Cases")
const Journal = require("@game/ServerScriptService/TwillTests/Journal")
const Remotes = require("@game/ReplicatedStorage/TwillTests/Remotes")
const Twill = require("@game/ServerScriptService/Twill")

-- // INITIALIZATION // --
return {
	["a player who leaves is taken back out of everything, and only out of that"] = function(test: Cases.Test)
		const player = Journal.Kept :: Player
		const name = player.Name
		const isKept = test.IsReversed
		const bag = Twill.Scope.Player(player)
		const allowance = Twill.Limit.PerPlayer(100)
		const throttle = Twill.Limit.Throttle(60)
		local lateBag: any = nil
		local lastBag: any = nil
		local reports: { any } = {}
		local couldTake: boolean? = nil
		local watched: any = nil

		const handle = Twill.Watch.Players(function(other: Player, watchedBag: any)
			if other == player then
				watched = watchedBag
			end
		end)
		const connection = Players.PlayerRemoving:Connect(function(leaving: Player)
			lateBag = Twill.Scope.Player(leaving)
			task.wait()
			reports = { throttle(leaving), throttle(leaving) }
			couldTake = allowance:Take(leaving)
		end)
		test.Finally(function()
			Journal.IsHeld = false
			connection:Disconnect()
			handle:Destroy()
		end)

		bag:Add(function()
			lastBag = Twill.Scope.Player(player)
		end)

		test.True(allowance:Take(player), "they can still act")

		if not isKept then
			Journal.IsHeld = true
			task.spawn(Journal.Waiting[player])
			test.Equal(
				Journal.About(`.Ready {name}`),
				`Alpha.Ready {name}, Beta.Ready {name}, Broken.Ready {name}, Slow.Ready {name}`,
				"a slow service holds the ones after it"
			)
		end

		test.Leave(player)
		test.Eventually(function()
			return not player.Parent
		end, "they left", 20)
		test.Eventually(function()
			return couldTake ~= nil
		end, "the server heard of it")
		test.Eventually(function()
			return bag:IsDestroyed()
		end, "their bag closed")
		Journal.IsHeld = false
		task.wait(0.1)

		test.Equal(
			Journal.About(`Removing {name}`),
			if isKept
				then ""
				else `Slow.Removing {name} with a bag that is open, Broken.Removing {name} with a bag that is open, Beta.Removing {name} with a bag that is open, Alpha.Removing {name} with a bag that is open`,
			"those who knew them heard it, last one first, before the bag closed"
		)
		test.Equal(Journal.About(`Unsorted.Ready {name}`), "", "a service that never heard of them never does")
		test.Eventually(function()
			return lateBag:IsDestroyed() and lastBag:IsDestroyed()
		end, "a bag asked for too late closes too")
		test.Equal(couldTake, false, "they have nothing left to spend")
		test.Equal(reports, { 1, 1 }, "a throttle keeps nothing about them")
		test.True(watched:IsDestroyed(), "a watch let them go")
		test.True(not Twill.Replication.SetPathFor(player, "Late", "Field", 1), "nothing is published to them")
		test.Equal(Twill.Replication.IncrementFor(player, "Late", "Field", 1), nil, "nothing is added up")
		Twill.Replication.MutateFor(player, "Late", function(): any
			error("it never runs")
		end)
		test.Equal(Twill.Replication.GetFor(player, "PlayOwn"), nil, "nothing is kept")
		test.True(not Remotes.Push:FireClient(player, "late", 1), "nothing is sent")

		if isKept then
			Journal.Waiting[player]()
			test.Equal(Journal.About(`.Ready {name}`), "", "letting them in after they left tells nobody")
		end
	end,
}
