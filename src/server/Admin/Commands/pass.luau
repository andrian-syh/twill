-- // VARIABLES // --
-- | Modules | --
const Actor = require("../Actor")
const Console = require("../Console")
const Monetization = require("../../Monetization")
const Shared: any = require("../../Link")

const Log = Shared.Log

-- | State Management | --
const logger = Log.new("Twill.Admin")

-- // INITIALIZATION // --
return function(context: any, action: string, player: Player, passId: number?): string
	const isId = type(passId) == "number" and passId % 1 == 0 and passId > 0

	if player.Parent == nil then
		return Console.Refuse(context, "They have left this server.")
	elseif not isId and (action == "check" or passId ~= nil) then
		return Console.Refuse(context, "Give the id of a pass.")
	end

	if action == "forget" then
		const what = if passId then `the pass {passId}` else "every pass"
		Monetization.ForgetPasses(player, passId)
		logger:Warn(`{Actor.NameOf(context)} had {what} of {player.Name} forgotten`)
		Console.Line(context, `Forgot {what} of {player.Name}. Roblox is asked again.`, Console.Done)

		return Console.Finish(context, `Forgot {what} of {player.Name}.`)
	end

	const ownsIt = Monetization.OwnsPassAsync(player, passId :: number)
	Console.Line(context, `{player.Name} {if ownsIt then "owns" else "does not own"} the pass {passId}.`, Console.Done)

	if not ownsIt then
		Console.Line(context, "  It reads the same when Roblox does not answer.", Console.Caution)
	end

	return Console.Finish(context, tostring(ownsIt))
end
