-- // VARIABLES // --
-- | Modules | --
const Cases = require("../harness/Cases")
const Easing = require("../../src/shared/Tween/Easing")

-- | Configuration | --
const STYLES = {
	"Back",
	"Bounce",
	"Circular",
	"Cubic",
	"Elastic",
	"Exponential",
	"Linear",
	"Quad",
	"Quart",
	"Quint",
	"Sine",
}
const DIRECTIONS = { "In", "Out", "InOut", "OutIn" }
const CLOSE = 1e-3

-- // FUNCTIONS // --
--[[
	Reports whether two numbers are nearly the same.

	@param first number -- One
	@param second number -- The other
	@return boolean -- False also for NaN
]]
const function isClose(first: number, second: number): boolean
	return math.abs(first - second) < CLOSE
end

-- // INITIALIZATION // --
return {
	["every curve goes from zero to one, and stays finite"] = function(test: Cases.Test)
		for _, style in STYLES do
			for _, direction in DIRECTIONS do
				const curve = Easing.Get(style, direction)
				test.True(isClose(curve(0), 0) and isClose(curve(1), 1), `{style}.{direction} keeps its ends`)

				for sample = 0, 100 do
					test.True(math.isfinite(curve(sample / 100)), `{style}.{direction} at {sample}`)
				end

				test.True(isClose(curve(0.5 - 1e-9), curve(0.5 + 1e-9)), `{style}.{direction} has no jump`)
			end
		end
	end,

	["the directions mirror each other"] = function(test: Cases.Test)
		for _, style in STYLES do
			for sample = 1, 9 do
				const alpha = sample / 10
				const into = Easing.Get(style, "In")(alpha)
				test.True(isClose(Easing.Get(style, "Out")(1 - alpha), 1 - into), `{style} Out`)
				test.True(isClose(Easing.Get(style, "InOut")(alpha / 2), into / 2), `{style} InOut`)
				test.True(isClose(Easing.Get(style, "OutIn")(0.5 + alpha / 2), 0.5 + into / 2), `{style} OutIn`)
			end
		end
	end,

	["a curve has the value its formula gives"] = function(test: Cases.Test)
		const expected = {
			Back = -0.0877,
			Bounce = 0.234375,
			Circular = 0.13397,
			Cubic = 0.125,
			Elastic = -0.015625,
			Exponential = 0.03125,
			Linear = 0.5,
			Quad = 0.25,
			Quart = 0.0625,
			Quint = 0.03125,
			Sine = 0.29289,
		}

		for style, value in expected do
			const answer = Easing.Get(style, "In")(0.5)
			test.True(isClose(answer, value), `{style} is {value}, and gave {answer}`)
		end
	end,

	["without a name it is Quad and Out"] = function(test: Cases.Test)
		test.True(Easing.Get() == Easing.Get("Quad", "Out"), "both left out")
		test.True(Easing.Get("Sine") == Easing.Get("Sine", "Out"), "the direction left out")
		test.True(Easing.Get(nil, "In") == Easing.Get("Quad", "In"), "the style left out")
	end,

	["a curve of the game is used as it is, and a bad one refused"] = function(test: Cases.Test)
		const function own(alpha: number): number
			return alpha * 3
		end

		test.True(Easing.Get(own) == own, "the same function")

		for _, wrong in { 0 / 0, math.huge, -math.huge, "text", false } :: { any } do
			test.Raises(function()
				Easing.Get(function(alpha: number): any
					return if alpha == 0.75 then wrong else alpha
				end)
			end, "finite number")
		end

		test.Raises(function()
			Easing.Get(function(): any
				return nil
			end)
		end, "finite number")
	end,

	["an unknown name is refused with the names there are"] = function(test: Cases.Test)
		for _, wrong in { "quad", "", 5, true } :: { any } do
			test.Raises(function()
				Easing.Get(wrong)
			end, "one of Back, Bounce, Circular, Cubic, Elastic, Exponential, Linear, Quad, Quart, Quint, Sine")
			test.Raises(function()
				Easing.Get("Quad", wrong)
			end, "one of In, InOut, Out, OutIn")
		end
	end,
}
