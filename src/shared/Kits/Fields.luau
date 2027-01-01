--[[
	Fields - where the kits keep what they save in the data of a player, and what they publish.

	Saves of games hold these names, so they never change.
]]

-- // INITIALIZATION // --
return table.freeze({
	Key = "Data",
	Inventory = "Inventory",
	Reward = "Reward",
	RewardRules = "TwillReward",
	Wallet = "Wallet",
})
