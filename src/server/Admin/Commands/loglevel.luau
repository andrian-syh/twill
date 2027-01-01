-- // VARIABLES // --
-- | Modules | --
const Actor = require("../Actor")
const Console = require("../Console")
const Shared: any = require("../../Link")

const Log = Shared.Log

-- | State Management | --
const logger = Log.new("Twill.Admin")

-- // INITIALIZATION // --
return function(context: any, level: string?): string
	const before = Log.GetLevel()

	if not level or level == before then
		Console.Line(context, `The log level is {before}.`, Console.Done)
		return Console.Finish(context, before)
	end

	const by = Actor.NameOf(context)
	logger:Warn(`{by} changes the log level from {before} to {level}`)
	Log.SetLevel(level)
	Console.Line(context, `The log level is {level} now.`, Console.Done)
	Console.Field(context, "was", before)

	return Console.Finish(context, `The log level is {level} now.`)
end
