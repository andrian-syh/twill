--[[
	Admin (Twill.Admin on the server) - decides who may run what in the console.

		Admin.Configure({
			MinimumRank = Ranks.Moderator,
			Commands = { moderation = Ranks.Admin, playerdata = Ranks.Owner },
		})

	- Is closed to everybody until it is configured.
	- Checks the rank and the pace of a player before it reads what they typed.
	- Checks the rank again that the command itself needs, by whichever name it was called.
	- Brings commands of Twill, and takes commands of the game.
	- Writes down who ran what.

	Ranks come from Twill.Authorization. A client brings the console up with StartAsync.
]]

-- // VARIABLES // --
-- | Modules | --
const Authorization = require("./Authorization")
const Console = require("@self/Console")
const Link = require("./Link")
const Replication = require("./Replication")

const Shared: any = Link
const Catalog = Shared["Admin/Catalog"]
const Gate = Shared["Admin/Gate"]
const Limit = Shared.Limit
const Log = Shared.Log
const SharedAdmin = Shared.Admin

const Messages = SharedAdmin.Messages

-- | Configuration | --
const MOST_CHARACTERS = 8000
const COMMANDS_PER_SECOND = 4
const REPORT_SECONDS = 5
const OPTIONS: { [any]: boolean } = table.freeze({
	MinimumRank = true,
	Commands = true,
	DefaultCommands = true,
	TwillCommands = true,
}) :: any

-- | Types | --
--[[
	Who may run what.

	@field MinimumRank -- The rank that every command needs, unless Commands says otherwise
	@field Commands -- The rank of single commands, by name
	@field DefaultCommands -- The commands that Cmdr itself brings: true for all, or a list of their names. None when left out
	@field TwillCommands -- The commands of Twill: false for none, or a list of their names. All when left out
]]
export type Config = {
	MinimumRank: number,
	Commands: { [string]: number }?,
	DefaultCommands: (boolean | { string })?,
	TwillCommands: (boolean | { string })?,
}

export type Admin = {
	Arguments: typeof(Link.Admin.Arguments),
	Console: typeof(Console),
	Messages: typeof(Link.Admin.Messages),
	Cmdr: any,
	Configure: (config: Config) -> (),
	Register: (container: Instance) -> (),
	RegisterTypes: (container: Instance) -> (),
	RunAsync: (text: string) -> string,
}

-- | State Management | --
const Admin = { Console = Console }
const logger = Log.new("Twill.Admin")
const speak = Limit.Throttle(REPORT_SECONDS)

local cmdr: any = nil
local rules: any = nil
local lowestRank = math.huge
local allowance: any = nil

-- // FUNCTIONS // --
-- | Private | --
--[[
	Tells whether a value can be a rank.

	@param value any -- The value
	@return boolean -- True for a finite number
]]
const function isRank(value: any): boolean
	return type(value) == "number" and math.isfinite(value)
end

--[[
	Says why a player may not use the console at all.

	@param player Player -- The player
	@return string? -- Why not, or nothing when they may
]]
const function refusalOf(player: Player): string?
	if not rules then
		return Messages.NotConfigured
	elseif Authorization.GetRank(player) < lowestRank then
		return Messages.NotAllowedHere
	end

	return if allowance:Take(player) then nil else Messages.TooFast
end

--[[
	Says why a command may not run.

	@param context any -- The command
	@return string? -- Why not, or nothing when it may
]]
const function gate(context: any): string?
	if not context.Executor then
		return nil
	elseif not rules then
		return Messages.NotConfigured
	end

	return if Authorization.GetRank(context.Executor) < Gate.RankFor(rules, context.Name, context.Aliases)
		then Messages.NotAllowedCommand
		else nil
end

--[[
	Answers what a player typed. Nothing of it is read before they pass.

	@param player Player -- The player
	@param text any -- What they typed
	@param options any -- What their console adds
	@return string -- The answer
	@yields
]]
const function answerAsync(player: Player, text: any, options: any): string
	const refusal = refusalOf(player)

	if refusal then
		const count = speak(player)

		if count then
			logger:Warn(`{player.Name} was refused at the console: {refusal} ({count} time(s))`)
		end

		return refusal
	elseif type(text) ~= "string" then
		return Messages.NotText
	elseif #text > MOST_CHARACTERS then
		return Messages.TooLong
	end

	return cmdr.Dispatcher:EvaluateAndRun(
		text,
		player,
		{ Data = if type(options) == "table" then options.Data else nil }
	)
end

--[[
	Returns the console, and brings it up the first time, closed.

	@return any -- Cmdr
]]
const function console(): any
	if cmdr then
		return cmdr
	end

	const loaded: any = (require :: any)("./Packages/Cmdr")
	loaded._remoteFunction.OnServerInvoke = answerAsync
	loaded.Registry:RegisterHook("BeforeRun", gate)
	loaded.Registry:RegisterHook("AfterRun", function(context: any)
		const executor = context.Executor
		logger:Info(`{if executor then `{executor.Name} ({executor.UserId})` else "the server"} ran: {context.RawText}`)
	end)
	Catalog.RegisterTypes(loaded)
	cmdr = loaded

	return loaded
end

--[[
	Refuses a choice of commands that cannot be used.

	@param value any -- The choice
	@param name string -- The option
	@param known { [string]: any }? -- The names there are, when they are known
	@error Bad choice -- Raised for anything but a boolean, nothing, or a list of names
]]
const function expectChoice(value: any, name: string, known: { [string]: any }?)
	assert(
		value == nil or type(value) == "boolean" or type(value) == "table",
		`{name} of Admin has to be a boolean, or a list of names`
	)

	for _, entry in if type(value) == "table" then value else {} do
		assert(
			type(entry) == "string" and (not known or known[entry]),
			`{name} of Admin names '{tostring(entry)}', and there is no such command`
		)
	end
end

-- | Public | --
--[[
	Opens the console for those who may use it. Call it once, in Init.

	@param config Config -- The rank that every command needs, the ranks of some of them, and which commands of Cmdr and Twill to bring
	@error Bad config -- Raised for a config that cannot be used, and for a second call
]]
function Admin.Configure(config: Config)
	const given: any = config
	assert(not rules, "Admin.Configure was called already")
	assert(type(given) == "table", "Admin.Configure expects a table")

	for field in given do
		assert(OPTIONS[field], `Admin.Configure has no option '{tostring(field)}'`)
	end

	assert(isRank(given.MinimumRank), "MinimumRank of Admin has to be a number")
	assert(given.Commands == nil or type(given.Commands) == "table", "Commands of Admin has to be a table of ranks")
	expectChoice(given.DefaultCommands, "DefaultCommands")
	expectChoice(given.TwillCommands, "TwillCommands", Catalog.Commands)

	const ranks: { [string]: number } = {}
	local lowest = given.MinimumRank

	for name, rank in given.Commands or {} do
		assert(type(name) == "string" and isRank(rank), `Commands of Admin has no rank for '{tostring(name)}'`)
		ranks[string.lower(name)] = rank
		lowest = math.min(lowest, rank)
	end

	const own: { string } = {}

	for name in Catalog.Commands do
		const isWanted = if type(given.TwillCommands) == "table"
			then table.find(given.TwillCommands, name) ~= nil
			else given.TwillCommands ~= false

		if isWanted then
			table.insert(own, name)
		end
	end

	const registry = console().Registry
	table.sort(own)

	if given.DefaultCommands then
		registry:RegisterDefaultCommands(if type(given.DefaultCommands) == "table" then given.DefaultCommands else nil)
	end

	for _, name in own do
		if not registry:GetCommand(name) then
			const command = table.clone(Catalog.Commands[name])
			command.Run = (require :: any)(script.Commands:FindFirstChild(name))
			registry:RegisterCommandObject(command)
		end
	end

	allowance = Limit.PerPlayer(COMMANDS_PER_SECOND)
	lowestRank = lowest
	rules = table.freeze({ MinimumRank = given.MinimumRank, Commands = table.freeze(ranks), Own = table.freeze(own) })
	Replication.Set(Messages.Key, rules)
end

--[[
	Takes the commands of the game: a ModuleScript for each, as Cmdr describes them. A
	command needs MinimumRank, or the rank that Commands gives it.

	@param container Instance -- What holds them
	@error Bad container -- Raised when it is no instance
]]
function Admin.Register(container: Instance)
	assert(typeof(container) == "Instance", "Admin.Register expects what holds the commands")
	console().Registry:RegisterCommandsIn(container)
end

--[[
	Takes types of arguments: a ModuleScript for each, as Cmdr describes them.

	@param container Instance -- What holds them
	@error Bad container -- Raised when it is no instance
]]
function Admin.RegisterTypes(container: Instance)
	assert(typeof(container) == "Instance", "Admin.RegisterTypes expects what holds the types")
	console().Registry:RegisterTypesIn(container)
end

--[[
	Runs a command as the server, which no rank holds back.

	@param text string -- What a person would type
	@return string -- The answer
	@error Bad call -- Raised when it is no text, and before Configure
	@yields
]]
function Admin.RunAsync(text: string): string
	assert(type(text) == "string", "Admin.RunAsync expects a command")
	assert(rules, "Admin.RunAsync was called before Admin.Configure")

	return console().Dispatcher:EvaluateAndRun(text)
end

-- // INITIALIZATION // --
return (
	table.freeze(setmetatable(Admin, {
		__index = function(_, name: any): any
			if name == "Cmdr" then
				return console()
			end

			return if name == "StartAsync" then nil else SharedAdmin[name]
		end,
	})) :: any
) :: Admin
