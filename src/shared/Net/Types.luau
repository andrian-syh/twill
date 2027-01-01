--[[
	Types (Twill.Net.Types) - what the arguments of a remote can be.

		const place = Net.Declare("Place", { Types.String(32), Types.Vector3F32 })
		const order = Net.Declare("Order", { Types.Struct({ Id = Types.NumberVarU }) })

	A type only describes. Both sides read the same description, so what a value is
	never travels, only the value does. String, Buffer, Instance, and Any work as they
	are, and take a setting when called.
]]

-- // VARIABLES // --
-- | Configuration | --
const MOST_BYTES = 65536
const MOST_ITEMS = 8192
const MOST_PAIRS = 4096
const PLAIN = table.freeze({
	"NumberU8",
	"NumberU16",
	"NumberU32",
	"NumberI8",
	"NumberI16",
	"NumberI32",
	"NumberVarU",
	"NumberVarI",
	"NumberF16",
	"NumberF32",
	"NumberF64",
	"Boolean",
	"Nil",
	"Vector2F16",
	"Vector2F32",
	"Vector3F16",
	"Vector3F32",
	"CFrame",
	"CFrameRot",
	"CFrameRotF16",
	"Color3",
	"Color3F32",
	"BrickColor",
	"UDim",
	"UDim2",
	"Rect",
	"Region3",
	"NumberRange",
	"TweenInfo",
	"DateTime",
	"NumberSequence",
	"ColorSequence",
	"Player",
})

-- | Types | --
export type Token = any

--[[
	What Any does with a value that cannot be sent.

	@field OnUnencodable -- "error" refuses the call, and "skip" leaves the value out. "error" when left out
]]
export type AnyOptions = {
	OnUnencodable: ("error" | "skip")?,
}

type Types = {
	NumberU8: Token,
	NumberU16: Token,
	NumberU32: Token,
	NumberI8: Token,
	NumberI16: Token,
	NumberI32: Token,
	NumberVarU: Token,
	NumberVarI: Token,
	NumberF16: Token,
	NumberF32: Token,
	NumberF64: Token,
	Boolean: Token,
	Nil: Token,
	Vector2F16: Token,
	Vector2F32: Token,
	Vector3F16: Token,
	Vector3F32: Token,
	CFrame: Token,
	CFrameRot: Token,
	CFrameRotF16: Token,
	Color3: Token,
	Color3F32: Token,
	BrickColor: Token,
	UDim: Token,
	UDim2: Token,
	Rect: Token,
	Region3: Token,
	NumberRange: Token,
	TweenInfo: Token,
	DateTime: Token,
	NumberSequence: Token,
	ColorSequence: Token,
	Player: Token,

	String: Token,
	Buffer: Token,
	Instance: Token,
	Any: Token,

	Vector3Fixed: (scale: number) -> Token,
	Array: (element: Token, maximum: number?) -> Token,
	Struct: (fields: { [string]: Token }) -> Token,
	Map: (key: Token, value: Token, maximum: number?) -> Token,
	Optional: (inner: Token) -> Token,
	Union: (...Token) -> Token,
	Enum: (enumType: Enum) -> Token,
	Static: (values: { any }) -> Token,
	Unchecked: (inner: Token) -> Token,
	Is: (value: any) -> boolean,
}

-- | State Management | --
const Types: any = {}

-- // FUNCTIONS // --
-- | Private | --
--[[
	Makes a type that takes a setting when it is called, and works without one.

	@param kind string -- Its name
	@param tune (setting: any) -> { [string]: any } -- Reads the setting
	@return Token -- The type
]]
const function tunable(kind: string, tune: (setting: any) -> { [string]: any }): Token
	const function make(setting: any): any
		const token = tune(setting)
		token.Kind = kind

		return token
	end

	return table.freeze(setmetatable(make(nil), {
		__call = function(_, setting: any): Token
			return table.freeze(make(setting))
		end,
	}) :: any)
end

--[[
	Reads the most of something a type allows.

	@param value any -- What was given
	@param default number -- What it is when left out
	@param from string -- Who asks, for the message
	@return number -- A whole number above zero
]]
const function mostOf(value: any, default: number, from: string): number
	const most = if value == nil then default else value
	assert(
		type(most) == "number" and most >= 1 and most < math.huge and most % 1 == 0,
		`Types.{from} expects its maximum to be a whole number above zero`
	)

	return most
end

--[[
	Refuses anything that is not a type.

	@param value any -- What was given
	@param from string -- Who asks, for the message
	@return Token -- The type
]]
const function expectToken(value: any, from: string): Token
	assert(Types.Is(value), `Types.{from} expects a type from Net.Types, got a {typeof(value)}`)

	return value
end

-- | Public | --
--[[
	A vector in whole steps, six bytes long.

	@param scale number -- How many steps a stud has; fewer reach further
	@return Token -- The type
]]
function Types.Vector3Fixed(scale: number): Token
	assert(type(scale) == "number" and scale > 0 and scale < math.huge, "Types.Vector3Fixed expects a scale above zero")

	return table.freeze({ Kind = "Vector3Fixed", Scale = scale })
end

--[[
	A list of one type.

	@param element Token -- The type of its items
	@param maximum number? -- The most items it can have, 8192 when left out
	@return Token -- The type
]]
function Types.Array(element: Token, maximum: number?): Token
	return table.freeze({
		Kind = "Array",
		Element = expectToken(element, "Array"),
		Maximum = mostOf(maximum, MOST_ITEMS, "Array"),
	})
end

--[[
	A table with fixed fields, whose names never travel.

	@param fields { [string]: Token } -- The type of each field
	@return Token -- The type
]]
function Types.Struct(fields: { [string]: Token }): Token
	assert(type(fields) == "table" and next(fields) ~= nil, "Types.Struct expects a table of fields")

	const names: { string } = {}

	for name, token in fields do
		assert(type(name) == "string", "Types.Struct expects its fields to have names")
		expectToken(token, "Struct")
		table.insert(names, name)
	end

	table.sort(names)

	return table.freeze({
		Kind = "Struct",
		Names = table.freeze(names),
		Fields = table.freeze(table.clone(fields)),
	})
end

--[[
	A table whose keys are not known before.

	@param key Token -- The type of its keys
	@param value Token -- The type of its values
	@param maximum number? -- The most pairs it can have, 4096 when left out
	@return Token -- The type
]]
function Types.Map(key: Token, value: Token, maximum: number?): Token
	return table.freeze({
		Kind = "Map",
		Key = expectToken(key, "Map"),
		Value = expectToken(value, "Map"),
		Maximum = mostOf(maximum, MOST_PAIRS, "Map"),
	})
end

--[[
	A value that may be missing.

	@param inner Token -- Its type when it is there
	@return Token -- The type
]]
function Types.Optional(inner: Token): Token
	assert(expectToken(inner, "Optional").Kind ~= "Optional", "Types.Optional cannot hold another optional")

	return table.freeze({ Kind = "Optional", Inner = inner })
end

--[[
	A value of one of several types.

	@param ... Token -- The types; a value has to tell them apart
	@return Token -- The type
]]
function Types.Union(...: Token): Token
	const members: { Token } = { ... }
	assert(#members >= 2, "Types.Union expects two types or more")

	for _, member in members do
		expectToken(member, "Union")
	end

	return table.freeze({ Kind = "Union", Members = table.freeze(members) })
end

--[[
	An item of one enum.

	@param enumType Enum -- The enum
	@return Token -- The type
]]
function Types.Enum(enumType: Enum): Token
	assert(typeof(enumType) == "Enum", "Types.Enum expects an enum, such as Enum.KeyCode")

	return table.freeze({ Kind = "Enum", EnumType = enumType })
end

--[[
	One of a few values that both sides know, sent as its place in the list.

	@param values { any } -- The values, each of them once
	@return Token -- The type
]]
function Types.Static(values: { any }): Token
	assert(type(values) == "table" and #values > 0, "Types.Static expects a list of values")

	const places: { [any]: number } = {}

	for index, value in ipairs(values) do
		const kind = type(value)
		assert(
			kind == "string" or kind == "boolean" or (kind == "number" and value == value),
			"Types.Static expects text, numbers, and booleans"
		)
		assert(not places[value], `Types.Static was given '{tostring(value)}' twice`)
		places[value] = index
	end

	return table.freeze({
		Kind = "Static",
		Values = table.freeze(table.clone(values)),
		Places = table.freeze(places),
	})
end

--[[
	A type whose numbers and text the server takes from a client without a check.

	@param inner Token -- The type
	@return Token -- The type, unchecked
]]
function Types.Unchecked(inner: Token): Token
	return table.freeze({ Kind = "Unchecked", Inner = expectToken(inner, "Unchecked") })
end

--[[
	Reports whether a value is a type.

	@param value any -- Anything
	@return boolean -- True for what this module made
]]
function Types.Is(value: any): boolean
	return type(value) == "table" and type(rawget(value, "Kind")) == "string"
end

-- // INITIALIZATION // --
for _, kind in PLAIN do
	Types[kind] = table.freeze({ Kind = kind })
end

--[[
	Text of up to 65536 bytes. Call it with a smaller limit, as in Types.String(32).
]]
Types.String = tunable("String", function(maximum: any): { [string]: any }
	return { Maximum = mostOf(maximum, MOST_BYTES, "String") }
end)

--[[
	A buffer of up to 65536 bytes. Call it with a smaller limit.
]]
Types.Buffer = tunable("Buffer", function(maximum: any): { [string]: any }
	return { Maximum = mostOf(maximum, MOST_BYTES, "Buffer") }
end)

--[[
	An instance that both sides can see. Call it with the name of a class to take only that one.
]]
Types.Instance = tunable("Instance", function(className: any): { [string]: any }
	assert(className == nil or type(className) == "string", "Types.Instance expects the name of a class")

	return { ClassName = className }
end)

--[[
	Any value, with its type sent along, which costs more. Call it with OnUnencodable = "skip"
	to leave out what cannot be sent instead of refusing the call.
]]
Types.Any = tunable("Any", function(options: any): { [string]: any }
	assert(options == nil or type(options) == "table", "Types.Any expects a table of options")

	const policy = if options and options.OnUnencodable ~= nil then options.OnUnencodable else "error"
	assert(policy == "error" or policy == "skip", "Types.Any expects OnUnencodable to be 'error' or 'skip'")

	return { IsSkipping = policy == "skip" }
end)

const strict: any = setmetatable(Types :: any, {
	__index = function(_, name: any)
		error(`Net.Types has no '{tostring(name)}'`, 2)
	end,
})

return table.freeze(strict) :: Types
