--[[
	Twill (ServerScriptService.Twill) - the server half, and the way in for a server.

		const Twill = require("@game/ServerScriptService/Twill")

	No client can read this module. It refuses to load when the shared half comes
	from another release.

	- Gives a server everything the shared half has, through this one module.
	- Loads a module of its own the first time it is named.
]]

-- // VARIABLES // --
-- | Modules | --
const Shared = require("@self/Link")

-- | Configuration | --
const VERSION = "1.0.0"
const MODULES = table.freeze({
	Admin = true,
	Authorization = true,
	Board = true,
	CrossServer = true,
	Data = true,
	Filter = true,
	Kits = true,
	Leaderstats = true,
	LiveConfig = true,
	Monetization = true,
	Net = true,
	Replication = true,
	SecureRandom = true,
	Store = true,
	Teleport = true,
	Token = true,
} :: { [any]: boolean })

-- | Types | --
export type Twill = {
	Version: string,
	Release: typeof(Shared.Release),

	Admin: typeof(require("@self/Admin")),
	Async: typeof(Shared.Async),
	Authorization: typeof(require("@self/Authorization")),
	Bag: typeof(Shared.Bag),
	BigNumber: typeof(Shared.BigNumber),
	Board: typeof(require("@self/Board")),
	Chance: typeof(Shared.Chance),
	Compress: typeof(Shared.Compress),
	CrossServer: typeof(require("@self/CrossServer")),
	Data: typeof(require("@self/Data")),
	Error: typeof(Shared.Error),
	Filter: typeof(require("@self/Filter")),
	Format: typeof(Shared.Format),
	Kits: typeof(require("@self/Kits")),
	Leaderstats: typeof(require("@self/Leaderstats")),
	Lifecycle: typeof(Shared.Lifecycle),
	Limit: typeof(Shared.Limit),
	LiveConfig: typeof(require("@self/LiveConfig")),
	Log: typeof(Shared.Log),
	Loop: typeof(Shared.Loop),
	Monetization: typeof(require("@self/Monetization")),
	Navigation: typeof(Shared.Navigation),
	Net: typeof(require("@self/Net")),
	Pool: typeof(Shared.Pool),
	Replication: typeof(require("@self/Replication")),
	Schema: typeof(Shared.Schema),
	Scope: typeof(Shared.Scope),
	SecureRandom: typeof(require("@self/SecureRandom")),
	Serialize: typeof(Shared.Serialize),
	Signal: typeof(Shared.Signal),
	Store: typeof(require("@self/Store")),
	Teleport: typeof(require("@self/Teleport")),
	Token: typeof(require("@self/Token")),
	Tree: typeof(Shared.Tree),
	Tween: typeof(Shared.Tween),
	Watch: typeof(Shared.Watch),
}

-- | State Management | --
const loaded: { [string]: any } = {}

-- // FUNCTIONS // --
-- | Private | --
--[[
	Loads a module of this half by name, and asks the shared half for the others.

	@param name any -- The name that was asked for
	@return any -- The module
	@error Unknown -- Raised when neither half has such a module
]]
const function resolve(_: any, name: any): any
	if not MODULES[name] then
		return (Shared :: any)[name]
	end

	if not loaded[name] then
		loaded[name] = (require :: any)(script:FindFirstChild(name))
	end

	return loaded[name]
end

-- // INITIALIZATION // --
const problem = Shared.Release.Mismatch(VERSION)
assert(not problem, problem)

const root: any = table.freeze(setmetatable({}, { __index = resolve }))
const hub: any = (Shared :: any)["Net/Hub"]

hub.LoadServer = function(): any
	return root.Net
end

return root :: Twill
