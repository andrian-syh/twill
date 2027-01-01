--[[
	Common - what the kits share: names, whole numbers, and the data of a player.
]]

-- // VARIABLES // --
-- | Modules | --
const Data = require("../Data")

-- | Configuration | --
const LONGEST_NAME = 64
const LARGEST = 2 ^ 53

-- | Types | --
--[[
	How Trade reads and moves one sort of thing. Has, Take, and Give must not wait.

	@field Has -- Says whether a side has so many
	@field Take -- Takes it out of the data of one side, and returns what Give needs
	@field Give -- Puts it into the data of the other side. An error refuses the trade
	@field Describe -- Returns what the other player sees of it
	@field Named -- false when an offer needs no Id, as for a currency
	@field Single -- true when each Id can be offered once
]]
export type Kind = {
	Has: (data: { [string]: any }, id: string, amount: number) -> boolean,
	Take: (data: { [string]: any }, id: string, amount: number) -> any,
	Give: (data: { [string]: any }, id: string, amount: number, taken: any) -> (),
	Describe: ((data: { [string]: any }, id: string) -> any)?,
	Named: boolean?,
	Single: boolean?,
}

-- | State Management | --
const Common = { Largest = LARGEST }

-- // FUNCTIONS // --
-- | Public | --
--[[
	Tells whether a text can name something that is replicated under it.

	@param name any -- The text
	@return boolean -- True for 1 to 64 characters without a dot
]]
function Common.IsName(name: any): boolean
	return type(name) == "string"
		and name ~= ""
		and #name <= LONGEST_NAME
		and utf8.len(name) ~= nil
		and not string.find(name, ".", 1, true)
end

--[[
	Tells whether a value is a whole number that is counted exactly.

	@param value any -- The value
	@param least number -- The lowest one that counts
	@return boolean -- Whether it is
]]
function Common.IsWhole(value: any, least: number): boolean
	return type(value) == "number" and value % 1 == 0 and value >= least and value <= LARGEST
end

--[[
	Refuses a kit that is configured twice, or before Data.

	@param name string -- The kit
	@param isConfigured boolean -- Whether it is configured
	@param config any -- What it was given
	@param options { [string]: boolean } -- The options there are
	@error Bad call -- Raised for either, for no table, and for another option
]]
function Common.ExpectConfig(name: string, isConfigured: boolean, config: any, options: { [string]: boolean })
	assert(not isConfigured, `{name}.Configure was called already`)
	assert(pcall(Data.Versions, 1, nil), `{name}.Configure was called before Data.Configure`)
	assert(type(config) == "table", `{name}.Configure expects a table`)

	for field in config do
		assert(options[field], `{name}.Configure has no option '{tostring(field)}'`)
	end
end

--[[
	Returns the data of a player for a function of a kit.

	@param player any -- The player
	@param isConfigured boolean -- Whether the kit is configured
	@param from string -- The kit and the function
	@return any -- Their data, or nothing when it is not here
	@error Bad call -- Raised when it is no player, and before Configure
]]
function Common.DataOf(player: any, isConfigured: boolean, from: string): any
	if not isConfigured then
		error(`{from} was called before Configure`, 3)
	elseif typeof(player) ~= "Instance" or not (player :: Instance):IsA("Player") then
		error(`{from} expects a player`, 3)
	end

	return Data.Get(player)
end

--[[
	Tells whether a transaction of a player is open, which can still take everything back.

	@param player Player -- The player
	@return boolean -- Whether one is
]]
function Common.IsInTransaction(player: Player): boolean
	local isOpen = true
	Data.Defer(player, function()
		isOpen = false
	end)

	return isOpen
end

-- // INITIALIZATION // --
return table.freeze(Common)
