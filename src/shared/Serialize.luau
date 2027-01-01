--[[
	Serialize (Twill.Serialize) - Roblox values in a shape that a DataStore takes.

	A DataStore holds only what JSON can. Encode turns the Roblox values in a table into plain
	tables, and Decode turns them back.

		data.Home = Serialize.Encode(spawnPoint.Position)
		const home = Serialize.Decode(data.Home)

	- Takes Vector3, Vector2, CFrame, Color3, UDim, UDim2, BrickColor, NumberRange, and enum items.
	- Leaves everything else as it is, both ways.
	- Finds the first value that storage would refuse, or drop without a word.

	Data never does this for you. It refuses a value that it cannot save, and says where it is.
]]

-- // VARIABLES // --
-- | Configuration | --
const TYPE_FIELD = "__twillType"
const PARTS_FIELD = "V"

const ENCODERS: { [string]: (value: any) -> { any } } = {
	Vector3 = function(value: Vector3)
		return { value.X, value.Y, value.Z }
	end,

	Vector2 = function(value: Vector2)
		return { value.X, value.Y }
	end,

	CFrame = function(value: CFrame)
		return { value:GetComponents() }
	end,

	Color3 = function(value: Color3)
		return { value.R, value.G, value.B }
	end,

	UDim = function(value: UDim)
		return { value.Scale, value.Offset }
	end,

	UDim2 = function(value: UDim2)
		return { value.X.Scale, value.X.Offset, value.Y.Scale, value.Y.Offset }
	end,

	BrickColor = function(value: BrickColor)
		return { value.Number }
	end,

	NumberRange = function(value: NumberRange)
		return { value.Min, value.Max }
	end,

	EnumItem = function(value: EnumItem)
		return { (string.gsub(tostring(value.EnumType), "^Enum%.", "")), value.Name }
	end,
}

const DECODERS: { [string]: (parts: { any }) -> any } = {
	Vector3 = function(parts: { any })
		return Vector3.new(parts[1], parts[2], parts[3])
	end,

	Vector2 = function(parts: { any })
		return Vector2.new(parts[1], parts[2])
	end,

	CFrame = function(parts: { any })
		return (CFrame.new :: any)(table.unpack(parts))
	end,

	Color3 = function(parts: { any })
		return Color3.new(parts[1], parts[2], parts[3])
	end,

	UDim = function(parts: { any })
		return UDim.new(parts[1], parts[2])
	end,

	UDim2 = function(parts: { any })
		return UDim2.new(parts[1], parts[2], parts[3], parts[4])
	end,

	BrickColor = function(parts: { any })
		return BrickColor.new(parts[1] :: number)
	end,

	NumberRange = function(parts: { any })
		return NumberRange.new(parts[1], parts[2])
	end,

	EnumItem = function(parts: { any })
		const family = (Enum :: any)[parts[1]]

		return if family then family[parts[2]] else nil
	end,
}

const PARTS: { [string]: number } = {
	Vector3 = 3,
	Vector2 = 2,
	CFrame = 12,
	Color3 = 3,
	UDim = 2,
	UDim2 = 4,
	BrickColor = 1,
	NumberRange = 2,
	EnumItem = 2,
}

-- | State Management | --
const Serialize = {}

-- // FUNCTIONS // --
-- | Private | --
--[[
	Reports what a table's keys would lose in storage, or nil when they all survive.

	@param value { [any]: any } -- The table whose keys are being weighed
	@return string? -- What the keys would lose, or nil when they are safe
]]
const function keyFault(value: { [any]: any }): string?
	local texts = 0
	local numbers = 0

	for key in value do
		const kind = type(key)

		if kind == "string" then
			if not utf8.len(key) then
				return "a key that is not valid UTF-8"
			end

			texts += 1
		elseif kind == "number" then
			if key % 1 ~= 0 or key < 1 then
				return "an index that is not a whole number from one"
			end

			numbers += 1
		else
			return `a {typeof(key)} key`
		end
	end

	if texts > 0 and numbers > 0 then
		return "both named and numbered keys"
	end

	if numbers > 0 and numbers ~= #value then
		return "gaps in its numbering"
	end

	return nil
end

--[[
	Finds the first thing in a tree that storage would refuse or quietly drop.

	@param value any -- The tree to walk
	@param here string -- Where the walk currently is
	@param open { [any]: boolean } -- The tables the walk is still inside
	@return string? -- Where it is, or nothing when all of it can be stored
	@return string? -- Why it cannot be stored
]]
const function walk(value: any, here: string, open: { [any]: boolean }): (string?, string?)
	const kind = type(value)

	if kind == "number" then
		if math.isfinite(value) then
			return nil, nil
		end

		return here, "not a finite number"
	end

	if kind == "string" then
		if utf8.len(value) then
			return nil, nil
		end

		return here, "text that is not valid UTF-8"
	end

	if kind == "boolean" or kind == "nil" then
		return nil, nil
	end

	if kind ~= "table" then
		return here, typeof(value)
	end

	if open[value] then
		return here, "a table that contains itself"
	end

	const fault = keyFault(value)

	if fault then
		return here, fault
	end

	open[value] = true

	for key, entry in value do
		const step = if here == "" then tostring(key) else `{here}.{key}`
		const found, what = walk(entry, step, open)

		if found then
			return found, what
		end
	end

	open[value] = nil

	return nil, nil
end

--[[
	Reports whether an encoded value has every part it was stored with. The engine
	would fill in a missing one, and put a player in the wrong place.

	@param kind string -- The type it is stored as
	@param parts any -- What it is stored with
	@return boolean -- False when something is missing, extra, or of another type
]]
const function isWhole(kind: string, parts: any): boolean
	if type(parts) ~= "table" or #parts ~= PARTS[kind] then
		return false
	end

	const expected = if kind == "EnumItem" then "string" else "number"

	for _, part in parts do
		if type(part) ~= expected then
			return false
		end
	end

	return true
end

--[[
	Encodes a tree, knowing which tables it is still inside.

	@param value any -- The tree
	@param open { [any]: boolean } -- The tables around it
	@return any -- A copy that can be stored
	@error Endless -- Raised when a table contains itself
]]
const function encodeTree(value: any, open: { [any]: boolean }): any
	const encode = ENCODERS[typeof(value)]

	if encode then
		return {
			[TYPE_FIELD] = typeof(value),
			[PARTS_FIELD] = encode(value :: any),
		}
	end

	if type(value) ~= "table" then
		return value
	end

	assert(not open[value], "Serialize.Encode was given a table that contains itself")
	open[value] = true

	const copied = {}

	for key, entry in value do
		copied[key] = encodeTree(entry, open)
	end

	open[value] = nil

	return copied
end

-- | Public | --
--[[
	Turns every Roblox value in a table into a plain table, and returns a copy.

	@param value any -- Any value
	@return any -- A copy that can be stored
	@error Endless -- Raised when a table contains itself
]]
function Serialize.Encode(value: any): any
	return encodeTree(value, {})
end

--[[
	Turns back what Encode made, and returns a copy. A value that is damaged, or an enum item that
	Roblox removed, reads as nothing.

	@param value any -- What Encode made, or ordinary data
	@return any -- The copy
]]
function Serialize.Decode(value: any): any
	if type(value) ~= "table" then
		return value
	end

	const marked = value[TYPE_FIELD]
	const decode = if type(marked) == "string" then DECODERS[marked] else nil

	if decode then
		if not isWhole(marked, value[PARTS_FIELD]) then
			return nil
		end

		const isSound, decoded = pcall(decode, value[PARTS_FIELD])

		return if isSound then decoded else nil
	end

	const copied = {}

	for key, entry in value do
		copied[key] = Serialize.Decode(entry)
	end

	return copied
end

--[[
	Finds the first value that storage would refuse, or drop without a word.

	@param value any -- The tree to walk
	@param path string? -- Where the walk currently is; leave out at the top
	@return string? -- Where it is, or nothing when all of it can be stored
	@return string? -- Why it cannot be stored
]]
function Serialize.FindUnstorable(value: any, path: string?): (string?, string?)
	return walk(value, path or "", {})
end

-- // INITIALIZATION // --
return table.freeze(Serialize)
