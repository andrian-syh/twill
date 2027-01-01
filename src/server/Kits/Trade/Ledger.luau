--[[
	Ledger - what can be traded, and how it changes hands, over plain tables.

	A trade is tried on copies first. Whatever goes wrong afterwards puts both sides back.
]]

-- // VARIABLES // --
-- | Modules | --
const Common = require("../Common")
const Shared: any = require("../../Link")
const Snapshot = require("../../Data/Snapshot")

const Delta = Shared["Replication/Delta"]

-- | Configuration | --
const LARGEST = 2 ^ 53

-- | Types | --
export type Data = { [string]: any }

--[[
	One thing in an offer.

	@field Kind -- The name that Kinds gives it
	@field Id -- Which one, or empty text for a currency
	@field Amount -- How many
]]
export type Entry = {
	Kind: string,
	Id: string,
	Amount: number,
}

export type Kind = Common.Kind

-- | State Management | --
const Ledger = {}

-- // FUNCTIONS // --
-- | Private | --
--[[
	Returns a table in some data, and makes it the first time.

	@param data Data -- The data
	@param field string -- Where it is
	@return { [any]: any } -- The table
	@error damaged -- Raised when something else is there
]]
const function openIn(data: Data, field: string): { [any]: any }
	const held = if data[field] == nil then {} else data[field]

	if type(held) ~= "table" then
		error("damaged", 0)
	end

	data[field] = held

	return held
end

--[[
	Adds to a number.

	@param current any -- The number, or nothing
	@param amount number -- What to add
	@return number -- The sum
	@error damaged, over limit -- Raised when it is no number, and when the sum is not exact any more
]]
const function sum(current: any, amount: number): number
	if current ~= nil and (type(current) ~= "number" or current ~= current) then
		error("damaged", 0)
	elseif amount > LARGEST - (current or 0) then
		error("over limit", 0)
	end

	return (current or 0) + amount
end

--[[
	Refuses anything but the name of a field.

	@param field any -- The name
	@param from string -- The function that was called
	@error Bad name -- Raised when it is none
]]
const function expectField(field: any, from: string)
	if type(field) ~= "string" or field == "" then
		error(`Trade.{from} expects the name of a field`, 3)
	end
end

--[[
	Takes what a side gives.

	@param data Data -- The side
	@param entries { Entry } -- What it gives
	@param kinds { [string]: Kind } -- The kinds
	@return { any } -- What each entry was
]]
const function take(data: Data, entries: { Entry }, kinds: { [string]: Kind }): { any }
	const taken: { any } = {}

	for index, entry in entries do
		taken[index] = kinds[entry.Kind].Take(data, entry.Id, entry.Amount)
	end

	return taken
end

--[[
	Gives a side what the other one gave.

	@param data Data -- The side
	@param entries { Entry } -- What it gets
	@param taken { any } -- What each entry was
	@param kinds { [string]: Kind } -- The kinds
]]
const function give(data: Data, entries: { Entry }, taken: { any }, kinds: { [string]: Kind })
	for index, entry in entries do
		kinds[entry.Kind].Give(data, entry.Id, entry.Amount, taken[index])
	end
end

-- | Public | --
-- [ Kinds ] --
--[[
	Makes a number in the data something that can be traded.

	@param field string -- Where it is
	@return Kind -- The kind
	@error Bad name -- Raised for anything but a name
]]
function Ledger.Currency(field: string): Kind
	expectField(field, "Currency")

	return (
		table.freeze({
			Named = false,
			Single = false,

			Has = function(data: Data, _id: string, amount: number): boolean
				return type(data[field]) == "number" and data[field] >= amount
			end,

			Take = function(data: Data, _id: string, amount: number): any
				data[field] -= amount
				return amount
			end,

			Give = function(data: Data, _id: string, amount: number)
				data[field] = sum(data[field], amount)
			end,
		}) :: any
	) :: Kind
end

--[[
	Makes a table of counts something that can be traded.

	@param field string -- Where it is
	@return Kind -- The kind
	@error Bad name -- Raised for anything but a name
]]
function Ledger.Stack(field: string): Kind
	expectField(field, "Stack")

	return (
		table.freeze({
			Named = true,
			Single = false,

			Has = function(data: Data, id: string, amount: number): boolean
				const held = data[field]
				return type(held) == "table" and type(held[id]) == "number" and held[id] >= amount
			end,

			Take = function(data: Data, id: string, amount: number): any
				const left = data[field][id] - amount
				data[field][id] = if left == 0 then nil else left
				return amount
			end,

			Give = function(data: Data, id: string, amount: number)
				const held = openIn(data, field)
				held[id] = sum(held[id], amount)
			end,
		}) :: any
	) :: Kind
end

--[[
	Makes a table with one value for each id something that can be traded.

	@param field string -- Where it is
	@return Kind -- The kind
	@error Bad name -- Raised for anything but a name
]]
function Ledger.Unique(field: string): Kind
	expectField(field, "Unique")

	return (
		table.freeze({
			Named = true,
			Single = true,

			Has = function(data: Data, id: string): boolean
				return type(data[field]) == "table" and data[field][id] ~= nil
			end,

			Take = function(data: Data, id: string): any
				const value = data[field][id]
				data[field][id] = nil
				return value
			end,

			Give = function(data: Data, id: string, _amount: number, taken: any)
				const held = openIn(data, field)

				if held[id] ~= nil then
					error("over limit", 0)
				end

				held[id] = taken
			end,

			Describe = function(data: Data, id: string): any
				return if type(data[field]) == "table" then data[field][id] else nil
			end,
		}) :: any
	) :: Kind
end

-- [ Offers ] --
--[[
	Reads an offer that came from a client, with one entry for each thing.

	@param entries any -- What came
	@param kinds { [string]: Kind } -- The kinds
	@param most number -- How many entries it may have
	@return { Entry }? -- The offer, or nothing
	@return string? -- "bad offer", or "offer too long"
]]
function Ledger.Read(entries: any, kinds: { [string]: Kind }, most: number): ({ Entry }?, string?)
	const offer: { Entry } = {}
	const places: { [string]: Entry } = {}

	if type(entries) ~= "table" then
		return nil, "bad offer"
	elseif #entries > most then
		return nil, "offer too long"
	end

	for index = 1, #entries do
		const given = entries[index]
		const kind: any = if type(given) == "table" then kinds[given.Kind] else nil
		const isEntry = kind ~= nil
			and type(given.Id) == "string"
			and (given.Id ~= "") == (kind.Named ~= false)
			and type(given.Amount) == "number"
			and given.Amount % 1 == 0
			and given.Amount >= 1
			and given.Amount <= LARGEST

		if not isEntry then
			return nil, "bad offer"
		end

		const place = `{given.Kind}\0{given.Id}`
		const entry = places[place] or { Kind = given.Kind, Id = given.Id, Amount = 0 }

		if given.Amount > (if kind.Single then 1 else LARGEST) - entry.Amount then
			return nil, "bad offer"
		elseif entry.Amount == 0 then
			places[place] = entry
			table.insert(offer, entry)
		end

		entry.Amount += given.Amount
	end

	return offer, nil
end

--[[
	Tells whether some data holds all of an offer.

	@param data Data -- The data
	@param entries { Entry } -- The offer
	@param kinds { [string]: Kind } -- The kinds
	@return boolean -- Whether it does
]]
function Ledger.Covers(data: Data, entries: { Entry }, kinds: { [string]: Kind }): boolean
	for _, entry in entries do
		if kinds[entry.Kind].Has(data, entry.Id, entry.Amount) ~= true then
			return false
		end
	end

	return true
end

--[[
	Moves two offers across. Both sides give before either gets, so that two full ones fit.

	@param first Data -- One side
	@param second Data -- The other one
	@param firstGives { Entry } -- What the one gives
	@param secondGives { Entry } -- What the other one gives
	@param kinds { [string]: Kind } -- The kinds
	@error not enough -- Raised when a side does not hold its offer, besides what a kind raises
]]
function Ledger.Exchange(
	first: Data,
	second: Data,
	firstGives: { Entry },
	secondGives: { Entry },
	kinds: { [string]: Kind }
)
	if not Ledger.Covers(first, firstGives, kinds) or not Ledger.Covers(second, secondGives, kinds) then
		error("not enough", 0)
	end

	const fromFirst = take(first, firstGives, kinds)
	const fromSecond = take(second, secondGives, kinds)
	give(second, firstGives, fromFirst, kinds)
	give(first, secondGives, fromSecond, kinds)
end

--[[
	Writes a record into a list, and drops the oldest ones.

	@param data Data -- The data
	@param field string -- Where the list is
	@param record any -- The record
	@param most number -- How many to keep
	@error damaged -- Raised when something else is there
]]
function Ledger.Note(data: Data, field: string, record: any, most: number)
	const list = openIn(data, field)
	table.insert(list, record)

	while #list > most do
		table.remove(list, 1)
	end
end

--[[
	Changes both sides, or neither.

	@param first Data -- One side
	@param second Data -- The other one
	@param apply (first: Data, second: Data) -> () -- Makes the change, and raises when it cannot
	@param check (data: Data) -> (boolean, string?) -- Says whether a side is sound afterwards
	@return boolean -- Whether it was made
	@return string? -- Why not
]]
function Ledger.Settle(
	first: Data,
	second: Data,
	apply: (first: Data, second: Data) -> (),
	check: (data: Data) -> (boolean, string?)
): (boolean, string?)
	const hasTried, problem = pcall(function()
		const firstTrial, secondTrial = Delta.Copy(first), Delta.Copy(second)
		apply(firstTrial, secondTrial)

		for _, trial in { firstTrial, secondTrial } do
			const isSound, refusal = check(trial)

			if isSound ~= true then
				error(refusal or "not allowed", 0)
			end
		end
	end)

	if not hasTried then
		return false, tostring(problem)
	end

	const before = Snapshot.Take(second, Snapshot.Take(first))
	const isMade, fault = pcall(apply, first, second)

	if not isMade then
		Snapshot.Restore(before)
		return false, tostring(fault)
	end

	return true, nil
end

-- // INITIALIZATION // --
return table.freeze(Ledger)
