-- // VARIABLES // --
-- | Services | --
const Players = game:GetService("Players")

-- | Modules | --
const Actor = require("../Actor")
const Console = require("../Console")
const Data = require("../../Data")
const Shared: any = require("../../Link")
const Store = require("../../Store")

const Delta = Shared["Replication/Delta"]
const Format = Shared.Format
const Log = Shared.Log

-- | Configuration | --
const MAIN = "main"
const ALL = "all"
const MOST_VERSIONS = 5
const OUTCOMES: { [string]: string } = table.freeze({
	applied = "made here, and saved",
	queued = "waiting for the server that holds them, or for their next visit",
	blocked = "not made: that path cannot be written",
	refused = "not made: the check of this game refused it",
	unsupported = "not made: that value cannot be stored",
	unknown = "not made: there is no such scope",
	failed = "not made: storage did not answer, or this user has no save",
}) :: any

-- | State Management | --
const logger = Log.new("Twill.Admin")

-- // FUNCTIONS // --
--[[
	Returns the scopes that a word stands for.

	@param scope any -- The word
	@return { string } -- Its scopes, none for a word that stands for nothing
	@return { string } -- Every scope there is
]]
const function scopesOf(scope: any): ({ string }, { string })
	const known = Data.ListBranches()
	table.insert(known, 1, MAIN)

	if scope == ALL then
		return known, known
	end

	return if table.find(known, scope) then { scope } else {}, known
end

--[[
	Returns a value of data, or all of it.

	@param data any -- The data
	@param steps { string }? -- The path to the value
	@return any -- The value
]]
const function pick(data: any, steps: { string }?): any
	return if steps then Delta.Resolve(data, steps) else data
end

--[[
	Tells how long ago something was.

	@param at number -- When, as os.time gives it
	@return string -- How long ago
]]
const function since(at: number): string
	return if at > 0 then `{Format.Duration(math.max(os.time() - at, 0))} ago` else "never"
end

const actions: { [string]: (request: any) -> string } = {}

--[[
	Shows saved data.

	@param request any -- What was asked for
	@return string -- What the command returns
	@yields
]]
function actions.get(request: any): string
	const context = request.Context
	Console.Line(context, `The data of {request.Who}:`, Console.Done)
	local found = 0

	for _, scope in request.Scopes do
		const data = Data.GetOfflineAsync(request.UserId, scope)
		const value = pick(data, request.Steps)

		if value == nil then
			Console.Line(context, `  {scope}: nothing`, Console.Caution)
		else
			found += 1
			Console.Line(context, `  {scope}`, Console.Done)
			Console.Value(context, value, request.Path)
			Console.Echo(value, `{request.Who} {scope}{if request.Path then `.{request.Path}` else ""}`)
		end
	end

	return Console.Finish(context, `Read {Format.Plural(found, "scope")} of {request.Who}.`)
end

--[[
	Writes one field.

	@param request any -- What was asked for
	@return string -- What the command returns
	@yields
]]
function actions.set(request: any): string
	const context = request.Context

	if #request.Scopes ~= 1 or not request.Path then
		return Console.Refuse(context, "Give one scope, and the path of one field.")
	end

	const scope = request.Scopes[1]
	const isGiven, outcome = pcall(Data.EditAsync, request.UserId, request.Path, request.Value, scope)

	if not isGiven then
		return Console.Refuse(context, "That path is the name of a scope. Give the path in it.")
	elseif outcome ~= "applied" and outcome ~= "queued" then
		return Console.Refuse(context, `{request.Path} is {OUTCOMES[outcome]}.`)
	end

	const shown = Console.Readable(request.Value)
	logger:Warn(`{Actor.NameOf(context)} set {scope}.{request.Path} of {request.Who} to {shown} ({outcome})`)
	Console.Line(context, `The change is {OUTCOMES[outcome]}.`, Console.Done)
	Console.Field(context, "user", request.Who)
	Console.Field(context, "field", `{scope}.{request.Path}`)
	Console.Field(context, "value", shown)

	return Console.Finish(context, outcome)
end

--[[
	Puts one field, or everything, back to the template.

	@param request any -- What was asked for
	@return string -- What the command returns
	@yields
]]
function actions.reset(request: any): string
	const context = request.Context
	const what = request.Path or "everything"

	if request.Path and #request.Scopes ~= 1 then
		return Console.Refuse(context, "Give one scope to put a field back.")
	end

	const outcomes: { string } = {}
	Console.Line(context, `Putting back {what} of {request.Who}:`, Console.Done)

	for index, scope in request.Scopes do
		const outcome = Data.ResetAsync(request.UserId, scope, request.Path)
		outcomes[index] = `{scope} {outcome}`
		Console.Field(context, scope, OUTCOMES[outcome])
	end

	const summary = table.concat(outcomes, ", ")
	logger:Warn(`{Actor.NameOf(context)} put back {what} of {request.Who}: {summary}`)

	return Console.Finish(context, summary)
end

--[[
	Shows what the data was before.

	@param request any -- What was asked for
	@return string -- What the command returns
	@yields
]]
function actions.versions(request: any): string
	const context = request.Context

	if #request.Scopes ~= 1 then
		return Console.Refuse(context, "Give one scope to look back in.")
	end

	const walk: any = Data.Versions(request.UserId, request.Scopes[1])
	local shown = 0

	while shown < MOST_VERSIONS do
		const older = walk:NextAsync()

		if not older then
			break
		end

		shown += 1
		const value = pick(older.Data, request.Steps)
		Console.Line(context, `  {shown}, written {since(older.Updated)}`, Console.Done)

		if value == nil then
			Console.Line(context, "    nothing", Console.Caution)
		else
			Console.Value(context, value, request.Path)
		end
	end

	if shown == 0 then
		return Console.Refuse(context, `Nothing older is kept of {request.Who}.`)
	end

	return Console.Finish(context, `Read {Format.Plural(shown, "older version")} of {request.Who}.`)
end

--[[
	Shows who holds the data, and how storage is.

	@param request any -- What was asked for
	@return string -- What the command returns
	@yields
]]
function actions.status(request: any): string
	const context = request.Context
	Console.Line(context, `The storage of {request.Who}:`, Console.Done)
	Console.Field(context, "storage", Store.Reach())
	Console.Field(context, "failing", if Store.IsStrained() then "again and again" else "no")

	for _, scope in request.Scopes do
		const facts: any = Data.InspectAsync(request.UserId, scope)

		if not facts then
			Console.Line(context, `  {scope}: nothing`, Console.Caution)
			continue
		end

		Console.Line(context, `  {scope}`, Console.Done)
		Console.Field(context, "held by", if facts.Holder then `server {facts.Holder.Job}` else "nobody")
		Console.Field(context, "loaded", Format.Plural(facts.Loads, "time"))
		Console.Field(context, "written", since(facts.Updated))
		Console.Field(context, "made", since(facts.Created))
	end

	return Console.Finish(context, `Read the storage of {request.Who}.`)
end

--[[
	Saves a player who is here.

	@param request any -- What was asked for
	@return string -- What the command returns
	@yields
]]
function actions.save(request: any): string
	const context = request.Context
	const player = Players:GetPlayerByUserId(request.UserId)

	if not player or not Data.Get(player) then
		return Console.Refuse(context, "They have no data on this server.")
	elseif not Data.SaveAsync(player) then
		return Console.Refuse(context, "It is not certain that it was saved.")
	end

	logger:Warn(`{Actor.NameOf(context)} saved {request.Who}`)
	Console.Line(context, `Saved {request.Who}.`, Console.Done)

	return Console.Finish(context, `Saved {request.Who}.`)
end

-- // INITIALIZATION // --
return function(context: any, action: string, userId: number, ...: any): string
	const scope, path, value = ...
	const needsScope = action ~= "status" and action ~= "save"
	const scopes, known = scopesOf(if needsScope then scope else ALL)
	const steps = if path == nil or path == "" then nil else Delta.Steps(path)

	if not pcall(Data.Versions, userId, nil) then
		return Console.Refuse(context, "This game keeps no player data with Twill.")
	elseif #scopes == 0 then
		return Console.Refuse(context, `There is no such scope. There are {table.concat(known, ", ")}, and all.`)
	elseif path ~= nil and path ~= "" and not steps then
		return Console.Refuse(context, "That is no path. Write it like Stats.Coins.")
	end

	return actions[action]({
		Context = context,
		UserId = userId,
		Who = Console.UserAsync(userId),
		Scopes = scopes,
		Path = if steps then path else nil,
		Steps = steps,
		Value = value,
	})
end
