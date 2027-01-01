# Services and cleanup

A game on Twill is a folder of services. `Lifecycle` starts them in order and tells them who plays, and bags end everything they began.

## Write a service

Each ModuleScript directly inside the folder is one service, and every field of it is optional.

```luau
-- ServerScriptService.Services.Rounds
local Twill = require("@game/ServerScriptService/Twill")

local Rounds = { Priority = 10, OnEnded = Twill.Signal.new() }
local number = 0

function Rounds.Start()
	Twill.Loop.Every(30, function()
		number += 1
		Rounds.OnEnded:Fire(number)
	end)
end

function Rounds.OnPlayerReady(player, _, bag)
	bag:Connect(player.CharacterAdded, function(character)
		print(`{character.Name} spawned in round {number + 1}`)
	end)
end

return Rounds
```

| Field | When it runs |
| :--- | :--- |
| `Priority` | Lower numbers boot first, 100 when left out. Names settle a tie |
| `Critical` | `true` turns every player away when this service cannot start |
| `Init` | Once, before any service has started. Set things up here |
| `Start` | Once, after every `Init` has ended |
| `OnPlayerReady` | For each player, once their data is there. The bag closes when they leave |
| `OnPlayerRemoving` | For each player who was ready, when they leave |

The functions take no `self`. Start the folder from a script:

```luau
-- ServerScriptService.Main
local Twill = require("@game/ServerScriptService/Twill")

Twill.Lifecycle.Start(script.Parent.Services)
```

A client can have services of its own in the same way, with `Init` and `Start` only.

## Call another service

```luau
-- ServerScriptService.Services.Rewards
local Twill = require("@game/ServerScriptService/Twill")

local logger = Twill.Log.new("Rewards")
local Rewards = {}

function Rewards.Init()
	local Rounds = Twill.Lifecycle.Get("Rounds")

	Rounds.OnEnded:Connect(function(number)
		logger:Info(`round {number} is over`)
	end)
end

return Rewards
```

`Lifecycle.Get` works from `Init` on, whatever the order. A `Signal` calls every listener, also after one of them failed.

## Give everything an owner

A bag closes what you put into it, newest first. Ask for the bag that lives as long as a thing should:

| Bag | Closes |
| :--- | :--- |
| `Scope.Player(player)` | When the player leaves |
| `Scope.Character(character)` | When the character goes, at respawn |
| `Scope.Alive(character)` | At the moment of death |
| `Scope.Framework()` | Never, while the server or the client runs |
| `Bag.new()` | When you call `Destroy` |

Most functions of Twill that start something take a bag as their last argument. `Loop.Every(1, regenerate, Scope.Alive(character))` ends with the character, and nobody has to remember it.

## Follow what comes and goes

```luau
-- ServerScriptService.Services.Hazards
local Players = game:GetService("Players")

local Twill = require("@game/ServerScriptService/Twill")

local Hazards = {}

function Hazards.Start()
	Twill.Watch.Tagged("Hazard", function(part, bag)
		bag:Connect(part.Touched, function(hit)
			local player = Players:GetPlayerFromCharacter(hit.Parent)

			if player and player.Character then
				player.Character.Humanoid:TakeDamage(10)
			end
		end)
	end)
end

return Hazards
```

`Watch` calls back for what is there already and for what comes later. Each one gets a bag, which closes when the tag or the instance goes. `Watch.Players` and `Watch.Children` work alike.

## Wait without getting stuck

```luau
local isDone, result = Twill.Async.Timeout(5, function()
	return HttpService:GetAsync(url)
end)

local hasSaved, problem = Twill.Async.Retry(function()
	return store:SetAsync(key, value)
end, { Attempts = 3, Owner = bag })
```

Both return `false` and a reason instead of raising an error. After a deadline, the reason is `Async.TimedOut`.

## See what happens

A logger names its source and has the levels `Debug`, `Info`, `Warn`, and `Error`. `Log.SetLevel` sets what is shown. `Error.Install(logger)` writes every error that nobody caught to a logger. On the server it can post them to a webhook too.
