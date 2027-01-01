--[[
	BigNumber (Twill.BigNumber) - whole numbers of any size, always exact.

	Luau counts whole numbers exactly only up to 2^53, about 9 quadrillion. Use this for a
	currency that grows past that.

		data.Coins = BigNumber.new(1500)
		data.Coins = BigNumber.Add(data.Coins, BigNumber.new(250))

		BigNumber.Format(data.Coins) --> "1.75K"
		BigNumber.ToString(data.Coins) --> "1750"

	- Takes a number, or text of digits.
	- Adds, subtracts, multiplies, divides, and raises to a power.
	- Compares two values, also for table.sort.
	- Gives back every digit, an ordinary number, or short text.

	A value is a plain table that a DataStore takes as it is. Change it only with these
	functions.
]]

-- // VARIABLES // --
-- | Modules | --
const Format = require("./Format")

const AptInt = require("./Packages/AptInt")
const Constants = require("./Packages/AptInt/Constants")

-- | Configuration | --
const BASE = Constants.BASE

-- | Types | --
export type BigNumber = {
	limbs: { number },
	signum: number,
}

-- | State Management | --
const BigNumber = {}

const APT_META = getmetatable(AptInt.new(0) :: any)

-- // FUNCTIONS // --
-- | Private | --
--[[
	Reads a value for AptInt, which would hang or lie when given a damaged one.

	@param value any -- The value offered as an amount
	@return any? -- The same amount, ready to be worked with, or nil when it is not one
]]
const function read(value: any): any?
	if type(value) ~= "table" or type(value.limbs) ~= "table" then
		return nil
	end

	const signum = value.signum

	if signum ~= 0 and signum ~= 1 and signum ~= -1 then
		return nil
	end

	local limbs: { number } = value.limbs
	local count = 0

	for index = 1, #limbs do
		const limb: any = limbs[index]

		if type(limb) ~= "number" or not (limb >= 0 and limb < BASE) or limb % 1 ~= 0 then
			return nil
		end

		if limb ~= 0 then
			count = index
		end
	end

	if signum == 0 and count > 0 then
		return nil
	end

	if count < #limbs then
		limbs = table.move(limbs, 1, count, 1, {})
	end

	return setmetatable({
		limbs = limbs,
		signum = if count == 0 then 0 else signum,
	}, APT_META)
end

--[[
	Reads one operand, refusing anything that is not a sound value.

	@param value any -- The value offered as an amount
	@param from string -- The function doing the asking, for the message
	@return any -- The same amount, ready to be worked with
	@error Not a BigNumber -- Raised when the value is damaged, or something else
]]
const function expectOne(value: any, from: string): any
	const amount = read(value)

	if not amount then
		error(
			`{from} expects a BigNumber, got a {if type(value) == "table"
				then "damaged or other table"
				else typeof(value)}`,
			3
		)
	end

	return amount
end

--[[
	Copies a result into a table this module owns, since AptInt reuses the one it returns.

	@param result any -- Whatever an operation returned
	@return BigNumber -- The same amount, safe to keep and to save
]]
const function detach(result: any): BigNumber
	return {
		limbs = table.clone(result.limbs),
		signum = result.signum,
	}
end

-- | Public | --
-- [ Making one ] --
--[[
	Makes a value from a number, from text of digits, or from nothing.

	@param value (number | string)? -- A number, a string of digits, or nil for zero
	@return BigNumber -- Plain data, safe to store as it is
	@error Bad value -- Raised for anything else, also for a fraction
]]
function BigNumber.new(value: (number | string)?): BigNumber
	const isWhole = type(value) == "number" and math.isfinite(value) and value % 1 == 0
	const isDigits = type(value) == "string" and string.match(value, "^%-?%d+$") ~= nil

	if value ~= nil and not isWhole and not isDigits then
		error(`BigNumber.new expects a whole number, a string of digits, or nothing, got {tostring(value)}`, 2)
	end

	const built: any = AptInt.new(value)

	return detach(read({ limbs = built.limbs, signum = built.signum }))
end

--[[
	Tells whether a value is a big number that is not damaged.

	@param value any -- Anything at all
	@return boolean -- True when every other function here will take it
]]
function BigNumber.Is(value: any): boolean
	return read(value) ~= nil
end

-- [ Arithmetic ] --
--[[
	Adds two values exactly, at any size. Neither operand is changed.

	@param left BigNumber -- The first value
	@param right BigNumber -- The second value
	@return BigNumber -- Their sum
]]
function BigNumber.Add(left: BigNumber, right: BigNumber): BigNumber
	const a, b = expectOne(left, "BigNumber.Add"), expectOne(right, "BigNumber.Add")

	return detach(a:AddRaw(b))
end

--[[
	Subtracts one value from another. Going below zero gives a negative value.

	@param left BigNumber -- The value to subtract from
	@param right BigNumber -- The value to take away
	@return BigNumber -- What is left
]]
function BigNumber.Subtract(left: BigNumber, right: BigNumber): BigNumber
	const a, b = expectOne(left, "BigNumber.Subtract"), expectOne(right, "BigNumber.Subtract")

	return detach(a:SubtractRaw(b))
end

--[[
	Multiplies two values exactly, at any size. Neither operand is changed.

	@param left BigNumber -- The first value
	@param right BigNumber -- The second value
	@return BigNumber -- Their product
]]
function BigNumber.Multiply(left: BigNumber, right: BigNumber): BigNumber
	const a, b = expectOne(left, "BigNumber.Multiply"), expectOne(right, "BigNumber.Multiply")

	return detach(a:MultiplyRaw(b))
end

--[[
	Divides one value by another, whole, handing back the remainder alongside it.

	@param left BigNumber -- The value to divide
	@param right BigNumber -- The value to divide by
	@return BigNumber -- The whole part of the division
	@return BigNumber -- What was left over
]]
function BigNumber.Divide(left: BigNumber, right: BigNumber): (BigNumber, BigNumber)
	const a, b = expectOne(left, "BigNumber.Divide"), expectOne(right, "BigNumber.Divide")

	const whole, rest = a:DivideRaw(b)

	return detach(whole), detach(rest)
end

--[[
	Returns what is left after dividing one value by another.

	@param left BigNumber -- The value to divide
	@param right BigNumber -- The value to divide by
	@return BigNumber -- What was left over
]]
function BigNumber.Modulo(left: BigNumber, right: BigNumber): BigNumber
	const a, b = expectOne(left, "BigNumber.Modulo"), expectOne(right, "BigNumber.Modulo")

	return detach(a:ModRaw(b))
end

--[[
	Raises a value to a power. Limit a power that comes from a player, because the result can be huge.

	@param value BigNumber -- The value to raise
	@param power BigNumber -- How many times to multiply it by itself
	@return BigNumber -- The result
	@error Below zero -- Raised for a power below zero
]]
function BigNumber.Power(value: BigNumber, power: BigNumber): BigNumber
	const a, b = expectOne(value, "BigNumber.Power"), expectOne(power, "BigNumber.Power")

	assert(b.signum >= 0, "BigNumber.Power expects a power of zero or more")

	return detach(a:PowRaw(b))
end

-- [ Comparing ] --
--[[
	Reports whether one value is smaller than another.

	@param left BigNumber -- The first value
	@param right BigNumber -- The second value
	@return boolean -- True when the first is the smaller
]]
function BigNumber.LessThan(left: BigNumber, right: BigNumber): boolean
	const a, b = expectOne(left, "BigNumber.LessThan"), expectOne(right, "BigNumber.LessThan")

	return a:LowerThanRaw(b)
end

--[[
	Reports whether two values stand for the same amount.

	@param left BigNumber -- The first value
	@param right BigNumber -- The second value
	@return boolean -- True when they stand for the same amount
]]
function BigNumber.Equals(left: BigNumber, right: BigNumber): boolean
	const a, b = expectOne(left, "BigNumber.Equals"), expectOne(right, "BigNumber.Equals")

	return a:EqualsRaw(b)
end

--[[
	Compares two values. The result is what table.sort and others expect.

	@param left BigNumber -- The first value
	@param right BigNumber -- The second value
	@return number -- Negative, zero or positive as the first sorts before, with, or after the second
]]
function BigNumber.Compare(left: BigNumber, right: BigNumber): number
	const a, b = expectOne(left, "BigNumber.Compare"), expectOne(right, "BigNumber.Compare")

	if a:EqualsRaw(b) then
		return 0
	end

	return if a:LowerThanRaw(b) then -1 else 1
end

-- [ Reading it back ] --
--[[
	Returns every digit, exactly, however many there are.

	@param value BigNumber -- The value to spell out
	@return string -- Every digit, with a leading sign when negative
]]
function BigNumber.ToString(value: BigNumber): string
	const amount = expectOne(value, "BigNumber.ToString")

	return amount:ToString()
end

--[[
	Returns an ordinary number. Past 2^53 it is only close.

	@param value BigNumber -- The value to bring back down
	@return number -- The nearest ordinary number
]]
function BigNumber.ToNumber(value: BigNumber): number
	const amount = expectOne(value, "BigNumber.ToNumber")

	return amount:ToNumber()
end

--[[
	Shortens a value to a few digits and a suffix, as Format.Abbreviate does.

	@param value BigNumber -- The value to render
	@param places number? -- How many decimal places to keep, 2 when left out
	@return string -- The value, written to be read at a glance
]]
function BigNumber.Format(value: BigNumber, places: number?): string
	const amount = expectOne(value, "BigNumber.Format")

	return Format.Digits(amount:ToString(), places)
end

-- // INITIALIZATION // --
return table.freeze(BigNumber)
