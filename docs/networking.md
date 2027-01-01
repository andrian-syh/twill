# Networking

`Net` carries calls between a client and the server, and `Replication` keeps clients up to date with what the server knows. Neither needs a RemoteEvent of your own.

## Declare a remote

Both sides require the same ModuleScript, so they agree on what a call holds.

```luau
-- ReplicatedStorage.Remotes
local Twill = require("@game/ReplicatedStorage/Twill")

local Net = Twill.Net
local Types = Net.Types

return {
	Buy = Net.Declare("Buy", { Types.String(32) }, { Types.Boolean, Types.Optional(Types.String) }),
	EndRound = Net.Declare("EndRound"),
}
```

The first list is what a call takes. The second one makes it a question, and is what the answer holds. `Net.DeclareUnreliable` makes a remote whose calls may get lost, for something like an effect.

A remote that the two sides declare differently is refused with an error on the client.

## Choose a type

A type says what may arrive, and only the value travels. Take the smallest one that holds your values.

| Type | Holds | Bytes |
| :--- | :--- | :--- |
| `NumberU8`, `NumberU16`, `NumberU32` | Whole numbers from 0 to 255, 65,535, or 4,294,967,295 | 1, 2, 4 |
| `NumberI8`, `NumberI16`, `NumberI32` | The same sizes, half of them below zero | 1, 2, 4 |
| `NumberVarU` | Whole numbers from 0 to 2^35 - 1 | 1 to 5, fewer for small ones |
| `NumberVarI` | Whole numbers from -2^34 to 2^34 - 1 | 1 to 5, fewer for small ones |
| `NumberF16`, `NumberF32`, `NumberF64` | Any number, with about 3, 7, or 15 digits | 2, 4, 8 |
| `Boolean` | `true` or `false` | 1 |
| `String`, `Buffer` | Up to 65,536 bytes, or fewer, as in `String(32)` | The length, and a count |
| `Vector2F16`, `Vector2F32` | A `Vector2` | 4, 8 |
| `Vector3F16`, `Vector3F32` | A `Vector3` | 6, 12 |
| `CFrame` | Any `CFrame` | 48 |
| `CFrameRotF16`, `CFrameRot` | A `CFrame` that only moves and turns, with a rounded turn | 10, 16 |
| `Color3`, `Color3F32` | A `Color3`, with 256 steps for each channel, or exact | 3, 12 |
| `Instance`, `Player` | An instance that both sides can see | Beside the message |
| `Any` | Anything Roblox can send, with its type | More than the others |

`NumberF16` and the types that end in `F16` go up to 65,504 and get coarse far from zero. There are also `Nil`, `BrickColor`, `UDim`, `UDim2`, `Rect`, `Region3`, `NumberRange`, `NumberSequence`, `ColorSequence`, `TweenInfo`, and `DateTime`.

`Struct`, `Array`, `Map`, `Optional`, `Union`, `Enum`, and `Static` build a type out of others, such as `Types.Array(Types.Struct({ Id = Types.String(16), Amount = Types.NumberVarU }), 20)`.

## Serve it

```luau
-- ServerScriptService.Services.Requests
local Remotes = require("@game/ReplicatedStorage/Remotes")
local Shop = require("@game/ServerScriptService/Shop")
local Twill = require("@game/ServerScriptService/Twill")

local Requests = {}

function Requests.Init()
	Twill.Net.Handle(Remotes.Buy, Shop.Buy, {
		Rate = 4,
		Schema = { { "enum", "Sword", "Bow" } },
		Reject = function()
			return false, "refused"
		end,
	})

	Twill.Net.Handle(Remotes.EndRound, function(player)
		print(`{player.Name} ended the round`)
	end, { MinimumRank = 50 })
end

return Requests
```

A handler runs only after every check passed.

| Option | What it checks |
| :--- | :--- |
| `MinimumRank` | The rank that `Authorization` gives the player |
| `Rate` | How many calls a second one player may make, 20 when left out |
| `Schema` | A rule for each argument, as `Schema.Check` takes it |
| `Validate` | A function of yours. Only `true` lets the call through |
| `Reject` | Not a check. It returns the answer for a refused question, and every question needs one |

The types are checked too, and NaN, infinity, and text that is not UTF-8 are refused. None of this says that a player can afford something, so the handler still has to.

## Call it

```luau
-- StarterPlayer.StarterPlayerScripts.Shop
local Remotes = require("@game/ReplicatedStorage/Remotes")

local outcome, isBought, reason = Remotes.Buy:AskAsync("Bow")

if outcome == "Answered" and isBought then
	print("bought")
else
	print(`not bought: {reason or outcome}`)
end
```

`Fire` calls without an answer. `AskAsync` waits, and always returns:

| Outcome | Meaning |
| :--- | :--- |
| `Answered` | The handler ran, and its values follow |
| `Refused` | A check failed, or the handler raised or took longer than 10 seconds. The values of `Reject` follow, unless the call was refused before it was read |
| `TimedOut` | No answer came within 12 seconds |
| `Unsent` | The call never left, because it does not fit its types or the remote is not known to the server |

The server calls a client with `FireClient(player, ...)`, or with a list of players. A client listens with `Connect`. A server never asks a client, because a client can answer anything or nothing.

## Decide who may do what

```luau
-- ServerScriptService.Services.Staff
local Twill = require("@game/ServerScriptService/Twill")

local Authorization = Twill.Authorization
local Staff = { Priority = 1 }

function Staff.Init()
	Authorization.Configure({
		Default = 0,
		Users = { [123456] = 100 },
		Resolve = function(player)
			return if Authorization.InGroupAsync(player, 1234567, 200) then 50 else nil
		end,
	})
end

return Staff
```

A rank is a number, and a higher one may do more. A player holds the rank of `Users` or `Default` while `Resolve` asks. When Roblox does not say who is in a group, the answer is no.

## Show state

```luau
-- ServerScriptService.Services.Rounds
local Twill = require("@game/ServerScriptService/Twill")

local Replication = Twill.Replication
local Rounds = {}

function Rounds.Start()
	Replication.Set("Round", { Number = 1, Left = 30 })

	Twill.Loop.Every(1, function()
		Replication.Increment("Round", "Left", -1)
	end)
end

return Rounds
```

```luau
-- StarterPlayer.StarterPlayerScripts.Round
local Twill = require("@game/ReplicatedStorage/Twill")

Twill.Replication.Observe("Round.Left", function(left)
	print(`{left} seconds`)
end)
```

`Set` publishes to everyone, and `SetFor` to one player. Only what changed is sent, at most ten times a second. The fields that `Data` replicates arrive under the key `Data`, so `Data.Coins` is a path here too.
