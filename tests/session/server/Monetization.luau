-- // VARIABLES // --
-- | Services | --
const MarketplaceService = game:GetService("MarketplaceService")
const Players = game:GetService("Players")
const Workspace = game:GetService("Workspace")

-- | Modules | --
const Cases = require("@game/ReplicatedStorage/TwillTests/Cases")
const Mock = require("@game/ServerScriptService/Twill/Store/Mock")
const Platform = require("@game/ServerScriptService/Twill/Platform")
const Twill = require("@game/ServerScriptService/Twill")

const Data = Twill.Data
const Monetization = Twill.Monetization

-- | Configuration | --
const COINS = 101
const RAISES = 102
const WAITS = 103
const INVALID = 104
const RECORD = "__twillPurchases"
const PAID = Enum.ProductPurchaseDecision.PurchaseGranted
const OPEN = Enum.ProductPurchaseDecision.NotProcessedYet
const PATIENT = 20

-- | State Management | --
const bound: { [number]: (receipt: any) -> any } = {}
local lastPurchase = 0

-- // FUNCTIONS // --
--[[
	Makes a receipt that nobody has seen.

	@param player Player -- The buyer
	@param productId number -- What they bought
	@return any -- The receipt
]]
const function newReceipt(player: Player, productId: number): any
	lastPurchase += 1

	return { PlayerId = player.UserId, ProductId = productId, PurchaseId = `purchase {lastPurchase}` }
end

--[[
	Returns the first player with no coins and no purchases.

	@param test Cases.Test -- The case
	@return Player -- The player
	@return any -- Their data
	@yields
]]
const function begin(test: Cases.Test): (Player, any)
	const player = Players:GetPlayers()[1]

	if not Data.Get(player) then
		Data.Gate(player, function() end)
	end

	const data = Data.Get(player)
	data.Coins = 0
	data[RECORD] = nil
	test.Finally(function()
		Mock.Steady()
		data[RECORD] = nil
	end)

	return player, data
end

--[[
	Answers who owns a pass until the case ends.

	@param test Cases.Test -- The case
	@param answer (userId: number, passId: number) -> any -- What Roblox says
]]
const function answerWith(test: Cases.Test, answer: (userId: number, passId: number) -> any)
	const before = Platform.UserOwnsPassAsync
	Platform.UserOwnsPassAsync = answer
	test.Finally(function()
		Platform.UserOwnsPassAsync = before
	end)
end

-- // INITIALIZATION // --
const bind = Platform.BindProduct
Platform.BindProduct = function(productId: number, handler: (receipt: any) -> any): any
	bound[productId] = handler
	return nil
end
Monetization.HandleProduct(COINS, function(player: Player, data: any, receipt: any)
	assert(player.UserId == receipt.PlayerId, "the buyer")
	data.Coins += 10
end)
Monetization.HandleProduct(RAISES, function(_, data: any)
	data.Coins += 10
	error("deliberate", 0)
end)
Monetization.HandleProduct(WAITS, function(_, data: any)
	data.Coins += 10
	task.wait()
end)
Monetization.HandleProduct(INVALID, function(_, data: any)
	data.Coins = -1
end)
Platform.BindProduct = bind

return {
	["a receipt is paid once, however often it comes"] = function(test: Cases.Test)
		const player, data = begin(test)
		const receipt = newReceipt(player, COINS)
		test.Equal(bound[COINS](receipt), Enum.ReceiptDecision.Processed, "it is done")
		test.Equal(data.Coins, 10, "the reward is here")
		const saved: any = Mock.new("TwillSpecPlayers"):GetAsync(tostring(player.UserId))
		test.True(saved.Data.Coins == 10 and saved.Data[RECORD][1] == receipt.PurchaseId, "saved with its receipt")
		test.Equal(Monetization.ProcessAsync(receipt), PAID, "it comes again")
		test.True(data.Coins == 10 and #data[RECORD] == 1, "and pays nothing")

		const twice = newReceipt(player, COINS)
		const answers: { any } = {}

		for _ = 1, 2 do
			task.spawn(function()
				table.insert(answers, Monetization.ProcessAsync(twice))
			end)
		end

		test.Eventually(function()
			return #answers == 2
		end, "both deliveries are answered", PATIENT)
		test.Equal(answers, { PAID, PAID }, "with yes")
		test.Equal(data.Coins, 20, "and paid once")
	end,

	["a reward that fails leaves nothing, and the receipt open"] = function(test: Cases.Test)
		const player, data = begin(test)

		for _, productId in { RAISES, WAITS, INVALID } do
			test.Equal(Monetization.ProcessAsync(newReceipt(player, productId)), OPEN, `product {productId}`)
			test.True(data.Coins == 0 and data[RECORD] == nil, "nothing stays")
		end

		test.Equal(bound[RAISES](newReceipt(player, RAISES)), Enum.ReceiptDecision.NotProcessedYet, "Roblox hears it")
	end,

	["a receipt that cannot be paid stays open"] = function(test: Cases.Test)
		const player, data = begin(test)
		test.Equal(Monetization.ProcessAsync(newReceipt(player, 999)), OPEN, "a product nobody handles")
		const away = newReceipt(player, COINS)
		away.PlayerId = 987654321
		test.Equal(Monetization.ProcessAsync(away), OPEN, "a buyer who is not here")

		for field, value in { PurchaseId = 5, PlayerId = "1" } :: { [string]: any } do
			const broken = newReceipt(player, COINS)
			broken[field] = value
			test.Equal(Monetization.ProcessAsync(broken), OPEN, `a wrong {field}`)
			broken[field] = nil
			test.Equal(Monetization.ProcessAsync(broken), OPEN, `no {field}`)
		end

		const unnamed = newReceipt(player, COINS)
		unnamed.PurchaseId = ""
		test.Equal(Monetization.ProcessAsync(unnamed), OPEN, "a purchase without a name")
		test.Equal(data.Coins, 0, "none of them pays")
		test.Raises(function()
			Monetization.ProcessAsync(nil)
		end, "Monetization.ProcessAsync expects a receipt")
	end,

	["a receipt that is paid and not saved stays open, and is not paid again"] = function(test: Cases.Test)
		const player, data = begin(test)
		const receipt = newReceipt(player, COINS)
		Mock.Fail(4)
		test.Equal(Monetization.ProcessAsync(receipt), OPEN, "storage fails")
		test.Equal(data.Coins, 10, "the reward is here all the same")
		Mock.Steady()
		test.Equal(Monetization.ProcessAsync(receipt), PAID, "the next delivery finds it")
		test.Equal(data.Coins, 10, "and saves it without another reward")
	end,

	["a receipt that was not saved with the reward is not called done"] = function(test: Cases.Test)
		const player, data = begin(test)
		local answer: any = nil
		task.spawn(function()
			answer = Monetization.ProcessAsync(newReceipt(player, COINS))
		end)
		test.True(data[RECORD], "it is written down at once")
		data[RECORD] = nil
		test.Eventually(function()
			return answer
		end, "it is saved", PATIENT)
		test.Equal(answer, OPEN, "but without the receipt, which a game took away")
	end,

	["only so many receipts are kept, and none that is still open is dropped"] = function(test: Cases.Test)
		const player, data = begin(test)
		const open = newReceipt(player, COINS)
		Mock.Fail(4)
		test.Equal(Monetization.ProcessAsync(open), OPEN, "one is not saved")
		Mock.Steady()
		const others: { string } = {}

		for index = 1, 60 do
			others[index] = `old {index}`
		end

		table.move(others, 1, 60, 2, data[RECORD])
		test.Equal(Monetization.ProcessAsync(newReceipt(player, COINS)), PAID, "one more")
		const kept = data[RECORD]
		test.Equal(#kept, 50, "the limit")
		test.Equal(kept[1], open.PurchaseId, "the open one stays")
		test.Equal(kept[2], "old 13", "the oldest of the others go")
		test.Equal(Monetization.ProcessAsync(open), PAID, "it is answered")
		test.Equal(data.Coins, 20, "without another reward")

		for index = 1, 50 do
			data[RECORD][index] = data[RECORD][index] or `more {index}`
		end

		Monetization.ProcessAsync(newReceipt(player, COINS))
		test.True(not table.find(data[RECORD], open.PurchaseId), "then it may go too")
	end,

	["a damaged record holds up no purchase"] = function(test: Cases.Test)
		const player, data = begin(test)

		for _, broken in { "text", { Name = "a" }, { 5, "known" } } :: { any } do
			data[RECORD] = broken
			const receipt = newReceipt(player, COINS)
			test.Equal(Monetization.ProcessAsync(receipt), PAID, "it is paid")
			test.True(table.find(data[RECORD], receipt.PurchaseId), "and written down")
		end

		test.Equal(#data[RECORD], 2, "what can be read stays")
	end,

	["a receipt that comes before the data waits for it"] = function(test: Cases.Test)
		const player = begin(test)
		Twill.Scope.Player(player):Clean()
		test.Equal(Data.Get(player), nil, "there is no data")
		local answer: any = nil
		task.spawn(function()
			answer = Monetization.ProcessAsync(newReceipt(player, COINS))
		end)
		task.wait(0.5)
		test.Equal(answer, nil, "it waits")
		Data.Gate(player, function() end)
		test.Eventually(function()
			return answer
		end, "it goes on", PATIENT)
		test.True(answer == PAID and Data.Get(player).Coins == 10, "and is paid")
		Data.Get(player)[RECORD] = nil
	end,

	["Roblox takes the handler of a product, and only of that one"] = function(test: Cases.Test)
		const mine = 900000001
		Monetization.HandleProduct(mine, function() end)
		test.Raises(function()
			Monetization.HandleProduct(mine, function() end)
		end, "has a handler already")
		const others = 900000002
		const connection = MarketplaceService:BindReceiptHandler(Enum.ReceiptType.DeveloperProduct, function(): any
			return Enum.ReceiptDecision.NotProcessedYet
		end, { others })
		test.Finally(function()
			connection:Disconnect()
		end)
		test.True(
			not pcall(Monetization.HandleProduct, others, function() end),
			"a product that another script handles is refused"
		)
		connection:Disconnect()
		Monetization.HandleProduct(others, function() end)
		test.True(true, "and can be handled when it is free")
	end,

	["a pass counts from when it is bought, and stays when Roblox is silent"] = function(test: Cases.Test)
		const player = Players:GetPlayers()[1]
		test.Finally(function()
			Monetization.ForgetPasses(player)
		end)
		local owns: any = false
		local asked = 0
		answerWith(test, function(userId: number, passId: number): any
			asked += 1
			test.True(userId == player.UserId and (passId == 7 or passId == 8), "who and what is asked about")
			task.wait()
			return if owns == nil then error("deliberate", 0) else owns
		end)

		test.Equal(Monetization.OwnsPassAsync(player, 7), false, "not yet")
		owns = nil
		test.Equal(Monetization.OwnsPassAsync(player, 7), false, "silence is a no")
		owns = "yes"
		test.Equal(Monetization.OwnsPassAsync(player, 7), false, "so is nonsense")
		owns = true
		test.Equal(Monetization.OwnsPassAsync(player, 7), true, "a pass bought meanwhile counts")
		test.Equal(Monetization.OwnsPassAsync(player, 8), true, "another one")
		owns = nil
		asked = 0
		test.True(Monetization.OwnsPassAsync(player, 7) and asked == 0, "a yes is remembered")
		Monetization.ForgetPasses(player, 7)
		test.True(
			not Monetization.OwnsPassAsync(player, 7) and Monetization.OwnsPassAsync(player, 8),
			"one is forgotten"
		)
		Monetization.ForgetPasses(player)
		test.True(not Monetization.OwnsPassAsync(player, 8), "all are")

		owns = true
		local late: any = nil
		task.spawn(function()
			late = Monetization.OwnsPassAsync(player, 7)
		end)
		Monetization.ForgetPasses(player, 7)
		test.Eventually(function()
			return late
		end, "an answer from before")
		owns = false
		test.Equal(Monetization.OwnsPassAsync(player, 7), false, "is not remembered")
	end,

	["wrong arguments are refused by name"] = function(test: Cases.Test)
		const all: any = Monetization
		const player = Players:GetPlayers()[1]

		for _, id in { "5", 0, -1, 1.5, 0 / 0 } :: { any } do
			test.Raises(function()
				all.HandleProduct(id, function() end)
			end, "Monetization.HandleProduct expects the id")
			test.Raises(function()
				all.OwnsPassAsync(player, id)
			end, "Monetization.OwnsPassAsync expects the id")
			test.Raises(function()
				all.ForgetPasses(player, id)
			end, "Monetization.ForgetPasses expects the id")
		end

		test.Raises(function()
			all.HandleProduct(5, "grant")
		end, "Monetization.HandleProduct expects a function")

		for _, name in { "OwnsPassAsync", "ForgetPasses" } do
			test.Raises(function()
				all[name](Workspace, 5)
			end, `Monetization.{name} expects a player`)
		end
	end,
}
