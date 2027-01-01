# World and interface

These modules build what players see, move it, and write numbers they can read. They work on both sides. `Tree`, `Tween`, `Pool`, and `Navigation` take a bag last and end with it, as [Services and cleanup](services.md) shows.

## Build an interface

```luau
-- StarterPlayer.StarterPlayerScripts.Hud
local Players = game:GetService("Players")

local Twill = require("@game/ReplicatedStorage/Twill")

local Format = Twill.Format

local _, refs = Twill.Tree.Build({
	ClassName = "ScreenGui",
	Name = "Hud",
	ResetOnSpawn = false,
	Children = {
		{
			ClassName = "TextLabel",
			Ref = "Coins",
			Size = UDim2.fromOffset(200, 50),
			Position = UDim2.fromOffset(20, -60),
			Text = `{Format.Abbreviate(1234567)} coins`,
		},
	},
}, Players.LocalPlayer:WaitForChild("PlayerGui"))

Twill.Tween.Play(refs.Coins, { Position = UDim2.fromOffset(20, 20) }, { Time = 0.4 })
```

`Tree.Build` puts the tree into the game only when all of it could be made. Each `Ref` comes back in the second result. Texts that players wrote need [a filter](live-game.md#show-text-and-draws-that-players-trust) first.

## Move things

`Tween` moves properties, attributes such as `"@Charge"`, and the `Pivot` and `Scale` of a model. When two tweens want the same property, the newest gets it.

```luau
local door = Twill.Tween.new(model, { Pivot = open }, { Time = 1 }, bag)

door.OnCompleted:Connect(playSound)
door:Play()
```

Run tweens of instances on the client. The server refuses one without `AllowServer = true`, because every step of it is sent to every player.

## Use parts again

```luau
-- ServerScriptService.Services.Coins
local Workspace = game:GetService("Workspace")

local Twill = require("@game/ServerScriptService/Twill")

local Coins = {}

function Coins.Start()
	local template = Instance.new("Part")
	template.Name = "Coin"
	template.Anchored = true
	template.Size = Vector3.one

	local pool = Twill.Pool.new(template, { Size = 20, Max = 50, Parent = Workspace })

	Twill.Loop.Every(2, function()
		local coin = pool:Take(CFrame.new(math.random(-40, 40), 3, math.random(-40, 40)))

		if coin then
			Twill.Loop.After(10, function()
				pool:Return(coin)
			end)
		end
	end)
end

return Coins
```

`Take` returns `nil` when `Max` copies are out. Anchor the template, because a waiting copy is still in the world, far away.

## Walk an agent

```luau
local agent = Twill.Navigation.new(npc, nil, bag)

agent.OnArrived:Connect(function()
	agent:GoTo(nextPoint())
end)

agent.OnFailed:Connect(function(reason)
	print(`{npc.Name} gave up: {reason}`)
end)

agent:GoTo(nextPoint())
```

`GoTo` never waits. The agent takes a new route when something blocks the way, and gives up with `unreachable`, `too far`, `stuck`, `gone`, or `faulted`.

## Draw by chance

```luau
-- ServerScriptService.Services.Drops
local Twill = require("@game/ServerScriptService/Twill")

local Drops = {}

function Drops.Start()
	local drops = Twill.Chance.new()
	drops:AddItem("Wood", 90)
	drops:AddItem("Gem", 10, 1)

	for item, share in drops:GetProbabilities() do
		print(`{item}: {share * 100}%`)
	end

	print(`you get: {drops:Next()}`)
end

return Drops
```

The numbers are weights and need not add up to anything. Show `GetProbabilities` to players before they pay for a draw. For a draw that anybody can check, pass a round of [`SecureRandom`](live-game.md#show-text-and-draws-that-players-trust) to `Chance.new`.

## Write numbers

| Call | Text |
| :--- | :--- |
| `Format.Comma(1234567)` | `1,234,567` |
| `Format.Abbreviate(1234567)` | `1.23M` |
| `Format.Time(90)` | `01:30` |
| `Format.Duration(5400)` | `1 hour 30 minutes` |
| `Format.Ordinal(21)` | `21st` |

Luau counts whole numbers exactly up to 2^53. `BigNumber` has no end, and can stand in saved data as it is.

## Keep Roblox values in saved data

A DataStore takes no `Vector3`, `CFrame`, or `Color3`. `Serialize.Encode` turns them into tables it takes, and `Serialize.Decode` turns them back. `Compress.Encode` makes one text of a large table, such as a house of many parts.
