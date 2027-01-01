--[[
	Monetization (Twill.Monetization) - pays out what a player bought, once.

		Monetization.HandleProduct(1234567, function(player, data)
			data.Coins += 1000
		end)

	- Gives the reward of a developer product and writes down its receipt in one change.
	- Tells Roblox that a receipt is done only when both are saved.
	- Leaves the receipts of every other product to whoever handles them.
	- Tells who owns a pass, and does not forget it when Roblox stops answering.

	It needs Twill.Data. Roblox delivers a receipt again until it is told that it is done,
	so whatever goes wrong here leaves the receipt open.
]]

-- // VARIABLES // --
-- | Services | --
const Players = game:GetService("Players")

-- | Modules | --
const Data = require("./Data")
const Platform = require("./Platform")
const Shared: any = require("./Link")

const Log = Shared.Log
const Scope = Shared.Scope

-- | Configuration | --
const RECORD = "__twillPurchases"
const MOST_RECORDED = 50
const SAVE_SECONDS = 30
const LOAD_SECONDS = 180
const LOAD_POLL = 0.25

-- | Types | --
export type Grant = (player: Player, data: any, receipt: any) -> ()

export type Monetization = {
	HandleProduct: (productId: number, grant: Grant) -> (),
	ProcessAsync: (receipt: any) -> Enum.ProductPurchaseDecision,
	OwnsPassAsync: (player: Player, passId: number) -> boolean,
	ForgetPasses: (player: Player, passId: number?) -> (),
}

type Visit = {
	Passes: { [number]: boolean },
	Unsaved: { [string]: boolean },
}

-- | State Management | --
const Monetization = {}
const logger = Log.new("Twill.Monetization")

const grants: { [number]: Grant } = {}
const visits: { [Player]: Visit } = {}

-- // FUNCTIONS // --
-- | Private | --
--[[
	Refuses anything but a player and the id of something that is sold.

	@param player any -- What was given as the player
	@param passId any -- What was given as the pass
	@param from string -- The function that was called
	@error Bad arguments -- Raised when one is wrong
]]
const function expectPass(player: any, passId: any, from: string)
	if typeof(player) ~= "Instance" or not (player :: Instance):IsA("Player") then
		error(`Monetization.{from} expects a player`, 3)
	elseif type(passId) ~= "number" or passId % 1 ~= 0 or passId <= 0 then
		error(`Monetization.{from} expects the id of a pass`, 3)
	end
end

--[[
	Returns what is remembered about a player until they leave.

	@param player Player -- The player
	@return Visit -- What is remembered
]]
const function visitOf(player: Player): Visit
	const known = visits[player]

	if known then
		return known
	end

	const made: Visit = { Passes = {}, Unsaved = {} }
	visits[player] = made
	Scope.Player(player):Add(function()
		visits[player] = nil
	end)

	return made
end

-- [ Receipts ] --
--[[
	Returns the receipts that some data says are paid, the oldest first.

	@param data { [string]: any } -- The data
	@return { string } -- Their ids, in a list of its own
]]
const function recordedIn(data: { [string]: any }): { string }
	const ids: { string } = {}

	for _, id in if type(data[RECORD]) == "table" then data[RECORD] else {} do
		if type(id) == "string" then
			table.insert(ids, id)
		end
	end

	return ids
end

--[[
	Waits for the data of a player, because a receipt can arrive before it.

	@param player Player -- The player
	@return any -- Their data, or nothing when they left or it takes too long
	@yields
]]
const function awaitData(player: Player): any
	const deadline = os.clock() + LOAD_SECONDS

	while not Data.Get(player) and player.Parent == Players and os.clock() < deadline do
		task.wait(LOAD_POLL)
	end

	return Data.Get(player)
end

--[[
	Writes down a receipt, and drops the oldest ones above the limit. One that Roblox
	still waits for is never dropped, or it would be paid again.

	@param data { [string]: any } -- The data
	@param purchaseId string -- The receipt
	@param unsaved { [string]: boolean } -- The receipts that are paid and not saved
]]
const function record(data: { [string]: any }, purchaseId: string, unsaved: { [string]: boolean })
	const ids = recordedIn(data)
	const kept: { string } = {}
	local spare = #ids + 1 - MOST_RECORDED

	for _, id in ids do
		if spare > 0 and not unsaved[id] then
			spare -= 1
		else
			table.insert(kept, id)
		end
	end

	table.insert(kept, purchaseId)
	data[RECORD] = kept
end

--[[
	Pays out a receipt unless that was done, and saves it.

	@param receipt any -- The receipt
	@return boolean -- Whether the reward is saved
	@yields
]]
const function settleAsync(receipt: any): boolean
	const productId, purchaseId = receipt.ProductId, receipt.PurchaseId

	if type(receipt.PlayerId) ~= "number" or type(purchaseId) ~= "string" or purchaseId == "" then
		logger:Error(`a receipt of the product {tostring(productId)} names no buyer or no purchase, and stays open`)
		return false
	end

	const grant = grants[productId]
	const player = Players:GetPlayerByUserId(receipt.PlayerId)

	if not grant then
		logger:Warn(`nothing handles the product {tostring(productId)}, so its receipt stays open`)
		return false
	elseif not player then
		return false
	end

	const data = awaitData(player)

	if not data then
		logger:Warn(`{player.Name} has no data, so their purchase {purchaseId} stays open`)
		return false
	end

	const unsaved = visitOf(player).Unsaved

	if not table.find(recordedIn(data), purchaseId) then
		const isKept, reason = Data.Transact(player, function(live: any)
			grant(player, live, receipt)
			record(live, purchaseId, unsaved)
		end)

		if not isKept then
			logger:Error(`the product {productId} was not given to {player.Name}, so its receipt stays open: {reason}`)
			return false
		end

		unsaved[purchaseId] = true
	end

	const isSaved = Data.SaveAsync(player, function(saved: { [string]: any }): boolean
		return table.find(recordedIn(saved), purchaseId) ~= nil
	end, SAVE_SECONDS)

	if not isSaved then
		logger:Warn(`the purchase {purchaseId} of {player.Name} is not saved yet, so its receipt stays open`)
		return false
	end

	unsaved[purchaseId] = nil
	logger:Info(`{player.Name} has the product {productId}`)

	return true
end

-- | Public | --
-- [ Products ] --
--[[
	Says what a developer product gives. The function writes into the data of the player
	and has to return at once. When it raises, waits, or leaves data that Validate
	refuses, nothing of it stays, and the receipt is open for the next delivery.

	Call it while the server starts, because an open receipt comes as soon as its buyer joins.

	@param productId number -- The product
	@param grant Grant -- Receives the player, their data, and the receipt
	@error Bad arguments -- Raised when an argument cannot be used, and when the product is handled already
]]
function Monetization.HandleProduct(productId: number, grant: Grant)
	assert(
		type(productId) == "number" and productId % 1 == 0 and productId > 0,
		"Monetization.HandleProduct expects the id of a product"
	)
	assert(type(grant) == "function", "Monetization.HandleProduct expects a function")
	assert(not grants[productId], `the product {productId} has a handler already`)

	Platform.BindProduct(productId, function(receipt: any): Enum.ReceiptDecision
		return if settleAsync(receipt) then Enum.ReceiptDecision.Processed else Enum.ReceiptDecision.NotProcessedYet
	end)
	grants[productId] = grant
end

--[[
	Answers a receipt by hand, for a game that has a ProcessReceipt of its own. The
	receipts of a handled product come here without it.

	@param receipt any -- The receipt, as Roblox delivers it
	@return Enum.ProductPurchaseDecision -- PurchaseGranted once the reward is saved, or NotProcessedYet
	@error Bad receipt -- Raised when it is no table
	@yields
]]
function Monetization.ProcessAsync(receipt: any): Enum.ProductPurchaseDecision
	assert(type(receipt) == "table", "Monetization.ProcessAsync expects a receipt")

	return if settleAsync(receipt)
		then Enum.ProductPurchaseDecision.PurchaseGranted
		else Enum.ProductPurchaseDecision.NotProcessedYet
end

-- [ Passes ] --
--[[
	Tells whether a player owns a pass. A yes is remembered until they leave. A no is
	not, so a pass that they buy while they play counts the next time.

	@param player Player -- The player
	@param passId number -- The pass
	@return boolean -- Whether they own it, and no when Roblox does not say
	@error Bad arguments -- Raised when an argument cannot be used
	@yields
]]
function Monetization.OwnsPassAsync(player: Player, passId: number): boolean
	expectPass(player, passId, "OwnsPassAsync")
	const passes = visitOf(player).Passes

	if passes[passId] then
		return true
	end

	const succeeded, answer = pcall(Platform.UserOwnsPassAsync, player.UserId, passId)

	if not succeeded then
		logger:Warn(`Roblox did not say whether {player.Name} owns the pass {passId}: {tostring(answer)}`)
	elseif answer == true then
		passes[passId] = true
	end

	return succeeded and answer == true
end

--[[
	Forgets which passes a player owns, so that Roblox is asked again.

	@param player Player -- The player
	@param passId number? -- One pass, or nothing for all of them
	@error Bad arguments -- Raised when an argument cannot be used
]]
function Monetization.ForgetPasses(player: Player, passId: number?)
	expectPass(player, if passId == nil then 1 else passId, "ForgetPasses")
	const visit = visits[player]

	if visit then
		const left = if passId then table.clone(visit.Passes) else {}
		left[passId or 0] = nil :: any
		visit.Passes = left
	end
end

-- // INITIALIZATION // --
return (table.freeze(Monetization) :: any) :: Monetization
