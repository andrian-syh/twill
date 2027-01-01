# Run a live game

These modules work across servers, or help the people who run the game. All of them are on the server.

## Bring up a console

```luau
-- ServerScriptService.Services.Staff
local Twill = require("@game/ServerScriptService/Twill")

local Staff = { Priority = 1 }

function Staff.Init()
	Twill.Authorization.Configure({ Users = { [123456] = 100 } })

	Twill.Admin.Configure({
		MinimumRank = 50,
		Commands = { moderation = 80, playerdata = 100 },
	})
end

return Staff
```

```luau
-- StarterPlayer.StarterPlayerScripts.Console
local Twill = require("@game/ReplicatedStorage/Twill")

Twill.Admin.StartAsync()
```

F2 opens the console for everyone, and the server runs a command only for a player with its rank. `Admin.Register` takes commands of your own, written for [Cmdr](https://eryn.io/Cmdr/).

| Command | What it does |
| :--- | :--- |
| `moderation` | Kicks, bans, and unbans users below the rank of whoever asks |
| `playerdata` | Reads and changes saved data, wherever the user is |
| `rank` | Shows a rank, or changes it for a visit |
| `pass` | Tells whether a player owns a pass |
| `repl` | Reads replicated state, and holds back a key |
| `twill` | Shows services, remotes, and traffic |
| `loglevel`, `saveall`, `verifyroll` | Change the log level, save everybody, and check a fair draw |

## Change values without an update

```luau
-- ServerScriptService.Services.Tuning
local Twill = require("@game/ServerScriptService/Twill")

local LiveConfig = Twill.LiveConfig
local Tuning = {}

function Tuning.Init()
	LiveConfig.Configure({ Defaults = { BossHealth = 500, IsEventOn = false } })
end

function Tuning.Start()
	LiveConfig.Observe("IsEventOn", function(isOn)
		print(`event: {isOn}`)
	end)

	print(`the boss has {LiveConfig.Get("BossHealth")} health`)
end

return Tuning
```

The values come from the [configs](https://create.roblox.com/docs/production/configs) of the experience. A default stands in until they arrive, and whenever one has another type.

## Show the best players

```luau
-- ServerScriptService.Services.Visits
local Players = game:GetService("Players")

local Twill = require("@game/ServerScriptService/Twill")

local Visits = {}
local board

function Visits.Init()
	board = Twill.Board.new("Visits", { Size = 10 })
	board.OnUpdated:Connect(function(top)
		for _, entry in top do
			local player = Players:GetPlayerByUserId(entry.UserId)

			if player then
				Twill.Replication.SetFor(player, "Place", entry.Rank)
			end
		end
	end)

	Twill.Leaderstats.Bind({ { Name = "Place", Key = "Place" } })
end

function Visits.OnPlayerReady(player)
	board:Increment(player.UserId, 1)
end

return Visits
```

A board gathers changes and writes them once a minute, so an entry shows after that. It stays empty in a place that is not published. `Leaderstats` fills the player list of Roblox from replicated state, here with the place of each player among the best ten.

## Talk to other servers

```luau
-- ServerScriptService.Services.News
local Twill = require("@game/ServerScriptService/Twill")

local News = {}

function News.Start()
	Twill.CrossServer.SubscribeAsync("News", function(message)
		print(`news: {message.Text}`)
	end)

	Twill.CrossServer.PublishAsync("News", { Text = "a server opened" })
end

return News
```

A message can get lost, so nothing that matters may depend on one. `CrossServer.Map` keeps values in memory for a while, for something like a list of lobbies.

## Move players

```luau
local isSent, code = Twill.Teleport.SendAsync(ARENA_PLACE, squad, {
	Reserve = true,
	Party = true,
	Data = { Mode = "ranked" },
})
```

`Reserve` opens a server of their own, and `code` leads others there through `AccessCode`. On the other side, `Teleport.ReceiveAsync(player)` returns `Data` once.

`Data` waits in memory, and the players carry only a ticket that the game signed. So every place needs the same secret, set in `Init`:

```luau
Twill.Token.Configure({ Secret = require(ServerStorage.TeleportSecret) })
```

Make the secret once with `SecureRandom.Id(64)`. Keep it in a ModuleScript in `ServerStorage`, where no client can read it.

| `SendAsync` answers | Meaning |
| :--- | :--- |
| `nobody to send` | Every player had left |
| `data not kept` | Memory did not take `Data`, so nobody was sent |
| `some not sent` | Roblox refused a player. `Teleport.OnFailed` names each one |

Studio plays a teleport between the places of a published game: press **Test**, and the other place starts as a new server in the same window. It starts from what is stored in the cloud, so publish or save that place with Twill in it first. `game.JobId` stays empty there, so try `ServerId` in the running game.

## Show text and draws that players trust

```luau
-- ServerScriptService.Services.Fairness
local Twill = require("@game/ServerScriptService/Twill")

local Fairness = {}

function Fairness.Start()
	local round = Twill.SecureRandom.Commit()
	print(`promise: {round.Commitment}`)

	local prize = round:Pick({ "Wood", "Stone", "Gold" })
	local seed = round:Reveal()

	print(`{prize}, checked: {Twill.SecureRandom.Verify(round.Commitment, seed)}`)
end

return Fairness
```

Publish the promise before a draw and the seed after it, and anybody can check that nothing was changed in between.

Text that one player wrote and another one reads goes through `Filter.ForBroadcastAsync(text, userId)`. It returns `nil` when Roblox does not answer, and never the text that went in.
