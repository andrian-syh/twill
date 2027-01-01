-- // VARIABLES // --
-- | Services | --
const Players = game:GetService("Players")

-- | Modules | --
const Actor = require("../Actor")
const Authorization = require("../../Authorization")
const Console = require("../Console")
const Platform = require("../../Platform")
const Shared: any = require("../../Link")

const Format = Shared.Format
const Log = Shared.Log

-- | Configuration | --
const LONGEST_REASON = 255
const FOREVER = -1
const MOST_ARGUMENTS: { [string]: number } = table.freeze({ kick = 3, ban = 7, unban = 3 }) :: any

-- | State Management | --
const logger = Log.new("Twill.Admin")

-- // FUNCTIONS // --
--[[
	Names users.

	@param userIds { number } -- The users
	@return string -- Their names and ids
	@yields
]]
const function nameAsync(userIds: { number }): string
	const names: { string } = {}

	for index, userId in userIds do
		names[index] = Console.UserAsync(userId)
	end

	return table.concat(names, ", ")
end

--[[
	Says why someone may not act on these users. A user who is away is known by the rank
	that the config of Authorization names for them.

	@param executor Player? -- Who acts, or nothing for the server
	@param userIds { number } -- On whom
	@return string? -- Why not, or nothing when they may
]]
const function refusalOf(executor: Player?, userIds: { number }): string?
	if not executor then
		return nil
	end

	const mine = Authorization.GetRank(executor)

	for _, userId in userIds do
		const player = Players:GetPlayerByUserId(userId)
		const rank = if player then Authorization.GetRank(player) else Authorization.GetUserRank(userId)

		if userId == executor.UserId then
			return "You cannot do that to yourself."
		elseif rank and rank >= mine then
			return `{if player then player.Name else userId} has a rank as high as yours.`
		end
	end

	return nil
end

--[[
	Removes players from this server.

	@param context any -- The command
	@param userIds { number } -- Who
	@param reason string -- Why
	@return string -- What the command returns
]]
const function kick(context: any, userIds: { number }, reason: string): string
	const removed: { string } = {}

	for _, userId in userIds do
		const player = Players:GetPlayerByUserId(userId)

		if player then
			table.insert(removed, `{player.Name} ({userId})`)
			Platform.Kick(player, reason)
		end
	end

	if #removed == 0 then
		return Console.Refuse(context, "None of them is on this server.")
	end

	const who = table.concat(removed, ", ")
	logger:Warn(`{Actor.NameOf(context)} kicked {who}: {reason}`)
	Console.Line(context, `Kicked {Format.Plural(#removed, "player")}.`, Console.Done)
	Console.Field(context, "users", who)
	Console.Field(context, "reason", reason)

	if #removed < #userIds then
		Console.Line(context, `  {#userIds - #removed} of them were not on this server.`, Console.Caution)
	end

	return Console.Finish(context, `Kicked {who}.`)
end

--[[
	Has Roblox ban users, or take a ban back.

	@param context any -- The command
	@param who string -- Their names
	@param what string -- What happens, such as "Banned"
	@param work () -> () -- The call
	@param fields { { string } } -- What to show of it
	@return string -- What the command returns
	@yields
]]
const function changeBanAsync(context: any, who: string, what: string, work: () -> (), fields: { { string } }): string
	const by = Actor.NameOf(context)
	const succeeded, problem = pcall(work)

	if not succeeded then
		logger:Error(`{by}: not {string.lower(what)}: {who}: {tostring(problem)}`)
		return Console.Refuse(context, `Roblox refused: {tostring(problem)}`)
	end

	const shown: { string } = {}
	Console.Line(context, `{what}.`, Console.Done)
	Console.Field(context, "users", who)

	for index, field in fields do
		Console.Field(context, field[1], field[2])
		shown[index] = `{field[1]} {field[2]}`
	end

	logger:Warn(`{by}: {string.lower(what)}: {who}; {table.concat(shown, "; ")}`)

	return Console.Finish(context, `{what}: {who}.`)
end

-- // INITIALIZATION // --
return function(context: any, action: string, userIds: { number }, ...: any): string
	if #userIds == 0 then
		return Console.Refuse(context, "Nobody has that name.")
	end

	const first, duration, isEverywhere, sparesAlts, note = ...
	const who = nameAsync(userIds)
	const refusal = refusalOf(context.Executor, userIds)

	if refusal then
		return Console.Refuse(context, refusal)
	elseif context.RawArguments[MOST_ARGUMENTS[action] + 1] then
		return Console.Refuse(context, "There are words too many. Put a reason of several words in quotes.")
	elseif action == "unban" then
		return changeBanAsync(context, who, "Unbanned", function()
			Platform.UnbanAsync({ UserIds = userIds, ApplyToUniverse = first == true })
		end, { { "where", if first == true then "everywhere" else "in this place" } })
	elseif type(first) ~= "string" or first == "" then
		return Console.Refuse(context, "Give a reason.")
	elseif #first > LONGEST_REASON then
		return Console.Refuse(context, `A reason has at most {LONGEST_REASON} characters, and this one {#first}.`)
	elseif action == "kick" then
		return kick(context, userIds, first)
	end

	const seconds = duration or FOREVER
	const private = if type(note) == "string" and note ~= "" then note else first

	return changeBanAsync(context, who, "Banned", function()
		Platform.BanAsync({
			UserIds = userIds,
			Duration = seconds,
			DisplayReason = first,
			PrivateReason = private,
			ExcludeAltAccounts = sparesAlts == true,
			ApplyToUniverse = isEverywhere == true,
		})
	end, {
		{ "for", if seconds == FOREVER then "ever" else Format.Duration(seconds) },
		{ "where", if isEverywhere == true then "everywhere" else "in this place" },
		{ "alts", if sparesAlts == true then "left alone" else "banned too" },
		{ "reason", first },
		{ "note", private },
	})
end
