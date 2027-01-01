-- // VARIABLES // --
-- | Services | --
const Players = game:GetService("Players")
const Workspace = game:GetService("Workspace")

-- | Modules | --
const Cases = require("@game/ReplicatedStorage/TwillTests/Cases")
const Twill = require("@game/ServerScriptService/Twill")

const Leaderstats = Twill.Leaderstats
const Replication = Twill.Replication

-- | State Management | --
local lastKey = 0

-- // FUNCTIONS // --
--[[
	Returns what holds a stat of a player.

	@param player Player -- The player
	@param name string -- The stat
	@return any -- Its holder, or nothing
]]
const function holder(player: Player, name: string): any
	const folder = player:FindFirstChild("leaderstats")

	return if folder then folder:FindFirstChild(name) else nil
end

--[[
	Makes a name that nobody has used.

	@param test Cases.Test -- The case
	@return string -- The name, for a key and a stat
]]
const function newName(test: Cases.Test): string
	lastKey += 1
	const name = `Stat{lastKey}`
	test.Finally(function()
		Replication.Set(name, nil)
	end)

	return name
end

-- // INITIALIZATION // --
return {
	["a stat follows its key, for everyone or for one"] = function(test: Cases.Test)
		const player = Players:GetPlayers()[1]
		const name = newName(test)
		Replication.Set(name, { Deep = { Coins = 5 } })
		Leaderstats.Bind({ { Name = name, Key = name, Path = "Deep.Coins" } })
		test.True(holder(player, name):IsA("IntValue") and holder(player, name).Value == 5, "it is there at once")
		Replication.SetPath(name, "Deep.Coins", 6)
		test.Eventually(function()
			return holder(player, name).Value == 6
		end, "a change is shown")
		Replication.SetFor(player, name, { Deep = { Coins = 9 } })
		test.Eventually(function()
			return holder(player, name).Value == 9
		end, "their own value stands above")
		Replication.SetFor(player, name, nil)
		test.Eventually(function()
			return holder(player, name).Value == 6
		end, "until it is gone")
		local folders = 0

		for _, child in player:GetChildren() do
			folders += if child.Name == "leaderstats" then 1 else 0
		end

		test.Equal(folders, 1, "in one folder")
	end,

	["its holder fits the value, and goes when there is none"] = function(test: Cases.Test)
		const player = Players:GetPlayers()[1]
		const name = newName(test)
		Leaderstats.Bind({ { Name = name, Key = name, Places = 1 } })
		test.Equal(holder(player, name), nil, "nothing to show yet")
		const cases: { { any } } = {
			{ 5, "IntValue", 5 },
			{ 5.5, "NumberValue", 5.5 },
			{ 6, "NumberValue", 6 },
			{ "text", "StringValue", "text" },
			{ true, "BoolValue", true },
			{ 1e300, "NumberValue", 1e300 },
			{ Twill.BigNumber.new("1500"), "StringValue", "1.5K" },
			{ -3, "IntValue", -3 },
		}

		for index, case in cases do
			Replication.Set(name, case[1])
			test.Eventually(function()
				const held = holder(player, name)
				return held and held.ClassName == case[2] and held.Value == case[3]
			end, `case {index}`)
		end

		for _, unfit in { { Name = "table" }, "nothing" } :: { any } do
			Replication.Set(name, 1)
			test.Eventually(function()
				return holder(player, name)
			end, "it is back")
			Replication.Set(name, if unfit == "nothing" then nil else unfit)
			test.Eventually(function()
				return holder(player, name) == nil
			end, "what cannot be shown is taken away")
		end
	end,

	["Refresh writes over what somebody else changed"] = function(test: Cases.Test)
		const player = Players:GetPlayers()[1]
		const name = newName(test)
		Replication.Set(name, 5)
		Leaderstats.Bind({ { Name = name, Key = name } })
		holder(player, name).Value = 99
		Leaderstats.Refresh(player)
		test.Equal(holder(player, name).Value, 5, "it is right again")
	end,

	["a list that cannot be used adds nothing"] = function(test: Cases.Test)
		const player = Players:GetPlayers()[1]
		const good, taken = newName(test), newName(test)
		Replication.Set(good, 5)
		Leaderstats.Bind({ { Name = taken, Key = taken } })
		const wrong: { { any } } = {
			{ 5, "expects a list" },
			{ { 5 }, "expects a list" },
			{ { { Name = "", Key = "a" } }, "expects a list" },
			{ { { Name = "a" } }, "expects a list" },
			{ { { Name = "a", Key = "a", Places = 1.5 } }, "expects a list" },
			{ { { Name = "a", Key = "a", Icon = 1 } }, "no field 'Icon'" },
			{ { { Name = "a", Key = "a.b" } }, "has a dot" },
			{ { { Name = "a", Key = "a", Path = "b..c" } }, "empty step" },
			{ { { Name = taken, Key = "a" } }, "bound already" },
			{ { { Name = "a", Key = "a" }, { Name = "a", Key = "b" } }, "bound already" },
		}

		for _, case in wrong do
			const list: any = if type(case[1]) == "table" then table.clone(case[1]) else case[1]

			if type(list) == "table" then
				table.insert(list, 1, { Name = good, Key = good })
			end

			test.Raises(function()
				Leaderstats.Bind(list)
			end, case[2])
		end

		test.Equal(holder(player, good), nil, "also not the good one beside it")
		test.Raises(function()
			Leaderstats.Refresh(Workspace :: any)
		end, "Leaderstats.Refresh expects a player")
	end,
}
