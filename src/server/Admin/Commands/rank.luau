-- // VARIABLES // --
-- | Modules | --
const Actor = require("../Actor")
const Authorization = require("../../Authorization")
const Console = require("../Console")
const Shared: any = require("../../Link")

const Log = Shared.Log

-- | State Management | --
const logger = Log.new("Twill.Admin")

-- // FUNCTIONS // --
--[[
	Says why someone may not give a rank. Nobody can reach a rank with it that they do not
	stand above.

	@param executor Player? -- Who gives it, or nothing for the server
	@param player Player -- Who gets it
	@param rank number -- The rank
	@return string? -- Why not, or nothing when they may
]]
const function refusalOf(executor: Player?, player: Player, rank: number): string?
	if not executor then
		return nil
	elseif player == executor then
		return "You cannot change your own rank."
	end

	const mine = Authorization.GetRank(executor)

	if Authorization.GetRank(player) >= mine then
		return `{player.Name} has a rank as high as yours.`
	elseif rank >= mine then
		return `You cannot give the rank {rank}, because yours is {mine}.`
	end

	return nil
end

-- // INITIALIZATION // --
return function(context: any, action: string, player: Player, rank: number?): string
	if player.Parent == nil then
		return Console.Refuse(context, "They have left this server.")
	end

	const before = Authorization.GetRank(player)

	if action == "show" then
		Console.Line(context, `{player.Name} has the rank {before}.`, Console.Done)
		return Console.Finish(context, tostring(before))
	elseif type(rank) ~= "number" or rank % 1 ~= 0 then
		return Console.Refuse(context, "A rank is a whole number.")
	end

	const refusal = refusalOf(context.Executor, player, rank)

	if refusal then
		return Console.Refuse(context, refusal)
	end

	const by = Actor.NameOf(context)
	Authorization.SetRank(player, rank)
	logger:Warn(`{by} changed the rank of {player.Name} ({player.UserId}) from {before} to {rank}`)
	Console.Line(context, `{player.Name} has the rank {rank} now.`, Console.Done)
	Console.Field(context, "was", tostring(before))
	Console.Field(context, "until", "they leave this server")

	return Console.Finish(context, `{player.Name} has the rank {rank} now.`)
end
