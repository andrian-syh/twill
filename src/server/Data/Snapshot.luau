--[[
	Snapshot - what every table of some data held, to put it back into the same tables.
]]

-- // VARIABLES // --
-- | Types | --
export type Snapshot = { [any]: any }

-- | State Management | --
const Snapshot = {}

-- // FUNCTIONS // --
-- | Public | --
--[[
	Writes down what every table holds, however often it stands in the data.

	@param held { [any]: any } -- The data
	@param before Snapshot? -- One to add to
	@return Snapshot -- What each table holds
]]
function Snapshot.Take(held: { [any]: any }, before: Snapshot?): Snapshot
	const taken: Snapshot = before or {}
	taken[held] = table.clone(held)

	for _, value in held do
		if type(value) == "table" and not taken[value] then
			Snapshot.Take(value, taken)
		end
	end

	return taken
end

--[[
	Puts everything back. A table that is frozen cannot have changed.

	@param before Snapshot -- What each table held
]]
function Snapshot.Restore(before: Snapshot)
	for held, entries in before do
		if table.isfrozen(held) then
			continue
		end

		table.clear(held)

		for key, value in entries do
			held[key] = value
		end
	end
end

-- // INITIALIZATION // --
return table.freeze(Snapshot)
