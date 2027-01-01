--[[
	Delta (internal to Twill.Replication) - what changed between two tables, and paths into them.

	A change is a tree of what is new, and a list of paths to what is gone, so that no
	value ever stands for "removed".
]]

-- // VARIABLES // --
-- | Configuration | --
const DEEPEST = 200

-- | Types | --
export type Path = { any }

-- | State Management | --
const Delta = {}

-- // FUNCTIONS // --
-- | Private | --
--[[
	Finds the key a step of a path means. A number in a path finds a numbered entry
	where there is no named one.

	@param held { [any]: any } -- The table
	@param step string -- The step
	@return any -- The key
]]
const function keyOf(held: { [any]: any }, step: string): any
	if held[step] ~= nil or not string.match(step, "^%-?%d+$") then
		return step
	end

	return tonumber(step)
end

--[[
	Reports whether two values that are no tables are the same, NaN included.

	@param first any -- One
	@param second any -- The other
	@return boolean -- True when nothing changed
]]
const function isSame(first: any, second: any): boolean
	return first == second or (first ~= first and second ~= second)
end

-- | Public | --
--[[
	Copies a value with everything in it.

	@param value any -- The value
	@param depth number? -- How many tables are around it
	@return any -- The copy
	@error Endless -- Raised for a table that contains itself, or is nested too deep
]]
function Delta.Copy(value: any, depth: number?): any
	if type(value) ~= "table" then
		return value
	end

	const level = (depth or 0) + 1
	assert(level <= DEEPEST, "the value contains itself, or is nested too deep")

	const copied: { [any]: any } = {}

	for key, entry in value do
		copied[key] = Delta.Copy(entry, level)
	end

	return copied
end

--[[
	Works out how a table changed.

	@param old { [any]: any } -- What it was
	@param new { [any]: any } -- What it is
	@param here Path? -- Where it is; left out at the top
	@param removed { Path }? -- Collects what is gone; left out at the top
	@return { [any]: any }? -- What is new, or nothing when no value is
	@return { Path } -- The paths to what is gone
]]
function Delta.Diff(
	old: { [any]: any },
	new: { [any]: any },
	here: Path?,
	removed: { Path }?
): ({ [any]: any }?, { Path })
	const path: Path = here or {}
	const gone: { Path } = removed or {}
	local fresh: { [any]: any }? = nil

	for key, value in new do
		const before = old[key]
		local change: any = nil

		if type(value) == "table" and type(before) == "table" then
			table.insert(path, key)
			change = Delta.Diff(before, value, path, gone)
			table.remove(path)
		elseif not isSame(before, value) then
			change = Delta.Copy(value, #path)
		end

		if change ~= nil then
			fresh = fresh or {}
			(fresh :: any)[key] = change
		end
	end

	for key in old do
		if new[key] == nil then
			const lost = table.clone(path)
			table.insert(lost, key)
			table.insert(gone, lost)
		end
	end

	return fresh, gone
end

--[[
	Makes a table what Diff said it has become.

	@param held { [any]: any } -- What it was
	@param fresh { [any]: any }? -- What is new
	@param removed { Path } -- The paths to what is gone
]]
function Delta.Apply(held: { [any]: any }, fresh: { [any]: any }?, removed: { Path })
	for _, path in removed do
		local current: any = held

		for index = 1, #path - 1 do
			current = if type(current) == "table" then current[path[index]] else nil
		end

		if type(current) == "table" then
			current[path[#path]] = nil
		end
	end

	for key, value in fresh or {} do
		if type(value) == "table" and type(held[key]) == "table" then
			Delta.Apply(held[key], value, {})
		else
			held[key] = value
		end
	end
end

--[[
	Takes a path apart.

	@param path any -- Steps joined by dots
	@return { string }? -- The steps, or nothing when it is no path
]]
function Delta.Steps(path: any): { string }?
	if type(path) ~= "string" then
		return nil
	end

	const steps = string.split(path, ".")

	return if table.find(steps, "") then nil else steps
end

--[[
	Follows a path into a value.

	@param value any -- Where it starts
	@param steps { string } -- The path
	@return any -- What is there, or nothing
]]
function Delta.Resolve(value: any, steps: { string }): any
	local current = value

	for _, step in steps do
		if type(current) ~= "table" then
			return nil
		end

		current = current[keyOf(current, step)]
	end

	return current
end

--[[
	Writes a value at the end of a path, and makes the tables on the way.

	@param held { [any]: any } -- Where it starts
	@param steps { string } -- The path
	@param value any -- What to write
	@return boolean -- False when something on the way is no table, and then nothing changed
]]
function Delta.Write(held: { [any]: any }, steps: { string }, value: any): boolean
	local current = held

	for index = 1, #steps - 1 do
		const inner = current[keyOf(current, steps[index])]

		if inner == nil then
			break
		elseif type(inner) ~= "table" then
			return false
		end

		current = inner
	end

	current = held

	for index = 1, #steps - 1 do
		const key = keyOf(current, steps[index])

		if current[key] == nil then
			if value == nil then
				return true
			end

			current[key] = {}
		end

		current = current[key]
	end

	current[keyOf(current, steps[#steps])] = value

	return true
end

--[[
	Reports whether a change touches what a path leads to.

	@param fresh { [any]: any }? -- What is new
	@param removed { Path } -- The paths to what is gone
	@param steps { string } -- The path
	@return boolean -- False when nothing there changed
]]
function Delta.Touches(fresh: { [any]: any }?, removed: { Path }, steps: { string }): boolean
	for _, path in removed do
		local isOnWay = true

		for index = 1, math.min(#path, #steps) do
			isOnWay = isOnWay and tostring(path[index]) == steps[index]
		end

		if isOnWay then
			return true
		end
	end

	local current: any = fresh

	for _, step in steps do
		if type(current) ~= "table" then
			break
		end

		current = current[keyOf(current, step)]
	end

	return current ~= nil
end

-- // INITIALIZATION // --
return table.freeze(Delta)
