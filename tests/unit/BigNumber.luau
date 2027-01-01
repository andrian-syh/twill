-- // VARIABLES // --
-- | Modules | --
const BigNumber = require("../../src/shared/BigNumber")
const Cases = require("../harness/Cases")

-- | Configuration | --
const HUGE = "123456789012345678901234567890"

const new = BigNumber.new
const text = BigNumber.ToString

-- // INITIALIZATION // --
return {
	["a value reads back digit for digit"] = function(test: Cases.Test)
		const pairs: { { any } } = {
			{ 1500, "1500" },
			{ -7, "-7" },
			{ 0, "0" },
			{ -0, "0" },
			{ "007", "7" },
			{ "-0", "0" },
			{ "-007", "-7" },
			{ "0000000000000000000000", "0" },
			{ "9007199254740993", "9007199254740993" },
			{ `-{HUGE}`, `-{HUGE}` },
			{ 2 ^ 60, "1152921504606846976" },
		}

		for _, pair in pairs do
			test.Equal(text(new(pair[1])), pair[2], `for {pair[1]}`)
		end

		test.Equal(text(new()), "0", "nothing is zero")

		const long = `9{string.rep("0123456789", 100)}`
		test.Equal(text(new(long)), long, "a thousand digits")
	end,

	["what is no whole number is refused, and never cut to one"] = function(test: Cases.Test)
		for _, bad in
			{ "", "abc", "1.5", "1e5", "0x10", "+5", " 5", "--5", "5-", "-", 1.5, 0 / 0, math.huge, {}, true } :: { any }
		do
			test.Raises(function()
				new(bad)
			end, "BigNumber.new expects")
		end
	end,

	["arithmetic is exact, and agrees with ordinary numbers"] = function(test: Cases.Test)
		test.Equal(text(BigNumber.Add(new(HUGE), new(1))), "123456789012345678901234567891", "a sum")
		test.Equal(text(BigNumber.Subtract(new(5), new(9))), "-4", "below zero")
		test.Equal(
			text(BigNumber.Multiply(new("99999999999"), new("99999999999"))),
			"9999999999800000000001",
			"a product"
		)
		test.Equal(text(BigNumber.Power(new(2), new(64))), "18446744073709551616", "a power")
		test.Equal(text(BigNumber.Power(new(-2), new(3))), "-8", "an odd power keeps the sign")
		test.Equal(text(BigNumber.Power(new(5), new(0))), "1", "a power of zero")

		local seed = 12345

		const function random(size: number): number
			seed = (seed * 1103515245 + 12345) % 2 ^ 31
			return seed % (size * 2) - size
		end

		for _ = 1, 500 do
			const left, right = random(2 ^ 30) * 1000 + random(500), random(2 ^ 20)
			const a, b = new(left), new(right)
			test.Equal(text(BigNumber.Add(a, b)), string.format("%d", left + right), `{left} + {right}`)
			test.Equal(BigNumber.Compare(a, b), math.sign(left - right), `{left} against {right}`)

			if right ~= 0 then
				const whole, rest = BigNumber.Divide(a, b)
				test.Equal(text(whole), string.format("%d", left // right), `{left} // {right}`)
				test.Equal(text(rest), string.format("%d", left % right), `{left} % {right}`)
				test.Equal(text(BigNumber.Modulo(a, b)), text(rest), "modulo agrees")
			end
		end
	end,

	["large values divide back into what they were made of"] = function(test: Cases.Test)
		local left = new(HUGE)

		for size = 1, 8 do
			const right = new(`7{string.rep("31", size * 60)}`)
			const rest = new(size)
			const product = BigNumber.Add(BigNumber.Multiply(left, right), rest)
			const whole, remainder = BigNumber.Divide(product, right)

			test.True(BigNumber.Equals(whole, left), `the whole part at size {size}`)
			test.True(BigNumber.Equals(remainder, rest), `the rest at size {size}`)
			left = product
		end
	end,

	["dividing by zero answers zero, as documented"] = function(test: Cases.Test)
		const whole, rest = BigNumber.Divide(new(5), new(0))
		test.Equal(text(whole), "0", "the whole part")
		test.Equal(text(rest), "0", "the rest")
		test.Equal(text(BigNumber.Modulo(new(5), new(0))), "0", "modulo too")
	end,

	["a negative power is refused"] = function(test: Cases.Test)
		test.Raises(function()
			BigNumber.Power(new(2), new(-1))
		end, "BigNumber.Power expects a power of zero or more")
	end,

	["values compare by amount"] = function(test: Cases.Test)
		test.True(BigNumber.LessThan(new(5), new(9)) and not BigNumber.LessThan(new(9), new(5)), "less than")
		test.True(BigNumber.LessThan(new(-9), new(-5)), "below zero")
		test.True(not BigNumber.LessThan(new(5), new(5)), "not less than itself")
		test.True(BigNumber.Equals(new("42"), new(42)), "equal")
		test.True(BigNumber.Equals(new("-0"), BigNumber.Subtract(new(5), new(5))), "every zero is one zero")
	end,

	["a value can be read as a number or as short text"] = function(test: Cases.Test)
		test.Equal(BigNumber.ToNumber(new(-1500)), -1500, "a number")
		test.Equal(BigNumber.Format(new(1750)), "1.75K", "short text")
		test.Equal(BigNumber.Format(new(HUGE), 1), "123.5Oc", "short text of a large one")
	end,

	["no function changes or shares what it was given"] = function(test: Cases.Test)
		const function frozen(value: any): any
			const made: any = new(value)
			table.freeze(made.limbs)
			return table.freeze(made)
		end

		const big = `9{string.rep("8", 900)}`

		for name, call in BigNumber :: { [string]: any } do
			if name == "new" then
				continue
			end

			const left, right = frozen(big), frozen(5)
			test.True(pcall(call, left, if name == "Format" then nil else right), `{name} takes frozen values`)
			test.Equal(text(left), big, `{name} leaves the first alone`)
			test.Equal(text(right), "5", `{name} leaves the second alone`)
			test.Equal(getmetatable(left), nil, `{name} leaves no mark on it`)
		end

		for _, name in { "Add", "Subtract", "Multiply", "Divide", "Modulo", "Power" } do
			for _, pair in { { big, 0 }, { 0, big }, { big, 1 }, { 1, big }, { 5, big }, { big, big } } :: { { any } } do
				if name == "Power" and pair[2] == big then
					continue
				end

				const left: any, right: any = new(pair[1]), new(pair[2])

				for _, result in { (BigNumber :: any)[name](left, right) } do
					test.True(
						result.limbs ~= left.limbs and result.limbs ~= right.limbs,
						`{name} gives digits of its own for {#left.limbs} and {#right.limbs} limbs`
					)
					test.Equal(getmetatable(result), nil, `{name} gives plain data`)
				end
			end
		end
	end,

	["a value that came back from storage works"] = function(test: Cases.Test)
		const stored: any = { limbs = { 10033684, 7358 }, signum = 1 }
		test.Equal(text(stored), "123456789012", "its digits")
		test.Equal(text(BigNumber.Add(stored, new(1))), "123456789013", "it can be added to")
		test.Equal(text({ limbs = {}, signum = 0 }), "0", "zero")
		test.Equal(text({ limbs = { 0 }, signum = -1 }), "0", "a zero with a sign")
		test.Equal(text({ limbs = { 5, 0, 0 }, signum = 1 }), "5", "zeros on top")
		test.Equal(new(123456789012), stored, "the shape that is stored never changes")
	end,

	["a damaged value is told apart, and refused instead of hanging the server"] = function(test: Cases.Test)
		const damaged: { any } = {
			5,
			{},
			{ limbs = 1, signum = 1 },
			{ limbs = { "x" }, signum = 1 },
			{ limbs = { 0 / 0 }, signum = 1 },
			{ limbs = { math.huge }, signum = 1 },
			{ limbs = { 1.5 }, signum = 1 },
			{ limbs = { -5 }, signum = 1 },
			{ limbs = { 2 ^ 24 }, signum = 1 },
			{ limbs = { 5, nil, 7 } :: any, signum = 1 },
			{ limbs = { 5 }, signum = 7 },
			{ limbs = { 5 }, signum = 0 },
			{ limbs = { 5 }, signum = 0 / 0 },
		}

		test.True(BigNumber.Is(new(HUGE)), "a sound one is one")
		test.True(not BigNumber.Is(nil), "nothing is not")

		for index, value in damaged do
			test.Equal(BigNumber.Is(value), false, `{index} is not one`)
			test.Raises(function()
				text(value)
			end, "BigNumber.ToString expects a BigNumber")
			test.Raises(function()
				BigNumber.Add(new(1), value)
			end, "BigNumber.Add expects")
		end
	end,
}
