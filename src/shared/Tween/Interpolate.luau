--[[
	Interpolate (internal to Twill.Tween) - the path between two values of one type.

	A path is worked out once, when the tween is made. It gives its two ends back
	exactly, and it can go past them. Colours mix in Oklab, where the eye sees even
	steps.
]]

-- // VARIABLES // --
-- | Types | --
export type Path = (alpha: number) -> any

type Builder = (from: any, to: any) -> Path

-- | State Management | --
const Interpolate = {}

-- // FUNCTIONS // --
-- | Private | --
-- [ Colour ] --
--[[
	Turns a channel of the screen into light.

	@param channel number -- The channel, also one that no screen can show
	@return number -- The light
]]
const function toLight(channel: number): number
	const shown = math.clamp(channel, 0, 1)

	return if shown > 0.04045 then ((shown + 0.055) / 1.055) ^ 2.4 else shown / 12.92
end

--[[
	Turns light into a channel of the screen.

	@param light number -- The light
	@return number -- The channel, from zero to one
]]
const function toChannel(light: number): number
	return math.clamp(if light > 0.0031308 then 1.055 * light ^ (1 / 2.4) - 0.055 else light * 12.92, 0, 1)
end

--[[
	Turns a colour into Oklab.

	@param colour Color3 -- The colour
	@return vector -- Lightness, green to red, and blue to yellow
]]
const function toOklab(colour: Color3): vector
	const red, green, blue = toLight(colour.R), toLight(colour.G), toLight(colour.B)
	const long = (0.4122214708 * red + 0.5363325363 * green + 0.0514459929 * blue) ^ (1 / 3)
	const medium = (0.2119034982 * red + 0.6806995451 * green + 0.1073969566 * blue) ^ (1 / 3)
	const short = (0.0883024619 * red + 0.2817188376 * green + 0.6299787005 * blue) ^ (1 / 3)

	return vector.create(
		0.2104542553 * long + 0.7936177850 * medium - 0.0040720468 * short,
		1.9779984951 * long - 2.4285922050 * medium + 0.4505937099 * short,
		0.0259040371 * long + 0.7827717662 * medium - 0.8086757660 * short
	)
end

--[[
	Turns Oklab into a colour.

	@param lab vector -- What toOklab gave
	@return Color3 -- The nearest colour a screen can show
]]
const function toColour(lab: vector): Color3
	const long = (lab.x + 0.3963377774 * lab.y + 0.2158037573 * lab.z) ^ 3
	const medium = (lab.x - 0.1055613458 * lab.y - 0.0638541728 * lab.z) ^ 3
	const short = (lab.x - 0.0894841775 * lab.y - 1.2914855480 * lab.z) ^ 3

	return Color3.new(
		toChannel(4.0767416621 * long - 3.3077115913 * medium + 0.2309699292 * short),
		toChannel(-1.2684380046 * long + 2.6097574011 * medium - 0.3413193965 * short),
		toChannel(-0.0041960863 * long - 0.7034186147 * medium + 1.7076147010 * short)
	)
end

-- [ Paths ] --
--[[
	Makes the path of a type that can be added and multiplied.

	@param from any -- The start
	@param to any -- The end
	@return Path -- The path
]]
const function linearPath(from: any, to: any): Path
	const span = to - from

	return function(alpha: number): any
		return from + span * alpha
	end
end

--[[
	Makes the path of a type that has a Lerp of its own.

	@param from any -- The start
	@param to any -- The end
	@return Path -- The path
]]
const function lerpPath(from: any, to: any): Path
	return function(alpha: number): any
		return from:Lerp(to, alpha)
	end
end

const straight: { [string]: Builder } = table.freeze({
	number = linearPath,
	Vector2 = linearPath,
	Vector3 = linearPath,
	UDim2 = lerpPath,
	CFrame = lerpPath,

	UDim = function(from: UDim, to: UDim): Path
		const scale = linearPath(from.Scale, to.Scale)
		const offset = linearPath(from.Offset, to.Offset)

		return function(alpha: number): any
			return UDim.new(scale(alpha), offset(alpha))
		end
	end,

	Color3 = function(from: Color3, to: Color3): Path
		const lab = linearPath(toOklab(from), toOklab(to))

		return function(alpha: number): any
			return toColour(lab(alpha))
		end
	end,

	NumberRange = function(from: NumberRange, to: NumberRange): Path
		const low = linearPath(from.Min, to.Min)
		const high = linearPath(from.Max, to.Max)

		return function(alpha: number): any
			const first, second = low(alpha), high(alpha)

			return NumberRange.new(math.min(first, second), math.max(first, second))
		end
	end,

	boolean = function(from: boolean, to: boolean): Path
		return function(alpha: number): any
			return if alpha < 0.5 then from else to
		end
	end,
}) :: any

--[[
	Makes a curve through control points, for a type with a Lerp.

	@param points { any } -- The start, the control points, and the end
	@return Path -- The curve
]]
const function bezier(points: { any }): Path
	const first, second, third, fourth = points[1], points[2], points[3], points[4]

	if not fourth then
		return function(alpha: number): any
			return first:Lerp(second, alpha):Lerp(second:Lerp(third, alpha), alpha)
		end
	end

	return function(alpha: number): any
		const middle = second:Lerp(third, alpha)
		const before = first:Lerp(second, alpha):Lerp(middle, alpha)

		return before:Lerp(middle:Lerp(third:Lerp(fourth, alpha), alpha), alpha)
	end
end

--[[
	Makes a curve for UDim2, whose own Lerp rounds its offsets at every step.

	@param points { UDim2 } -- The start, the control points, and the end
	@return Path -- The curve
]]
const function udim2Bezier(points: { UDim2 }): Path
	const scales: { Vector2 } = {}
	const offsets: { Vector2 } = {}

	for _, point in points do
		table.insert(scales, Vector2.new(point.X.Scale, point.Y.Scale))
		table.insert(offsets, Vector2.new(point.X.Offset, point.Y.Offset))
	end

	const scale = bezier(scales)
	const offset = bezier(offsets)

	return function(alpha: number): any
		const relative: Vector2 = scale(alpha)
		const absolute: Vector2 = offset(alpha)

		return UDim2.new(relative.X, absolute.X, relative.Y, absolute.Y)
	end
end

const curved: { [string]: (points: { any }) -> Path } = table.freeze({
	Vector2 = bezier,
	Vector3 = bezier,
	CFrame = bezier,
	UDim2 = udim2Bezier,
}) :: any

--[[
	Lists the types that have a path.

	@param builders { [string]: any } -- The paths by type
	@return string -- The types, sorted
]]
const function listTypes(builders: { [string]: any }): string
	const names: { string } = {}

	for name in builders do
		table.insert(names, name)
	end

	table.sort(names)

	return table.concat(names, ", ")
end

-- | Public | --
--[[
	Makes the path from one value to another, straight or through control points.

	@param name string -- What it is for, for the message
	@param from any -- The start
	@param to any -- The end, of the same type
	@param controls { any } -- One or two control points, or none
	@return Path -- The path
	@error No path -- Raised for a type that cannot be moved this way
]]
function Interpolate.For(name: string, from: any, to: any, controls: { any }): Path
	const kind = typeof(from)
	local path: Path

	if #controls > 0 then
		const build = curved[kind]

		if not build then
			error(`'{name}' is a {kind}, which cannot be curved; these can: {listTypes(curved)}`, 0)
		end

		path = build({ from, controls[1], controls[2] or to, if controls[2] then to else nil })
	else
		const build = straight[kind]

		if not build then
			error(`'{name}' is a {kind}, which cannot be tweened; these can: {listTypes(straight)}`, 0)
		end

		path = build(from, to)
	end

	return function(alpha: number): any
		if alpha == 0 then
			return from
		end

		return if alpha == 1 then to else path(alpha)
	end
end

-- // INITIALIZATION // --
return table.freeze(Interpolate)
