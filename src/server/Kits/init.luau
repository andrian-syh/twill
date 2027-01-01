--[[
	Kits (Twill.Kits on the server) - systems that many games have: money, items, rewards, and trades.

		const Wallet = Twill.Kits.Wallet

	- Loads each kit the first time it is named.
	- Keeps everything in the data of a player, so that Data loads and saves it.
	- Leaves to the game who may do what. Only Trade has remotes of its own.

	Configure a kit once, after Data.Configure. A change answers with false and a fixed
	reason when it cannot be made, and has then changed nothing.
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
