-- // VARIABLES // --
-- | Modules | --
const Actor = require("../Actor")
const Console = require("../Console")
const Replication = require("../../Replication")
const Shared: any = require("../../Link")

const Log = Shared.Log

-- | State Management | --
const logger = Log.new("Twill.Admin")

-- // FUNCTIONS // --
--[[
	Shows a value.

	@param context any -- The command
	@param key string -- Its key
	@param whose string -- Who sees it
	@param value any -- The value
	@return string -- What the command returns
]]
const function show(context: any, key: string, whose: string, value: any): string
	if value == nil then
		return Console.Refuse(context, `{whose} sees nothing at '{key}'.`)
	end

	Console.Line(context, `{whose} sees at '{key}':`, Console.Done)
	Console.Value(context, value)

	return Console.Finish(context, Console.Readable(value))
end

-- // INITIALIZATION // --
return function(context: any, action: string, ...: any): string
	const first, second = ...
	const key = if action == "getfor" then second else first

	if type(key) ~= "string" or key == "" or string.find(`.{key}.`, "..", 1, true) then
		return Console.Refuse(context, "Give a key, or a path such as Round.Left.")
	elseif action == "get" then
		return show(context, key, "Everybody", Replication.Get(key))
	elseif action == "getfor" then
		return if first and first.Parent
			then show(context, key, first.Name, Replication.GetFor(first, key))
			else Console.Refuse(context, "They have left this server.")
	elseif string.find(key, ".", 1, true) then
		return Console.Refuse(context, "This works on a whole key, and not on a path.")
	end

	local summary = `'{key}' is held back.`

	if action == "freeze" then
		Replication.Freeze(key)
	elseif action == "unfreeze" then
		Replication.Unfreeze(key)
		summary = `'{key}' is sent again.`
	elseif second ~= nil and (type(second) ~= "number" or not (second >= 0 and second < math.huge)) then
		return Console.Refuse(context, "An interval is a number of seconds.")
	else
		Replication.SetThrottle(key, second)
		summary = `'{key}' is sent {if second then `every {second} seconds at most` else "whenever it changes"}.`
	end

	logger:Warn(`{Actor.NameOf(context)}: {summary}`)
	Console.Line(context, summary, Console.Done)

	return Console.Finish(context, summary)
end
