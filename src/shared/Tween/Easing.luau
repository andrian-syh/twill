--[[
	Easing (internal to Twill.Tween) - the shapes progress takes from start to end.

	Each family is written once as its In curve, and the other directions come from
	it. A curve may leave zero to one on the way, as Back and Elastic do.
]]

-- // VARIABLES // --
-- | Configuration | --
const DEFAULT_STYLE = "Quad"
const DEFAULT_DIRECTION = "Out"
const DIRECTIONS = "In, InOut, Out, OutIn"
const ELASTIC_PERIOD = 0.3
const BACK_OVERSHOOT = 1.70158
const BOUNCE_SCALE = 7.5625
const BOUNCE_STEP = 2.75
const SAMPLES = table.freeze({ 0, 0.25, 0.5, 0.75, 1 })

-- | Types | --
export type Curve = (alpha: number) -> number

-- | State Management | --
const Easing = {}

-- // FUNCTIONS // --
-- | Private | --
--[[
	A ball that comes to rest, from its first fall to its last.

	@param alpha number -- Progress
	@return number -- Its height above the start
]]
const function settle(alpha: number): number
	if alpha < 1 / BOUNCE_STEP then
		return BOUNCE_SCALE * alpha ^ 2
	elseif alpha < 2 / BOUNCE_STEP then
		return BOUNCE_SCALE * (alpha - 1.5 / BOUNCE_STEP) ^ 2 + 0.75
	elseif alpha < 2.5 / BOUNCE_STEP then
		return BOUNCE_SCALE * (alpha - 2.25 / BOUNCE_STEP) ^ 2 + 0.9375
	end

	return BOUNCE_SCALE * (alpha - 2.625 / BOUNCE_STEP) ^ 2 + 0.984375
end

--[[
	Makes the four directions of a family.

	@param base Curve -- Its In curve
	@return { [string]: Curve } -- The curves by direction
]]
const function family(base: Curve): { [string]: Curve }
	return table.freeze({
		In = base,
		Out = function(alpha: number): number
			return 1 - base(1 - alpha)
		end,
		InOut = function(alpha: number): number
			return if alpha < 0.5 then 0.5 * base(alpha * 2) else 1 - 0.5 * base(2 - alpha * 2)
		end,
		OutIn = function(alpha: number): number
			return if alpha < 0.5 then 0.5 * (1 - base(1 - alpha * 2)) else 0.5 + 0.5 * base(alpha * 2 - 1)
		end,
	}) :: { [string]: Curve }
end

const styles: { [string]: { [string]: Curve } } = table.freeze({
	Linear = family(function(alpha: number): number
		return alpha
	end),
	Quad = family(function(alpha: number): number
		return alpha ^ 2
	end),
	Cubic = family(function(alpha: number): number
		return alpha ^ 3
	end),
	Quart = family(function(alpha: number): number
		return alpha ^ 4
	end),
	Quint = family(function(alpha: number): number
		return alpha ^ 5
	end),
	Sine = family(function(alpha: number): number
		return 1 - math.cos(alpha * math.pi * 0.5)
	end),
	Exponential = family(function(alpha: number): number
		return if alpha == 0 then 0 else 2 ^ (10 * (alpha - 1))
	end),
	Circular = family(function(alpha: number): number
		return 1 - math.sqrt(1 - alpha ^ 2)
	end),
	Back = family(function(alpha: number): number
		return alpha ^ 2 * ((BACK_OVERSHOOT + 1) * alpha - BACK_OVERSHOOT)
	end),
	Elastic = family(function(alpha: number): number
		if alpha == 0 or alpha == 1 then
			return alpha
		end

		const shifted = alpha - 1

		return -(2 ^ (10 * shifted)) * math.sin((shifted - ELASTIC_PERIOD * 0.25) * (2 * math.pi / ELASTIC_PERIOD))
	end),
	Bounce = family(function(alpha: number): number
		return 1 - settle(1 - alpha)
	end),
}) :: { [string]: { [string]: Curve } }

--[[
	Lists the styles.

	@return string -- Their names, sorted
]]
const function listStyles(): string
	const names: { string } = {}

	for name in styles do
		table.insert(names, name)
	end

	table.sort(names)

	return table.concat(names, ", ")
end

-- | Public | --
--[[
	Returns the curve of a style, or checks one that a game wrote.

	@param style (string | Curve)? -- The style, or a curve
	@param direction string? -- The direction of the style
	@return Curve -- The curve
	@error Unknown -- Raised on a name that does not exist, or a curve that gives no finite number
]]
function Easing.Get(style: (string | Curve)?, direction: string?): Curve
	if type(style) == "function" then
		for _, alpha in SAMPLES do
			const answer: any = style(alpha)

			if type(answer) ~= "number" or not math.isfinite(answer) then
				error(`EasingStyle gave {tostring(answer)} at {alpha}, and it has to give a finite number`, 0)
			end
		end

		return style
	end

	const found = styles[(style or DEFAULT_STYLE) :: any]

	if not found then
		error(`EasingStyle is {tostring(style)}, and it has to be a curve or one of {listStyles()}`, 0)
	end

	const curve = found[(direction or DEFAULT_DIRECTION) :: any]

	if not curve then
		error(`EasingDirection is {tostring(direction)}, and it has to be one of {DIRECTIONS}`, 0)
	end

	return curve
end

-- // INITIALIZATION // --
return table.freeze(Easing)
