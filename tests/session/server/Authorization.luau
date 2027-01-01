-- // VARIABLES // --
-- | Services | --
const Players = game:GetService("Players")
const Workspace = game:GetService("Workspace")

-- | Modules | --
const Cases = require("@game/ReplicatedStorage/TwillTests/Cases")
const Platform = require("@game/ServerScriptService/Twill/Platform")
const Remotes = require("@game/ReplicatedStorage/TwillTests/Remotes")
const Twill = require("@game/ServerScriptService/Twill")

const Authorization = Twill.Authorization

-- | Configuration | --
const NAMED = 987654321
const FIRST = 7
const RESOLVED = 20

-- | State Management | --
const during: { [Player]: number } = {}

-- // FUNCTIONS // --
--[[
	Answers for the groups of Roblox until the case ends.

	@param test Cases.Test -- The case
	@param answer (userId: number, groupId: number) -> any -- What it says
]]
const function answerWith(test: Cases.Test, answer: (userId: number, groupId: number) -> any)
	const before = Platform.GetRolesInGroupAsync
	Platform.GetRolesInGroupAsync = answer
	test.Finally(function()
		Platform.GetRolesInGroupAsync = before
	end)
end

-- // INITIALIZATION // --
const early = Authorization.GetUserRank(NAMED)
const wrong: { { any } } = {
	{ 5, "expects a table" },
	{ { Defaults = 1 }, "no option 'Defaults'" },
	{ { Default = "1" }, "Default of" },
	{ { Default = 0 / 0 }, "Default of" },
	{ { Default = math.huge }, "Default of" },
	{ { Users = 5 }, "Users of" },
	{ { Users = { ["123"] = 1 } }, "no user id" },
	{ { Users = { [1.5] = 1 } }, "no user id" },
	{ { Users = { [1] = "100" } }, "the rank of the user 1" },
	{ { Users = { [1] = 0 / 0 } }, "the rank of the user 1" },
	{ { Resolve = 5 }, "Resolve of" },
}
const answers: { string } = {}

for index, case in wrong do
	const _, problem = pcall(Authorization.Configure, case[1])
	answers[index] = tostring(problem)
end

const users = { [NAMED] = 100 }
Authorization.Configure({
	Default = FIRST,
	Users = users,
	Resolve = function(player: Player): number
		task.wait(0.2)
		during[player] = Authorization.GetRank(player)
		return RESOLVED
	end,
})
users[NAMED] = 1

Twill.Net.Handle(Remotes.SetRank, function(player: Player, rank: number)
	Authorization.SetRank(player, rank)
end)

return {
	["a config that cannot be used is refused, and nothing is kept of it"] = function(test: Cases.Test)
		for index, case in wrong do
			test.True(string.find(answers[index], case[2], 1, true), `config {index}: {answers[index]}`)
		end

		test.Raises(function()
			Authorization.Configure({})
		end, "was called already")
	end,

	["a named user has their rank while they are away"] = function(test: Cases.Test)
		test.Equal(early, nil, "nobody has one before Configure")
		test.Equal(Authorization.GetUserRank(NAMED), 100, "it is the one that was given then")
		test.Equal(Authorization.GetUserRank(NAMED + 1), nil, "nobody else has one")
	end,

	["everybody holds the first rank until theirs is decided"] = function(test: Cases.Test)
		for _, player in Players:GetPlayers() do
			test.Eventually(function()
				return during[player] ~= nil
			end, "Resolve is asked")
			test.Equal(during[player], FIRST, "with the default in place")
		end
	end,

	["a call below the rank of its remote is counted"] = function(test: Cases.Test)
		test.Eventually(function()
			const entry = Twill.Net.GetStats().Remotes.TestRanked
			return entry and (entry.Refused.Rank or 0) >= #Players:GetPlayers()
		end, "as Rank", 25)
	end,

	["what a player is in a group is asked once, unless it failed"] = function(test: Cases.Test)
		const player = Players:GetPlayers()[1]
		local asked = 0
		local answer: any = nil
		answerWith(test, function(userId: number, groupId: number): any
			asked += 1
			test.True(userId == player.UserId and groupId == 11, "who is asked about")
			task.wait()
			return if answer == nil then error("deliberate", 0) else answer
		end)

		for _, broken in { false, "text", {}, { IsMember = "yes" } } :: { any } do
			answer = if broken == false then nil else broken
			test.Equal(Authorization.GetGroupStandingAsync(player, 11), nil, `{tostring(broken)} says nothing`)
			test.Equal(Authorization.InGroupAsync(player, 11), false, "and lets nobody in")
		end

		answer = {
			IsMember = true,
			Roles = {
				{ Name = "Member", Rank = 1 },
				{ Name = "Builder", Rank = 100, Id = 5 },
				{ Name = "Broken" },
				5,
			},
		}
		asked = 0
		const standing: any = Authorization.GetGroupStandingAsync(player, 11)
		test.Equal(standing, { IsMember = true, Ranks = { 1, 100 }, Roles = { "Member", "Builder" } }, "every role")
		test.True(Authorization.GetGroupStandingAsync(player, 11) == standing and asked == 1, "it is remembered")
		test.Raises(function()
			standing.IsMember = false
		end, "readonly")
		test.Raises(function()
			table.insert(standing.Ranks, 255)
		end, "readonly")

		for _, case in { { nil, true }, { 0, true }, { 100, true }, { 101, false } } :: { { any } } do
			test.Equal(Authorization.InGroupAsync(player, 11, case[1]), case[2], `rank {case[1]}`)
		end
	end,

	["who is in no group reaches no rank in it"] = function(test: Cases.Test)
		const player = Players:GetPlayers()[1]
		answerWith(test, function(): any
			return { IsMember = false, Roles = { { Name = "Guest", Rank = 0 } } }
		end)
		test.Equal(Authorization.InGroupAsync(player, 12), false, "a guest is no member")
		test.Equal(Authorization.InGroupAsync(player, 12, 0), false, "also at the lowest rank")
		answerWith(test, function(): any
			return { IsMember = true }
		end)
		test.Equal(Authorization.InGroupAsync(player, 13), true, "a member without roles")
		test.Equal(Authorization.InGroupAsync(player, 13, 1), false, "has no rank")
	end,

	["wrong arguments are refused by name"] = function(test: Cases.Test)
		const all: any = Authorization
		const player = Players:GetPlayers()[1]

		for _, name in { "GetRank", "AtLeast", "OnChanged", "SetRank", "GetGroupStandingAsync", "InGroupAsync" } do
			for _, value in { Workspace, 5, {} } :: { any } do
				test.Raises(function()
					all[name](value, 1)
				end, `Authorization.{name} expects a player`)
			end
		end

		for _, rank in { "5", 0 / 0, math.huge } :: { any } do
			test.Raises(function()
				all.SetRank(player, rank)
			end, "Authorization.SetRank expects a finite number")
			test.Raises(function()
				all.InGroupAsync(player, 11, rank)
			end, "Authorization.InGroupAsync expects a number")
		end

		for _, rank in { "5", 0 / 0 } :: { any } do
			test.Raises(function()
				all.AtLeast(player, rank)
			end, "Authorization.AtLeast expects a number")
		end

		for _, id in { "5", 1.5, 0 / 0 } :: { any } do
			test.Raises(function()
				all.GetUserRank(id)
			end, "Authorization.GetUserRank expects a user id")

			for _, name in { "GetGroupStandingAsync", "InGroupAsync" } do
				test.Raises(function()
					all[name](player, id)
				end, `Authorization.{name} expects a group id`)
			end
		end
	end,
}
