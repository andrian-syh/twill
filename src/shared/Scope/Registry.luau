--[[
	Registry (internal to Twill.Scope) - the open bags, and the ways to close them.

	Lifecycle needs to close a player's bag after its last hook, and a game must
	never close one that others still use. So closing lives here, out of the
	public module.
]]

-- // VARIABLES // --
-- | Modules | --
const Bag = require("../Bag")

-- | Types | --
export type Bags = { [Instance]: Bag.Bag }

-- | State Management | --
const Registry = {
	Players = {} :: Bags,
	Characters = {} :: Bags,
	Lives = {} :: Bags,
	Leaving = {} :: { [Instance]: boolean },
	ClosesPlayers = true,
}

-- // FUNCTIONS // --
-- | Public | --
--[[
	Closes the bag of one owner now. Does nothing when there is none.

	@param bags Bags -- The kind of bag
	@param owner Instance -- Whose bag
]]
function Registry.Close(bags: Bags, owner: Instance)
	const bag = bags[owner]

	if not bag then
		return
	end

	bags[owner] = nil
	bag:Destroy()
end

--[[
	Closes the bag of a player who leaves. A bag that is asked for while this one
	closes is not kept, because nobody would close it.

	@param player Player -- Who leaves
]]
function Registry.Leave(player: Player)
	Registry.Leaving[player] = true
	Registry.Close(Registry.Players, player)

	task.defer(function()
		Registry.Leaving[player] = nil
	end)
end

-- // INITIALIZATION // --
return Registry
