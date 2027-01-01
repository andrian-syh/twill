-- // VARIABLES // --
-- | Modules | --
const Cases = require("../harness/Cases")
const Format = require("../../src/shared/Format")

-- // FUNCTIONS // --
--[[
	Checks what a function writes for a list of values.

	@param test Cases.Test -- The case it is for
	@param write (...any) -> string -- The function
	@param expected { { any } } -- Each value, with the text last
]]
const function checkAll(test: Cases.Test, write: (...any) -> string, expected: { { any } })
	for _, row in expected do
		const count = #row
		test.Equal(write(table.unpack(row, 1, count - 1)), row[count], `for {tostring(row[1])}`)
	end
end

-- // INITIALIZATION // --
return {
	["time reads as a clock"] = function(test: Cases.Test)
		checkAll(test, Format.Time, {
			{ 0, "00:00" },
			{ 90, "01:30" },
			{ 90.9, "01:30" },
			{ 3690, "1:01:30" },
			{ 360000, "100:00:00" },
			{ -5, "00:00" },
			{ 3.6e18, "1000000000000000:00:00" },
		})
	end,

	["a duration reads in its two largest units"] = function(test: Cases.Test)
		checkAll(test, Format.Duration, {
			{ 0, "no time at all" },
			{ 1, "1 second" },
			{ 5400, "1 hour 30 minutes" },
			{ 3601, "1 hour 1 second" },
			{ 90061, "1 day 1 hour" },
			{ -5, "no time at all" },
		})
	end,

	["digits are grouped at any size"] = function(test: Cases.Test)
		checkAll(test, Format.Comma, {
			{ 0, "0" },
			{ 999, "999" },
			{ 1000, "1,000" },
			{ -1234567, "-1,234,567" },
			{ 1234.5, "1,234.5" },
			{ -0.5, "-0.5" },
			{ 2 ^ 53, "9,007,199,254,740,992" },
			{ 1e21, "1,000,000,000,000,000,000,000" },
		})
	end,

	["a number is shortened with a suffix"] = function(test: Cases.Test)
		checkAll(test, Format.Abbreviate, {
			{ 0, "0" },
			{ 999, "999" },
			{ 12.345, "12.35" },
			{ 999.994, "999.99" },
			{ 999.999, "1.00K" },
			{ -999.999, "-1.00K" },
			{ 999999, "1.00M" },
			{ 1234567, 1, "1.2M" },
			{ -0.001, "0.00" },
			{ 1e33, "1.00Dc" },
		})
	end,

	["written digits are shortened, however many there are"] = function(test: Cases.Test)
		checkAll(test, Format.Digits, {
			{ "999", "999" },
			{ "-2500000", "-2.50M" },
			{ "999999", "1.00M" },
			{ "1234567", 0, "1M" },
			{ "000123456", "123.46K" },
			{ "-000", "0" },
			{ `1{string.rep("0", 33)}`, "1.00Dc" },
			{ `1{string.rep("0", 36)}`, "1.00UDc" },
			{ `1234{string.rep("0", 2997)}`, "1.234e3000" },
		})
	end,

	["every named suffix is its own"] = function(test: Cases.Test)
		const seen: { [string]: number } = {}

		for tier = 1, 999 do
			const suffix = string.match(Format.Digits(`1{string.rep("0", tier * 3)}`), "%a+$") or ""
			test.Equal(seen[suffix], nil, `'{suffix}' of tier {tier} is not taken`)
			seen[suffix] = tier
		end
	end,

	["places and counts agree with their words"] = function(test: Cases.Test)
		checkAll(test, Format.Ordinal, {
			{ 1, "1st" },
			{ 2, "2nd" },
			{ 3, "3rd" },
			{ 4, "4th" },
			{ 11, "11th" },
			{ 12, "12th" },
			{ 13, "13th" },
			{ 21, "21st" },
			{ 111, "111th" },
			{ 1002, "1002nd" },
		})
		checkAll(test, Format.Plural, { { 1, "user", "1 user" }, { 0, "user", "0 users" }, { 2, "user", "2 users" } })
	end,

	["what cannot be written is refused by name"] = function(test: Cases.Test)
		for name, write in Format :: { [string]: any } do
			for _, bad in { 0 / 0, math.huge, {} } :: { any } do
				test.Raises(function()
					write(bad, "word")
				end, `Format.{name} expects`)
			end
		end

		for _, digits in { "", "12a45", "1.5", " 5", "--5" } do
			test.Raises(function()
				Format.Digits(digits)
			end, "Format.Digits expects a string of digits")
		end

		for _, places in { -1, 1.5, 100, 0 / 0 } do
			test.Raises(function()
				Format.Abbreviate(1234, places)
			end, "Format.Abbreviate expects places")
			test.Raises(function()
				Format.Digits("1234", places)
			end, "Format.Digits expects places")
		end
	end,
}
