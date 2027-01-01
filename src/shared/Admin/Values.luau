--[[
	Values - reads what a person types into the console as a value, or as a length of time.
]]

-- // VARIABLES // --
-- | Services | --
const HttpService = game:GetService("HttpService")

-- | Modules | --
const BigNumber = require("../BigNumber")

-- | Configuration | --
const MARK = "big:"
const WHOLE = "^%-?%d+$"
const FOREVER = -1
const UNITS: { [string]: number } = table.freeze({
	s = 1,
	m = 60,
	h = 3600,
	d = 86400,
	w = 604800,
	mo = 2629744,
	y = 31556926,
}) :: any

-- | State Management | --
const Values = { BigMark = MARK }

-- // FUNCTIONS // --
-- | Public | --
--[[
	Reads a value: a big number, JSON, or else the text itself. A whole number that an
	ordinary one cannot hold exactly becomes a big one.

	@param text string -- What was typed
	@return any -- The value, or nothing when it cannot be one
	@return string? -- Why it cannot
]]
function Values.Read(text: string): (any, string?)
	const isMarked = string.sub(text, 1, #MARK) == MARK
	const digits = if isMarked then string.sub(text, #MARK + 1) else text

	if text == "" then
		return nil, "Give a value."
	elseif isMarked and not string.find(digits, WHOLE) then
		return nil, `A value with {MARK} is made of digits, such as {MARK}1500.`
	elseif string.find(digits, WHOLE) then
		const big = BigNumber.new(digits)

		if isMarked or string.format("%.0f", tonumber(digits) :: number) ~= BigNumber.ToString(big) then
			return big, nil
		end
	end

	const succeeded, decoded = pcall(HttpService.JSONDecode, HttpService, text)

	return if succeeded and decoded ~= nil then decoded else text, nil
end

--[[
	Reads a length of time, such as 7d or 1h30m, or "perm".

	@param text string -- What was typed
	@return number? -- The seconds, -1 for ever, or nothing when it is none
]]
function Values.ReadSeconds(text: string): number?
	const lowered = string.lower(text)

	if lowered == "perm" or lowered == "permanent" then
		return FOREVER
	end

	local total = 0
	local letters = 0

	for amount: any, unit: any in string.gmatch(lowered, "(%d+)(%a+)") do
		total += (tonumber(amount) or math.huge) * (UNITS[unit] or math.huge)
		letters += #amount + #unit
	end

	return if letters == #lowered and total > 0 and total < math.huge then total else nil
end

-- // INITIALIZATION // --
return table.freeze(Values)
