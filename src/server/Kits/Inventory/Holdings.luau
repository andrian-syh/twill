--[[
	Holdings - the rules of Inventory, over plain tables.

	Each change checks everything, and then writes. A reason is a fixed code. A counted item
	is one number under its id, and a unique one is an entry of its own under a uid.
]]

-- // VARIABLES // --
-- | Services | --
const HttpService = game:GetService("HttpService")

-- | Modules | --
const Common = require("../Common")
const Prompt = require("../../Store/Prompt")
const Shared: any = require("../../Link")

const Delta = Shared["Replication/Delta"]
const Serialize = Shared.Serialize

-- | Configuration | --
const LARGEST = 2 ^ 53
const MOST_NEW = 100
const MOST_DATA_CHARACTERS = 4096
const EMPTY = table.freeze({ Stacks = table.freeze({}), Items = table.freeze({}) })

-- | Types | --
export type Data = { [string]: any }

--[[
	What an item is. A game can add fields of its own, and read them with Inventory.Definition.

	@field Unique -- Whether each one has an id and data of its own, instead of being counted
	@field Limit -- How many a player can hold, in all containers together. No limit when left out
	@field Tradeable -- false keeps it out of trades
]]
export type Definition = {
	Unique: boolean?,
	Limit: number?,
	Tradeable: boolean?,
	[string]: any,
}

--[[
	Where items are kept.

	@field Capacity -- How many stacks and unique items fit. No limit when left out
	@field Accepts -- Says whether an item may go in. It must not wait
]]
export type Container = {
	Capacity: number?,
	Accepts: ((id: string, definition: Definition) -> boolean)?,
}

--[[
	A unique item.

	@field Id -- Which item it is
	@field Data -- What it carries
]]
export type Item = {
	Id: string,
	Data: { [string]: any }?,
}

--[[
	What a container holds. Read it only.

	@field Stacks -- How many of each counted item
	@field Items -- The unique items, by uid
]]
export type Contents = {
	Stacks: { [string]: number },
	Items: { [string]: Item },
}

export type Rules = {
	Field: string,
	Items: { [string]: Definition },
	Containers: { [string]: Container },
}

export type Kind = Common.Kind

-- | State Management | --
const Holdings = {}

-- // FUNCTIONS // --
-- | Private | --
--[[
	Tells whether a value is an amount.

	@param value any -- The value
	@return boolean -- True for a whole number from 1 that is counted exactly
]]
const function isAmount(value: any): boolean
	return type(value) == "number" and value % 1 == 0 and value >= 1 and value <= LARGEST
end

--[[
	Returns what a container holds.

	@param rules Rules -- The rules
	@param data Data -- The data
	@param container string -- The container
	@return Contents? -- What it holds, or nothing when it is damaged
]]
const function look(rules: Rules, data: Data, container: string): Contents?
	const all = data[rules.Field]
	const held = if type(all) == "table" then all[container] else nil

	if all == nil or (type(all) == "table" and held == nil) then
		return EMPTY :: any
	end

	return if type(held) == "table" and type(held.Stacks) == "table" and type(held.Items) == "table" then held else nil
end

--[[
	Returns a container to write into, and makes it the first time.

	@param rules Rules -- The rules
	@param data Data -- The data
	@param container string -- The container
	@return Contents -- What it holds
]]
const function open(rules: Rules, data: Data, container: string): Contents
	const all = data[rules.Field] or {}
	data[rules.Field] = all
	all[container] = all[container] or { Stacks = {}, Items = {} }

	return all[container]
end

--[[
	Returns the stack of an item.

	@param contents Contents -- What a container holds
	@param id string -- The item
	@return number? -- How many, 0 for none, or nothing when it is damaged
]]
const function stackOf(contents: Contents, id: string): number?
	const count = contents.Stacks[id]

	return if count == nil then 0 elseif isAmount(count) then count else nil
end

--[[
	Counts an item in one container.

	@param contents Contents -- What it holds
	@param id string -- The item
	@return number -- How many
]]
const function countIn(contents: Contents, id: string): number
	local count = stackOf(contents, id) or 0

	for _, item in contents.Items do
		count += if type(item) == "table" and item.Id == id then 1 else 0
	end

	return count
end

--[[
	Says why a container does not take an item.

	@param rules Rules -- The rules
	@param id string -- The item
	@param container string -- The container
	@param contents Contents -- What it holds
	@param places number -- How many places the item needs there
	@return string? -- Why not, or nothing when it does
]]
const function refusalOf(rules: Rules, id: string, container: string, contents: Contents, places: number): string?
	const rule = rules.Containers[container]

	if rule.Accepts then
		const hasAnswered, isWelcome = Prompt.Call(rule.Accepts :: any, id, rules.Items[id])

		if not hasAnswered or isWelcome ~= true then
			return "not accepted"
		end
	end

	if places > 0 and rule.Capacity then
		local used = 0

		for _ in contents.Stacks do
			used += 1
		end

		for _ in contents.Items do
			used += 1
		end

		if used + places > rule.Capacity then
			return "full"
		end
	end

	return nil
end

--[[
	Tells whether an item can carry something.

	@param itemData any -- What it should carry
	@return boolean -- True for nothing, and for a small table that can be stored
]]
const function canCarry(itemData: any): boolean
	if itemData == nil then
		return true
	elseif type(itemData) ~= "table" or Serialize.FindUnstorable(itemData) then
		return false
	end

	return #HttpService:JSONEncode(itemData) <= MOST_DATA_CHARACTERS
end

--[[
	Puts an item that exists into a container.

	@param rules Rules -- The rules
	@param data Data -- The data
	@param container string -- The container
	@param uid string -- The item
	@param item any -- What it is
	@param isNew boolean -- Whether this player did not have it
	@return string? -- Why not, or nothing when it is there
]]
const function put(rules: Rules, data: Data, container: string, uid: string, item: any, isNew: boolean): string?
	const definition = if type(item) == "table" then rules.Items[item.Id] else nil
	const contents = look(rules, data, container)

	if not definition or not definition.Unique then
		return "unknown item"
	elseif not contents or contents.Items[uid] ~= nil then
		return "damaged"
	elseif isNew and definition.Limit and Holdings.Count(rules, data, item.Id) >= definition.Limit then
		return "over limit"
	end

	const refusal = refusalOf(rules, item.Id, container, contents, 1)

	if not refusal then
		open(rules, data, container).Items[uid] = item
	end

	return refusal
end

-- | Public | --
-- [ Changes ] --
--[[
	Adds items.

	@param rules Rules -- The rules
	@param data Data -- The data
	@param id string -- The item
	@param amount number -- How many
	@param container string -- Where to
	@param itemData any -- What a unique one carries
	@return boolean -- Whether they were added
	@return string? -- Why not
	@return { string }? -- The uids of unique ones
]]
function Holdings.Add(
	rules: Rules,
	data: Data,
	id: string,
	amount: number,
	container: string,
	itemData: any
): (boolean, string?, { string }?)
	const definition = rules.Items[id]

	if not definition then
		return false, "unknown item", nil
	elseif not rules.Containers[container] then
		return false, "unknown container", nil
	elseif not isAmount(amount) then
		return false, "bad amount", nil
	elseif itemData ~= nil and not definition.Unique then
		return false, "takes no data", nil
	elseif not canCarry(itemData) then
		return false, "bad data", nil
	elseif definition.Unique and amount > MOST_NEW then
		return false, "too many", nil
	end

	const contents = look(rules, data, container)
	const held = if contents then stackOf(contents, id) else nil

	if not contents or not held then
		return false, "damaged", nil
	elseif
		amount > LARGEST - held or (definition.Limit and amount > definition.Limit - Holdings.Count(rules, data, id))
	then
		return false, "over limit", nil
	end

	const places = if definition.Unique then amount elseif held == 0 then 1 else 0
	const refusal = refusalOf(rules, id, container, contents, places)

	if refusal then
		return false, refusal, nil
	end

	const target = open(rules, data, container)

	if not definition.Unique then
		target.Stacks[id] = held + amount
		return true, nil, nil
	end

	const made: { string } = {}

	for index = 1, amount do
		const uid = (string.gsub(HttpService:GenerateGUID(false), "-", ""))
		target.Items[uid] = { Id = id, Data = Delta.Copy(itemData) }
		made[index] = uid
	end

	return true, nil, made
end

--[[
	Removes items.

	@param rules Rules -- The rules
	@param data Data -- The data
	@param key string -- The id of a counted item, or the uid of a unique one
	@param amount number -- How many
	@param container string -- Where from
	@return boolean -- Whether they were removed
	@return string? -- Why not
	@return Item? -- The unique one that is gone
]]
function Holdings.Remove(
	rules: Rules,
	data: Data,
	key: string,
	amount: number,
	container: string
): (boolean, string?, Item?)
	const definition = rules.Items[key]
	const contents = look(rules, data, container)

	if not rules.Containers[container] then
		return false, "unknown container", nil
	elseif not isAmount(amount) then
		return false, "bad amount", nil
	elseif definition and definition.Unique then
		return false, "needs unique id", nil
	elseif not contents then
		return false, "damaged", nil
	elseif definition then
		const held = stackOf(contents, key)

		if not held then
			return false, "damaged", nil
		elseif held < amount then
			return false, "not enough", nil
		end

		contents.Stacks[key] = if held == amount then nil :: any else held - amount
		return true, nil, nil
	end

	const item = contents.Items[key]

	if amount ~= 1 then
		return false, "one at a time", nil
	elseif item == nil then
		return false, "not found", nil
	end

	contents.Items[key] = nil

	return true, nil, item
end

--[[
	Moves items to another container.

	@param rules Rules -- The rules
	@param data Data -- The data
	@param key string -- The id of a counted item, or the uid of a unique one
	@param amount number -- How many
	@param from string -- Where from
	@param to string -- Where to
	@return boolean -- Whether they were moved
	@return string? -- Why not
]]
function Holdings.Move(
	rules: Rules,
	data: Data,
	key: string,
	amount: number,
	from: string,
	to: string
): (boolean, string?)
	const definition = rules.Items[key]
	const source = look(rules, data, from)
	const target = look(rules, data, to)

	if not rules.Containers[from] or not rules.Containers[to] then
		return false, "unknown container"
	elseif from == to then
		return false, "same container"
	elseif not isAmount(amount) then
		return false, "bad amount"
	elseif definition and definition.Unique then
		return false, "needs unique id"
	elseif not source or not target then
		return false, "damaged"
	elseif definition then
		const held = stackOf(source, key)
		const there = stackOf(target, key)

		if not held or not there then
			return false, "damaged"
		elseif held < amount then
			return false, "not enough"
		elseif amount > LARGEST - there then
			return false, "over limit"
		end

		const refusal = refusalOf(rules, key, to, target, if there == 0 then 1 else 0)

		if refusal then
			return false, refusal
		end

		source.Stacks[key] = if held == amount then nil :: any else held - amount
		open(rules, data, to).Stacks[key] = there + amount
		return true, nil
	end

	const item = source.Items[key]

	if amount ~= 1 then
		return false, "one at a time"
	elseif item == nil then
		return false, "not found"
	end

	const refusal = put(rules, data, to, key, item, false)

	if refusal then
		return false, refusal
	end

	source.Items[key] = nil

	return true, nil
end

--[[
	Gives a unique item other data.

	@param rules Rules -- The rules
	@param data Data -- The data
	@param uid string -- The item
	@param itemData any -- What it carries from now on, or nothing
	@return boolean -- Whether it was changed
	@return string? -- Why not
]]
function Holdings.SetData(rules: Rules, data: Data, uid: string, itemData: any): (boolean, string?)
	const item: any = Holdings.Find(rules, data, uid)

	if item == nil then
		return false, "not found"
	elseif type(item) ~= "table" then
		return false, "damaged"
	elseif not canCarry(itemData) then
		return false, "bad data"
	end

	item.Data = Delta.Copy(itemData)

	return true, nil
end

-- [ Reads ] --
--[[
	Returns what a container holds.

	@param rules Rules -- The rules
	@param data Data -- The data
	@param container string -- The container
	@return Contents? -- What it holds, or nothing when it is damaged
]]
function Holdings.Contents(rules: Rules, data: Data, container: string): Contents?
	return look(rules, data, container)
end

--[[
	Counts an item.

	@param rules Rules -- The rules
	@param data Data -- The data
	@param id string -- The item
	@param container string? -- Where, or nothing for everywhere
	@return number -- How many
]]
function Holdings.Count(rules: Rules, data: Data, id: string, container: string?): number
	local count = 0

	for name in rules.Containers do
		const contents = if container == nil or container == name then look(rules, data, name) else nil
		count += if contents then countIn(contents, id) else 0
	end

	return count
end

--[[
	Finds a unique item.

	@param rules Rules -- The rules
	@param data Data -- The data
	@param uid string -- The item
	@return Item? -- What it is, or nothing
	@return string? -- The container it is in
]]
function Holdings.Find(rules: Rules, data: Data, uid: string): (Item?, string?)
	for name in rules.Containers do
		const contents = look(rules, data, name)
		const item = if contents then contents.Items[uid] else nil

		if item ~= nil then
			return item, name
		end
	end

	return nil, nil
end

--[[
	Checks everything that is held, also in containers that the game does not have any more.

	@param rules Rules -- The rules
	@param data Data -- The data
	@return boolean -- Whether it is sound
	@return string? -- What is wrong, in a sentence
]]
function Holdings.Check(rules: Rules, data: Data): (boolean, string?)
	const all = data[rules.Field]
	const seen: { [string]: boolean } = {}

	if all ~= nil and type(all) ~= "table" then
		return false, `'{rules.Field}' is a {type(all)} and not a table`
	end

	for name in all or {} do
		const place = `{rules.Field}.{tostring(name)}`
		const contents = look(rules, data, name)

		if type(name) ~= "string" or not contents then
			return false, `'{place}' is no container`
		end

		for id in contents.Stacks do
			if type(id) ~= "string" or not stackOf(contents, id) then
				return false, `'{place}' has a wrong count of '{tostring(id)}'`
			end
		end

		for uid, item: any in contents.Items do
			const isSound = type(uid) == "string"
				and type(item) == "table"
				and type(item.Id) == "string"
				and (item.Data == nil or type(item.Data) == "table")

			if not isSound then
				return false, `'{place}' has a broken item '{tostring(uid)}'`
			elseif seen[uid] then
				return false, `the item '{uid}' is there twice`
			end

			seen[uid] = true
		end
	end

	return true, nil
end

-- [ Trading ] --
--[[
	Makes the counted items of a container something that players can trade.

	@param rules Rules -- The rules
	@param container string -- The container
	@return Kind -- How a trade counts, takes, and gives them
]]
function Holdings.Stacks(rules: Rules, container: string): Kind
	return (
		table.freeze({
			Named = true,
			Single = false,

			Has = function(data: Data, id: string, amount: number): boolean
				const definition = rules.Items[id]
				const contents = look(rules, data, container)
				const isOpen = definition ~= nil and not definition.Unique and definition.Tradeable ~= false

				return isOpen and contents ~= nil and (stackOf(contents, id) or 0) >= amount
			end,

			Take = function(data: Data, id: string, amount: number): any
				const isTaken, reason = Holdings.Remove(rules, data, id, amount, container)

				if not isTaken then
					error(reason, 0)
				end

				return amount
			end,

			Give = function(data: Data, id: string, amount: number)
				const isGiven, reason = Holdings.Add(rules, data, id, amount, container, nil)

				if not isGiven then
					error(reason, 0)
				end
			end,
		}) :: any
	) :: Kind
end

--[[
	Makes the unique items of a container something that players can trade. An item keeps
	its uid and what it carries.

	@param rules Rules -- The rules
	@param container string -- The container
	@return Kind -- How a trade finds, takes, gives, and shows them
]]
function Holdings.Uniques(rules: Rules, container: string): Kind
	const function find(data: Data, uid: string): any
		const contents = look(rules, data, container)
		const item: any = if contents then contents.Items[uid] else nil

		return if type(item) == "table" then item else nil
	end

	return (
		table.freeze({
			Named = true,
			Single = true,

			Has = function(data: Data, uid: string): boolean
				const item = find(data, uid)
				const definition = if item then rules.Items[item.Id] else nil

				return definition ~= nil and definition.Unique == true and definition.Tradeable ~= false
			end,

			Take = function(data: Data, uid: string): any
				const isTaken, reason, item = Holdings.Remove(rules, data, uid, 1, container)

				if not isTaken then
					error(reason, 0)
				end

				return item
			end,

			Give = function(data: Data, uid: string, _amount: number, taken: any)
				const refusal = put(rules, data, container, uid, taken, true)

				if refusal then
					error(refusal, 0)
				end
			end,

			Describe = function(data: Data, uid: string): any
				return (find(data, uid))
			end,
		}) :: any
	) :: Kind
end

-- // INITIALIZATION // --
return table.freeze(Holdings)
