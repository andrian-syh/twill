--[[
	Inventory (Twill.Kits.Inventory on the server) - items that a player holds, none of them twice.

		Inventory.Configure({
			Items = { Wood = {}, Sword = { Unique = true } },
			Containers = { Bag = { Capacity = 40 }, Equipped = { Capacity = 4 } },
			Default = "Bag",
		})

		const isAdded, reason = Inventory.Add(player, "Wood", 5)

	- Counts an item, or keeps each one by itself with what it carries.
	- Keeps items in containers, each with its own room and its own choice of items.
	- Adds, removes, and moves all of a change or nothing, and says why not.
	- Tells about a change once it is certain to stay.
	- Checks saved items for the Validate of Data, and lends its containers to Trade.

	Nothing here waits. To swap one thing for another, do both inside one Data.Transact. A
	trade tells about itself, so OnChanged is silent about what it moves.
]]

-- // VARIABLES // --
-- | Modules | --
const Common = require("./Common")
const Data = require("../Data")
const Holdings = require("@self/Holdings")
const Link = require("../Link")

const Shared: any = Link
const Signal = Shared.Signal

-- | Configuration | --
const FIELD = Shared["Kits/Fields"].Inventory
const USUAL = "Bag"
const OPTIONS = table.freeze({ Items = true, Containers = true, Default = true }) :: any

-- | Types | --
export type Definition = Holdings.Definition
export type Container = Holdings.Container
export type Item = Holdings.Item
export type Contents = Holdings.Contents
export type Kind = Holdings.Kind

--[[
	The items of a game, and where players keep them.

	@field Items -- Every item, by id
	@field Containers -- Every container, by name; one named Bag when left out
	@field Default -- The container that is meant when none is named. Needed when there are several
]]
export type Config = {
	Items: { [string]: Definition },
	Containers: { [string]: Container }?,
	Default: string?,
}

--[[
	How items are added.

	@field Container -- Where to; the usual container when left out
	@field Data -- What a unique item carries, up to 4096 characters as JSON
]]
export type Options = {
	Container: string?,
	Data: { [string]: any }?,
}

--[[
	What OnChanged tells.

	@field Action -- What happened
	@field Key -- The id of a counted item, or the uid of a unique one
	@field Amount -- How many
	@field Container -- Where
	@field To -- Where to, for a move
	@field Made -- The uids of new unique items
]]
export type Change = {
	Action: "added" | "removed" | "moved" | "changed",
	Key: string,
	Amount: number,
	Container: string,
	To: string?,
	Made: { string }?,
}

-- | State Management | --
const Inventory = {}
const rules: Holdings.Rules = { Field = FIELD, Items = {}, Containers = {} }

local isConfigured = false
local usual = USUAL

--[[
	The field of player data that holds the items, for Replicate and Template of Data.
]]
Inventory.Field = FIELD

--[[
	Fires once a change is certain to stay, with the player and a Change.
]]
Inventory.OnChanged = Signal.new() :: typeof(Link.Signal.new())

-- // FUNCTIONS // --
-- | Private | --
--[[
	Tells about a change once it is certain to stay.

	@param player Player -- Whose items changed
	@param change Change -- What changed
]]
const function announce(player: Player, change: Change)
	Data.Defer(player, function()
		Inventory.OnChanged:Fire(player, change)
	end)
end

--[[
	Returns the container that a call means.

	@param data any -- The data
	@param key any -- The id of a counted item, or the uid of a unique one
	@param container string? -- The container that was named
	@return string -- That one, or where the unique item is, or the usual one
]]
const function whereOf(data: any, key: any, container: string?): string
	if container ~= nil then
		return container
	end

	const _, found = Holdings.Find(rules, data, key)

	return found or usual
end

--[[
	Refuses a limit that is none.

	@param value any -- The limit
	@param what string -- What it limits
	@error Bad limit -- Raised for anything but a whole number above zero, or nothing
]]
const function expectLimit(value: any, what: string)
	assert(value == nil or Common.IsWhole(value, 1), `{what} has to be a whole number above zero`)
end

--[[
	Returns the containers of a config.

	@param given any -- What was given
	@return { [string]: Container } -- A copy that cannot be changed
	@error Bad containers -- Raised for some that cannot be used
]]
const function readContainers(given: any): { [string]: Container }
	const containers: { [string]: Container } = {}
	assert(type(given) == "table" and next(given) ~= nil, "Containers of Inventory has to name at least one")

	for name, rule in given do
		assert(
			Common.IsName(name),
			`'{tostring(name)}' cannot name a container; it needs 1 to 64 characters without a dot`
		)
		assert(type(rule) == "table", `the container '{name}' has to be a table`)

		for field in rule do
			assert(
				field == "Capacity" or field == "Accepts",
				`the container '{name}' has no option '{tostring(field)}'`
			)
		end

		expectLimit(rule.Capacity, `Capacity of the container '{name}'`)
		assert(
			rule.Accepts == nil or type(rule.Accepts) == "function",
			`Accepts of the container '{name}' has to be a function`
		)
		containers[name] = table.freeze(table.clone(rule))
	end

	return table.freeze(containers)
end

-- | Public | --
--[[
	Names the items and the containers. Call it once, after Data.Configure.

	@param config Config -- The items, the containers, and which one is meant when none is named
	@error Bad config -- Raised for a config that cannot be used, for a second call, and before Data.Configure
]]
function Inventory.Configure(config: Config)
	const given: any = config
	Common.ExpectConfig("Inventory", isConfigured, given, OPTIONS)
	assert(type(given.Items) == "table", "Items of Inventory has to be a table")
	const items: { [string]: Definition } = {}

	for id, definition in given.Items do
		assert(Common.IsName(id), `'{tostring(id)}' cannot name an item; it needs 1 to 64 characters without a dot`)
		assert(type(definition) == "table", `the item '{id}' has to be a table`)

		for _, flag in { "Unique", "Tradeable" } do
			assert(
				definition[flag] == nil or type(definition[flag]) == "boolean",
				`{flag} of the item '{id}' has to be a boolean`
			)
		end

		expectLimit(definition.Limit, `Limit of the item '{id}'`)
		items[id] = table.freeze(table.clone(definition))
	end

	const containers = readContainers(if given.Containers == nil then { [USUAL] = {} } else given.Containers)
	const first = next(containers)
	const chosen = if given.Default ~= nil then given.Default elseif next(containers, first) == nil then first else nil
	assert(chosen ~= nil and containers[chosen], "Default of Inventory has to name one of its containers")

	rules.Items = table.freeze(items)
	rules.Containers = containers
	usual = chosen
	isConfigured = true
end

-- [ Changes ] --
--[[
	Adds items.

	@param player Player -- The player
	@param id string -- The item
	@param amount number? -- How many, 1 when left out
	@param options Options? -- Where to, and what a unique one carries
	@return boolean -- Whether they were added
	@return string? -- "not loaded", "unknown item", "unknown container", "bad amount", "takes no data", "bad data", "too many", "over limit", "full", "not accepted", or "damaged"
	@return { string }? -- The uids of unique ones
	@error Bad call -- Raised for no player, options that are no table, and before Configure
]]
function Inventory.Add(player: Player, id: string, amount: number?, options: Options?): (boolean, string?, { string }?)
	const data = Common.DataOf(player, isConfigured, "Inventory.Add")
	assert(options == nil or type(options) == "table", "Inventory.Add expects a table of options, or nothing")

	if not data then
		return false, "not loaded", nil
	end

	const count = if amount == nil then 1 else amount
	const container = if options and options.Container ~= nil then options.Container else usual
	const isAdded, refusal, made =
		Holdings.Add(rules, data, id, count, container, if options then options.Data else nil)

	if isAdded then
		announce(player, { Action = "added", Key = id, Amount = count, Container = container, Made = made })
	end

	return isAdded, refusal, made
end

--[[
	Removes items.

	@param player Player -- The player
	@param key string -- The id of a counted item, or the uid of a unique one
	@param amount number? -- How many, 1 when left out
	@param container string? -- Where from, or nothing for where a unique one is, and for the usual one
	@return boolean -- Whether they were removed
	@return string? -- "not loaded", "unknown container", "bad amount", "needs unique id", "one at a time", "not enough", "not found", or "damaged"
	@error Bad call -- Raised for no player, and before Configure
]]
function Inventory.Remove(player: Player, key: string, amount: number?, container: string?): (boolean, string?)
	const data = Common.DataOf(player, isConfigured, "Inventory.Remove")

	if not data then
		return false, "not loaded"
	end

	const count = if amount == nil then 1 else amount
	const from = whereOf(data, key, container)
	const isRemoved, refusal = Holdings.Remove(rules, data, key, count, from)

	if isRemoved then
		announce(player, { Action = "removed", Key = key, Amount = count, Container = from })
	end

	return isRemoved, refusal
end

--[[
	Moves items to another container.

	@param player Player -- The player
	@param key string -- The id of a counted item, or the uid of a unique one
	@param to string -- Where to
	@param amount number? -- How many, 1 when left out
	@param from string? -- Where from, or nothing for where a unique one is, and for the usual one
	@return boolean -- Whether they were moved
	@return string? -- What Add and Remove answer, or "same container"
	@error Bad call -- Raised for no player, and before Configure
]]
function Inventory.Move(player: Player, key: string, to: string, amount: number?, from: string?): (boolean, string?)
	const data = Common.DataOf(player, isConfigured, "Inventory.Move")

	if not data then
		return false, "not loaded"
	end

	const count = if amount == nil then 1 else amount
	const source = whereOf(data, key, from)
	const isMoved, refusal = Holdings.Move(rules, data, key, count, source, to)

	if isMoved then
		announce(player, { Action = "moved", Key = key, Amount = count, Container = source, To = to })
	end

	return isMoved, refusal
end

--[[
	Gives a unique item other data.

	@param player Player -- The player
	@param uid string -- The item
	@param itemData { [string]: any }? -- What it carries from now on, or nothing
	@return boolean -- Whether it was changed
	@return string? -- "not loaded", "not found", "bad data", or "damaged"
	@error Bad call -- Raised for no player, and before Configure
]]
function Inventory.SetData(player: Player, uid: string, itemData: { [string]: any }?): (boolean, string?)
	const data = Common.DataOf(player, isConfigured, "Inventory.SetData")

	if not data then
		return false, "not loaded"
	end

	const container = whereOf(data, uid, nil)
	const isChanged, refusal = Holdings.SetData(rules, data, uid, itemData)

	if isChanged then
		announce(player, { Action = "changed", Key = uid, Amount = 1, Container = container })
	end

	return isChanged, refusal
end

-- [ Reads ] --
--[[
	Counts an item.

	@param player Player -- The player
	@param id string -- The item
	@param container string? -- Where, or nothing for everywhere
	@return number -- How many
	@error Bad call -- Raised for no player, and before Configure
]]
function Inventory.Count(player: Player, id: string, container: string?): number
	return Holdings.Count(rules, Common.DataOf(player, isConfigured, "Inventory.Count") or {}, id, container)
end

--[[
	Tells whether a player has so many of an item, in all containers together.

	@param player Player -- The player
	@param id string -- The item
	@param amount number? -- How many, 1 when left out
	@return boolean -- Whether they do
	@error Bad call -- Raised for no player, and before Configure
]]
function Inventory.Has(player: Player, id: string, amount: number?): boolean
	const data = Common.DataOf(player, isConfigured, "Inventory.Has")

	return data ~= nil and Holdings.Count(rules, data, id) >= (if amount == nil then 1 else amount)
end

--[[
	Finds a unique item. Read it only, and change it with SetData.

	@param player Player -- The player
	@param uid string -- The item
	@return Item? -- What it is, or nothing
	@return string? -- The container it is in
	@error Bad call -- Raised for no player, and before Configure
]]
function Inventory.Find(player: Player, uid: string): (Item?, string?)
	return Holdings.Find(rules, Common.DataOf(player, isConfigured, "Inventory.Find") or {}, uid)
end

--[[
	Returns what a container holds. Read it only.

	@param player Player -- The player
	@param container string? -- The container, or nothing for the usual one
	@return Contents? -- Its Stacks and its Items, or nothing without data
	@error Bad call -- Raised for no player, and before Configure
]]
function Inventory.Get(player: Player, container: string?): Contents?
	const data = Common.DataOf(player, isConfigured, "Inventory.Get")

	return if data then Holdings.Contents(rules, data, container or usual) else nil
end

--[[
	Returns what Configure said about an item.

	@param id string -- The item
	@return Definition? -- Its definition, which cannot be changed, or nothing
]]
function Inventory.Definition(id: string): Definition?
	return rules.Items[id]
end

--[[
	Checks the saved items of some data, for the Validate of Data.

	@param data { [string]: any } -- The data
	@return boolean -- Whether they are sound
	@return string? -- What is wrong, in a sentence for the log
]]
function Inventory.Check(data: { [string]: any }): (boolean, string?)
	return Holdings.Check(rules, data)
end

-- [ Trading ] --
--[[
	Lends the counted items of a container to Trade.

	@param container string? -- The container, or nothing for the usual one
	@return Kind -- What the Kinds of Trade take
	@error Unknown container -- Raised for a name that Configure does not have
]]
function Inventory.Stacks(container: string?): Kind
	assert(rules.Containers[container or usual], `Inventory has no container '{tostring(container or usual)}'`)

	return Holdings.Stacks(rules, container or usual)
end

--[[
	Lends the unique items of a container to Trade.

	@param container string? -- The container, or nothing for the usual one
	@return Kind -- What the Kinds of Trade take
	@error Unknown container -- Raised for a name that Configure does not have
]]
function Inventory.Uniques(container: string?): Kind
	assert(rules.Containers[container or usual], `Inventory has no container '{tostring(container or usual)}'`)

	return Holdings.Uniques(rules, container or usual)
end

-- // INITIALIZATION // --
return table.freeze(Inventory)
