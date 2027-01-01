--[[
	Authorization (Twill.Authorization) - what a player may do, as a number.

		if Authorization.AtLeast(player, Ranks.Moderator) then
			openThePanel(player)
		end

	- Reads the rank of a player on either side, and tells when it changes.

	A higher number may do more, and the game names the numbers. The server decides them.
	On a client a rank is only good for what it shows, because every action is checked
	again on the server.
]]

-- // VARIABLES // --
-- | Configuration | --
const ATTRIBUTE = "TwillRank"
const LOWEST = 0

-- | State Management | --
const Authorization = {}

-- // FUNCTIONS // --
-- | Private | --
--[[
	Refuses anything but a player.

	@param player any -- What was given
	@param from string -- The function that was called
	@error Bad player -- Raised when it is no player
]]
const function expectPlayer(player: any, from: string)
	if typeof(player) ~= "Instance" or not (player :: Instance):IsA("Player") then
		error(`Authorization.{from} expects a player`, 3)
	end
end

-- | Public | --
--[[
	Returns the rank of a player. One that nobody has decided reads as 0.

	@param player Player -- The player
	@return number -- Their rank
	@error Bad player -- Raised when it is no player
]]
function Authorization.GetRank(player: Player): number
	expectPlayer(player, "GetRank")
	const rank = player:GetAttribute(ATTRIBUTE)

	return if type(rank) == "number" and math.isfinite(rank) then rank else LOWEST
end

--[[
	Tells whether a player has at least a rank.

	@param player Player -- The player
	@param rank number -- The lowest rank that passes
	@return boolean -- Whether they reach it
	@error Bad arguments -- Raised when it is no player, or no number
]]
function Authorization.AtLeast(player: Player, rank: number): boolean
	expectPlayer(player, "AtLeast")
	assert(type(rank) == "number" and rank == rank, "Authorization.AtLeast expects a number as the rank")

	return Authorization.GetRank(player) >= rank
end

--[[
	Returns the signal that fires whenever the rank of a player changes. It does not
	fire for the rank they have already.

	@param player Player -- The player
	@return RBXScriptSignal -- Fires with nothing
	@error Bad player -- Raised when it is no player
]]
function Authorization.OnChanged(player: Player): RBXScriptSignal
	expectPlayer(player, "OnChanged")

	return player:GetAttributeChangedSignal(ATTRIBUTE)
end

-- // INITIALIZATION // --
return table.freeze(Authorization)
