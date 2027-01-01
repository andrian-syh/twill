# Player data

`Data` loads what a player keeps when they join, saves it while they play, and saves it a last time when they leave or the server closes. It needs `Lifecycle`, which holds a player back until their data is there. [Networking](networking.md) shows how a client asks for a change.

## Set it up

```luau
-- ServerScriptService.Services.PlayerData
local Twill = require("@game/ServerScriptService/Twill")

local PlayerData = { Priority = 1 }

function PlayerData.Init()
	Twill.Data.Configure({
		Store = "Players",
		Template = { Coins = 0, Owned = {}, Stats = { Wins = 0 } },

		Version = 2,
		Migrations = {
			[2] = function(data)
				data.Coins = data.Money or 0
				data.Money = nil
			end,
		},

		Validate = function(data)
			return data.Coins >= 0, "not enough coins"
		end,

		Replicate = { "Coins", "Owned" },
		Branches = { House = { Template = { Rooms = {} } } },
	})

	Twill.Lifecycle.SetPlayerGate(Twill.Data.Gate)
end

return PlayerData
```

| Option | What it does |
| :--- | :--- |
| `Store` | The name of the DataStore. Changing it later leaves every save behind |
| `Template` | What a new player has. It also fills fields that an older save does not have |
| `Version`, `Migrations` | Bring an older save up to date, one step for each version |
| `Validate` | Says whether data may be saved, and why not. It has to answer at once |
| `Replicate` | The fields a player sees on their own client, under the key `Data` |
| `Branches` | Large or rare data with a key of its own, loaded when you ask for it |

Field names that start with `__twill` belong to Twill.

## Read and change it

```luau
-- ServerScriptService.Services.Rewards
local Twill = require("@game/ServerScriptService/Twill")

local Rewards = {}

function Rewards.OnPlayerReady(player, data)
	data.Coins += 100
	data.Stats.Wins += 1

	local house = Twill.Data.LoadBranchAsync(player, "House")

	if house then
		table.insert(house.Rooms, "Kitchen")
	end
end

return Rewards
```

Write into the table directly. Outside a hook, call `Twill.Data.Get(player)` each time instead of keeping the table, because it returns `nil` once the data is no longer held here.

## Change several things as one

```luau
-- ServerScriptService.Shop
local Twill = require("@game/ServerScriptService/Twill")

local PRICES = { Sword = 250, Bow = 50 }

local Shop = {}

function Shop.Buy(player, item)
	return Twill.Data.Transact(player, function(data)
		data.Coins -= PRICES[item]
		data.Owned[item] = true

		Twill.Data.Defer(player, function()
			print(`{player.Name} bought a {item}`)
		end)
	end)
end

return Shop
```

`Transact` returns `true`, or `false` with a reason. After a failure the data is as it was before, and nothing that was deferred runs.

| Reason | Cause |
| :--- | :--- |
| `not loaded` | The player has no data here |
| `yielded` | The function waited. It has to finish at once |
| `invalid` | The data cannot be stored, or `Validate` refused it without saying why |
| Any other text | What `Validate` said, or the error that the function raised |

## Move old saves forward

Raise `Version` by one and add the step that gets there. A player who joins takes every step they have not seen, in order. A new player takes none.

- A step that raises leaves the save as it was, and the player is turned away. Test each step with a copy of a real save.
- A save from a newer version stays as it is, so an old server cannot damage it during an update.
- Never change or remove a step that is live.

## Change someone who is not here

```luau
local outcome = Twill.Data.EditAsync(123456, "Stats.Wins", 5)
local reset = Twill.Data.ResetAsync(123456, "main", "Owned")
```

| Outcome | Meaning |
| :--- | :--- |
| `applied` | The player is on this server, and has it now |
| `queued` | It is made where they play, or when they join next |
| `blocked` | The path goes through something that is no table, or into a field of Twill |
| `refused` | `Validate` refused the result |
| `unsupported` | The value cannot be stored |
| `unknown` | There is no such branch |
| `failed` | Storage did not answer, or this user has no save |

A queued edit is checked when it is made, so `queued` does not promise that it stays.

## Sell developer products

```luau
-- ServerScriptService.Services.Products
local Twill = require("@game/ServerScriptService/Twill")

local Products = {}

function Products.Init()
	Twill.Monetization.HandleProduct(1234567, function(player, data)
		data.Coins += 1000
	end)
end

return Products
```

The reward and its receipt are saved in one write, and Roblox hears that the purchase is done only after that. When anything fails, the receipt stays open and Roblox delivers it again. Register products in `Init`, because an open receipt comes as soon as its buyer joins.

Twill takes only the products you register. A `ProcessReceipt` of your own goes on answering all others.

## When storage is out of reach

- A player whose data cannot be loaded is kicked with a message that asks them to rejoin. Their save is not touched.
- A save that fails is tried again. `Data.SaveAsync` returns `true` only when the data is stored.
- One server holds the data of a player at a time. When another server takes it over, the first one saves, lets go, and kicks the player.
- A Studio that cannot reach DataStores keeps everything in memory, and says so in the output.

Use `Store` for keys that do not belong to one player, such as a guild.
