-- // VARIABLES // --
-- | Services | --
const Players = game:GetService("Players")

-- | Modules | --
const Cases = require("@game/ReplicatedStorage/TwillTests/Cases")
const Mock = require("@game/ServerScriptService/Twill/Store/Mock")
const Twill = require("@game/ServerScriptService/Twill")
const Upgrade = require("@game/ServerScriptService/Twill/Data/Upgrade")

const Data = Twill.Data

-- | Configuration | --
const PATIENT = 15
const STORE = "TwillSpecPlayers"
const TEMPLATE = { Coins = 0, Stats = { Wins = 0 }, Owned = {} }
const VERSION = "__twillVersion"
const SHARED: any = table.freeze({ Bonus = table.freeze({ 1 }) })

-- // FUNCTIONS // --
--[[
	Reads what is stored for a user.

	@param userId number -- The user
	@param branch string? -- The branch
	@return any -- The envelope as it is stored
	@yields
]]
const function stored(userId: number, branch: string?): any
	return (Mock.new(if branch then `{STORE}_{branch}` else STORE):GetAsync(tostring(userId)))
end

--[[
	Puts something into storage for a user, as an older server left it.

	@param userId number -- The user
	@param data any -- The data
	@param branch string? -- The branch
	@yields
]]
const function put(userId: number, data: any, branch: string?)
	const name = if branch then `{STORE}_{branch}` else STORE
	Mock.new(name):UpdateAsync(tostring(userId), function(): any
		return { Format = 1, Data = data, Meta = {}, Mail = {}, Users = {}, Marks = {} }
	end)
end

--[[
	Returns the first player with their data loaded and as in the template.

	@param test Cases.Test -- The case
	@return Player -- The player
	@return any -- Their data
	@yields
]]
const function begin(test: Cases.Test): (Player, any)
	const player = Players:GetPlayers()[1]
	test.Finally(Mock.Steady)

	if not Data.Get(player) then
		Data.Gate(player, function() end)
	end

	const data = Data.Get(player)
	data.Coins = 0
	data.Stats = { Wins = 0 }
	data.Owned = {}
	data.Bad = nil

	for _, field in { "Wallet", "Inventory", "Reward", "TradeLog", "Goods" } do
		data[field] = nil
	end

	return player, data
end

-- // INITIALIZATION // --
const early: { [string]: { any } } = {
	Gate = { Players:GetPlayers()[1], function() end },
	Check = { {} },
	GetOfflineAsync = { 1 },
	EditAsync = { 1, "Coins", 5 },
	ResetAsync = { 1, "main" },
	InspectAsync = { 1 },
	Versions = { 1 },
}
const refusals: { [string]: string } = {}

for name, arguments in early do
	const _, problem = pcall((Data :: any)[name], table.unpack(arguments, 1, 3))
	refusals[name] = tostring(problem)
end

const wrong: { { any } } = {
	{ 5, "expects a table" },
	{ { Store = "", Template = {} }, "Store of Data" },
	{ { Store = "A" }, "Template of Data" },
	{ { Store = "A", Template = {}, Templates = {} }, "no option 'Templates'" },
	{ { Store = "A", Template = { __twillVersion = 1 } }, "belong to Twill" },
	{ { Store = "A", Template = {}, Version = 0 }, "Version of Data" },
	{ { Store = "A", Template = {}, Version = 1.5 }, "Version of Data" },
	{ { Store = "A", Template = {}, Version = 2, Migrations = { [3] = print } }, "would never run" },
	{ { Store = "A", Template = {}, Version = 2, Migrations = { [1] = print } }, "would never run" },
	{ { Store = "A", Template = {}, Version = 2, Migrations = { [2] = 5 } }, "has to be a function" },
	{ { Store = "A", Template = {}, Validate = 5 }, "Validate of Data" },
	{ { Store = "A", Template = {}, Replicate = "Coins" }, "Replicate of Data" },
	{ { Store = "A", Template = {}, Replicate = { 5 } }, "Replicate of Data" },
	{ { Store = "A", Template = {}, Branches = { main = { Template = {} } } }, "cannot be named 'main'" },
	{ { Store = "A", Template = {}, Branches = { Pets = {} } }, "Template of the branch 'Pets'" },
	{ { Store = "A", Template = {}, Branches = { Pets = { Template = {}, Store = "B" } } }, "no option 'Store'" },
	{ { Store = string.rep("a", 48), Template = {}, Branches = { Pets = { Template = {} } } }, "expects a name" },
}
const answers: { string } = {}

for index, case in wrong do
	const _, problem = pcall(Data.Configure, case[1])
	answers[index] = tostring(problem)
end

local moves = 0
const typed = Data.Typed(TEMPLATE)
const hasMixed, mixed = pcall(Data.Configure :: any, { Store = "A", Template = {} })
Data.Configure({
	Store = STORE,
	Template = TEMPLATE,
	Version = 3,
	Migrations = {
		[2] = function(data: any)
			data.Coins = data.Money or 0
			data.Money = nil
		end,
		[3] = function(data: any)
			assert(data.Coins ~= 13, "deliberate")
			data.Coins += 5
		end,
	},
	Replicate = { "Coins", "Stats" },
	Validate = function(data: any): (boolean, string?)
		assert(data.Coins ~= 666, "deliberate")
		return type(data.Coins) == "number" and data.Coins >= 0, "poor"
	end,
	Branches = {
		Pets = {
			Template = { Slots = 3, List = {} },
			Validate = function(data: any): boolean
				return data.Slots >= 0
			end,
		},
		Archive = { Template = {} },
		Late = {
			Template = {},
			Version = 2,
			Migrations = {
				[2] = function(data: any)
					moves += 1
					task.wait(0.3)
					data.Moved = (data.Moved or 0) + 1
				end,
			},
		},
		Fixed = {
			Template = { Stats = { Wins = 0 } },
			Version = 2,
			Migrations = {
				[2] = function(data: any)
					data.Stats = SHARED
					data.Loop = if data.IsLooped then data else nil
				end,
			},
		},
		Waits = {
			Template = {},
			Validate = function(): boolean
				task.wait()
				return true
			end,
		},
	},
})
Twill.Watch.Players(function(player: Player)
	Data.Gate(player, function() end)
end)

return {
	["a config that cannot be used is refused, and nothing is kept of it"] = function(test: Cases.Test)
		for index, case in wrong do
			test.True(string.find(answers[index], case[2], 1, true), `config {index}: {answers[index]}`)
		end

		test.True(
			not hasMixed and string.find(tostring(mixed), "Data.Typed", 1, true),
			"nor another template than Typed got"
		)
		test.True(typed == Data and Data.Typed(TEMPLATE) == Data, "Typed gives the same module")
		test.Raises(function()
			Data.Typed({})
		end, "another template")
		test.Raises(function()
			Data.Configure({ Store = "A", Template = {} })
		end, "was called already")
		test.Equal(Data.ListBranches(), { "Archive", "Fixed", "Late", "Pets", "Waits" }, "the branches")

		for name, problem in refusals do
			test.True(string.find(problem, `Data.{name}`, 1, true), `{name} before Configure: {problem}`)
		end
	end,

	["a new player starts with the template, and it is saved"] = function(test: Cases.Test)
		const player, data = begin(test)
		test.Equal(data[VERSION], 3, "at the version of the server, without a migration")
		test.True(data.Stats ~= TEMPLATE.Stats, "without sharing the template")
		data.Coins = 5
		test.True(Data.SaveAsync(player), "it saves")
		const raw = stored(player.UserId)
		test.True(raw.Data.Coins == 5 and raw.Data[VERSION] == 3, "what it holds")
		test.Equal(raw.Users, { player.UserId }, "tied to the user")
		local given: any = nil
		Data.Gate(player, function(ready: any)
			given = ready
		end)
		test.True(given == data, "the gate gives the same data again")
	end,

	["older data takes every step it has not seen"] = function(test: Cases.Test)
		const steps: any = {
			[2] = function(data: any)
				data.Order = `{data.Order or ""}2`
			end,
			[4] = function(data: any)
				data.Order = `{data.Order or ""}4`
			end,
		}
		const old = { Inner = { 1 } }
		const data: any = Upgrade.Run(old, 4, steps)
		test.Equal(data, { Inner = { 1 }, Order = "24", [VERSION] = 4 }, "in order, past a gap")
		test.Equal(old, { Inner = { 1 } }, "the old one does not change")
		test.Equal((Upgrade.Run({ [VERSION] = 2 }, 4, steps) :: any).Order, "4", "only the later ones")
		test.Equal((Upgrade.Run({ [VERSION] = 4 }, 4, steps) :: any).Order, nil, "none when it is there")

		for _, version in { 0, -3, -1e15 } do
			test.Equal(
				(Upgrade.Run({ [VERSION] = version }, 4, steps) :: any).Order,
				"24",
				`all of them from {version}`
			)
		end

		const newer, note = Upgrade.Run({ [VERSION] = 5, Gems = 1 }, 4, steps)
		test.Equal(newer, { [VERSION] = 5, Gems = 1 }, "newer data stays as it is")
		test.True(note, "and that is told")

		for _, version in { "two", 1.5, 0 / 0, {} } :: { any } do
			const broken, problem = Upgrade.Run({ [VERSION] = version }, 4, steps)
			test.True(broken == nil and problem, `a version of {tostring(version)} is none`)
		end

		local reached = 0
		const failed, why = Upgrade.Run({ Coins = 1 }, 3, {
			[2] = function(half: any)
				half.Coins = 99
				reached += 1
			end,
			[3] = function()
				error("deliberate")
			end,
		})
		test.True(
			failed == nil and reached == 1 and string.find(tostring(why), "version 3 failed", 1, true),
			"a step that fails gives nothing"
		)
	end,

	["the data of anybody can be read, as this server would load it"] = function(test: Cases.Test)
		put(101, { Money = 10, Extra = true })
		test.Equal(
			Data.GetOfflineAsync(101),
			{ Coins = 15, Extra = true, Stats = { Wins = 0 }, Owned = {}, [VERSION] = 3 },
			"brought up to date and filled in"
		)
		test.Equal(stored(101).Data, { Money = 10, Extra = true }, "what is stored does not change")
		put(102, { Money = 13 })
		test.Equal(Data.GetOfflineAsync(102), nil, "data that cannot be brought up to date")
		test.Equal(Data.GetOfflineAsync(999), nil, "a user without data")
		put(103, {})
		test.Equal(Data.GetOfflineAsync(103), nil, "a user with nothing in it")
		put(104, { Slots = 7 }, "Pets")
		test.Equal((Data.GetOfflineAsync(104, "Pets") :: any).Slots, 7, "a branch")
		const player, data = begin(test)
		test.True(Data.GetOfflineAsync(player.UserId) == data, "somebody here gives the live table")
		Data.SaveAsync(player)
		const facts: any = Data.InspectAsync(player.UserId, "main")
		test.True(facts.Holder and facts.Loads >= 1 and facts.Users[1] == player.UserId, "who holds it")
		test.Equal(Data.InspectAsync(999), nil, "nobody")
		test.Equal((Data.Versions(101) :: any):NextAsync(), nil, "memory keeps no versions")
	end,

	["a transaction keeps everything or nothing"] = function(test: Cases.Test)
		const player, data = begin(test)
		data.Coins = 10
		data.Owned = { Bow = { Level = 1 } }
		const stats = data.Stats
		const before = { Coins = 10, Stats = { Wins = 0 }, Owned = { Bow = { Level = 1 } }, [VERSION] = 3 }
		const effects: { string } = {}

		test.Equal({
			Data.Transact(player, function(live: any)
				live.Coins -= 4
				live.Owned.Sword = true
				Data.Defer(player, function()
					table.insert(effects, `kept {live.Coins}`)
				end)
				test.Equal(#effects, 0, "an effect waits")
			end),
		}, { true }, "it stays")
		test.True(data.Coins == 6 and data.Owned.Sword and effects[1] == "kept 6", "with its effect")
		data.Coins = 10
		data.Owned.Sword = nil

		const failures: { { any } } = {
			{
				function(live: any)
					live.Coins = 1
					live.Owned.Bow.Level = 9
					live.Owned.Bow = nil
					live.New = {}
					Data.Defer(player, function()
						table.insert(effects, "never")
					end)
					error("not enough", 0)
				end,
				"not enough",
			},
			{
				function(live: any)
					live.Coins = 1
					assert(live.Coins > 5, "too few")
				end,
				"too few",
			},
			{
				function()
					error("at 5:30: closed", 0)
				end,
				"at 5:30: closed",
			},
			{
				function(live: any)
					live.Coins = 1
					task.wait()
				end,
				"yielded",
			},
			{
				function(live: any)
					live.Coins = -5
				end,
				"poor",
			},
			{
				function(live: any)
					live.Coins = 666
				end,
				"invalid",
			},
			{
				function(live: any)
					live.Stats.Wins = 0 / 0
				end,
				"invalid",
			},
			{
				function(live: any)
					live.Coins = 1
					Data.Transact(player, function(inner: any)
						inner.Coins = 2
						error("inner", 0)
					end)
				end,
				"inner",
			},
		}

		for index, case in failures do
			const isKept, reason = Data.Transact(player, case[1])
			test.True(not isKept and reason == case[2], `failure {index}: {reason}`)
			test.Equal(data, before, `failure {index} leaves nothing`)
			test.True(Data.Get(player) == data and data.Stats == stats, "and the same tables")
		end

		test.Equal(#effects, 1, "no effect of them ran")
		test.Equal({
			Data.Transact(player, function(live: any)
				live.Coins = 3
				assert(Data.Transact(player, function(inner: any)
					inner.Coins += 1
					Data.Defer(player, function()
						table.insert(effects, "inner")
					end)
				end))
				test.Equal(#effects, 1, "an inner effect waits for the outer one")
			end),
		}, { true }, "one inside another")
		test.True(data.Coins == 4 and effects[2] == "inner", "counts as one")
		Data.Defer(player, function()
			table.insert(effects, "now")
		end)
		test.Equal(effects[3], "now", "without a transaction an effect runs at once")
	end,

	["a transaction that is taken back restores tables that were moved about"] = function(test: Cases.Test)
		const player, data = begin(test)
		data.Owned = { Bow = { Level = 1 }, Sword = { Level = 2 }, Worn = { Level = 3 } }
		const owned, bow, worn = data.Owned, data.Owned.Bow, data.Owned.Worn

		for _ = 1, 20 do
			test.Equal({
				Data.Transact(player, function(live: any)
					live.Owned.Worn = live.Owned.Bow
					live.Owned.Sword, live.Owned.Bow = live.Owned.Bow, live.Owned.Sword
					live.Owned.Sword.Level = 9
					live.Stats = live.Owned
					error("back", 0)
				end),
			}, { false, "back" }, "it is taken back")
			test.Equal(data, {
				Coins = 0,
				Stats = { Wins = 0 },
				Owned = { Bow = { Level = 1 }, Sword = { Level = 2 }, Worn = { Level = 3 } },
				[VERSION] = 3,
			}, "with what each held")
			test.True(data.Owned == owned and owned.Bow == bow and owned.Worn == worn, "in the place it had")
		end

		test.Equal(
			{ Data.Transact(player, function(live: any)
				live.Owned.Self = live
			end) },
			{ false, "invalid" },
			"data that contains itself"
		)
		test.True(data.Owned.Self == nil and data.Owned == owned, "is taken back too")
	end,

	["an edit does not reach a table that stands in two places"] = function(test: Cases.Test)
		const player, data = begin(test)

		for _ = 1, 10 do
			const shared = { Level = 1 }
			data.Owned = { Bow = shared, Worn = shared, Shield = shared }
			test.Equal(Data.EditAsync(player.UserId, "Owned.Bow.Level", 5), "applied", "it is made")
			test.Equal(
				data.Owned,
				{ Bow = { Level = 5 }, Worn = { Level = 1 }, Shield = { Level = 1 } },
				"where it was meant"
			)
		end

		data.Owned = table.freeze({ Bow = 1, Worn = 2 })
		const fixed = data.Owned
		test.Equal(Data.EditAsync(player.UserId, "Owned.Bow", 5), "applied", "a table that is fixed gives way")
		test.Equal(data.Owned, { Bow = 5, Worn = 2 }, "to one that holds the edit")
		data.Owned = fixed
		test.Equal({
			Data.Transact(player, function(live: any)
				live.Coins = 9
				live.Owned = {}
				error("back", 0)
			end),
		}, { false, "back" }, "and holds up no transaction")
		test.True(data.Coins == 0 and data.Owned == fixed, "that is taken back")
		data.Owned = {}
		data.Owned.Self = data
		test.Equal(Data.EditAsync(player.UserId, "Coins", 5), "refused", "data that contains itself takes no edit")
		data.Owned.Self = nil
	end,

	["what belongs to Twill cannot be edited"] = function(test: Cases.Test)
		const player, data = begin(test)
		const id = player.UserId
		test.Equal(Data.EditAsync(id, VERSION, 1), "blocked", "an edit")
		test.Equal(Data.EditAsync(id, "__twillPurchases.Last", 1), "blocked", "one below it")
		test.Equal(Data.ResetAsync(id, "main", VERSION), "blocked", "a reset")
		test.Equal(data[VERSION], 3, "or every migration would run again")
		put(id, {}, "Archive")
		test.Equal(Data.ResetAsync(id, "Archive", VERSION), "blocked", "for who is not here either")
		test.Equal(stored(id, "Archive").Mail, {}, "nothing waits")
	end,

	["new data has its version from the first write on"] = function(test: Cases.Test)
		const player = begin(test)
		Mock.new(`{STORE}_Late`):RemoveAsync(tostring(player.UserId))
		const late = Data.LoadBranchAsync(player, "Late")
		test.Equal(late, { [VERSION] = 2 }, "no migration runs")
		test.Equal(
			stored(player.UserId, "Late").Data,
			{ [VERSION] = 2 },
			"also not after a server that stops before it saves"
		)
		Data.UnloadBranch(player, "Late")
		test.Eventually(function()
			return stored(player.UserId, "Late").Meta.Session == nil
		end, "it is let go", PATIENT)
	end,

	["a migration that waits does not open the data twice"] = function(test: Cases.Test)
		const player = begin(test)
		const id = player.UserId
		put(id, { Old = true }, "Late")
		const found: { any } = {}
		const function load()
			table.insert(found, Data.LoadBranchAsync(player, "Late") or false)
		end
		moves = 0
		task.spawn(load)
		test.Eventually(function()
			return moves == 1
		end, "it begins", PATIENT)
		task.spawn(load)
		test.Eventually(function()
			return #found == 2
		end, "both get it", PATIENT)
		test.True(found[1] and found[1] == found[2], "the same one")
		test.Equal(found[1], { Old = true, Moved = 1, [VERSION] = 2 }, "moved once")
		test.Equal(stored(id, "Late").Meta.Loads, 1, "and loaded once")
		Data.UnloadBranch(player, "Late")
		test.Eventually(function()
			return stored(id, "Late").Meta.Session == nil
		end, "it is let go", PATIENT)
	end,

	["what a migration hands over is copied, and a loop in it is a failure"] = function(test: Cases.Test)
		const player = begin(test)
		const id = player.UserId
		put(id, { Old = 1 }, "Fixed")
		local loaded: any = "none"
		task.spawn(function()
			loaded = Data.LoadBranchAsync(player, "Fixed")
		end)
		test.Eventually(function()
			return loaded ~= "none"
		end, "loading ends", PATIENT)
		test.Equal(
			loaded,
			{ Old = 1, Stats = { Bonus = { 1 }, Wins = 0 }, [VERSION] = 2 },
			"a fixed table is filled in"
		)
		loaded.Stats.Bonus[1] = 2
		test.Equal(SHARED, { Bonus = { 1 } }, "and shared with nobody")
		Data.UnloadBranch(player, "Fixed")
		test.Eventually(function()
			return stored(id, "Fixed").Meta.Session == nil
		end, "it is let go", PATIENT)

		put(id, { IsLooped = true }, "Fixed")
		loaded = "none"
		task.spawn(function()
			loaded = Data.LoadBranchAsync(player, "Fixed")
		end)
		test.Eventually(function()
			return loaded == nil
		end, "data that contains itself is not loaded", PATIENT)
		test.Eventually(function()
			return stored(id, "Fixed").Meta.Session == nil
		end, "the key is free", PATIENT)
		test.Equal(stored(id, "Fixed").Data, { IsLooped = true }, "with what it had")
		test.Equal(Data.GetOfflineAsync(id, "Fixed"), nil, "and cannot be read either")
	end,

	["a Validate that waits is refused, and holds up nothing"] = function(test: Cases.Test)
		begin(test)
		test.Equal({ Data.Check({}, "Waits") }, { false, "invalid" }, "it says no at once")
	end,

	["Save does not wait, so it can be used in a transaction"] = function(test: Cases.Test)
		const player = begin(test)
		test.Equal({
			Data.Transact(player, function(live: any)
				live.Coins = 21
				Data.Save(player)
				Data.SaveAll()
			end),
		}, { true }, "it stays")
		test.Eventually(function()
			return stored(player.UserId).Data.Coins == 21
		end, "and is saved", PATIENT)
	end,

	["a save is certain, or it says no"] = function(test: Cases.Test)
		const player, data = begin(test)
		data.Coins = 30
		const seen: { any } = {}
		test.True(
			Data.SaveAsync(player, function(saved: any): boolean
				table.insert(seen, saved.Coins)
				return saved.Coins == 30
			end),
			"it is verified"
		)
		test.Equal(seen, { 30 }, "with what was saved")
		test.True(not Data.SaveAsync(player, function(): any
			return "yes"
		end), "only true counts")
		test.True(not Data.SaveAsync(player, function(): boolean
			error("deliberate")
		end), "a verify that fails says no")
		data.Coins = -1
		test.True(not Data.SaveAsync(player), "data that Validate refuses")
		test.Equal(stored(player.UserId).Data.Coins, 30, "is not saved")
		data.Coins = 31
		Mock.Fail(4)
		const started = os.clock()
		test.True(not Data.SaveAsync(player, nil, 0.3), "it does not wait longer than it may")
		test.True(os.clock() - started < 3, "for storage that fails")
		Mock.Steady()
		test.Eventually(function()
			return stored(player.UserId).Data.Coins == 31
		end, "the save itself goes on", PATIENT)
		test.Raises(function()
			Data.SaveAsync(player, nil, -1)
		end, "seconds")
	end,

	["an edit reaches a player here, and waits for one who is not"] = function(test: Cases.Test)
		const player, data = begin(test)
		const id = player.UserId
		const stats = data.Stats
		test.Equal(Data.EditAsync(id, "Stats.Wins", 4), "applied", "here")
		test.True(data.Stats == stats, "in the table that the game holds")
		test.True(data.Stats.Wins == 4 and stored(id).Data.Stats.Wins == 4, "it is live and saved")
		const list = { 1 }
		Data.EditAsync(id, "Owned.List", list)
		list[1] = 99
		test.Equal(data.Owned.List, { 1 }, "it shares no table")
		test.Equal(Data.EditAsync(id, "Coins", -1), "refused", "one that Validate refuses")
		test.Equal(Data.EditAsync(id, "Coins.Deep", 1), "blocked", "one through a number")
		test.Equal(Data.EditAsync(id, "Coins", workspace), "unsupported", "one that cannot be stored")
		test.Equal(Data.EditAsync(id, "Coins", 1, "Nothing"), "unknown", "one for no branch")
		test.True(data.Coins == 0 and data.Stats.Wins == 4, "none of them changed anything")
		data.Coins = 50
		test.Equal(Data.ResetAsync(id, "main", "Stats"), "applied", "a field goes back")
		test.True(data.Stats.Wins == 0 and data.Coins == 50 and TEMPLATE.Stats.Wins == 0, "alone")
		data.__twillPurchases = { "a" }
		test.Equal(Data.ResetAsync(id, "main"), "applied", "everything goes back")
		test.Equal(
			data,
			{ Coins = 0, Stats = { Wins = 0 }, Owned = {}, [VERSION] = 3, __twillPurchases = { "a" } },
			"but not what belongs to Twill"
		)
		data.__twillPurchases = nil

		test.Equal(Data.EditAsync(998, "Coins", 1), "failed", "somebody without data")
		put(105, { Coins = 1, [VERSION] = 3 })
		test.Equal(Data.EditAsync(105, "Coins", 77), "queued", "somebody who plays elsewhere")
		test.Equal(
			stored(105).Mail.Queue[1].Body,
			{ __twillEdit = "edit", Path = "Coins", Value = 77 },
			"as other servers read it"
		)
		test.Equal(Data.ResetAsync(105, "main", "Coins"), "queued", "a reset too")
		test.Equal(stored(105).Mail.Queue[2].Body, { __twillEdit = "reset", Path = "Coins" }, "in the same way")

		for _, path in { "main", "Pets", "", "a..b", 5 } :: { any } do
			test.Raises(function()
				Data.EditAsync(id, path, "Coins")
			end, "Data.EditAsync expects a path")
		end

		test.Raises(function()
			Data.ResetAsync(id, nil :: any)
		end, "Data.ResetAsync expects")
	end,

	["edits that waited are made when the data is loaded"] = function(test: Cases.Test)
		const player = begin(test)
		const id = player.UserId
		Data.UnloadBranch(player, "Pets")
		put(id, { Slots = 1, List = { "cat" } }, "Pets")
		test.Equal(Data.EditAsync(id, "Slots", 8, "Pets"), "queued", "the branch is not loaded")
		Data.EditAsync(id, "Slots", -4, "Pets")
		Data.EditAsync(id, "List", nil, "Pets")
		Mock.new(`{STORE}_Pets`):UpdateAsync(tostring(id), function(raw: any): any
			table.insert(raw.Mail.Queue, { Id = 99, Body = { __twillEdit = "reset", Path = VERSION } })
			return raw
		end)
		const pets = Data.LoadBranchAsync(player, "Pets")
		test.Equal(pets, { Slots = 8, [VERSION] = 1 }, "those that are allowed")
		Data.UnloadBranch(player, "Pets")
		test.Eventually(function()
			const raw = stored(id, "Pets")
			return raw.Meta.Session == nil and #raw.Mail.Queue == 0
		end, "none of them waits any more", PATIENT)
		test.Equal(stored(id, "Pets").Data.Slots, 8, "and they are saved")
	end,

	["a branch is loaded once, and let go"] = function(test: Cases.Test)
		const player = begin(test)
		test.Equal(Data.GetBranch(player, "Archive"), nil, "it is not loaded by itself")
		const found: { any } = {}

		for _ = 1, 3 do
			task.spawn(function()
				table.insert(found, Data.LoadBranchAsync(player, "Archive"))
			end)
		end

		test.Eventually(function()
			return #found == 3
		end, "everyone who asks gets it", PATIENT)
		test.True(found[1] == found[2] and found[2] == found[3], "the same one")
		test.Equal(stored(player.UserId, "Archive").Meta.Loads, 1, "which was loaded once")
		found[1].Note = "hi"
		test.True(Data.GetBranch(player, "Archive") == found[1], "it stays loaded")
		Data.UnloadBranch(player, "Archive")
		test.Equal(Data.GetBranch(player, "Archive"), nil, "it is gone at once")
		test.Eventually(function()
			const raw = stored(player.UserId, "Archive")
			return raw.Meta.Session == nil and raw.Data.Note == "hi"
		end, "and saved", PATIENT)
		local late: any = "none"
		task.spawn(function()
			late = Data.LoadBranchAsync(player, "Archive")
		end)
		Data.UnloadBranch(player, "Archive")
		test.Eventually(function()
			return late == nil
		end, "one that is let go while it loads is not kept", PATIENT)
		test.Eventually(function()
			return stored(player.UserId, "Archive").Meta.Session == nil
		end, "nor held", PATIENT)
		test.True(Data.LoadBranchAsync(player, "Archive"), "and it can be loaded again")

		for _, name in { "LoadBranchAsync", "GetBranch", "UnloadBranch" } do
			for _, branch in { "Nothing", "main", 5 } :: { any } do
				test.Raises(function()
					(Data :: any)[name](player, branch)
				end, `Data.{name}`)
			end
		end
	end,

	["data that is lost to another server is not handed out any more"] = function(test: Cases.Test)
		const player = begin(test)
		const id = player.UserId
		const pets = Data.LoadBranchAsync(player, "Pets")
		Mock.new(`{STORE}_Pets`):UpdateAsync(tostring(id), function(raw: any): any
			raw.Meta.Session = { Place = 99, Job = "another", Id = "x" }
			raw.Meta.Loads += 1
			return raw
		end)
		pets.Slots = 50
		Data.SaveAll()
		test.Eventually(function()
			return Data.GetBranch(player, "Pets") == nil
		end, "the branch is gone", PATIENT)
		test.True(stored(id, "Pets").Data.Slots ~= 50, "and the other server keeps its data")
		test.True(player.Parent == Players and Data.Get(player), "the player goes on")
	end,

	["a branch that cannot be brought up to date is left as it is"] = function(test: Cases.Test)
		const player = begin(test)
		Data.UnloadBranch(player, "Pets")
		test.Eventually(function()
			const raw = stored(player.UserId, "Pets")
			return not raw or not raw.Meta.Session or raw.Meta.Session.Job == "another"
		end, "nobody here holds it", PATIENT)
		put(player.UserId, { Slots = 2, [VERSION] = "broken" }, "Pets")
		test.Equal(Data.LoadBranchAsync(player, "Pets"), nil, "it is not loaded")
		test.Eventually(function()
			return stored(player.UserId, "Pets").Meta.Session == nil
		end, "the key is free", PATIENT)
		test.Equal(stored(player.UserId, "Pets").Data, { Slots = 2, [VERSION] = "broken" }, "with what it had")
		put(player.UserId, { Slots = 2 }, "Pets")
	end,

	["everything of a player is saved when their bag closes"] = function(test: Cases.Test)
		const player, data = begin(test)
		const pets = Data.LoadBranchAsync(player, "Pets")
		data.Coins = 88
		pets.Slots = 6
		Twill.Scope.Player(player):Clean()
		test.True(Data.Get(player) == nil and Data.GetBranch(player, "Pets") == nil, "nothing is loaded any more")
		test.Equal({ Data.Transact(player, function() end) }, { false, "not loaded" }, "nothing can be changed")
		test.True(not Data.SaveAsync(player), "or saved")
		test.Eventually(function()
			const main, branch = stored(player.UserId), stored(player.UserId, "Pets")
			return main.Meta.Session == nil
				and main.Data.Coins == 88
				and branch.Meta.Session == nil
				and branch.Data.Slots == 6
		end, "both are saved and free", PATIENT)
		test.True(player.Parent == Players, "nobody is turned away for it")
		Data.Gate(player, function(again: any)
			test.Equal(again.Coins, 88, "who comes back finds it")
		end)
	end,

	["a check says why, without saving"] = function(test: Cases.Test)
		test.Equal({ Data.Check({ Coins = 1 }) }, { true }, "fine")
		test.Equal({ Data.Check({ Coins = -1 }) }, { false, "poor" }, "what Validate says")
		test.Equal({ Data.Check({ Coins = 666 }) }, { false, "invalid" }, "a Validate that fails")
		test.Equal({ Data.Check({ Slots = -1 }, "Pets") }, { false, "invalid" }, "a branch")
		test.Raises(function()
			Data.Check(5 :: any)
		end, "expects a table")
		test.Raises(function()
			Data.Check({}, "Nothing")
		end, "no branch named 'Nothing'")
	end,

	["a player sees their own fields, and only the listed ones"] = function(test: Cases.Test)
		const player, data = begin(test)
		data.Coins = 12
		data.Owned = { Secret = true }
		test.Eventually(function()
			const view: any = Twill.Replication.GetFor(player, "Data")
			return view and view.Coins == 12
		end, "Coins is shown")
		test.Equal(Twill.Replication.GetFor(player, "Data"), { Coins = 12, Stats = { Wins = 0 } }, "Owned is not")
	end,

	["wrong arguments are refused by name"] = function(test: Cases.Test)
		const all: any = Data

		for _, name in
			{ "Gate", "Get", "Transact", "Defer", "Save", "SaveAsync", "LoadBranchAsync", "GetBranch", "UnloadBranch" }
		do
			test.Raises(function()
				all[name](workspace, "Pets")
			end, `Data.{name} expects a player`)
		end

		for _, name in { "GetOfflineAsync", "EditAsync", "ResetAsync", "InspectAsync", "Versions" } do
			for _, id in { "5", 1.5, 0 / 0 } :: { any } do
				test.Raises(function()
					all[name](id, "main", 1)
				end, `Data.{name} expects a user id`)
			end
		end

		const player = begin(test)

		for _, name in { "Transact", "Defer" } do
			test.Raises(function()
				all[name](player, 5)
			end, `Data.{name} expects a function`)
		end
	end,
}
