--[[
	Format (Twill.Format) - numbers and times that people can read.

		Format.Time(90) --> "01:30"
		Format.Duration(5400) --> "1 hour 30 minutes"
		Format.Comma(1234567) --> "1,234,567"
		Format.Abbreviate(1234567) --> "1.23M"
		Format.Ordinal(21) --> "21st"
		Format.Plural(1, "user") --> "1 user"

	- Writes a length of time as a clock, or in words.
	- Groups the digits of a number, or shortens it to a few and a suffix.
	- Writes a place in a ranking, and counts things in English.

	Nothing here waits or keeps anything, so it is fast enough for every frame. BigNumber.Format
	uses the same suffixes.
]]

-- // VARIABLES // --
-- | Configuration | --
const SECONDS_PER_MINUTE = 60
const SECONDS_PER_HOUR = 3600

const SUFFIXES = table.freeze({ "K", "M", "B", "T", "Qa", "Qi", "Sx", "Sp", "Oc", "No" })

const ONES = table.freeze({ "", "U", "D", "T", "Qa", "Qi", "Sx", "Sp", "Oc", "No" })
const TENS = table.freeze({ "", "Dc", "Vg", "Tg", "qg", "Qg", "sg", "Sg", "Og", "Ng" })
const HUNDREDS = table.freeze({ "", "Ce", "Dn", "Tc", "Qe", "Qu", "Sc", "Si", "Oe", "Ne" })

const LAST_COMPOSED_TIER = 999
const GROUP = 3
const DEFAULT_PLACES = 2
const MOST_PLACES = 99

const SPANS = table.freeze({
	{ Seconds = 31556926, Name = "year" },
	{ Seconds = 2629744, Name = "month" },
	{ Seconds = 604800, Name = "week" },
	{ Seconds = 86400, Name = "day" },
	{ Seconds = 3600, Name = "hour" },
	{ Seconds = 60, Name = "minute" },
	{ Seconds = 1, Name = "second" },
})

const SPAN_PARTS = 2

const ORDINALS = table.freeze({ "st", "nd", "rd" })
const TEEN_START = 11
const TEEN_END = 13

-- | State Management | --
const Format = {}

-- // FUNCTIONS // --
-- | Private | --
--[[
	Refuses a value that is not a number arithmetic can carry, naming who was asked.

	@param value any -- The value offered
	@param from string -- The function doing the asking, for the message
	@param label string -- What the value was given as, so a refusal can name it
	@error Not a number -- Raised when the value is not a number, or is not finite
]]
const function expectNumber(value: any, from: string, label: string)
	if type(value) ~= "number" then
		error(`{from} expects {label} to be a number, got a {typeof(value)}`, 3)
	end

	if not math.isfinite(value) then
		error(`{from} expects {label} to be finite, got {value}`, 3)
	end
end

--[[
	Refuses a places count that text cannot be written with.

	@param places number? -- How many decimal places the caller asked to keep
	@param from string -- The function doing the asking, for the message
	@error Bad places -- Raised when places is present but cannot be used
]]
const function expectPlaces(places: number?, from: string)
	if places == nil then
		return
	end

	if type(places) ~= "number" or not (places >= 0 and places <= MOST_PLACES) or places % 1 ~= 0 then
		error(`{from} expects places to be a whole number from zero to {MOST_PLACES}, got {tostring(places)}`, 3)
	end
end

--[[
	Names one thousands tier, composing one for tiers too large to have their own.

	@param tier number -- How many groups of three digits sit after the leading ones
	@return string? -- The name for that tier, or nil when it has none
]]
const function suffixFor(tier: number): string?
	if tier <= 0 then
		return ""
	end

	if tier <= #SUFFIXES then
		return SUFFIXES[tier]
	end

	if tier > LAST_COMPOSED_TIER then
		return nil
	end

	const position = tier - 1

	return ONES[position % 10 + 1]
		.. TENS[math.floor(position / 10) % 10 + 1]
		.. HUNDREDS[math.floor(position / 100) + 1]
end

-- | Public | --
--[[
	Writes a length of time as a clock, dropping the hours when there are none.

	@param seconds number -- How long, counted in seconds
	@return string -- The same length, written to be read at a glance
]]
function Format.Time(seconds: number): string
	expectNumber(seconds, "Format.Time", "seconds")

	const whole = math.max(math.floor(seconds), 0)

	const hours = whole // SECONDS_PER_HOUR
	const minutes = (whole % SECONDS_PER_HOUR) // SECONDS_PER_MINUTE
	const rest = whole % SECONDS_PER_MINUTE

	if hours > 0 then
		return string.format("%.0f:%02d:%02d", hours, minutes, rest)
	end

	return string.format("%02d:%02d", minutes, rest)
end

--[[
	Writes a length of time in words, keeping only the two largest units that apply.

	@param seconds number -- How long, counted in seconds
	@return string -- The same length, written out in words
]]
function Format.Duration(seconds: number): string
	expectNumber(seconds, "Format.Duration", "seconds")

	local left = math.max(math.floor(seconds), 0)

	if left == 0 then
		return "no time at all"
	end

	const parts = {}

	for _, span in SPANS do
		if #parts == SPAN_PARTS then
			break
		end

		const count = left // span.Seconds

		if count > 0 then
			table.insert(parts, Format.Plural(count, span.Name))
			left -= count * span.Seconds
		end
	end

	return table.concat(parts, " ")
end

--[[
	Groups the digits of a number so a long one can be read without counting them.

	@param value number -- The number to group
	@return string -- The same number, grouped for reading
]]
function Format.Comma(value: number): string
	expectNumber(value, "Format.Comma", "the value")

	const sign = if value < 0 then "-" else ""
	const size = math.abs(value)
	const text = if size % 1 == 0 then string.format("%.0f", size) else tostring(size)

	const whole, fraction = string.match(text, "^(%d*)%.?(%d*)$")

	if not whole then
		return tostring(value)
	end

	local grouped = whole
	local replacements = 1

	while replacements > 0 do
		grouped, replacements = string.gsub(grouped, "^(-?%d+)(%d%d%d)", "%1,%2")
	end

	if fraction ~= "" then
		return `{sign}{grouped}.{fraction}`
	end

	return `{sign}{grouped}`
end

--[[
	Shortens a number that is written out as text, exactly and at any size.

	@param digits string -- Every digit of the number, with a leading sign when negative
	@param places number? -- Digits kept after the point, 2 when left out
	@return string -- The same number, shortened to fit
]]
function Format.Digits(digits: string, places: number?): string
	assert(
		type(digits) == "string" and string.match(digits, "^%-?%d+$") ~= nil,
		"Format.Digits expects a string of digits"
	)
	expectPlaces(places, "Format.Digits")

	const body = string.match(digits, "^%-?0*(%d+)$") :: string
	const sign = if string.sub(digits, 1, 1) == "-" and body ~= "0" then "-" else ""

	if #body <= GROUP then
		return `{sign}{body}`
	end

	const kept = places or DEFAULT_PLACES

	local tier = (#body - 1) // GROUP
	const lead = #body - tier * GROUP
	local shown = tonumber(`{string.sub(body, 1, lead)}.{string.sub(body, lead + 1)}`) :: number

	if tonumber(string.format(`%.{kept}f`, shown)) :: number >= 1000 then
		shown /= 1000
		tier += 1
	end

	const suffix = suffixFor(tier)

	if not suffix then
		return `{sign}{string.sub(body, 1, 1)}.{string.sub(body, 2, 4)}e{#body - 1}`
	end

	return `{sign}{string.format(`%.{kept}f`, shown)}{suffix}`
end

--[[
	Shortens a number to a few digits and a suffix. Small whole numbers are left alone.

	@param value number -- The number to shorten
	@param places number? -- Digits kept after the point, 2 when left out
	@return string -- The same number, shortened to fit
]]
function Format.Abbreviate(value: number, places: number?): string
	expectNumber(value, "Format.Abbreviate", "the value")
	expectPlaces(places, "Format.Abbreviate")

	const sign = if value < 0 then "-" else ""
	const size = math.abs(value)

	if size < 1000 and size % 1 == 0 then
		return `{sign}{size}`
	end

	if size < 1000 then
		const shown = string.format(`%.{places or DEFAULT_PLACES}f`, size)

		if tonumber(shown) == 0 then
			return shown
		end

		if (tonumber(shown) :: number) < 1000 then
			return `{sign}{shown}`
		end
	end

	return `{sign}{Format.Digits(string.format("%.0f", size), places)}`
end

--[[
	Writes a number as a place in a ranking, in English.

	@param value number -- The place to write
	@return string -- The place with its ending attached
]]
function Format.Ordinal(value: number): string
	expectNumber(value, "Format.Ordinal", "the place")

	const whole = math.floor(value)
	const lastTwo = math.abs(whole) % 100

	if lastTwo >= TEEN_START and lastTwo <= TEEN_END then
		return `{whole}th`
	end

	const ending = ORDINALS[math.abs(whole) % 10]

	return `{whole}{ending or "th"}`
end

--[[
	Writes a count and its word. It adds an s, and knows no irregular plurals.

	@param count number -- How many there are
	@param word string -- What they are, in the singular
	@return string -- The count and the word, agreeing with each other
]]
function Format.Plural(count: number, word: string): string
	expectNumber(count, "Format.Plural", "the count")
	assert(type(word) == "string", "Format.Plural expects a word")

	return `{count} {word}{if count == 1 then "" else "s"}`
end

-- // INITIALIZATION // --
return table.freeze(Format)
