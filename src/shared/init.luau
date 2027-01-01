--[[
	Twill (ReplicatedStorage.Twill) - the shared half, and the way in for a client.

		const Twill = require("@game/ReplicatedStorage/Twill")
		const bag = Twill.Bag.new()

	Every client can read what is in this module, so it never names the server
	half and never holds a secret.

	- Loads a module the first time it is named, so an unused one costs nothing.
	- Refuses a name it does not have, instead of answering nothing.
]]

-- // VARIABLES // --
-- | Modules | --
const Release = require("@self/Release")

-- | Configuration | --
const MODULES = table.freeze({
	Admin = true,
	Async = true,
	Authorization = true,
	Bag = true,
	BigNumber = true,
	Chance = true,
	Compress = true,
	Error = true,
	Format = true,
	Kits = true,
	Lifecycle = true,
	Limit = true,
	Log = true,
	Loop = true,
	Navigation = true,
	Net = true,
	Pool = true,
	Replication = true,
	Schema = true,
	Scope = true,
	Serialize = true,
	Signal = true,
	Tree = true,
	Tween = true,
	Watch = true,
} :: { [any]: boolean })
const INTERNAL = table.freeze({
	["Admin/Catalog"] = true,
	["Admin/Gate"] = true,
	["Admin/Values"] = true,
	["Kits/Fields"] = true,
	["Kits/Reward/Calendar"] = true,
	["Kits/Trade/Remotes"] = true,
	["Net/Codec"] = true,
	["Net/Hub"] = true,
	["Net/Message"] = true,
	["Net/Stats"] = true,
	["Replication/Delta"] = true,
	["Replication/Packets"] = true,
} :: { [any]: boolean })

-- | Types | --
export type Twill = {
	Version: string,
	Release: typeof(Release),

	Admin: typeof(require("@self/Admin")),
	Async: typeof(require("@self/Async")),
	Authorization: typeof(require("@self/Authorization")),
	Bag: typeof(require("@self/Bag")),
	BigNumber: typeof(require("@self/BigNumber")),
	Chance: typeof(require("@self/Chance")),
	Compress: typeof(require("@self/Compress")),
	Error: typeof(require("@self/Error")),
	Format: typeof(require("@self/Format")),
	Kits: typeof(require("@self/Kits")),
	Lifecycle: typeof(require("@self/Lifecycle")),
	Limit: typeof(require("@self/Limit")),
	Log: typeof(require("@self/Log")),
	Loop: typeof(require("@self/Loop")),
	Navigation: typeof(require("@self/Navigation")),
	Net: typeof(require("@self/Net")),
	Pool: typeof(require("@self/Pool")),
	Replication: typeof(require("@self/Replication")),
	Schema: typeof(require("@self/Schema")),
	Scope: typeof(require("@self/Scope")),
	Serialize: typeof(require("@self/Serialize")),
	Signal: typeof(require("@self/Signal")),
	Tree: typeof(require("@self/Tree")),
	Tween: typeof(require("@self/Tween")),
	Watch: typeof(require("@self/Watch")),
}

-- | State Management | --
const loaded: { [string]: any } = {
	Version = Release.Version,
	Release = Release,
}

-- // FUNCTIONS // --
-- | Private | --
--[[
	Loads a module by name and keeps it for the next time.

	@param name any -- The name that was asked for
	@return any -- The module
	@error Unknown -- Raised when this half has no such module
]]
const function resolve(_: any, name: any): any
	const known = loaded[name]

	if known ~= nil then
		return known
	end

	if not MODULES[name] and not INTERNAL[name] then
		error(`[Twill] this half has no '{tostring(name)}'; a server module is reached through the server half only`, 2)
	end

	local source: any = script

	for _, step in string.split(name, "/") do
		source = source:FindFirstChild(step)
	end

	const module = (require :: any)(source)
	loaded[name] = module

	return module
end

-- // INITIALIZATION // --
return (table.freeze(setmetatable({}, { __index = resolve })) :: any) :: Twill
