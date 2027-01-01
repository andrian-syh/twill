--[[
	Catalog - the commands of Twill as a console shows them, and the types of their arguments.

	Both sides register them from here. What a command does is on the server.
]]

-- // VARIABLES // --
-- | Modules | --
const Arguments = require("./Arguments")
const Values = require("./Values")

-- | Configuration | --
const GROUP = "TwillAdmin"
const CHOICES: { [string]: { string } } = {
	twillLogLevel = { "Debug", "Info", "Warn", "Error" },
	twillModeration = { "ban", "unban", "kick" },
	twillPass = { "check", "forget" },
	twillPlayerData = { "get", "set", "reset", "save", "status", "versions" },
	twillRank = { "show", "set" },
	twillReplication = { "get", "getfor", "freeze", "unfreeze", "throttle" },
	twillTopic = { "version", "services", "net", "traffic", "data", "replication", "all" },
}
const SPANS = { "s", "m", "h", "d", "w", "mo", "y" }
const SCOPE = {
	Type = "twillScope",
	Name = "scope",
	Description = "main, the name of a branch, or all.",
}
const KEY = {
	Type = "string",
	Name = "key",
	Description = "The replicated key. A dot goes into it.",
}
const EVERYWHERE = {
	Type = "boolean",
	Name = "everywhere",
	Description = "In every place of the experience, and not only in this one.",
	Default = false,
}
const REASON = {
	Type = "string",
	Name = "reason",
	Description = "Why. The user reads it. Put it in quotes when it is more than one word.",
}

-- // FUNCTIONS // --
--[[
	Describes an argument that is a path into data.

	@param description string -- What it is for
	@param isOptional boolean -- Whether it can be left out
	@return any -- The argument
]]
const function path(description: string, isOptional: boolean): any
	return { Type = "string", Name = "path", Description = description, Optional = isOptional }
end

-- // INITIALIZATION // --
const moderation = Arguments.Following({
	kick = { REASON },
	ban = {
		REASON,
		{
			Type = "twillDuration",
			Name = "duration",
			Description = "How long, such as 7d or 1h30m. Leave it out for ever.",
			Optional = true,
		},
		EVERYWHERE,
		{
			Type = "boolean",
			Name = "spareAlts",
			Description = "Leave their other accounts alone.",
			Default = false,
		},
		{
			Type = "string",
			Name = "note",
			Description = "What only your team reads. It is the reason when left out.",
			Optional = true,
		},
	},
	unban = { EVERYWHERE },
})
const pass = Arguments.Following({
	check = { { Type = "number", Name = "pass", Description = "The id of the pass." } },
	forget = {
		{
			Type = "number",
			Name = "pass",
			Description = "The id of one pass. Leave it out for all of them.",
			Optional = true,
		},
	},
})
const playerData = Arguments.Following({
	get = { SCOPE, path("Such as Stats.Coins. Leave it out for everything.", true) },
	set = {
		SCOPE,
		path("Such as Stats.Coins.", false),
		{
			Type = "twillValue",
			Name = "value",
			Description = "Read as JSON when it can be, and as text when it cannot.",
		},
	},
	reset = { SCOPE, path("One field. Leave it out for everything.", true) },
	versions = { SCOPE, path("One field. Leave it out for everything.", true) },
})
const rank = Arguments.Following({
	set = { { Type = "number", Name = "rank", Description = "The rank they get. It has to be below yours." } },
})
const replication = Arguments.Following({
	get = { KEY },
	getfor = {
		{ Type = "player", Name = "user", Description = "Whose view. They have to be on this server." },
		KEY,
	},
	freeze = { KEY },
	unfreeze = { KEY },
	throttle = {
		KEY,
		{
			Type = "number",
			Name = "interval",
			Description = "Seconds between two messages. Leave it out for none.",
			Optional = true,
		},
	},
})

return table.freeze({
	Commands = {
		loglevel = {
			Name = "loglevel",
			Aliases = { "loglvl" },
			Description = "Shows the log level of this server, or changes it until the server closes.",
			Group = GROUP,
			Args = {
				{
					Type = "twillLogLevel",
					Name = "level",
					Description = "Debug, Info, Warn, or Error. Leave it out to read it.",
					Optional = true,
				},
			},
		},
		moderation = {
			Name = "moderation",
			Aliases = { "mod" },
			Description = "Kicks, bans, or unbans users.",
			Group = GROUP,
			Args = {
				{ Type = "twillModeration", Name = "action", Description = "kick, ban, or unban." },
				{
					Type = "playerIds",
					Name = "users",
					Description = "Who. Somebody who is not here goes by full name, or by # and their id.",
				},
				moderation(1),
				moderation(2),
				moderation(3),
				moderation(4),
				moderation(5),
			},
		},
		pass = {
			Name = "pass",
			Aliases = { "gamepass" },
			Description = "Tells whether a player owns a pass, or forgets what is remembered of it.",
			Group = GROUP,
			Args = {
				{ Type = "twillPass", Name = "action", Description = "check or forget." },
				{ Type = "player", Name = "user", Description = "Whose. They have to be on this server." },
				pass(1),
			},
		},
		playerdata = {
			Name = "playerdata",
			Aliases = { "pdata" },
			Description = "Reads and changes the saved data of a user, wherever they are.",
			Group = GROUP,
			Args = {
				{
					Type = "twillPlayerData",
					Name = "action",
					Description = "get, set, reset, versions, status, or save.",
				},
				{
					Type = "playerId",
					Name = "user",
					Description = "Whose. Somebody who is not here goes by full name, or by # and their id.",
				},
				playerData(1),
				playerData(2),
				playerData(3),
			},
		},
		rank = {
			Name = "rank",
			Aliases = {},
			Description = "Shows the rank of a player, or changes it until they leave.",
			Group = GROUP,
			Args = {
				{ Type = "twillRank", Name = "action", Description = "show or set." },
				{ Type = "player", Name = "user", Description = "Whose. They have to be on this server." },
				rank(1),
			},
		},
		repl = {
			Name = "repl",
			Aliases = { "replication" },
			Description = "Reads replicated state, and holds back a key that sends too much.",
			Group = GROUP,
			Args = {
				{
					Type = "twillReplication",
					Name = "action",
					Description = "get, getfor, freeze, unfreeze, or throttle.",
				},
				replication(1),
				replication(2),
			},
		},
		saveall = {
			Name = "saveall",
			Aliases = {},
			Description = "Has all data on this server saved now.",
			Group = GROUP,
			Args = {},
		},
		twill = {
			Name = "twill",
			Aliases = {},
			Description = "Shows what this server runs: services, remotes, traffic, data, and replication.",
			Group = GROUP,
			Args = {
				{
					Type = "twillTopic",
					Name = "topic",
					Description = "version, services, net, traffic, data, replication, or all.",
					Default = "all",
				},
			},
		},
		verifyroll = {
			Name = "verifyroll",
			Aliases = { "verify" },
			Description = "Tells whether the seed of a round is the one that was promised.",
			Group = GROUP,
			Args = {
				{ Type = "string", Name = "commitment", Description = "What was published before the draws." },
				{ Type = "string", Name = "seed", Description = "What was revealed after them." },
			},
		},
	} :: { [string]: any },

	--[[
		Teaches a console the types of these arguments.

		@param cmdr any -- The console of this side
	]]
	RegisterTypes = function(cmdr: any)
		const registry = cmdr.Registry

		for name, choices in CHOICES do
			registry:RegisterType(name, cmdr.Util.MakeEnumType(name, choices))
		end

		registry:RegisterType("twillScope", {
			DisplayName = "scope",
			Validate = function(text: string): (boolean, string)
				return text ~= "", "Name a scope: main, all, or a branch."
			end,
			Autocomplete = function(text: string): { string }
				const fitting: { string } = {}

				for _, name in { "main", "all" } do
					if string.sub(name, 1, #text) == string.lower(text) then
						table.insert(fitting, name)
					end
				end

				return fitting
			end,
			Parse = function(text: string): string
				const lowered = string.lower(text)
				return if lowered == "main" or lowered == "all" then lowered else text
			end,
		})
		registry:RegisterType("twillValue", {
			DisplayName = "value",
			Validate = function(text: string): (boolean, string?)
				const _, problem = Values.Read(text)
				return problem == nil, problem
			end,
			Parse = function(text: string): any
				return (Values.Read(text))
			end,
		})
		registry:RegisterType("twillDuration", {
			DisplayName = "duration",
			Validate = function(text: string): (boolean, string)
				return Values.ReadSeconds(text) ~= nil, "Write it like 30s, 45m, 12h, 7d, 2w, 3mo, 1y, or perm."
			end,
			Autocomplete = function(text: string): { string }
				const fitting: { string } = {}

				for _, span in if string.find(text, "%d$") then SPANS else {} do
					table.insert(fitting, text .. span)
				end

				return if text == "" then { "perm" } else fitting
			end,
			Parse = function(text: string): number?
				return Values.ReadSeconds(text)
			end,
		})
	end,
})
