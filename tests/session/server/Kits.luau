-- // VARIABLES // --
-- | Services | --
const Players = game:GetService("Players")
const Workspace = game:GetService("Workspace")

-- | Modules | --
const Cases = require("@game/ReplicatedStorage/TwillTests/Cases")
const DataSpec = require("./Data")
const Platform: any = require("@game/ServerScriptService/Twill/Platform")
const TradeRemotes: any = require("@game/ReplicatedStorage/Twill/Kits/Trade/Remotes")
const Twill = require("@game/ServerScriptService/Twill")

const Data = Twill.Data
const Kits = Twill.Kits
const Inventory = Kits.Inventory
const Reward = Kits.Reward
const Trade = Kits.Trade
const Wallet = Kits.Wallet

-- | Configuration | --
const DAY = 86400
const PATIENT = 20

-- | State Management | --
local clock = 1000 * DAY
local refusal: any = nil
local objection: any = nil
const given: { any } = {}

-- // FUNCTIONS // --
--[[
	Returns a player with nothing of the kits in their data.

	@param test Cases.Test -- The case
	@param index number? -- Which one, the first when left out
	@return Player -- The player
	@return any -- Their data
	@yields
]]
const function begin(test: Cases.Test, index: number?): (Player, any)
	const player = Players:GetPlayers()[index or 1]
	Data.Gate(player, function() end)
	task.wait()
	Twill.Scope.Player(player):Clean()
	Data.Gate(player, function() end)
	const data = Data.Get(player)

	const function clear()
		for _, field in { "Wallet", "Inventory", "Reward", "TradeLog", "Goods" } do
			data[field] = nil
		end
	end

	clear()
	test.Finally(clear)
	table.clear(given)
	refusal = nil
	objection = nil

	return player, data
end

--[[
	Writes down what a signal says until the case ends.

	@param test Cases.Test -- The case
	@param signal any -- The signal
	@return { any } -- What it said about each change
]]
const function hear(test: Cases.Test, signal: any): { any }
	const heard: { any } = {}
	const connection = signal:Connect(function(first: any, second: any)
		table.insert(heard, second or first)
	end)
	test.Finally(function()
		connection:Disconnect()
	end)

	return heard
end

--[[
	Keeps what the clients ask of Trade waiting until the case ends, and asks in their place.

	@param test Cases.Test -- The case
	@return (name: string, player: Player, ...any) -> () -- Asks as a player would
]]
const function holdAsks(test: Cases.Test): (name: string, player: Player, ...any) -> ()
	const answering: { [string]: (...any) -> () } = {}

	for _, name in { "Request", "Respond", "Offer", "Ready", "Confirm", "Cancel" } do
		const serving = TradeRemotes[name].Serving
		const handler = serving.Handler
		answering[name] = handler
		serving.Handler = function(...: any)
			while serving.Handler ~= handler do
				task.wait()
			end

			handler(...)
		end
		test.Finally(function()
			serving.Handler = handler
		end)
	end

	return function(name: string, player: Player, ...: any)
		answering[name](player, ...)
	end
end

--[[
	Returns what a player sees of their trades.

	@param player Player -- The player
	@return any -- The view
]]
const function view(player: Player): any
	return Twill.Replication.GetFor(player, "TwillTrade")
end

-- // INITIALIZATION // --
const early: { string } = {}
const wrong: { { any } } = {
	{ Wallet, 5, "expects a table" },
	{ Wallet, {}, "Currencies of Wallet" },
	{ Wallet, { Currencies = {} }, "Currencies of Wallet" },
	{ Wallet, { Currencies = { ["a.b"] = {} } }, "cannot name a currency" },
	{ Wallet, { Currencies = { A = 5 } }, "has to be a table" },
	{ Wallet, { Currencies = { A = { Maximum = 5 } } }, "no option 'Maximum'" },
	{ Wallet, { Currencies = { A = { Big = 1 } } }, "Big of the currency" },
	{ Wallet, { Currencies = { A = { Max = 0 } } }, "Max of the currency" },
	{ Wallet, { Currencies = { A = {} }, Items = {} }, "no option 'Items'" },
	{ Inventory, {}, "Items of Inventory" },
	{ Inventory, { Items = { ["a.b"] = {} } }, "cannot name an item" },
	{ Inventory, { Items = { A = { Unique = 1 } } }, "Unique of the item" },
	{ Inventory, { Items = { A = { Limit = 0 } } }, "Limit of the item" },
	{ Inventory, { Items = {}, Containers = {} }, "Containers of Inventory" },
	{ Inventory, { Items = {}, Containers = { A = { Capacity = 1.5 } } }, "Capacity of the container" },
	{ Inventory, { Items = {}, Containers = { A = { Accepts = 5 } } }, "Accepts of the container" },
	{ Inventory, { Items = {}, Containers = { A = { Room = 5 } } }, "no option 'Room'" },
	{ Inventory, { Items = {}, Containers = { A = {}, B = {} } }, "Default of Inventory" },
	{ Inventory, { Items = {}, Default = "Box" }, "Default of Inventory" },
	{ Reward, {}, "expects Tracks, Offline" },
	{ Reward, { Tracks = { A = { Rewards = { 1 } } } }, "needs a Grant" },
	{ Reward, { Tracks = {}, Grant = print }, "Tracks of Reward" },
	{ Reward, { Tracks = { A = { Rewards = {} } }, Grant = print }, "Rewards of the track" },
	{ Reward, { Tracks = { A = { Rewards = { 1 }, Miss = "x" } }, Grant = print }, "Miss of the track" },
	{ Reward, { Tracks = { A = { Rewards = { 1 }, Grace = -1 } }, Grant = print }, "Grace of the track" },
	{ Reward, { Tracks = { A = { Rewards = { 1 } } }, Grant = print, ResetHour = 24 }, "ResetHour of Reward" },
	{ Reward, { Offline = { Cap = 0, Grant = print } }, "Cap of Offline" },
	{ Reward, { Offline = { Cap = 5 } }, "Grant of Offline" },
	{ Reward, { Offline = { Cap = 5, Grant = print }, Mend = print }, "only with them" },
	{ Trade, {}, "Kinds of Trade" },
	{ Trade, { Kinds = { A = {} } }, "needs a function Has" },
	{ Trade, { Kinds = { [string.rep("a", 33)] = {} } }, "cannot name a kind" },
	{ Trade, { Kinds = { A = Trade.Stack("Ore") }, MaxEntries = 33 }, "MaxEntries of Trade" },
	{ Trade, { Kinds = { A = Trade.Stack("Ore") }, ConfirmDelay = -1 }, "ConfirmDelay of Trade" },
	{ Trade, { Kinds = { A = Trade.Stack("Ore") }, InviteSeconds = 0 }, "InviteSeconds of Trade" },
	{ Trade, { Kinds = { A = Trade.Stack("Ore") }, LogField = 5 }, "LogField of Trade" },
	{ Trade, { Kinds = { A = Trade.Stack("Ore") }, CanTrade = 5 }, "CanTrade of Trade" },
}
const answers: { string } = {}

for index, call in
	{
		function()
			Wallet.Get(nil :: any, "Coins")
		end,
		function()
			Inventory.Get(nil :: any, nil)
		end,
		function()
			Reward.Status(nil :: any, "Daily")
		end,
		function()
			Reward.Today()
		end,
	}
do
	early[index] = tostring(select(2, pcall(call :: any)))
end

for index, case in wrong do
	answers[index] = tostring(select(2, pcall(case[1].Configure, case[2])))
end

Wallet.Configure({
	Currencies = { Coins = { Track = true }, Gems = { Max = 100 }, Cash = { Big = true } },
})
Inventory.Configure({
	Items = { Wood = {}, Sword = { Unique = true } },
	Containers = { Bag = { Capacity = 3 }, Vault = {} },
	Default = "Bag",
})
Reward.Configure({
	Tracks = {
		Daily = { Rewards = { 10, 20, 30 } },
		Weekly = { Rewards = { 1 }, Miss = "Reset", Grace = 1 },
	},
	Grant = function(player: Player, claim: any): any
		table.insert(given, claim)
		Wallet.Add(player, "Coins", claim.Reward, "Daily")

		if refusal == "wait" then
			task.wait()
		elseif refusal == "raise" then
			error("deliberate", 0)
		end

		if refusal ~= nil then
			return false, refusal
		end

		return true
	end,
	Mend = function(player: Player, mend: any): (boolean, string?)
		table.insert(given, mend)
		return Wallet.Spend(player, "Coins", 5)
	end,
	Offline = {
		Cap = 3600,
		Grant = function(player: Player, away: any): any
			table.insert(given, away)
			Wallet.Add(player, "Coins", away.Seconds)
			return refusal == nil
		end,
	},
	Clock = function(): number
		return clock + 0.5
	end,
})
Trade.Configure({
	Kinds = {
		Coins = Wallet.Kind("Coins"),
		Swords = Inventory.Uniques("Bag"),
		Ore = Trade.Stack("Goods"),
	},
	ConfirmDelay = 0.2,
	InviteSeconds = 2,
	Cooldown = 1,
	CanTrade = function(_, _, firstGives: any): (boolean, any)
		while objection == "wait" do
			task.wait()
		end

		firstGives[1] = nil
		return objection == nil, objection
	end,
})

return {
	["a config that cannot be used is refused, and nothing is kept of it"] = function(test: Cases.Test)
		for index, problem in early do
			test.True(string.find(problem, "called before Configure", 1, true), `early {index}: {problem}`)
		end

		for index, case in wrong do
			test.True(string.find(answers[index], case[3], 1, true), `config {index}: {answers[index]}`)
		end

		for _, kit in { Wallet, Inventory, Reward, Trade } :: { any } do
			test.Raises(function()
				kit.Configure({})
			end, "was called already")
		end

		test.Raises(function()
			print((Kits :: any).Bank)
		end, "there is no kit 'Bank'")
		test.True(DataSpec, "the data comes from its spec")
	end,

	["a balance changes, and that is told when it is certain"] = function(test: Cases.Test)
		const player, data = begin(test)
		const heard = hear(test, Wallet.OnChanged)
		const reports: { any } = {}
		const report = Platform.LogEconomy
		Platform.LogEconomy = function(...: any)
			table.insert(reports, { ... })
		end
		test.Finally(function()
			Platform.LogEconomy = report
		end)
		test.True(Wallet.Add(player, "Coins", 10, "Quest"), "it is added")
		test.Equal({ Wallet.Spend(player, "Coins", 11) }, { false, "not enough" } :: { any }, "no more than there is")
		test.True(Wallet.Spend(player, "Coins", 4), "a part is spent")
		test.True(Wallet.Get(player, "Coins") == 6 and data.Wallet.Coins == 6, "it is saved with the rest")
		test.True(Wallet.Has(player, "Coins", 6) and not Wallet.Has(player, "Coins", 7), "it covers")
		test.True(Wallet.Set(player, "Coins", 100), "it can be set")
		test.Eventually(function()
			return #heard == 3
		end, "every change is told")
		test.Equal(
			heard,
			{
				{ Action = "added", Currency = "Coins", Amount = 10, Balance = 10, Reason = "Quest" },
				{ Action = "spent", Currency = "Coins", Amount = 4, Balance = 6 },
				{ Action = "set", Currency = "Coins", Amount = 100, Balance = 100 },
			} :: { any },
			"as it was"
		)
		test.Equal(
			reports,
			{
				{ player, true, "Coins", 10, 10, "Quest" },
				{ player, false, "Coins", 4, 6, "Gameplay" },
			} :: { any },
			"the dashboard hears of what was earned and spent"
		)

		test.Equal({
			Data.Transact(player, function()
				assert(Wallet.Spend(player, "Coins", 50))
				local isAdded, reason = Inventory.Add(player, "Wood", 5)
				assert(isAdded, reason)
				isAdded, reason = Inventory.Add(player, "Sword", 3)
				assert(isAdded, reason)
			end),
		}, { false, "full" } :: { any }, "a purchase that does not fit")
		test.True(Wallet.Get(player, "Coins") == 100 and Inventory.Count(player, "Wood") == 0, "costs nothing")
		task.wait()
		test.True(#heard == 3 and #reports == 2, "and nobody hears of it")
	end,

	["money moves between two players, never inside a transaction"] = function(test: Cases.Test)
		const player = begin(test)
		test.Equal(
			{ Wallet.Transfer(player, player, "Coins", 1) },
			{ false, "same player" } :: { any },
			"not to oneself"
		)
		const isKept, problem = Data.Transact(player, function()
			Wallet.Transfer(player, player, "Coins", 1)
		end)
		test.True(
			not isKept and string.find(problem :: string, "part of a transaction", 1, true),
			"not in a transaction"
		)

		if test.Clients < 2 then
			return
		end

		const other = begin(test, 2)
		Wallet.Add(player, "Gems", 50)
		Wallet.Add(other, "Gems", 90)
		test.True(Wallet.Transfer(player, other, "Gems", 10), "it moves")
		test.True(Wallet.Get(player, "Gems") == 40 and Wallet.Get(other, "Gems") == 100, "from one to the other")
		test.Equal({ Wallet.Transfer(player, other, "Gems", 1) }, { false, "over limit" } :: { any }, "one who is full")
		test.Equal(
			{ Wallet.Transfer(player, other, "Gems", 41) },
			{ false, "not enough" } :: { any },
			"one who has not"
		)
		test.True(Wallet.Get(player, "Gems") == 40 and Wallet.Get(other, "Gems") == 100, "nothing is lost")
	end,

	["items change, and that is told when it is certain"] = function(test: Cases.Test)
		const player, data = begin(test)
		const heard = hear(test, Inventory.OnChanged)
		test.True(Inventory.Add(player, "Wood"), "one, when no number is given")
		const _, _, made: any = Inventory.Add(player, "Sword", 1, { Data = { Level = 1 }, Container = "Vault" })
		const uid = made[1]
		test.True(Inventory.Move(player, uid, "Bag"), "a unique one moves from wherever it is")
		test.True(Inventory.SetData(player, uid, { Level = 2 }), "it changes")
		test.Equal(
			{ Inventory.Find(player, uid) },
			{ { Id = "Sword", Data = { Level = 2 } }, "Bag" } :: { any },
			"it is found"
		)
		test.True(Inventory.Has(player, "Sword") and not Inventory.Has(player, "Sword", 2), "it is counted")
		test.True(Inventory.Remove(player, uid), "it goes")
		test.Equal({ Inventory.Remove(player, uid) }, { false, "not found" } :: { any }, "once")
		test.Equal((Inventory.Get(player) :: any).Stacks, { Wood = 1 }, "what is left")
		test.True((Inventory.Get(player) :: any) == data.Inventory.Bag, "in the usual container")
		test.True((Inventory.Definition("Sword") :: any).Unique and not Inventory.Definition("x"), "what an item is")
		test.Eventually(function()
			return #heard == 5
		end, "every change is told")
		test.Equal(heard[3], { Action = "moved", Key = uid, Amount = 1, Container = "Vault", To = "Bag" }, "as it was")
		test.Equal(heard[2].Made, { uid }, "with the uid of a new one")
	end,

	["a reward is claimed once a day, together with what it gives"] = function(test: Cases.Test)
		const player, data = begin(test)
		const heard = hear(test, Reward.OnChanged)
		clock = 1000 * DAY + 60

		for _, case in
			{ { "wait", "yielded" }, { "raise", "deliberate" }, { "too poor", "too poor" }, { 5, "not granted" } }
		do
			refusal = case[1]
			test.Equal({ Reward.Claim(player, "Daily") }, { false, case[2] } :: { any }, `a grant that says {case[1]}`)
			test.True(data.Wallet == nil and data.Reward == nil, "leaves nothing, and the day open")
		end

		refusal = nil
		const isClaimed, _, claim: any = Reward.Claim(player, "Daily")
		test.True(isClaimed and claim.Reward == 10 and claim.Streak == 1, "the first day")
		test.True(Wallet.Get(player, "Coins") == 10, "is paid")
		test.Equal({ Reward.Claim(player, "Daily") }, { false, "already claimed" } :: { any }, "once")
		test.True(not (Reward.Status(player, "Daily") :: any).Claimable, "as the status says")
		clock += DAY
		test.Equal((select(3, Reward.Claim(player, "Daily")) :: any).Reward, 20, "the next day goes on")
		clock += 3 * DAY
		test.Equal({ Reward.Mend(player, "Weekly") }, { false, "nothing to mend" } :: { any }, "no streak")
		const isMended, _, mended: any = Reward.Mend(player, "Daily")
		test.True(isMended and mended.Missed == 2 and mended.Streak == 2, "a broken one is mended")
		test.Equal(Wallet.Get(player, "Coins"), 25, "at a price")
		test.Equal({ Reward.Mend(player, "Daily") }, { false, "nothing to mend" } :: { any }, "once")
		test.Equal((select(3, Reward.Claim(player, "Daily")) :: any).Streak, 3, "and goes on")
		test.Equal(
			{ Reward.Claim(player, "Nothing") },
			{ false, "unknown track" } :: { any },
			"a track that is not there"
		)
		data.Reward.Tracks.Daily = 5
		test.Equal({ Reward.Claim(player, "Daily") }, { false, "damaged" } :: { any }, "one that is damaged")
		test.Equal(Reward.Status(player, "Daily"), nil, "says nothing")
		test.Eventually(function()
			return #heard == 4
		end, "every change is told")
		test.Equal(heard[3].Action, "mended", "as it was")
		test.Equal(Reward.Today(), clock // DAY, "the day")
		test.Equal(Reward.NextReset(), (clock // DAY + 1) * DAY, "and the next one")
	end,

	["time away is paid once in a visit"] = function(test: Cases.Test)
		const player, data = begin(test)
		clock = 2000 * DAY
		test.Equal({ Reward.Offline(player) }, { true, nil, 0 } :: { any }, "nobody was away before their first visit")
		test.Equal(data.Reward.Seen, clock, "it is written down when they were seen")
		clock += 600
		test.Equal({ Reward.Offline(player) }, { false, "already collected" } :: { any }, "once in a visit")
		const reward = data.Reward

		const function comeBack(seconds: number): any
			Twill.Scope.Player(player):Clean()
			Data.Gate(player, function() end)
			const live = Data.Get(player)
			live.Reward = { Seen = clock, Tracks = {} }
			live.Wallet = nil
			clock += seconds
			return live
		end

		test.True(reward.Seen >= clock - 600, "it stays written down")
		local live = comeBack(100)
		test.Equal({ Reward.Offline(player) }, { true, nil, 100 } :: { any }, "the next visit pays")
		test.Equal(live.Wallet.Coins, 100, "for the time between")
		live = comeBack(99999)
		test.Equal({ Reward.Offline(player) }, { true, nil, 3600 } :: { any }, "up to the limit")
		test.Equal(given[#given].Raw, 99999, "and says how long it was")
		live = comeBack(50)
		refusal = 5
		test.Equal({ Reward.Offline(player) }, { false, "not granted" } :: { any }, "a refusal")
		test.Equal(live.Wallet, nil, "pays nothing")
		refusal = nil
		test.Equal(select(3, Reward.Offline(player)), 50, "and leaves it open")

		live = comeBack(70)
		Data.Transact(player, function()
			test.True(Reward.Offline(player), "inside a transaction")
			test.Equal(select(2, Reward.Offline(player)), "already collected", "once as well")
			error("deliberate", 0)
		end)
		test.Equal(live.Wallet, nil, "that is taken back")
		test.Equal(select(3, Reward.Offline(player)), 70, "it can still be collected")
		live = comeBack(-500)
		test.Equal(select(3, Reward.Offline(player)), 0, "a clock that went back pays nothing")
	end,

	["who has no data is told, and wrong calls are refused by name"] = function(test: Cases.Test)
		const player = begin(test)
		Twill.Scope.Player(player):Clean()

		for _, answer in
			{
				{ Wallet.Add(player, "Coins", 1) },
				{ Wallet.Spend(player, "Coins", 1) },
				{ Wallet.Set(player, "Coins", 1) },
				{ Inventory.Add(player, "Wood") },
				{ Inventory.Remove(player, "Wood") },
				{ Inventory.Move(player, "Wood", "Vault") },
				{ Inventory.SetData(player, "x", nil) },
				{ Reward.Claim(player, "Daily") },
				{ Reward.Mend(player, "Daily") },
				{ Reward.Offline(player) },
			} :: { any }
		do
			test.Equal({ answer[1], answer[2] }, { false, "not loaded" }, "there is no data")
		end

		test.True(Wallet.Get(player, "Coins") == 0 and Inventory.Count(player, "Wood") == 0, "a read finds nothing")

		if test.Clients >= 2 then
			const other = begin(test, 2)
			Wallet.Add(other, "Coins", 5)
			test.Equal(
				{ Wallet.Transfer(other, player, "Coins", 1) },
				{ false, "not loaded" } :: { any },
				"nor can it get"
			)
			test.Equal({ Wallet.Transfer(player, other, "Coins", 1) }, { false, "not loaded" } :: { any }, "or give")
			test.Equal(Wallet.Get(other, "Coins"), 5, "and nobody pays")
		end

		Data.Gate(player, function() end)

		for name, kit in { Wallet = Wallet, Inventory = Inventory, Reward = Reward } :: { [string]: any } do
			for _, method in
				if name == "Reward" then { "Claim", "Mend", "Offline", "Status" } else { "Add", "Get", "Has" }
			do
				test.Raises(function()
					kit[method](Workspace, "Coins", 1)
				end, `{name}.{method} expects a player`)
			end
		end

		test.Raises(function()
			Wallet.Add(player, "Coins", 1, 5 :: any)
		end, "Wallet.Add expects text")
		test.Raises(function()
			Wallet.Kind("Nothing")
		end, "no currency 'Nothing'")
		test.Raises(function()
			Inventory.Stacks("Nothing")
		end, "no container 'Nothing'")
		test.Raises(function()
			Trade.Currency("")
		end, "Trade.Currency expects")
	end,

	["saved data of the kits is checked"] = function(test: Cases.Test)
		test.True(Wallet.Check({ Wallet = { Coins = 5 } }) and not Wallet.Check({ Wallet = { Coins = -5 } }), "money")
		test.True(Inventory.Check({}) and not Inventory.Check({ Inventory = 5 }), "items")
		test.True(Reward.Check({}) and not Reward.Check({ Reward = 5 }), "rewards")
	end,

	["a third player neither sees a trade nor reaches it"] = function(test: Cases.Test)
		if test.Clients < 3 then
			test.True(true, "it takes three")
			return
		end

		const first, firstData = begin(test, 1)
		const second = begin(test, 2)
		const third, thirdData = begin(test, 3)
		const ask = holdAsks(test)
		const ore = { Kind = "Ore", Id = "Iron", Amount = 2 }
		firstData.Goods = { Iron = 2 }
		thirdData.Goods = { Iron = 2 }
		test.Finally(function()
			Trade.Cancel(first)
			Trade.Cancel(third)
		end)

		test.Eventually(function()
			ask("Request", first, second.UserId)
			return view(second) and #view(second).Invites == 1
		end, "an invite comes", PATIENT)
		ask("Respond", third, first.UserId, true)
		test.Equal(view(third).Notice, "invite closed", "nobody takes the invite of another")
		test.True(not Trade.IsTrading(first) and not Trade.IsTrading(third), "and no trade opens")
		ask("Respond", second, first.UserId, true)
		ask("Offer", first, { ore })
		const version = view(second).Session.Version

		test.True(view(third).Session == nil and #view(third).Invites == 0, "who watches sees nothing of it")

		for _, busy in { first, second } do
			ask("Request", third, busy.UserId)
			test.Equal(view(third).Notice, "cannot trade", `{busy.Name} cannot be asked`)
			test.Equal(#view(busy).Invites, 0, "nor do they hear of it")
		end

		for _, name in { "Offer", "Ready", "Confirm", "Cancel" } do
			ask(name, third, if name == "Ready" then true elseif name == "Offer" then { ore } else version, version)
			test.Equal(view(third).Notice, "no trade", `{name} of a third player`)
		end

		test.Equal(view(first).Session.Version, version, "nothing of it changed the trade")
		test.True(not view(first).Session.Theirs.Ready and not view(second).Session.Mine.Ready, "and nobody agreed")
		ask("Ready", first, true, version)
		ask("Ready", second, true, version)
		task.wait(0.4)
		ask("Confirm", first, version)
		ask("Confirm", third, version)
		test.True(Trade.IsTrading(first), "a third yes is not the second one")
		ask("Confirm", second, version)
		test.Equal(view(first).Last.Outcome, "completed", "the two of them make it")
		test.Equal({ firstData.Goods.Iron, thirdData.Goods.Iron }, { nil, 2 } :: any, "and only they")
		task.wait(1.1)
	end,

	["two players trade, and each sees the other's side"] = function(test: Cases.Test)
		if test.Clients < 2 then
			test.True(true, "it takes two")
			return
		end

		const first, firstData = begin(test, 1)
		const second, secondData = begin(test, 2)
		const heard = hear(test, Trade.OnCompleted)

		const ask = holdAsks(test)

		const function open()
			test.Eventually(function()
				ask("Request", first, second.UserId)
				return view(second) and #view(second).Invites == 1
			end, "an invite comes", PATIENT)
			ask("Respond", second, first.UserId, true)
			test.True(Trade.IsTrading(first) and Trade.IsTrading(second), "and opens a trade")
		end

		const function agree(): any
			const version = view(first).Session.Version
			ask("Ready", first, true, version)
			ask("Ready", second, true, version)
			task.wait(0.4)
			ask("Confirm", first, version)
			ask("Confirm", second, version)
			return view(first).Last
		end

		test.Finally(function()
			Trade.Cancel(first)
		end)
		Wallet.Add(first, "Coins", 100)
		firstData.Goods = { Iron = 5 }
		const _, _, made: any = Inventory.Add(second, "Sword", 1, { Data = { Level = 3 } })
		const uid = made[1]

		ask("Request", first, first.UserId)
		test.Equal(view(first).Notice, "cannot invite", "nobody trades alone")
		ask("Respond", second, first.UserId, true)
		test.Equal(view(second).Notice, "invite closed", "nor without an invite")
		ask("Request", first, second.UserId)
		ask("Respond", second, first.UserId, false)
		test.Equal(view(first).Last.Outcome, "declined", "an invite can be declined")
		objection = "too new"
		ask("Request", first, second.UserId)
		test.Equal(view(first).Notice, "too new", "the game has a say")
		objection = nil
		ask("Request", first, second.UserId)
		task.wait(2.2)
		ask("Respond", second, first.UserId, true)
		test.Equal(view(second).Notice, "invite expired", "an invite ends")

		open()
		ask("Request", first, second.UserId)
		test.Equal(view(first).Notice, "busy", "one trade at a time")
		ask("Offer", first, { { Kind = "Coins", Id = "", Amount = 101 } })
		test.Equal(view(first).Notice, "not enough", "nobody offers what they do not have")
		ask("Offer", first, { { Kind = "Coins", Id = "", Amount = 60 }, { Kind = "Ore", Id = "Iron", Amount = 5 } })
		ask("Offer", second, { { Kind = "Swords", Id = uid, Amount = 1 } })
		test.Equal(
			view(first).Session.Theirs.Entries[1].Detail,
			{ Id = "Sword", Data = { Level = 3 } },
			"what an item carries is shown"
		)
		test.Equal(
			agree(),
			{ Id = view(first).Last.Id, With = second.UserId, Outcome = "completed", Saved = true },
			"it is made"
		)
		test.True(Wallet.Get(first, "Coins") == 40 and Wallet.Get(second, "Coins") == 60, "coins for one")
		test.True(firstData.Goods.Iron == nil and secondData.Goods.Iron == 5, "with ore")
		test.Equal(Inventory.Find(first, uid), { Id = "Sword", Data = { Level = 3 } }, "a sword for the other")
		test.Equal(Inventory.Find(second, uid), nil, "and only there")
		test.True(firstData.TradeLog[1].Id == secondData.TradeLog[1].Id, "both have the record")
		test.Eventually(function()
			return #heard == 1
		end, "it is told once")
		ask("Request", first, second.UserId)
		test.Equal(view(first).Notice, "cooldown", "then they rest")
		task.wait(1.1)

		open()
		ask("Offer", first, { { Kind = "Swords", Id = uid, Amount = 1 } })
		const version = view(second).Session.Version
		ask("Ready", first, true, version)
		ask("Ready", second, true, version)
		task.wait(0.4)
		ask("Confirm", second, version)
		Inventory.SetData(first, uid, { Level = 1 })
		ask("Confirm", first, version)
		test.Equal(view(second).Last.Outcome, "refused", "an item that changed since it was shown")
		test.Equal(view(second).Last.Reason, "stale offer", "is not traded")
		test.True(Inventory.Find(first, uid) and not Inventory.Find(second, uid), "nothing moved")

		open()
		ask("Offer", first, { { Kind = "Swords", Id = uid, Amount = 1 } })
		const older = view(second).Session.Version
		ask("Ready", first, true, older)
		ask("Ready", second, true, older)
		task.wait(0.4)
		ask("Confirm", second, older)
		Inventory.SetData(first, uid, { Level = 0 })
		ask("Ready", first, true, older)
		const renewed = view(second).Session
		test.Equal(renewed.Theirs.Entries[1].Detail.Data, { Level = 0 }, "when the change is shown")
		test.True(renewed.Version > older and not renewed.Mine.Confirmed and not renewed.Theirs.Ready, "nobody agreed")
		test.Equal(view(first).Session.Version, renewed.Version, "on both sides")
		ask("Confirm", first, older)
		test.Equal(view(first).Notice, "stale offer", "and the older agreement is worth nothing")
		task.wait(0.4)
		objection = "wait"
		const latest = renewed.Version
		ask("Ready", first, true, latest)
		ask("Ready", second, true, latest)
		task.wait(0.4)
		ask("Confirm", second, latest)
		task.spawn(ask, "Confirm", first, latest)
		Inventory.SetData(first, uid, { Level = -1 })
		ask("Ready", second, true, latest)
		test.Equal(view(second).Notice, "completing", "nothing counts while it is made")
		test.True(not Trade.Cancel(first), "nor can it be ended")
		objection = nil
		test.Eventually(function()
			return not Trade.IsTrading(first)
		end, "it ends")
		test.Equal(view(second).Last.Reason, "stale offer", "and a change until then is found")

		open()
		test.True(Trade.Cancel(first, "shutdown") and not Trade.Cancel(first), "the game can end it")
		test.Equal(view(second).Last, {
			Id = view(second).Last.Id,
			With = first.UserId,
			Outcome = "cancelled",
			Reason = "shutdown",
		}, "for both")
		open()
		ask("Cancel", second)
		test.True(not Trade.IsTrading(first) and view(first).Last.Outcome == "cancelled", "so can a player")

		for _, name in { "Offer", "Ready", "Confirm", "Cancel" } do
			ask(name, first, if name == "Ready" then true else {}, 0)
			test.Equal(view(first).Notice, "no trade", `{name} needs a trade`)
		end
	end,
}
