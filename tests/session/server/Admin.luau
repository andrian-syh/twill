-- // VARIABLES // --
-- | Services | --
const Players = game:GetService("Players")

-- | Modules | --
const Authorization = require("./Authorization")
const Cases = require("@game/ReplicatedStorage/TwillTests/Cases")
const Mock = require("@game/ServerScriptService/Twill/Store/Mock")
const Moderation: any = require("@game/ServerScriptService/Twill/Admin/Commands/moderation")
const Platform: any = require("@game/ServerScriptService/Twill/Platform")
const Rank: any = require("@game/ServerScriptService/Twill/Admin/Commands/rank")
const Twill = require("@game/ServerScriptService/Twill")

const Admin = Twill.Admin
const Data = Twill.Data

-- | Configuration | --
const NAMED = 987654321
const STRANGER = 555

-- // FUNCTIONS // --
--[[
	Makes the context of a command that a player runs.

	@param player Player? -- The player, or nothing for the server
	@param words number? -- How many words they typed after the command
	@return any -- The context, with what it wrote in Lines
]]
const function newContext(player: Player?, words: number?): any
	const context: any = { Executor = player, RawArguments = table.create(words or 3, "word"), Lines = {} }

	function context.Reply(_, message: string)
		table.insert(context.Lines, message)
	end

	return context
end

--[[
	Tells whether a command wrote something.

	@param context any -- The command
	@param text string -- What
	@return boolean -- Whether a line has it
]]
const function hasLine(context: any, text: string): boolean
	return string.find(table.concat(context.Lines, "\n"), text, 1, true) ~= nil
end

--[[
	Stands in for the moderation of Roblox until the case ends.

	@param test Cases.Test -- The case
	@return { any } -- What was called with what
]]
const function hearModeration(test: Cases.Test): { any }
	const calls: { any } = {}

	for _, name in { "BanAsync", "UnbanAsync", "Kick" } do
		const before = Platform[name]
		Platform[name] = function(...: any)
			table.insert(calls, { name, ... })
		end
		test.Finally(function()
			Platform[name] = before
		end)
	end

	const nameOf = Platform.GetNameAsync
	Platform.GetNameAsync = function(userId: number): string
		task.wait()
		return if userId == STRANGER then "Stranger" else error("deliberate", 0)
	end
	test.Finally(function()
		Platform.GetNameAsync = nameOf
	end)

	return calls
end

-- // INITIALIZATION // --
const wrong: { { any } } = {
	{ 5, "expects a table" },
	{ {}, "MinimumRank of Admin" },
	{ { MinimumRank = 0 / 0 }, "MinimumRank of Admin" },
	{ { MinimumRank = 1, Ranks = {} }, "no option 'Ranks'" },
	{ { MinimumRank = 1, Commands = 5 }, "Commands of Admin" },
	{ { MinimumRank = 1, Commands = { ban = "90" } }, "no rank for 'ban'" },
	{ { MinimumRank = 1, TwillCommands = { "ban" } }, "names 'ban'" },
	{ { MinimumRank = 1, TwillCommands = 5 }, "TwillCommands of Admin" },
	{ { MinimumRank = 1, DefaultCommands = { 5 } }, "DefaultCommands of Admin" },
}
const answers: { string } = {}
const early = tostring(select(2, pcall(Admin.RunAsync, "twill")))

for index, case in wrong do
	answers[index] = tostring(select(2, pcall(Admin.Configure :: any, case[1])))
end

Admin.Register(game:GetService("ServerScriptService").TwillTests.Commands)
Admin.Configure({
	MinimumRank = 50,
	Commands = { Moderation = 90, saveall = 60 },
	DefaultCommands = { "DefaultUtil" },
})

return {
	["a config that cannot be used is refused, and nothing is kept of it"] = function(test: Cases.Test)
		test.True(string.find(early, "Admin.RunAsync was called before", 1, true), early)

		for index, case in wrong do
			test.True(string.find(answers[index], case[2], 1, true), answers[index])
		end

		test.Raises(function()
			Admin.Configure({ MinimumRank = 1 })
		end, "was called already")
		test.True(Authorization, "the ranks come from its spec")
	end,

	["the server runs commands of the game, of Twill, and of Cmdr"] = function(test: Cases.Test)
		test.Equal(Admin.RunAsync("greet Ann"), "hello Ann, from the server", "one of the game")
		test.Equal(Admin.RunAsync("hello Ann"), "hello Ann, from the server", "by its other name")
		test.Equal(Admin.RunAsync("twill version"), `Twill {Twill.Version}`, "one of Twill")
		test.Equal(Admin.RunAsync("twill"), `Twill {Twill.Version}`, "with every topic")
		test.True(Admin.Cmdr.Registry:GetCommand("len"), "a group of Cmdr that was asked for")
		test.Equal(Admin.Cmdr.Registry:GetCommand("announce"), nil, "none that was not")
		test.True(string.find(Admin.RunAsync("nonsense"), "not a valid command", 1, true), "no command")
	end,

	["it reads and changes saved data"] = function(test: Cases.Test)
		const player = Players:GetPlayers()[1]

		if not Data.Get(player) then
			Data.Gate(player, function() end)
		end

		const data = Data.Get(player)
		data.Coins = 5
		const name = player.Name
		test.Equal(Admin.RunAsync(`playerdata set {name} main Coins 7`), "applied", "a field is set")
		test.Equal(data.Coins, 7, "to what was typed")
		test.True(
			string.find(
				Admin.RunAsync(`playerdata set {name} main Coins -7`),
				"the check of this game refused",
				1,
				true
			),
			"what the game refuses is refused"
		)
		test.Equal(data.Coins, 7, "and changes nothing")
		test.Equal(Admin.RunAsync(`playerdata reset {name} main Coins`), "main applied", "a field is put back")
		test.Equal(data.Coins, 0, "to the template")
		test.True(
			string.find(Admin.RunAsync(`playerdata get {name} main Coins`), "Read 1 scope", 1, true),
			"it is read"
		)
		test.True(string.find(Admin.RunAsync(`playerdata get {name} main Nothing`), "Read 0 scopes", 1, true), "or not")
		test.True(string.find(Admin.RunAsync(`playerdata status {name}`), "Read the storage", 1, true), "who holds it")
		test.True(string.find(Admin.RunAsync(`playerdata save {name}`), "Saved", 1, true), "it is saved")
		test.True(
			string.find(Admin.RunAsync(`playerdata versions {name} main`), "Nothing older", 1, true),
			"no versions"
		)
		test.True(string.find(Admin.RunAsync("saveall"), "is being saved", 1, true), "all of it is")

		for command, why in
			{
				[`playerdata get {name} Nothing`] = "There is no such scope",
				[`playerdata set {name} all Coins 5`] = "Give one scope",
				[`playerdata set {name} main Pets 5`] = "name of a scope",
				[`playerdata set {name} main a..b 5`] = "no path",
				[`playerdata set {name} main __twillVersion 5`] = "cannot be written",
				[`playerdata reset {name} all Coins`] = "Give one scope",
				[`playerdata versions {name} all`] = "Give one scope",
			}
		do
			const answer = Admin.RunAsync(command)
			test.True(string.find(answer, why, 1, true), `{command}: {answer}`)
		end

		test.True(Mock, "the storage is a stand-in")
	end,

	["it reads replicated state, and holds a key back"] = function(test: Cases.Test)
		const player = Players:GetPlayers()[1]
		Twill.Replication.Set("AdminSeen", { Deep = 5 })
		test.Equal(Admin.RunAsync("repl get AdminSeen.Deep"), "5", "a shared value")
		Twill.Replication.SetFor(player, "AdminSeen", { Deep = 6 })
		test.Equal(Admin.RunAsync(`repl getfor {player.Name} AdminSeen.Deep`), "6", "what one player sees")
		test.True(string.find(Admin.RunAsync("repl get Nothing"), "sees nothing", 1, true), "nothing")
		test.True(string.find(Admin.RunAsync("repl freeze AdminSeen"), "held back", 1, true), "it is held back")
		test.True(string.find(Admin.RunAsync("repl unfreeze AdminSeen"), "sent again", 1, true), "and let go")
		test.True(string.find(Admin.RunAsync("repl throttle AdminSeen 5"), "every 5 seconds", 1, true), "it is slowed")
		test.True(string.find(Admin.RunAsync("repl throttle AdminSeen"), "whenever", 1, true), "and not any more")
		test.True(string.find(Admin.RunAsync("repl throttle AdminSeen -5"), "number of seconds", 1, true), "not back")
		test.True(string.find(Admin.RunAsync("repl freeze AdminSeen.Deep"), "whole key", 1, true), "only as a whole")
		test.True(string.find(Admin.RunAsync("repl get a..b"), "Give a key", 1, true), "a wrong path")
		Twill.Replication.SetFor(player, "AdminSeen", nil)
		Twill.Replication.Set("AdminSeen", nil)
	end,

	["the other commands do what they say"] = function(test: Cases.Test)
		const player = Players:GetPlayers()[1]
		const level = Admin.RunAsync("loglevel")
		test.Equal(level, Twill.Log.GetLevel(), "the log level is read")
		Admin.RunAsync("loglevel Error")
		test.Equal(Twill.Log.GetLevel(), "Error", "and changed")
		Admin.RunAsync(`loglevel {level}`)
		test.Equal(Twill.Log.GetLevel(), level, "and put back")

		const round = Twill.SecureRandom.Commit()
		test.Equal(Admin.RunAsync(`verifyroll {round.Commitment} {round:Reveal()}`), "true", "a seed that fits")
		const other = Twill.SecureRandom.Commit():Reveal()
		test.Equal(Admin.RunAsync(`verifyroll {round.Commitment} {other}`), "false", "one that does not")
		test.True(string.find(Admin.RunAsync(`verifyroll {round.Commitment} abc`), "no seed", 1, true), "none")

		const owns = Platform.UserOwnsPassAsync
		test.Finally(function()
			Platform.UserOwnsPassAsync = owns
			Twill.Monetization.ForgetPasses(player)
		end)
		Platform.UserOwnsPassAsync = function(): any
			return true
		end
		test.Equal(Admin.RunAsync(`pass check {player.Name} 77`), "true", "a pass")
		Platform.UserOwnsPassAsync = function(): any
			return false
		end
		test.Equal(Admin.RunAsync(`pass check {player.Name} 77`), "true", "it is remembered")
		Admin.RunAsync(`pass forget {player.Name}`)
		test.Equal(Admin.RunAsync(`pass check {player.Name} 77`), "false", "and forgotten")
		test.True(string.find(Admin.RunAsync(`pass check {player.Name} 1.5`), "Give the id", 1, true), "no id")
	end,

	["nobody is moderated by someone who does not stand above them"] = function(test: Cases.Test)
		const calls = hearModeration(test)
		const player = Players:GetPlayers()[1]

		for _, action in { "ban", "unban", "kick" } do
			const own = newContext(player)
			Moderation(own, action, { player.UserId }, "reason")
			test.True(hasLine(own, "to yourself"), `{action}: oneself`)
			const above = newContext(player)
			Moderation(above, action, { STRANGER, NAMED }, "reason")
			test.True(
				hasLine(above, `{NAMED} has a rank as high as yours`),
				`{action}: somebody away with a higher rank`
			)
		end

		test.Equal(#calls, 0, "Roblox is never asked")
	end,

	["a ban says what it should"] = function(test: Cases.Test)
		const calls = hearModeration(test)
		const player = Players:GetPlayers()[1]
		const context = newContext(player)
		Moderation(context, "ban", { STRANGER }, "cheating", 3600, true, true, "seen twice")
		test.Equal(
			calls[1],
			{
				"BanAsync",
				{
					UserIds = { STRANGER },
					Duration = 3600,
					DisplayReason = "cheating",
					PrivateReason = "seen twice",
					ExcludeAltAccounts = true,
					ApplyToUniverse = true,
				},
			} :: { any },
			"everything that was asked for"
		)
		test.True(hasLine(context, "Stranger (555)"), "it names the user")
		test.True(
			string.find(Moderation(newContext(nil), "ban", { STRANGER }, "cheating"), "Banned: Stranger (555)", 1, true),
			"the server may do it too"
		)
		test.Equal(calls[2][2].Duration, -1, "for ever, when nothing else is said")
		test.Equal(calls[2][2].PrivateReason, "cheating", "with the same reason for the team")
		test.True(calls[2][2].ApplyToUniverse == false and calls[2][2].ExcludeAltAccounts == false, "and no more")
		Moderation(newContext(nil), "unban", { STRANGER }, true)
		test.Equal(
			calls[3],
			{ "UnbanAsync", { UserIds = { STRANGER }, ApplyToUniverse = true } } :: { any },
			"it is lifted"
		)
		Platform.BanAsync = function()
			error("deliberate", 0)
		end
		test.Equal(Moderation(newContext(nil), "ban", { 1 }, "x"), "Roblox refused: deliberate", "a failure is told")
		test.Equal(Moderation(newContext(nil), "kick", { STRANGER }, "x"), "None of them is on this server.", "a kick")
		Moderation(newContext(nil), "kick", { STRANGER, player.UserId }, "x")
		test.Equal(calls[4], { "Kick", player, "x" } :: { any }, "of who is here")

		for _, case in
			{
				{ {}, "x", "Nobody has that name" },
				{ { STRANGER }, "", "Give a reason" },
				{ { STRANGER }, string.rep("a", 256), "at most 255" },
			} :: { { any } }
		do
			test.True(string.find(Moderation(newContext(nil), "kick", case[1], case[2]), case[3], 1, true), case[3])
		end

		test.True(
			string.find(Moderation(newContext(nil, 4), "kick", { STRANGER }, "two words"), "too many", 1, true),
			"a reason without quotes is not cut"
		)
	end,

	["nobody gives a rank that they do not stand above"] = function(test: Cases.Test)
		const players = Players:GetPlayers()
		const own = newContext(players[1])
		Rank(own, "set", players[1], 1)
		test.True(hasLine(own, "your own rank"), "not to oneself")
		test.Equal(Rank(newContext(nil), "set", players[1], 1.5), "A rank is a whole number.", "no fraction")
		test.Equal(
			Rank(newContext(nil), "show", players[1]),
			tostring(Twill.Authorization.GetRank(players[1])),
			"it is shown"
		)

		if test.Clients < 2 then
			return
		end

		const above = newContext(players[1])
		Rank(above, "set", players[2], 1000)
		test.True(hasLine(above, "You cannot give") or hasLine(above, "as high as yours"), "none above one's own")
	end,

	["wrong arguments are refused by name"] = function(test: Cases.Test)
		const all: any = Admin

		for _, name in { "Register", "RegisterTypes" } do
			test.Raises(function()
				all[name](5)
			end, `Admin.{name} expects`)
		end

		test.Raises(function()
			all.RunAsync(5)
		end, "Admin.RunAsync expects a command")
	end,
}
