# Kits

A kit is a system that many games have: money, items, daily rewards, and trades. It keeps everything in the data of a player, so set up [player data](player-data.md) first. The game decides who may do what, and calls the kit.

## Set them up

```luau
-- ServerScriptService.Services.PlayerData
local Twill = require("@game/ServerScriptService/Twill")

local Kits = Twill.Kits
local PlayerData = { Priority = 1 }

function PlayerData.Init()
	Twill.Data.Configure({
		Store = "Players",
		Template = { Wallet = { Coins = 100 } },
		Replicate = { Kits.Wallet.Field, Kits.Inventory.Field, Kits.Reward.Field },

		Validate = function(data)
			for _, kit in { Kits.Wallet, Kits.Inventory, Kits.Reward } do
				local isSound, problem = kit.Check(data)

				if not isSound then
					return false, problem
				end
			end

			return true
		end,
	})

	Kits.Wallet.Configure({
		Currencies = { Coins = {}, Gems = { Max = 100000, Track = true }, Cash = { Big = true } },
	})

	Kits.Inventory.Configure({
		Items = { Wood = {}, Sword = { Unique = true, Limit = 5 } },
		Containers = { Bag = { Capacity = 40 }, Equipped = { Capacity = 4 } },
		Default = "Bag",
	})

	Kits.Reward.Configure({
		Tracks = { Daily = { Rewards = { 100, 200, 400 } } },
		Grant = function(player, claim)
			return Kits.Wallet.Add(player, "Coins", claim.Reward, "Daily")
		end,
	})

	Kits.Trade.Configure({
		Kinds = { Coins = Kits.Wallet.Kind("Coins"), Swords = Kits.Inventory.Uniques("Bag") },
	})

	Twill.Lifecycle.SetPlayerGate(Twill.Data.Gate)
end

return PlayerData
```

Leave out the kits you do not use. `Check` in `Validate` keeps damaged balances and items from being saved.

## Buy something

```luau
-- ServerScriptService.Shop
local Twill = require("@game/ServerScriptService/Twill")

local Inventory = Twill.Kits.Inventory
local Wallet = Twill.Kits.Wallet

local PRICES = { Wood = 10, Sword = 80 }

local Shop = {}

function Shop.Buy(player, item)
	return Twill.Data.Transact(player, function()
		assert(Wallet.Spend(player, "Coins", PRICES[item], "Shop"))

		local isAdded, reason = Inventory.Add(player, item)
		assert(isAdded, reason)
	end)
end

return Shop
```

A change that cannot be made answers `false` and a fixed reason, and changes nothing. Inside `Data.Transact`, raise the reason, and everything before it is taken back too. `Shop.Buy` then answers `false, "not enough"`, or `false, "full"`.

| Kit | Reasons |
| :--- | :--- |
| All | `not loaded`, `damaged` |
| `Wallet` | `unknown currency`, `bad amount`, `not enough`, `over limit`, `same player` |
| `Inventory` | `unknown item`, `unknown container`, `bad amount`, `not enough`, `not found`, `over limit`, `full`, `not accepted`, `same container`, `needs unique id`, `one at a time`, `too many`, `takes no data`, `bad data` |
| `Reward` | `unknown track`, `already claimed`, `nothing to mend`, `already collected`, `not configured`, `not granted` |

A text that your own function returns comes back as it is.

- An ordinary currency counts exactly up to 2^53. A `Big` one has no such end, and its balance is a `BigNumber`.
- An item with `Unique` gets an id of its own, and can carry a small table. Every other item is a count.
- `Wallet.Transfer` moves money between two players. It cannot be part of a transaction, which could take back only one side.

## Give daily rewards

```luau
-- ServerScriptService.Services.Daily
local Twill = require("@game/ServerScriptService/Twill")

local Daily = {}

function Daily.OnPlayerReady(player)
	local isClaimed, reason, claim = Twill.Kits.Reward.Claim(player, "Daily")

	if isClaimed then
		print(`{player.Name} is on day {claim.Streak}`)
	else
		print(`{player.Name} gets nothing: {reason}`)
	end
end

return Daily
```

The day is used up only when `Grant` returns `true`. A day begins at `ResetHour` in UTC on every server. `Reward.Offline` pays for time away, and `Reward.Mend` repairs a streak at a price you take.

## Show it on the client

```luau
-- StarterPlayer.StarterPlayerScripts.Purse
local Twill = require("@game/ReplicatedStorage/Twill")

local Kits = Twill.Kits

Kits.Wallet.Observe("Coins", function(balance)
	print(`{balance} coins`)
end)

Kits.Inventory.Observe(function(bag)
	print(`{bag and bag.Stacks.Wood or 0} wood`)
end, nil, "Bag")

Kits.Reward.Observe("Daily", function(status)
	print(status and status.Claimable and "a reward waits" or "come back tomorrow")
end)
```

## Trade

Trade is the only kit with remotes of its own, because both players act on it. A client asks, and draws what the server shows:

```luau
-- StarterPlayer.StarterPlayerScripts.Trading
local Twill = require("@game/ReplicatedStorage/Twill")

local Trade = Twill.Kits.Trade

Trade.Observe(function(view)
	if view and view.Notice then
		print(`trade: {view.Notice}`)
	elseif view and view.Session then
		print(`trading with {view.Session.With}`)
	end
end)

Trade.Request(1)
```

1. `Trade.Request` invites a player, and `Trade.Respond` answers.
2. `Trade.Offer` replaces the whole offer. Any change makes both players ready again from the start.
3. `Trade.Ready` says that a player likes both offers.
4. `Trade.Confirm` agrees. It counts from `ConfirmAt`, a moment after the last change.

The server checks both offers again when the trade is made, moves both sides at once, and writes a record into the data of both. When an offered item changes after it was shown, both players have to agree again. A trade changes two saves, and no single write covers both. They are saved side by side, so only a server that stops between them can split a trade, and the records show it.

`Notice` holds one of `busy`, `cooldown`, `cannot invite`, `cannot trade`, `too many invites`, `invite closed`, `invite expired`, `no trade`, `bad offer`, `offer too long`, `not enough`, `not allowed`, `stale offer`, `not ready`, `too soon`, and `completing`.

Roblox does not allow trading paid items everywhere. Ask `PolicyService` in `CanTrade`.
