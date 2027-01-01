--[[
	Inventory (Twill.Kits.Inventory on a client) - shows the items of this player.

		Inventory.Observe(function(bag)
			draw(bag)
		end, screenBag, "Bag")

	The server sends them when Replicate of Data names Inventory.Field.
]]

-- // VARIABLES // --
-- | Modules | --
const Bag = require("../Bag")
const Fields = require("./Fields")
const Replication = require("../Replication")

-- | Configuration | --
const PATH = `{Fields.Key}.{Fields.Inventory}`

-- | Types | --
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

-- | State Management | --
const Inventory = {}

--[[
	The field of player data that holds the items.
]]
Inventory.Field = Fields.Inventory

-- // FUNCTIONS // --
-- | Private | --
--[[
	Returns the path of a container.

	@param container string? -- The container, or nothing for all of them
	@return string -- The path
]]
const function pathOf(container: string?): string
	return if container then `{PATH}.{container}` else PATH
end

-- | Public | --
--[[
	Returns what a container holds.

	@param container string? -- The container, or nothing for a table of all of them
	@return any -- Its Stacks and its Items, or nothing
]]
function Inventory.Get(container: string?): any
	return Replication.Get(pathOf(container))
end

--[[
	Counts an item.

	@param id string -- The item
	@param container string? -- Where, or nothing for everywhere
	@return number -- How many
]]
function Inventory.Count(id: string, container: string?): number
	const held: any = Replication.Get(pathOf(container))
	local count = 0

	for _, contents in if container then { held } else held or {} do
		count += contents.Stacks[id] or 0

		for _, item in contents.Items do
			count += if item.Id == id then 1 else 0
		end
	end

	return count
end

--[[
	Runs a callback with what a container holds now, when it is known, and whenever it changes.

	@param callback (held: any) -> () -- Receives what Get returns
	@param owner Bag? -- Stops it when it closes
	@param container string? -- The container, or nothing for all of them
	@return Connection -- Stops it as well
]]
function Inventory.Observe(callback: (held: any) -> (), owner: Bag.Bag?, container: string?): Replication.Connection
	return Replication.Observe(pathOf(container), callback, owner)
end

-- // INITIALIZATION // --
return table.freeze(Inventory)
