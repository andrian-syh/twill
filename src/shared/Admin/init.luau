--[[
	Admin (Twill.Admin on a client) - a console for the people who run the game, built on Cmdr.

		Twill.Admin.StartAsync()

	- Brings the console to this client. F2 opens it.
	- Refuses a command here already that the rank of the player does not allow.
	- Lets a command of the game take other arguments for each of its actions.

	The server decides who may run what, whatever this side says. Cmdr itself is in
	Admin.Cmdr once StartAsync has returned.
]]

-- // VARIABLES // --
-- | Services | --
const ReplicatedStorage = game:GetService("ReplicatedStorage")
const RunService = game:GetService("RunService")

-- | Modules | --
const Arguments = require("@self/Arguments")
const Authorization = require("./Authorization")
const Catalog = require("@self/Catalog")
const Gate = require("@self/Gate")
const Messages = require("@self/Messages")
const Replication = require("./Replication")
const Signal = require("./Signal")

-- | Configuration | --
const CONSOLE = "CmdrClient"
const WAIT_SECONDS = 30

-- | Types | --
export type Admin = {
	Arguments: typeof(Arguments),
	Messages: typeof(Messages),
	Cmdr: any,
	StartAsync: () -> (),
}

-- | State Management | --
const Admin = { Arguments = Arguments, Messages = Messages }

local cmdr: any = nil
local starting: any = nil

-- // FUNCTIONS // --
-- | Private | --
--[[
	Refuses a command that the server would refuse as well, without asking it.

	@param context any -- The command
	@return string? -- Why, or nothing when it may run
]]
const function refusalOf(context: any): string?
	const rules: any = Replication.Get(Messages.Key)

	if not rules then
		return Messages.NotReady
	end

	const required = Gate.RankFor(rules, context.Name, context.Aliases)

	return if Authorization.GetRank(context.Executor) < required then Messages.NotAllowedCommand else nil
end

--[[
	Adds the commands of Twill that this game uses, unless it has one of the same name.

	@param rules any -- What the server published
]]
const function addCommands(rules: any)
	for _, name in if rules then rules.Own else {} do
		if not cmdr.Registry:GetCommand(name) then
			cmdr.Registry:RegisterCommandObject(table.clone(Catalog.Commands[name]))
		end
	end
end

--[[
	Loads the console.

	@error No console -- Raised when the server never made one
	@yields
]]
const function loadAsync()
	const module = ReplicatedStorage:WaitForChild(CONSOLE, WAIT_SECONDS)
	assert(module, `there is no console after {WAIT_SECONDS} seconds, so the server has not called Admin.Configure`)
	const loaded: any = (require :: any)(module)
	loaded.Registry:RegisterHook("BeforeRun", refusalOf)
	Catalog.RegisterTypes(loaded)
	cmdr = loaded
	Replication.Observe(Messages.Key, addCommands)
end

-- | Public | --
--[[
	Brings the console to this client. Call it once; another call waits for the first.

	@error No console -- Raised on a server, and when the server never called Admin.Configure
	@yields
]]
function Admin.StartAsync()
	assert(RunService:IsClient(), "Admin.StartAsync is for a client; the server calls Admin.Configure")

	if starting then
		starting:Wait()
	end

	if cmdr then
		return
	end

	const finished = Signal.new()
	starting = finished
	const succeeded, problem = pcall(loadAsync)
	starting = nil
	finished:Fire()
	assert(succeeded, problem :: any)
end

-- // INITIALIZATION // --
return (
	table.freeze(setmetatable(Admin, {
		__index = function(_, name: any): any
			return if name == "Cmdr" then cmdr else nil
		end,
	})) :: any
) :: Admin
