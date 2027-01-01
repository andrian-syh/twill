-- // VARIABLES // --
-- | Modules | --
const Journal = require("@game/ServerScriptService/TwillTests/Journal")

-- | State Management | --
const Slow = Journal.Service("Slow", 30)

-- // FUNCTIONS // --
-- | Public | --
--[[
	Takes its time with a player, for as long as the journal says.

	@param player Player -- Who is in
	@yields
]]
function Slow.OnPlayerReady(player: Player)
	Journal.Note(`Slow.Ready {player.Name}`)

	while Journal.IsHeld do
		task.wait()
	end
end

-- // INITIALIZATION // --
return Slow
