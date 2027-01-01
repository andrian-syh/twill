--[[
	Ranks - decides the rank of a player, and writes it where both sides read it.
]]

-- // VARIABLES // --
-- | Services | --
const Players = game:GetService("Players")

-- | Modules | --
const Shared: any = require("../Link")

const Log = Shared.Log

-- | Configuration | --
const ATTRIBUTE = "TwillRank"

-- | Types | --
export type Rules = {
	Default: number,
	Users: { [number]: number },
	Resolve: ((player: Player) -> number?)?,
}

-- | State Management | --
const Ranks = {}
const logger = Log.new("Twill.Authorization")

const deciding: { [Player]: boolean } = {}

-- // FUNCTIONS // --
-- | Public | --
--[[
	Tells whether a value can be a rank.

	@param value any -- The value
	@return boolean -- True for a finite number
]]
function Ranks.Is(value: any): boolean
	return type(value) == "number" and math.isfinite(value)
end

--[[
	Gives a player a rank, which stands above whatever is still being decided.

	@param player Player -- The player
	@param rank number -- The rank
]]
function Ranks.Set(player: Player, rank: number)
	deciding[player] = nil
	player:SetAttribute(ATTRIBUTE, rank)
end

--[[
	Decides the rank of a player who came in, unless they were given one already.

	@param player Player -- The player
	@param rules Rules -- Who holds which rank
	@yields
]]
function Ranks.Decide(player: Player, rules: Rules)
	if Ranks.Is(player:GetAttribute(ATTRIBUTE)) then
		return
	end

	player:SetAttribute(ATTRIBUTE, rules.Users[player.UserId] or rules.Default)

	if not rules.Resolve then
		return
	end

	deciding[player] = true
	const succeeded, rank: any = pcall(rules.Resolve, player)
	const isWanted = deciding[player] and player.Parent == Players
	deciding[player] = nil

	if not succeeded then
		logger:Error(`Resolve failed for {player.Name}, who keeps their rank: {tostring(rank)}`)
	elseif not isWanted or rank == nil then
		return
	elseif Ranks.Is(rank) then
		player:SetAttribute(ATTRIBUTE, rank)
	else
		logger:Warn(`Resolve gave {player.Name} {tostring(rank)}, which is no rank, so they keep theirs`)
	end
end

-- // INITIALIZATION // --
return table.freeze(Ranks)
