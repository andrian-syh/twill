--[[
	Schema (Twill.Schema) - checks the shape of values that came from outside.

	A rule is the name of a type, or a table that says more. Nothing here raises: a value that
	does not fit answers false, and so does a rule that cannot be read.

		const isValid = Schema.Validate(payload.Count, { "number", 0, 10^6 })
		const isNamed, reason = Schema.Check(name, { "string", 1, 20 })

	- { "number", low, high } and { "integer", low, high } check a range.
	- { "string", shortest, longest } checks a length.
	- { "enum", "Sword", "Bow" } takes one of the values.
	- { "array", rule } takes a list, and checks each item.
	- { "object", { Field = rule } } checks the fields that it names, and no others.
	- { "optional", rule } also takes nil.

	NaN and infinity are no numbers here, because a DataStore cannot keep them. A value nested
	more than 32 levels deep is refused.
]]

-- // VARIABLES // --
-- | Configuration | --
const DEEPEST = 32
const INVALID = "has an invalid rule"

const SIMPLE_KINDS = table.freeze({
	string = true,
	number = true,
	integer = true,
	boolean = true,
	table = true,
	["function"] = true,
	["nil"] = true,
	thread = true,
	userdata = true,
} :: { [string]: boolean })

-- | Types | --
export type Rule = string | { [string]: any }

-- | State Management | --
const Schema = {}

-- // FUNCTIONS // --
-- | Private | --
--[[
	Reports whether a low or high can be compared with.

	@param bound any -- What the rule holds; nothing means no bound
	@return boolean -- False for NaN, which every comparison would pass
]]
const function isBound(bound: any): boolean
	return bound == nil or (type(bound) == "number" and bound == bound)
end

--[[
	Matches one value against a kind name, plain Luau kinds and Roblox ones alike.

	@param value any -- What is being checked
	@param kind any -- The kind it must match
	@return string? -- What is wrong with it, or nil when it matches
]]
const function kindFault(value: any, kind: any): string?
	if kind == "integer" or kind == "number" then
		const label = if kind == "integer" then "whole number" else "number"

		if type(value) ~= "number" then
			return `should be a {label}`
		end

		if not math.isfinite(value) then
			return `should be a real {label}`
		end

		return if kind == "integer" and value % 1 ~= 0 then `should be a {label}` else nil
	end

	const actual = if SIMPLE_KINDS[kind] then type(value) else typeof(value)

	return if actual == kind then nil else `should be a {tostring(kind)}`
end

--[[
	Checks a number, or the length of a text, against the bounds of a rule.

	@param size number -- The number or the length
	@param rule any -- The rule holding the bounds
	@param below string -- What to say of one under the low bound
	@param above string -- What to say of one over the high bound
	@return string? -- What is wrong, or nil when it is within
]]
const function boundFault(size: number, rule: any, below: string, above: string): string?
	const low = rule[2]
	const high = rule[3]

	if not isBound(low) or not isBound(high) then
		return INVALID
	end

	if low ~= nil and size < low then
		return below
	end

	return if high ~= nil and size > high then above else nil
end

--[[
	Checks one value against a rule, stopping at the first mismatch.

	@param value any -- What is being checked
	@param rule any -- What it must satisfy
	@param depth number -- How many rules are around this one
	@return string? -- What is wrong, or nil when it passes
	@return string? -- Where inside the value, when it is not the value itself
]]
local function faultOf(value: any, rule: any, depth: number): (string?, string?)
	if depth > DEEPEST then
		return "goes too deep", nil
	end

	if type(rule) == "string" then
		return kindFault(value, rule), nil
	end

	if type(rule) ~= "table" then
		return INVALID, nil
	end

	const kind = rule[1]

	if kind == "optional" then
		if value == nil then
			return nil, nil
		end

		return faultOf(value, rule[2], depth + 1)
	end

	if kind == "enum" then
		for index = 2, #rule do
			if value == rule[index] then
				return nil, nil
			end
		end

		return "is not one of the allowed values", nil
	end

	if kind == "array" then
		if type(value) ~= "table" then
			return "should be an array", nil
		end

		local count = 0
		local isList = true

		for key in value do
			count += 1
			isList = isList and type(key) == "number"
		end

		if not isList or count ~= #value then
			return "should be an array", nil
		end

		for index = 1, count do
			const fault, where = faultOf(value[index], rule[2], depth + 1)

			if fault then
				return fault, `[{index}]{where or ""}`
			end
		end

		return nil, nil
	end

	if kind == "object" then
		if type(value) ~= "table" then
			return "should be a table", nil
		end

		if type(rule[2]) ~= "table" then
			return INVALID, nil
		end

		for name, fieldRule in rule[2] do
			const fault, where = faultOf(value[name], fieldRule, depth + 1)

			if fault then
				return fault, `.{name}{where or ""}`
			end
		end

		return nil, nil
	end

	const fault = kindFault(value, kind)

	if fault then
		return fault, nil
	end

	if kind == "number" or kind == "integer" then
		return boundFault(value, rule, "is below the allowed minimum", "is above the allowed maximum"), nil
	end

	if kind == "string" then
		return boundFault(#value, rule, "is too short", "is too long"), nil
	end

	return nil, nil
end

-- | Public | --
--[[
	Tells whether a value fits a rule.

	@param value any -- What is being checked
	@param rule Rule -- What it must satisfy
	@return boolean -- Whether it does
]]
function Schema.Validate(value: any, rule: Rule): boolean
	const hasRun, fault = pcall(faultOf, value, rule, 1)

	return hasRun and fault == nil
end

--[[
	Tells whether a value fits a rule, and where it does not.

	@param value any -- What is being checked
	@param rule Rule -- What it must satisfy
	@return boolean -- Whether it does
	@return string? -- Why not, with the place of the value
]]
function Schema.Check(value: any, rule: Rule): (boolean, string?)
	const hasRun, fault, where = pcall(faultOf, value, rule, 1)

	if not hasRun then
		return false, "value could not be read"
	end

	if fault then
		return false, `value{where or ""} {fault}`
	end

	return true, nil
end

-- // INITIALIZATION // --
return table.freeze(Schema)
