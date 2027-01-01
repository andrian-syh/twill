--[[
	Platform - the calls to services of Roblox that a test place cannot answer.

	It can be changed on purpose, so that a spec puts its own answers in.
]]

-- // VARIABLES // --
-- | Services | --
const AnalyticsService = game:GetService("AnalyticsService")
const ConfigService = game:GetService("ConfigService")
const DataStoreService = game:GetService("DataStoreService")
const GroupService = game:GetService("GroupService")
const MarketplaceService = game:GetService("MarketplaceService")
const MemoryStoreService = game:GetService("MemoryStoreService")
const MessagingService = game:GetService("MessagingService")
const Players = game:GetService("Players")
const TeleportService = game:GetService("TeleportService")
const TextService = game:GetService("TextService")

-- | State Management | --
const Platform = {}

-- // FUNCTIONS // --
-- | Public | --
--[[
	Asks what a user is in a group.

	@param userId number -- The user
	@param groupId number -- The group
	@return any -- What Roblox answers
	@error Unreachable -- Raised when Roblox does not answer
	@yields
]]
function Platform.GetRolesInGroupAsync(userId: number, groupId: number): any
	return GroupService:GetRolesInGroupAsync(userId, groupId)
end

--[[
	Takes over the receipts of one developer product.

	@param productId number -- The product
	@param handler (receipt: any) -> Enum.ReceiptDecision -- Answers each receipt
	@return RBXScriptConnection -- Lets go of them
	@error Taken -- Raised when another script handles this product already
]]
function Platform.BindProduct(productId: number, handler: (receipt: any) -> Enum.ReceiptDecision): RBXScriptConnection
	return MarketplaceService:BindReceiptHandler(Enum.ReceiptType.DeveloperProduct, handler, { productId })
end

--[[
	Asks whether a user owns a pass.

	@param userId number -- The user
	@param passId number -- The pass
	@return boolean -- Whether they do
	@error Unreachable -- Raised when Roblox does not answer
	@yields
]]
function Platform.UserOwnsPassAsync(userId: number, passId: number): boolean
	return MarketplaceService:UserOwnsGamePassAsync(userId, passId)
end

--[[
	Has a text filtered.

	@param text string -- The text
	@param fromUserId number -- Who wrote it
	@param toUserId number? -- Who reads it, or nothing for everybody
	@return string -- What may be shown
	@error Unreachable -- Raised when Roblox does not answer
	@yields
]]
function Platform.FilterTextAsync(text: string, fromUserId: number, toUserId: number?): string
	const result = TextService:FilterStringAsync(text, fromUserId, Enum.TextFilterContext.PublicChat)

	return if toUserId
		then result:GetNonChatStringForUserAsync(toUserId)
		else result:GetNonChatStringForBroadcastAsync()
end

--[[
	Sends a message to the servers of the game.

	@param topic string -- The topic
	@param message any -- The message
	@error Unreachable -- Raised when Roblox does not answer
	@yields
]]
function Platform.PublishAsync(topic: string, message: any)
	MessagingService:PublishAsync(topic, message)
end

--[[
	Listens to a topic.

	@param topic string -- The topic
	@param callback (packet: any) -> () -- Receives each message
	@return RBXScriptConnection -- Stops the listening
	@error Unreachable -- Raised when Roblox does not answer
	@yields
]]
function Platform.SubscribeAsync(topic: string, callback: (packet: any) -> ()): RBXScriptConnection
	return MessagingService:SubscribeAsync(topic, callback)
end

--[[
	Opens a map in the memory of the game.

	@param name string -- Its name
	@return any -- The map
]]
function Platform.OpenMap(name: string): any
	return MemoryStoreService:GetHashMap(name)
end

--[[
	Asks for the configs of the experience.

	@param player Player? -- Whose, or nothing for everybody's
	@return any -- The snapshot
	@error Unreachable -- Raised when Roblox does not answer
	@yields
]]
function Platform.GetConfigAsync(player: Player?): any
	return if player then ConfigService:GetConfigForPlayerAsync(player) else ConfigService:GetConfigAsync()
end

--[[
	Opens a store that is sorted by its values.

	@param name string -- Its name
	@return any -- The store
]]
function Platform.OpenBoard(name: string): any
	return DataStoreService:GetOrderedDataStore(name)
end

--[[
	Returns how many writes to sorted stores are allowed now.

	@return number -- How many
]]
function Platform.BoardBudget(): number
	return DataStoreService:GetRequestBudgetForRequestType(Enum.DataStoreRequestType.SetIncrementSortedAsync)
end

--[[
	Sends players to a place.

	@param placeId number -- The place
	@param players { Player } -- Who
	@param options any -- Which server, and what they carry
	@error Unreachable -- Raised when Roblox does not answer
	@yields
]]
function Platform.TeleportAsync(placeId: number, players: { Player }, options: any)
	TeleportService:TeleportAsync(placeId, players, options)
end

--[[
	Makes the options of a teleport.

	@return any -- The options, still empty
]]
function Platform.NewTeleportOptions(): any
	return Instance.new("TeleportOptions")
end

--[[
	Hears of every teleport that fails after it began.

	@param callback (...any) -> () -- Receives the player, the result, why, the place, and the options
]]
function Platform.OnTeleportFailed(callback: (...any) -> ())
	TeleportService.TeleportInitFailed:Connect(callback :: any)
end

--[[
	Returns what a player carried here. It passed through their client, so it can say anything.

	@param player Player -- The player
	@return any -- What they carried
]]
function Platform.GetTeleportData(player: Player): any
	return player:GetJoinData().TeleportData
end

--[[
	Asks for the name of a user.

	@param userId number -- The user
	@return string -- Their name
	@error Unreachable -- Raised when Roblox does not answer
	@yields
]]
function Platform.GetNameAsync(userId: number): string
	return Players:GetNameFromUserIdAsync(userId)
end

--[[
	Bans users.

	@param config any -- Who, for how long, and why, as Players:BanAsync takes it
	@error Refused -- Raised when Roblox does not do it
	@yields
]]
function Platform.BanAsync(config: any)
	Players:BanAsync(config)
end

--[[
	Takes a ban back.

	@param config any -- Whose, as Players:UnbanAsync takes it
	@error Refused -- Raised when Roblox does not do it
	@yields
]]
function Platform.UnbanAsync(config: any)
	Players:UnbanAsync(config)
end

--[[
	Removes a player from this server.

	@param player Player -- The player
	@param reason string -- What they read
]]
function Platform.Kick(player: Player, reason: string)
	player:Kick(reason)
end

--[[
	Reports to the economy dashboard. It is for the dashboard only, so a failure is left alone.

	@param player Player -- Who earned or spent
	@param isEarned boolean -- Whether they earned
	@param currency string -- What
	@param amount number -- How much
	@param balance number -- What they have after it
	@param reason string -- What for
]]
function Platform.LogEconomy(
	player: Player,
	isEarned: boolean,
	currency: string,
	amount: number,
	balance: number,
	reason: string
)
	const flow = if isEarned then Enum.AnalyticsEconomyFlowType.Source else Enum.AnalyticsEconomyFlowType.Sink
	pcall(function()
		AnalyticsService:LogEconomyEvent(player, flow, currency, amount, balance, reason)
	end)
end

-- // INITIALIZATION // --
return Platform
