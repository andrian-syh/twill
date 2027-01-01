--[[
	Kits (Twill.Kits on a client) - shows what the kits on the server keep for this player.

	Each kit loads the first time it is named. Only the server changes anything.
]]

-- // VARIABLES // --
-- | Configuration | --
const NAMES = table.freeze({ Inventory = true, Reward = true, Trade = true, Wallet = true }) :: { [any]: boolean }

-- | Types | --
export type Kits = {
	Inventory: typeof(require("@self/Inventory")),
	Reward: typeof(require("@self/Reward")),
	Trade: typeof(require("@self/Trade")),
	Wallet: typeof(require("@self/Wallet")),
}

-- // FUNCTIONS // --
-- | Private | --
--[[
	Loads a kit by name.

	@param name any -- The name
	@return any -- The kit
	@error Unknown -- Raised when there is no such kit
]]
const function resolve(_: any, name: any): any
	if not NAMES[name] then
		error(`[Twill] there is no kit '{tostring(name)}'`, 2)
	end

	return (require :: any)(script:FindFirstChild(name))
end

-- // INITIALIZATION // --
return (table.freeze(setmetatable({}, { __index = resolve })) :: any) :: Kits
