<h1 align="center"><img src=".github/banner.svg" alt="Twill" width="100%"></h1>

<p align="center">
  <a href="https://andrian-syh.github.io/twill/start/">Get started</a> ·
  <a href="https://andrian-syh.github.io/twill/">Documentation</a> ·
  <a href="CHANGELOG.md">Changelog</a> ·
  <a href="CONTRIBUTING.md">Contribute</a>
</p>

<p align="center">
  <a href="https://github.com/andrian-syh/twill/actions/workflows/ci.yml"><img src="https://github.com/andrian-syh/twill/actions/workflows/ci.yml/badge.svg" alt="CI status"></a>
</p>

Twill is a Luau framework for Roblox. It covers the infrastructure that most games need, such as boot order, networking, saved player data, replicated state, and cleanup. Your game keeps its own genre, rules, and interface.

- It needs nothing but Roblox Studio.
- A module loads the first time you name it, so one you never use costs nothing.
- Everything that starts work can belong to a bag, and ends with it.

## Install

Pick one way. Each brings both halves from the same release.

- **New game:** open `Twill-Starter-v1.0.0.rbxl` from the [releases](https://github.com/andrian-syh/twill/releases). Both halves are in place, with empty folders for your code.
- **Existing game:** insert `Twill-v1.0.0.rbxm` from the same page, and move each `Twill` into the service that its folder is named after.
- **Wally:** add both packages to `wally.toml`.

```toml
[dependencies]
Twill = "andrian-syh/twill@1.0.0"

[server-dependencies]
TwillServer = "andrian-syh/twill-server@1.0.0"

[place]
shared-packages = "game.ReplicatedStorage.Packages"
```

`[place]` says where your project file puts the folder `Packages`, because the server half looks for the shared one there. Require both from their package folders, such as `@game/ServerScriptService/ServerPackages/TwillServer` and `@game/ReplicatedStorage/Packages/Twill`, and not from the paths that the examples show.

To save data while you test in Studio, publish the place and turn on [Studio access to API services](https://create.roblox.com/docs/cloud-services/data-stores#enable-studio-access). Without it Twill keeps data in memory. `print(Twill.Version)` shows the release you have.

## Two halves

Every client can read what is in `ReplicatedStorage`, so Twill is two modules. Secrets, limits, and every write to saved data belong on the server, in code that never replicates.

```luau
-- In a server script
local Twill = require("@game/ServerScriptService/Twill")

-- In a client script
local Twill = require("@game/ReplicatedStorage/Twill")
```

## A first game

This one gives a player a coin each second, keeps their coins, and shows them on the client.

1. Every ModuleScript in the folder you give to `Lifecycle.Start` is a service. Put this one in a folder named `Services`:

```luau
-- ServerScriptService.Services.Coins
local Twill = require("@game/ServerScriptService/Twill")

local Coins = {}

function Coins.OnPlayerReady(player, data, bag)
	Twill.Loop.Every(1, function()
		data.Coins += 1
	end, bag)
end

return Coins
```

2. Start it from a script. The gate holds each player until their data is loaded, and turns away anyone whose data cannot be:

```luau
-- ServerScriptService.Main
local Twill = require("@game/ServerScriptService/Twill")

Twill.Data.Configure({
	Store = "Players",
	Template = { Coins = 0 },
	Replicate = { "Coins" },
})

Twill.Lifecycle.SetPlayerGate(Twill.Data.Gate)
Twill.Lifecycle.Start(script.Parent.Services)
```

3. Watch the coins on the client:

```luau
-- StarterPlayer.StarterPlayerScripts.Main
local Twill = require("@game/ReplicatedStorage/Twill")

Twill.Replication.Observe("Data.Coins", function(coins)
	print(`{coins} coins`)
end)
```

The loop ends when the player leaves. Their data is saved then, while they play, and when the server closes.

## Guides

The [documentation](https://andrian-syh.github.io/twill/) has them too, with every function of every module.

- [Services and cleanup](docs/services.md): boot order, players who come and go, and bags that end what they hold.
- [Player data](docs/player-data.md): loading, transactions, migrations, edits of players who are away, and developer products.
- [Networking](docs/networking.md): remotes and their checks, ranks, and state that clients watch.
- [World and interface](docs/world.md): interfaces from tables, tweens, pools, walking agents, draws, and numbers.
- [Kits](docs/kits.md): money, items, daily rewards, and trades.
- [Run a live game](docs/live-game.md): the console, configs, leaderboards, other servers, and teleports.
- [Troubleshooting](docs/troubleshooting.md): what the messages in the output mean, and what to do.

## Modules

The server half has all of them. A client has those of the first three groups, except `Data` and `Store`. Of the last group it has `Authorization`, `Admin`, and `Kits`, which only read and ask there.

### Structure

| Module | What it does |
| :--- | :--- |
| `Lifecycle` | Starts the services of a game in order, and tells them who joins and leaves |
| `Scope` | Gives each player and character a bag that closes when they go |
| `Bag` | Holds what has to be cleaned up, and cleans it up once |
| `Watch` | Runs code for every player, child, or tagged instance, now and later |
| `Loop` | Repeats, delays, and spreads out work |
| `Signal` | Events of your own, with typed arguments |
| `Async` | Retries, deadlines, and work side by side |
| `Limit` | Says how often someone may do something |
| `Log` | Messages with a level and the name of their source |
| `Error` | Hears every error nobody caught |

### Data and network

| Module | What it does |
| :--- | :--- |
| `Net` | Remotes that carry only what they declare, checked before your code runs |
| `Replication` | State that the server publishes, and clients watch |
| `Data` | What players keep: loaded, migrated, changed as one, and saved |
| `Store` | Saved keys that one server holds at a time |
| `Schema` | Checks the shape of data that came from outside |
| `Serialize` | Turns Roblox values into something a DataStore takes |
| `Compress` | Makes large data small enough to store or send |

### World, numbers, and interface

| Module | What it does |
| :--- | :--- |
| `Tree` | Builds instances from a table |
| `Pool` | Uses parts and models again |
| `Tween` | Moves properties, attributes, and models over time |
| `Navigation` | Walks many agents on one loop |
| `BigNumber` | Whole numbers of any size |
| `Chance` | Weighted draws, and the odds to show for them |
| `Format` | Numbers and times that people can read |

### Systems

| Module | What it does |
| :--- | :--- |
| `Authorization` | Gives each player a rank, and says who reaches it |
| `Admin` | A console for the people who run the game, with a rank for each command |
| `Kits` | Money, items, daily rewards, and trades |
| `Monetization` | Pays out a developer product once, and tells who owns a pass |
| `Leaderstats` | Fills the player list of Roblox |
| `Board` | A leaderboard of the whole game |
| `LiveConfig` | The configs of the experience, with defaults |
| `CrossServer` | Messages and memory that all servers share |
| `Teleport` | Moves players to other servers, with what they carry kept from them |
| `Token` | Text that proves this game wrote it |
| `SecureRandom` | Draws nobody can predict, and draws anybody can check |
| `Filter` | Makes what players write fit for others to read |

## Contribute

[CONTRIBUTING.md](CONTRIBUTING.md) takes you from a clone to green tests. Report a vulnerability [in private](SECURITY.md).

## License

[MIT](LICENSE)
