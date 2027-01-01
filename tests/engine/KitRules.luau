-- // VARIABLES // --
-- | Modules | --
const Balances = require("@game/ServerScriptService/Twill/Kits/Wallet/Balances")
const Calendar = require("@game/ReplicatedStorage/Twill/Kits/Reward/Calendar")
const Cases = require("@game/ReplicatedStorage/TwillTests/Cases")
const Holdings = require("@game/ServerScriptService/Twill/Kits/Inventory/Holdings")
const Ledger = require("@game/ServerScriptService/Twill/Kits/Trade/Ledger")
const Session = require("@game/ServerScriptService/Twill/Kits/Trade/Session")
const Twill = require("@game/ServerScriptService/Twill")

const BigNumber = Twill.BigNumber

-- | Configuration | --
const LARGEST = 2 ^ 53
const MONEY: any = {
	Field = "Wallet",
	Currencies = {
		Coins = {},
		Gems = { Max = 100 },
		Cash = { Big = true },
		Bonds = { Big = true },
		Rep = { Tradeable = false },
	},
	Ceilings = { Coins = LARGEST, Gems = 100, Rep = LARGEST, Bonds = BigNumber.new("1000") },
}
const GOODS: any = {
	Field = "Inventory",
	Items = {
		Wood = {},
		Gold = { Limit = 10 },
		Sword = { Unique = true, Limit = 3 },
		Pet = { Unique = true },
		Cup = { Tradeable = false },
	},
	Containers = {
		Bag = { Capacity = 3 },
		Belt = {
			Accepts = function(id: string): any
				if id == "Gold" then
					task.wait()
				end
				return id == "Wood" or id == "Sword" or id == "Gold"
			end,
		},
		Vault = {},
	},
}

-- // FUNCTIONS // --
--[[
	Returns what stands for a balance in a comparison.

	@param value any -- The balance
	@return any -- Digits for a big number, and anything else as it is
]]
const function plain(value: any): any
	return if BigNumber.Is(value) then BigNumber.ToString(value) else value
end

-- // INITIALIZATION // --
return {
	["money: a change is exact, or it is refused and changes nothing"] = function(test: Cases.Test)
		const cases: { { any } } = {
			{ "Add", nil, "Coins", 5, true, nil, 5 },
			{ "Add", 5, "Coins", 5, true, nil, 10 },
			{ "Add", LARGEST - 1, "Coins", 1, true, nil, LARGEST },
			{ "Add", LARGEST - 1, "Coins", 2, false, "over limit" },
			{ "Add", LARGEST, "Coins", 1, false, "over limit" },
			{ "Add", 95, "Gems", 5, true, nil, 100 },
			{ "Add", 95, "Gems", 6, false, "over limit" },
			{ "Add", 5, "Cash", "99999999999999999999", true, nil, "100000000000000000004" },
			{ "Add", 990, "Bonds", 10, true, nil, "1000" },
			{ "Add", 990, "Bonds", 11, false, "over limit" },
			{ "Add", 5, "Nothing", 5, false, "unknown currency" },
			{ "Add", "5", "Coins", 5, false, "damaged" },
			{ "Add", -5, "Coins", 5, false, "damaged" },
			{ "Spend", 5, "Coins", 5, true, nil, 0 },
			{ "Spend", 5, "Coins", 6, false, "not enough" },
			{ "Spend", nil, "Coins", 1, false, "not enough" },
			{ "Spend", 1.5, "Coins", 1, false, "damaged" },
			{ "Spend", BigNumber.new("100000000000000000004"), "Cash", 5, true, nil, "99999999999999999999" },
			{ "Spend", 5, "Cash", BigNumber.new("6"), false, "not enough" },
			{ "Set", "broken", "Coins", 0, true, nil, 0 },
			{ "Set", 5, "Gems", 101, false, "over limit" },
			{ "Set", 5, "Cash", "7", true, nil, "7" },
			{ "Set", 5, "Coins", -1, false, "bad amount" },
		}

		for index, case in cases do
			const data: any = { Wallet = { [case[3]] = case[2] } }
			const change: any = (Balances :: any)[case[1]]
			const isDone, reason, balance = change(MONEY, data, case[3], case[4])
			test.Equal({ isDone, reason } :: { any }, { case[5], case[6] } :: { any }, `case {index}`)

			if isDone then
				test.Equal(plain(balance), case[7], `case {index}: the balance`)
				test.Equal(plain(data.Wallet[case[3]]), case[7], `case {index}: what is saved`)
			else
				test.Equal(data.Wallet[case[3]], case[2], `case {index}: nothing changed`)
			end
		end

		for _, amount in { 0, -1, 1.5, "5", 0 / 0, math.huge, LARGEST * 2, {} } :: { any } do
			const data: any = { Wallet = { Coins = 5 } }
			test.Equal(
				{ Balances.Add(MONEY, data, "Coins", amount) },
				{ false, "bad amount" } :: { any },
				`{tostring(amount)}`
			)
			test.Equal(
				{ Balances.Spend(MONEY, data, "Coins", amount) },
				{ false, "bad amount" } :: { any },
				"either way"
			)
		end

		for _, amount in { "0", "-5", "1.5", "", string.rep("9", 1001), BigNumber.new("0"), -5 } :: { any } do
			test.Equal(select(2, Balances.Add(MONEY, {}, "Cash", amount)), "bad amount", "no amount of a big currency")
		end

		const none: any = {}
		Balances.Add(MONEY, none, "Coins", 1)
		test.Equal(none, { Wallet = { Coins = 1 } }, "the first one makes its place")
		const broken: any = { Wallet = "text" }

		for _, name in { "Add", "Spend", "Set" } do
			test.Equal(select(2, (Balances :: any)[name](MONEY, broken, "Coins", 1)), "damaged", name)
		end

		test.Equal(broken, { Wallet = "text" }, "what is broken stays as it is")
	end,

	["money: reads answer for everything, and give nothing away"] = function(test: Cases.Test)
		const data: any = { Wallet = { Coins = 5, Cash = BigNumber.new("5"), Gems = "x" } }
		test.Equal(Balances.Get(MONEY, data, "Coins"), 5, "a balance")
		test.Equal(Balances.Get(MONEY, data, "Gems"), 0, "a damaged one")
		test.Equal(Balances.Get(MONEY, data, "Nothing"), 0, "an unknown one")
		test.Equal(plain(Balances.Get(MONEY, {}, "Cash")), "0", "a big one that is not there")
		const big = Balances.Get(MONEY, data, "Cash")
		test.True(big ~= data.Wallet.Cash and plain(big) == "5", "a big one is a copy")
		test.True(
			Balances.Covers(MONEY, data, "Coins", 5) and not Balances.Covers(MONEY, data, "Coins", 6),
			"it covers"
		)
		test.True(
			not Balances.Covers(MONEY, data, "Coins", 0 / 0) and not Balances.Covers(MONEY, data, "x", 1),
			"or not"
		)

		for _, saved in { nil, {}, { Coins = 0, Old = 5, Cash = BigNumber.new("9") } } :: { any } do
			test.True(Balances.Check(MONEY, { Wallet = saved }), "sound")
		end

		for _, saved in
			{ "text", { Coins = -1 }, { Coins = 1.5 }, { Coins = "5" }, { 5 }, { Coins = 0 / 0 } } :: { any }
		do
			const isSound, problem = Balances.Check(MONEY, { Wallet = saved })
			test.True(not isSound and problem, "not sound")
		end
	end,

	["items: a change is made whole, or refused and changes nothing"] = function(test: Cases.Test)
		const function newData(): any
			return {
				Inventory = {
					Bag = { Stacks = { Wood = 5 }, Items = { s1 = { Id = "Sword", Data = { Level = 1 } } } },
					Belt = { Stacks = { Wood = 1 }, Items = {} },
					Vault = { Stacks = { Gold = 8 }, Items = { p1 = { Id = "Pet" } } },
				},
			}
		end

		const cases: { { any } } = {
			{ "Add", { "Wood", 5, "Bag" }, true },
			{ "Add", { "Wood", LARGEST - 5, "Bag" }, true },
			{ "Add", { "Wood", LARGEST - 4, "Bag" }, false, "over limit" },
			{ "Add", { "Gold", 2, "Bag" }, true },
			{ "Add", { "Gold", 3, "Bag" }, false, "over limit" },
			{ "Add", { "Gold", 1, "Belt" }, false, "not accepted" },
			{ "Add", { "Cup", 1, "Belt" }, false, "not accepted" },
			{ "Add", { "Pet", 1, "Bag" }, true },
			{ "Add", { "Pet", 2, "Bag" }, false, "full" },
			{ "Add", { "Sword", 2, "Vault" }, true },
			{ "Add", { "Sword", 3, "Vault" }, false, "over limit" },
			{ "Add", { "Pet", 101, "Vault" }, false, "too many" },
			{ "Add", { "Wood", 1, "Bag", { A = 1 } }, false, "takes no data" },
			{ "Add", { "Pet", 1, "Bag", { A = print } }, false, "bad data" },
			{ "Add", { "Pet", 1, "Bag", { A = string.rep("a", 5000) } }, false, "bad data" },
			{ "Add", { "Pet", 1, "Bag", 5 }, false, "bad data" },
			{ "Add", { "Nothing", 1, "Bag" }, false, "unknown item" },
			{ "Add", { "Wood", 1, "Nowhere" }, false, "unknown container" },
			{ "Add", { "Wood", 1.5, "Bag" }, false, "bad amount" },
			{ "Add", { "Wood", 0 / 0, "Bag" }, false, "bad amount" },
			{ "Remove", { "Wood", 5, "Bag" }, true },
			{ "Remove", { "Wood", 6, "Bag" }, false, "not enough" },
			{ "Remove", { "s1", 1, "Bag" }, true },
			{ "Remove", { "s1", 2, "Bag" }, false, "one at a time" },
			{ "Remove", { "s1", 1, "Vault" }, false, "not found" },
			{ "Remove", { "Sword", 1, "Bag" }, false, "needs unique id" },
			{ "Remove", { "Wood", 0, "Bag" }, false, "bad amount" },
			{ "Remove", { "Wood", 1, "Nowhere" }, false, "unknown container" },
			{ "Move", { "Wood", 5, "Bag", "Belt" }, true },
			{ "Move", { "Wood", 6, "Bag", "Belt" }, false, "not enough" },
			{ "Move", { "s1", 1, "Bag", "Belt" }, true },
			{ "Move", { "p1", 1, "Vault", "Belt" }, false, "not accepted" },
			{ "Move", { "p1", 1, "Vault", "Bag" }, true },
			{ "Move", { "p1", 1, "Bag", "Vault" }, false, "not found" },
			{ "Move", { "Wood", 1, "Bag", "Bag" }, false, "same container" },
			{ "Move", { "Wood", 1, "Bag", "Nowhere" }, false, "unknown container" },
			{ "Move", { "Sword", 1, "Bag", "Belt" }, false, "needs unique id" },
			{ "Move", { "s1", 2, "Bag", "Belt" }, false, "one at a time" },
			{ "Move", { "Wood", -1, "Bag", "Belt" }, false, "bad amount" },
		}

		for index, case in cases do
			const data = newData()
			const before = newData()
			const isDone, reason = (Holdings :: any)[case[1]](GOODS, data, table.unpack(case[2], 1, 4))
			test.Equal({ isDone, reason } :: { any }, { case[3], case[4] } :: { any }, `case {index}`)
			test.True(Holdings.Check(GOODS, data), `case {index} leaves it sound`)

			if not isDone then
				test.Equal(data, before, `case {index} changes nothing`)
			end
		end
	end,

	["items: moving and removing count right, and unique ones keep what they are"] = function(test: Cases.Test)
		const data: any = {}
		const itemData = { Level = 5 }
		const _, _, made: any = Holdings.Add(GOODS, data, "Sword", 2, "Bag", itemData)
		itemData.Level = 99
		test.True(#made == 2 and made[1] ~= made[2] and #made[1] == 32, "each has a uid")
		test.Equal(
			Holdings.Find(GOODS, data, made[1]),
			{ Id = "Sword", Data = { Level = 5 } },
			"with a copy of its data"
		)
		test.True(
			(Holdings.Find(GOODS, data, made[1]) :: any).Data ~= (Holdings.Find(GOODS, data, made[2]) :: any).Data,
			"of its own"
		)
		test.True(Holdings.Move(GOODS, data, made[1], 1, "Bag", "Vault"), "one moves")
		test.Equal(
			{ Holdings.Find(GOODS, data, made[1]) },
			{ { Id = "Sword", Data = { Level = 5 } }, "Vault" } :: { any },
			"whole"
		)
		test.Equal(Holdings.Count(GOODS, data, "Sword"), 2, "none is lost or doubled")
		test.Equal(Holdings.Count(GOODS, data, "Sword", "Bag"), 1, "one is left")
		test.True(Holdings.SetData(GOODS, data, made[1], { Level = 6 }), "its data can change")
		test.Equal((Holdings.Find(GOODS, data, made[1]) :: any).Data, { Level = 6 }, "wherever it is")
		test.Equal(select(2, Holdings.SetData(GOODS, data, "x", nil)), "not found", "one that is not there")
		test.Equal(
			select(2, Holdings.SetData(GOODS, data, made[1], { print })),
			"bad data",
			"data that cannot be stored"
		)

		Holdings.Add(GOODS, data, "Wood", 5, "Bag")
		Holdings.Move(GOODS, data, "Wood", 2, "Bag", "Vault")
		test.True(data.Inventory.Bag.Stacks.Wood == 3 and data.Inventory.Vault.Stacks.Wood == 2, "a part moves")
		Holdings.Remove(GOODS, data, "Wood", 3, "Bag")
		test.Equal(data.Inventory.Bag.Stacks.Wood, nil, "an empty stack takes no room")
	end,

	["items: damage is found, and never written over"] = function(test: Cases.Test)
		const sound: { any } = {
			nil,
			{},
			{ Old = { Stacks = { Gone = 5 }, Items = { x = { Id = "Gone" } } } },
		}
		const broken: { any } = {
			"text",
			{ Bag = 5 },
			{ Bag = { Stacks = {} } },
			{ Bag = { Stacks = { Wood = -1 }, Items = {} } },
			{ Bag = { Stacks = { Wood = 1.5 }, Items = {} } },
			{ Bag = { Stacks = {}, Items = { x = 5 } } },
			{ Bag = { Stacks = {}, Items = { x = { Id = "Pet", Data = 5 } } } },
			{
				Bag = { Stacks = {}, Items = { x = { Id = "Pet" } } },
				Vault = { Stacks = {}, Items = { x = { Id = "Pet" } } },
			},
		}

		for index = 1, 3 do
			test.True(Holdings.Check(GOODS, { Inventory = sound[index] }), `sound {index}`)
		end

		for index, held in broken do
			const isSound, problem = Holdings.Check(GOODS, { Inventory = held })
			test.True(not isSound and problem, `broken {index}`)
		end

		for index = 1, 4 do
			const data: any = { Inventory = Twill.Serialize.Decode(Twill.Serialize.Encode(broken[index])) }
			test.Equal(select(2, Holdings.Add(GOODS, data, "Wood", 1, "Bag")), "damaged", `adding to {index}`)
			test.Equal(select(2, Holdings.Remove(GOODS, data, "Wood", 1, "Bag")), "damaged", `removing from {index}`)
			test.Equal(data.Inventory, broken[index], "it stays as it is")
			test.Equal(Holdings.Count(GOODS, data, "Wood"), 0, "and counts as nothing")
		end
	end,

	["days: a claim opens once a day, and a streak breaks when it should"] = function(test: Cases.Test)
		const hour = 5
		const start = Calendar.Start(100, hour)
		test.Equal(Calendar.Today(start, hour), 100, "a day begins at its hour")
		test.Equal(Calendar.Today(start - 1, hour), 99, "and not a second before")
		const keep: any = { Length = 3, Miss = "Keep", Grace = 0 }
		const reset: any = { Length = 3, Miss = "Reset", Grace = 1 }
		const cases: { { any } } = {
			{ keep, nil, { 1, 1, 1, false } },
			{ keep, { Last = 99, Streak = 2, Total = 2 }, { 3, 3, 3, false } },
			{ keep, { Last = 99, Streak = 3, Total = 3 }, { 1, 4, 4, false } },
			{ keep, { Last = 98, Streak = 2, Total = 2 }, { 3, 1, 3, true } },
			{ reset, { Last = 98, Streak = 1, Total = 5 }, { 2, 2, 6, false } },
			{ reset, { Last = 97, Streak = 2, Total = 5 }, { 1, 1, 6, true } },
		}

		for index, case in cases do
			const claim: any = Calendar.Claim(case[1], case[2], 100)
			test.Equal({ claim.Day, claim.Streak, claim.Total, claim.Broke } :: { any }, case[3], `case {index}`)
			const status = Calendar.Status(case[1], case[2], start, hour)
			test.True(status.Claimable and status.Day == claim.Day, `case {index} is what the status promised`)
		end

		const today: any = { Last = 100, Streak = 2, Total = 2 }
		test.Equal(Calendar.Claim(keep, today, 100), nil, "not twice")
		test.Equal(Calendar.Claim(keep, today, 99), nil, "nor with a clock that went back")
		const status = Calendar.Status(keep, today, start + 60, hour)
		test.True(not status.Claimable and status.Streak == 2 and status.Day == 3, "what comes next")
		test.Equal(status.NextAt, Calendar.Start(101, hour), "and when")
		test.Equal(status.BreaksAt, Calendar.Start(102, hour), "and until when")
		test.Equal(Calendar.Missed(keep, { Last = 95, Streak = 2, Total = 2 }, 100), 4, "the days that were missed")
		test.Equal(Calendar.Missed(keep, { Last = 99, Streak = 2, Total = 2 }, 100), nil, "none")
		test.Equal(Calendar.Missed(keep, nil, 100), nil, "nor without a streak")

		for _, saved in { nil, {}, { Seen = 5, Tracks = { Daily = today } } } :: { any } do
			test.True(Calendar.Check(saved), "sound")
		end

		for _, saved in
			{
				5,
				{ Seen = -1 },
				{ Tracks = 5 },
				{ Tracks = { Daily = 5 } },
				{ Tracks = { Daily = { Last = 1, Streak = 3, Total = 2 } } },
				{ Tracks = { Daily = { Last = 1.5, Streak = 1, Total = 2 } } },
				{ Tracks = { [""] = today } },
			} :: { any }
		do
			const isSound, problem = Calendar.Check(saved)
			test.True(not isSound and problem, "not sound")
		end
	end,

	["trades: an offer is read whole, or refused"] = function(test: Cases.Test)
		const kinds: any = { Coins = Ledger.Currency("Coins"), Ore = Ledger.Stack("Ore"), Pets = Ledger.Unique("Pets") }
		const function entry(kind: any, id: any, amount: any): any
			return { Kind = kind, Id = id, Amount = amount }
		end

		test.Equal(
			Ledger.Read({ entry("Coins", "", 5), entry("Ore", "Iron", 2), entry("Coins", "", 3) }, kinds, 3),
			{ entry("Coins", "", 8), entry("Ore", "Iron", 2) },
			"one entry for each thing"
		)
		test.Equal(Ledger.Read({}, kinds, 3), {}, "nothing is an offer")
		const wrong: { any } = {
			5,
			{ 5 },
			{ entry("Nothing", "", 1) },
			{ entry("Coins", "x", 1) },
			{ entry("Ore", "", 1) },
			{ entry("Ore", 5, 1) },
			{ entry("Coins", "", 0) },
			{ entry("Coins", "", 1.5) },
			{ entry("Coins", "", 0 / 0) },
			{ entry("Coins", "", -5) },
			{ entry("Pets", "a", 2) },
			{ entry("Pets", "a", 1), entry("Pets", "a", 1) },
			{ entry("Coins", "", LARGEST), entry("Coins", "", 1) },
		}

		for index, entries in wrong do
			test.Equal({ Ledger.Read(entries, kinds, 3) }, { nil, "bad offer" } :: { any }, `wrong {index}`)
		end

		test.Equal(
			select(2, Ledger.Read({ entry("Ore", "a", 1), entry("Ore", "b", 1) }, kinds, 1)),
			"offer too long",
			"too much"
		)
	end,

	["trades: both sides change, or neither"] = function(test: Cases.Test)
		const kinds: any = {
			Coins = Ledger.Currency("Coins"),
			Ore = Ledger.Stack("Ore"),
			Pets = Ledger.Unique("Pets"),
			Money = Balances.Kind(MONEY, "Gems"),
			Rep = Balances.Kind(MONEY, "Rep"),
			Goods = Holdings.Stacks(GOODS, "Bag"),
			Things = Holdings.Uniques(GOODS, "Bag"),
		}
		const function newSide(coins: number): any
			return {
				Coins = coins,
				Ore = { Iron = 3 },
				Pets = { [`pet{coins}`] = { Level = coins } },
				Wallet = { Gems = 95, Rep = 5 },
				Inventory = {
					Bag = {
						Stacks = { Wood = 5, Cup = 1 },
						Items = { [`sword{coins}`] = { Id = "Sword", Data = { Level = coins } } },
					},
				},
			}
		end

		const function trade(
			first: any,
			second: any,
			firstGives: any,
			secondGives: any,
			check: any?
		): (boolean, string?)
			return Ledger.Settle(first, second, function(one: any, other: any)
				Ledger.Exchange(one, other, firstGives, secondGives, kinds)
			end, check or function(): any
				return true
			end)
		end

		const function entry(kind: string, id: string, amount: number): any
			return { Kind = kind, Id = id, Amount = amount }
		end

		const first, second = newSide(1), newSide(2)
		const pet = first.Pets.pet1
		test.Equal({
			trade(first, second, { entry("Coins", "", 1), entry("Pets", "pet1", 1), entry("Things", "sword1", 1) }, {
				entry("Ore", "Iron", 3),
				entry("Things", "sword2", 1),
			}),
		}, { true }, "a trade of all sorts")
		test.True(first.Coins == 0 and second.Coins == 3, "coins")
		test.True(first.Ore.Iron == 6 and second.Ore.Iron == nil, "ore")
		test.True(first.Pets.pet1 == nil and second.Pets.pet1 == pet, "a pet, the same one")
		test.Equal(
			first.Inventory.Bag.Items,
			{ sword2 = { Id = "Sword", Data = { Level = 2 } } },
			"a sword for a sword"
		)
		test.Equal(
			second.Inventory.Bag.Items,
			{ sword1 = { Id = "Sword", Data = { Level = 1 } } },
			"though both are full"
		)

		const refusals: { { any } } = {
			{ { entry("Coins", "", 2) }, {}, "not enough" },
			{ { entry("Pets", "pet2", 1) }, {}, "not enough" },
			{ { entry("Money", "", 6) }, {}, "over limit" },
			{ { entry("Rep", "", 1) }, {}, "not enough" },
			{ { entry("Goods", "Cup", 1) }, {}, "not enough" },
			{ { entry("Things", "sword1", 1) }, {}, "full" },
		}

		for index, case in refusals do
			const one, other = newSide(1), newSide(2)
			const bag = one.Inventory.Bag
			test.Equal({ trade(one, other, case[1], case[2]) }, { false, case[3] } :: { any }, `refusal {index}`)
			test.Equal({ one, other }, { newSide(1), newSide(2) }, "nothing moved")
			test.True(one.Inventory.Bag == bag, "in the same tables")
		end

		const rich = newSide(3)
		rich.Inventory.Bag.Items = {}
		Holdings.Add(GOODS, rich, "Sword", 3, "Vault")
		test.Equal(
			{ trade(newSide(1), rich, { entry("Things", "sword1", 1) }, {}) },
			{ false, "over limit" } :: { any },
			"one more than a player may have"
		)

		const one, other = newSide(1), newSide(2)
		test.Equal({
			trade(one, other, { entry("Coins", "", 1) }, {}, function(data: any): (boolean, string?)
				return data.Coins > 0, "poor"
			end),
		}, { false, "poor" } :: { any }, "what the game refuses afterwards")
		test.Equal({ one, other }, { newSide(1), newSide(2) }, "moves nothing either")

		local runs = 0
		const ore = one.Ore
		const isMade, reason = Ledger.Settle(one, other, function(left: any, right: any)
			runs += 1
			left.Coins, right.Coins = 0, 3
			left.Ore.Iron = nil
			left.Ore = nil
			assert(runs == 1, "deliberate")
		end, function(): any
			return true
		end)
		test.True(not isMade and reason, "a change that fails only the second time")
		test.Equal({ one, other }, { newSide(1), newSide(2) }, "is taken back")
		test.True(one.Ore == ore, "into the same tables")

		const listed: any = {}

		for index = 1, 25 do
			Ledger.Note(listed, "TradeLog", index, 20)
		end

		test.True(#listed.TradeLog == 20 and listed.TradeLog[1] == 6, "a record keeps the newest ones")
	end,

	["trades: nobody agrees to what they did not see"] = function(test: Cases.Test)
		const session = Session.new("id", "a", "b", 3, 100)
		const offer = { { Kind = "Coins", Id = "", Amount = 5 } }
		test.Equal(session:SetOffer("a", offer, 101), nil, "an offer")
		test.Equal(session.Version, 1, "makes a new version")
		test.Equal(session:SetReady("b", true, 0, 101), "stale offer", "the old one cannot be liked")
		test.Equal(session:Confirm("a", 1, 110), "not ready", "nobody is ready")
		test.Equal(session:SetReady("a", true, 1, 102), nil, "one is")
		test.Equal(session:Confirm("a", 1, 110), "not ready", "which is not both")
		test.Equal(session:SetReady("b", true, 1, 103), nil, "both are")
		test.Equal(session:Confirm("a", 1, 105.9), "too soon", "a moment has to pass after that")
		test.Equal(session:Confirm("a", 0, 110), "stale offer", "for the newest version only")
		test.Equal(session:Confirm("a", 1, 106), nil, "one agrees")
		test.True(not session:IsAgreed(), "one is not enough")
		session:SetOffer("b", {}, 107)
		test.Equal(
			session:Show("a"),
			{ Entries = offer, Ready = false, Confirmed = false },
			"a change takes all of it back"
		)
		session:SetReady("a", true, 2, 108)
		session:SetReady("b", true, 2, 108)
		session:Confirm("a", 2, 111)
		session:SetReady("b", false, 0, 112)
		test.True(not session:Show("a").Confirmed and session:Show("a").Ready, "so does one who is not ready any more")
		session:SetReady("b", true, 2, 113)
		test.Equal(session:Confirm("a", 2, 115), "too soon", "and the moment begins again")
		session:Confirm("a", 2, 116)
		session:Confirm("b", 2, 116)
		test.True(session:IsAgreed(), "both agree")
		session:Lock()

		for _, reason in
			{ session:SetOffer("a", {}, 117), session:SetReady("a", false, 2, 117), session:Confirm("a", 2, 117) }
		do
			test.Equal(reason, "completing", "nothing counts any more")
		end

		const empty = Session.new("id", "a", "b", 0, 0)
		empty:SetReady("a", true, 0, 0)
		empty:SetReady("b", true, 0, 0)
		test.Equal(empty:Confirm("a", 0, 1), "bad offer", "nothing for nothing is no trade")
		test.True(empty:Other("a") == "b" and empty:Other("b") == "a", "each has the other one")
	end,
}
