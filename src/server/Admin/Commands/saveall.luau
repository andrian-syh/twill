-- // VARIABLES // --
-- | Services | --
const Players = game:GetService("Players")

-- | Modules | --
const Actor = require("../Actor")
const Console = require("../Console")
const Data = require("../../Data")
const Shared: any = require("../../Link")

const Format = Shared.Format
const Log = Shared.Log

-- | State Management | --
const logger = Log.new("Twill.Admin")

-- // INITIALIZATION // --
return function(context: any): string
	local count = 0

	for _, player in Players:GetPlayers() do
		count += if Data.Get(player) then 1 else 0
	end

	if count == 0 then
		return Console.Refuse(context, "Nobody has data on this server.")
	end

	Data.SaveAll()
	const summary = `The data of {Format.Plural(count, "player")} is being saved.`
	logger:Warn(`{Actor.NameOf(context)} had the data of {Format.Plural(count, "player")} saved`)
	Console.Line(context, summary, Console.Done)
	Console.Line(context, "  It is not certain yet that it lands.", Console.Caution)

	return Console.Finish(context, summary)
end
