-- // VARIABLES // --
-- | Services | --
const Players = game:GetService("Players")
const Workspace = game:GetService("Workspace")

-- | Modules | --
const Cases = require("@game/ReplicatedStorage/TwillTests/Cases")
const TradeRemotes: any = require("@game/ReplicatedStorage/Twill/Kits/Trade/Remotes")
const Twill = require("@game/ReplicatedStorage/Twill")

const Kits = Twill.Kits
const Replication = Twill.Replication

-- | Configuration | --
const DAY = 86400

-- // FUNCTIONS // --
--[[
	Shows this client data as if the server had sent it. Nothing may wait before Finally puts
	back what was there, or a change of the server gets lost.

	@param value any -- The data
	@param key string? -- Another key than that of the data
]]
const function show(value: any, key: string?)
	(Twill.Net.Get("TwillReplicationState") :: any).OnCalled:Fire(key or "Data", 0, value, nil)
end

-- // INITIALIZATION // --
return {
	["what the kits keep is read from the data of this player"] = function(test: Cases.Test)
		test.True(select(2, Replication.WaitFor("TwillReward.Tracks", 25)), "the rules of the days come")
		test.True(select(2, Replication.WaitFor("Data", 25)), "and the data")
		const before = Replication.Get("Data")
		const today = Workspace:GetServerTimeNow() // DAY
		show({
			Wallet = { Coins = 5 },
			Inventory = {
				Bag = { Stacks = { Wood = 2 }, Items = { a = { Id = "Sword" } } },
				Vault = { Stacks = { Wood = 3 }, Items = {} },
			},
			Reward = { Tracks = { Daily = { Last = today, Streak = 2, Total = 2 } } },
		})
		const read = {
			Kits.Wallet.Get("Coins"),
			Kits.Wallet.Get("Gems"),
			Kits.Inventory.Count("Wood"),
			Kits.Inventory.Count("Wood", "Vault"),
			Kits.Inventory.Count("Sword"),
			Kits.Inventory.Get("Bag").Stacks.Wood,
		} :: { any }
		const status: any = Kits.Reward.Status("Daily")
		const none = Kits.Reward.Status("Nothing")
		const reset = Kits.Reward.NextReset()
		const seen: { any } = {}
		const bag = Twill.Bag.new()
		Kits.Wallet.Observe("Coins", function(balance: any)
			table.insert(seen, balance)
		end, bag)
		Kits.Reward.Observe("Daily", function(shown: any)
			table.insert(seen, shown.Streak)
		end, bag)
		Kits.Inventory.Observe(function(held: any)
			table.insert(seen, held.Stacks.Wood)
		end, bag, "Vault")
		bag:Destroy()
		show(before)

		test.Equal(read, { 5, 0, 5, 3, 1, 2 }, "balances and items")
		test.True(not status.Claimable and status.Streak == 2 and none == nil, "how a track stands")
		test.Equal(reset, (today + 1) * DAY, "when the next day begins")
		test.Equal(seen, { 5, 2, 3 }, "who watches hears at once")

		for _, name in { "Claim", "Add", "Configure" } do
			test.Equal((Kits.Reward :: any)[name], nil, `a client has no {name}`)
		end
	end,

	["an ask reaches the server, and its answer comes back"] = function(test: Cases.Test)
		const player = Players.LocalPlayer :: Player
		const views: { any } = {}
		const connection = Kits.Trade.Observe(function(view: any)
			table.insert(views, view)
		end)
		test.Finally(function()
			connection:Disconnect()
		end)
		test.Eventually(function()
			Kits.Trade.Request(player.UserId)
			task.wait(0.3)
			const view: any = Kits.Trade.Get()
			return view and view.Notice
		end, "a player asks to trade with themselves", 25)
		test.True(#views > 0, "who watches sees it")
		const asks: { { any } } = {
			{ "Offer", { { Kind = "Ore", Id = "Iron", Amount = 1 } } },
			{ "Ready", true },
			{ "Confirm" },
			{ "Cancel" },
		}

		for _, ask in asks do
			task.wait(0.3)
			Kits.Trade.Respond(1, true)
			test.Eventually(function()
				return (Kits.Trade.Get() :: any).Notice == "invite closed"
			end, "an answer to an invite that is not there", 15);
			(Kits.Trade :: any)[ask[1]](ask[2])
			test.Eventually(function()
				return (Kits.Trade.Get() :: any).Notice == "no trade"
			end, `{ask[1]} arrives, and there is no trade`, 15)
		end
	end,

	["every ask has its own remote, and a yes names the version that the player sees"] = function(test: Cases.Test)
		const sent: { any } = {}

		for _, name in { "Request", "Respond", "Offer", "Ready", "Confirm", "Cancel" } do
			TradeRemotes[name].Fire = function(_, ...: any)
				table.insert(sent, { name, ... })
			end
			test.Finally(function()
				TradeRemotes[name].Fire = nil
			end)
		end

		const before = Replication.Get("TwillTrade")
		const offer: { any } = { { Kind = "Ore", Id = "Iron", Amount = 1 } }
		show({ Invites = {}, Session = { Version = 7 } }, "TwillTrade")
		Kits.Trade.Request(5)
		Kits.Trade.Respond(5, false)
		Kits.Trade.Offer(offer)
		Kits.Trade.Ready(true)
		Kits.Trade.Confirm()
		Kits.Trade.Cancel()
		show(before, "TwillTrade")
		test.Equal(
			sent,
			{
				{ "Request", 5 },
				{ "Respond", 5, false },
				{ "Offer", offer },
				{ "Ready", true, 7 },
				{ "Confirm", 7 },
				{ "Cancel" },
			} :: { any },
			"in order"
		)
	end,
}
