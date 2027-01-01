-- // VARIABLES // --
-- | Services | --
const Players = game:GetService("Players")
const Workspace = game:GetService("Workspace")

-- | Modules | --
const Cases = require("@game/ReplicatedStorage/TwillTests/Cases")
const Platform: any = require("@game/ServerScriptService/Twill/Platform")
const Twill = require("@game/ServerScriptService/Twill")

const LiveConfig = Twill.LiveConfig

-- | Configuration | --
const PATIENT = 20

-- | State Management | --
const personal: { [Player]: any } = {}

local calls = 0

-- // FUNCTIONS // --
--[[
	Makes a snapshot that a case can change.

	@param values { [string]: any } -- What it says
	@return any -- The snapshot, with what comes next in Next
]]
const function newSnapshot(values: { [string]: any }): any
	const snapshot: any = {
		Values = values,
		Next = values,
		Outdated = false,
		Error = Enum.ConfigSnapshotErrorState.None,
		UpdateAvailable = Twill.Signal.new(),
	}

	function snapshot.GetValue(self: any, key: string): any
		assert(key ~= "Raises", "deliberate")
		return self.Values[key]
	end

	function snapshot.Refresh(self: any)
		assert(self.Next, "deliberate")
		self.Values = self.Next
	end

	return snapshot
end

--[[
	Publishes other values for everybody.

	@param snapshot any -- The snapshot
	@param values any -- What it says from now on
]]
const function publish(snapshot: any, values: any)
	snapshot.Next = values
	snapshot.UpdateAvailable:Fire()
end

-- // INITIALIZATION // --
const wrong: { { any } } = {
	{ 5, "expects a table" },
	{ {}, "Defaults of LiveConfig" },
	{ { Defaults = { 5 } }, "name every key" },
	{ { Defaults = {}, Refresh = "Never" }, "Refresh of LiveConfig" },
	{ { Defaults = {}, PerPlayer = 1 }, "PerPlayer of LiveConfig" },
	{ { Defaults = {}, Default = {} }, "no option 'Default'" },
}
const answers: { string } = {}
const early = tostring(select(2, pcall(LiveConfig.Get, "Health")))

for index, case in wrong do
	answers[index] = tostring(select(2, pcall(LiveConfig.Configure :: any, case[1])))
end

const general = newSnapshot({ Health = 700, List = { 1, 2 }, Name = 5 })
const fetch = Platform.GetConfigAsync
Platform.GetConfigAsync = function(player: Player?): any
	calls += 1

	if calls == 1 then
		error("deliberate", 0)
	end

	task.wait()

	if player then
		personal[player] = personal[player] or newSnapshot({ Health = 900 })
		return personal[player]
	end

	return general
end
const defaults = { Health = 500, List = { 0 }, Name = "boss", Raises = true, Missing = "here" }
LiveConfig.Configure({ Defaults = defaults, PerPlayer = true })
const first = { LiveConfig.Get("Health"), LiveConfig.IsLive() } :: { any }
const heard: { any } = {}
LiveConfig.Observe("Health", function(value: any)
	table.insert(heard, { value, LiveConfig.Get("Health") })
end)
defaults.List[1] = 99

return {
	["a config that cannot be used is refused, and nothing is kept of it"] = function(test: Cases.Test)
		test.True(string.find(early, "LiveConfig.Get was called before", 1, true), early)

		for index, case in wrong do
			test.True(string.find(answers[index], case[2], 1, true), answers[index])
		end

		test.Raises(function()
			LiveConfig.Configure({ Defaults = {} })
		end, "was called already")
	end,

	["the defaults stand in until the configs come, and for what does not fit"] = function(test: Cases.Test)
		test.Equal(first, { 500, false } :: { any }, "a default answers at once")
		test.Eventually(LiveConfig.IsLive, "the configs come after a failure", PATIENT)
		test.Equal(
			{ heard[1], heard[2] },
			{ { 500, 500 }, { 700, 700 } } :: { any },
			"who watches hears that they came"
		)
		publish(general, { Health = 700, List = { 1, 2 }, Name = 5 })
		test.Equal(LiveConfig.Get("Health"), 700, "a value that came")
		test.Equal(LiveConfig.Get("Name"), "boss", "one of another type is left out")
		test.Equal(LiveConfig.Get("Raises"), true, "one that cannot be read is too")
		test.Equal(LiveConfig.Get("Missing"), "here", "one that did not come has its default")
		test.Equal(LiveConfig.Defaults().List, { 0 }, "a default is what it was at Configure")
		test.Raises(function()
			LiveConfig.Get("List")[1] = 5
		end, "readonly")
		test.Raises(function()
			LiveConfig.Get("Helth")
		end, "no default for 'Helth'")
	end,

	["who watches a key hears each change of it, and no other"] = function(test: Cases.Test)
		test.Eventually(LiveConfig.IsLive, "the configs come", PATIENT)
		publish(general, { Health = 700, List = { 1, 2 } })
		const bag = Twill.Bag.new()
		const healths: { any } = {}
		const lists: { any } = {}
		LiveConfig.Observe("Health", function(value: any)
			table.insert(healths, { value, LiveConfig.Get("Health") })
		end, bag)
		LiveConfig.Observe("List", function(value: any)
			table.insert(lists, value)
		end, bag)
		publish(general, { Health = 800, List = { 1, 2 } })
		test.Eventually(function()
			return #healths == 2
		end, "it is told")
		test.Equal(healths, { { 700, 700 }, { 800, 800 } } :: { any }, "when Get says so too")
		test.Equal(#lists, 1, "a table that holds the same is no change")
		publish(general, { Health = 800, List = { 1, 2, 3 } })
		test.Eventually(function()
			return #lists == 2
		end, "one that holds more is")
		general.Next = nil
		general.UpdateAvailable:Fire()
		test.Equal(LiveConfig.Get("Health"), 800, "a refresh that fails changes nothing")
		bag:Destroy()
		publish(general, { Health = 700 })
		task.wait()
		test.Equal(#healths, 2, "nothing is told after the bag closed")
	end,

	["a player can have values of their own"] = function(test: Cases.Test)
		const player = Players:GetPlayers()[1]
		test.True(LiveConfig.LoadForAsync(player), "they are loaded")
		test.Equal(LiveConfig.GetFor(player, "Health"), 900, "theirs")
		test.Equal(LiveConfig.GetFor(player, "Missing"), "here", "or the default")
		const before = #heard
		publish(personal[player], { Health = 901 })
		test.Eventually(function()
			return LiveConfig.GetFor(player, "Health") == 901
		end, "a change of theirs comes too")
		test.True(LiveConfig.Get("Health") ~= 901 and #heard == before, "and reaches nobody else")
		publish(personal[player], { Health = 900 })

		Twill.Scope.Player(player):Clean()
		test.Equal(
			LiveConfig.GetFor(player, "Health"),
			LiveConfig.Get("Health"),
			"without theirs they have everybody's"
		)
		const asked = calls
		const loaded: { boolean } = {}

		for _ = 1, 3 do
			task.spawn(function()
				table.insert(loaded, LiveConfig.LoadForAsync(player))
			end)
		end

		test.Eventually(function()
			return #loaded == 3
		end, "everyone who asks is answered")
		test.Equal(loaded, { true, true, true }, "with yes")
		test.Equal(calls - asked, 1, "for one call")
	end,

	["Refresh takes what is new at once"] = function(test: Cases.Test)
		test.Eventually(LiveConfig.IsLive, "the configs come", PATIENT)
		general.Next = { Health = 650 }
		LiveConfig.Refresh()
		test.Equal(LiveConfig.Get("Health"), 650, "without waiting for Roblox to tell")
		general.Error = Enum.ConfigSnapshotErrorState.LoadFailed
		general.Next = { Health = 1 }
		LiveConfig.Refresh()
		test.Equal(LiveConfig.Get("Health"), 650, "a snapshot that failed is left out")
		general.Error = Enum.ConfigSnapshotErrorState.None
	end,

	["wrong arguments are refused by name"] = function(test: Cases.Test)
		const all: any = LiveConfig
		test.Raises(function()
			all.Observe("Health", 5)
		end, "LiveConfig.Observe expects a function")
		test.Raises(function()
			all.Observe("Health", print, {})
		end, "LiveConfig.Observe expects a bag")
		test.Raises(function()
			all.GetFor(Workspace, "Health")
		end, "LiveConfig.GetFor expects a player")
		test.Raises(function()
			all.LoadForAsync(Workspace)
		end, "LiveConfig.LoadForAsync expects a player")
		test.True(fetch, "the call to Roblox is there")
	end,
}
