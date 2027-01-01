--[[
	Layouts (internal to Twill.Compress) - how each Roblox type is laid out in bytes.

	Text that a game has stored has to stay readable, so an entry is never changed or
	given another tag. A new type is a new entry.
]]

-- // VARIABLES // --
-- | Modules | --
const Stream = require("./Stream")

-- | Configuration | --
const COLOUR_POINT_BYTES = 7
const NUMBER_POINT_BYTES = 12
const FACES = table.freeze({ "Top", "Bottom", "Left", "Right", "Front", "Back" })
const AXES = table.freeze({ "X", "Y", "Z" })

-- | Types | --
export type Layout = {
	Tag: number,
	Write: (writer: Stream.Writer, value: any) -> (),
	Read: (reader: Stream.Reader) -> any,
}

-- // FUNCTIONS // --
-- | Private | --
--[[
	Writes a colour, each channel rounded to the nearest step a screen can show.

	@param writer Stream.Writer -- The stream
	@param value Color3 -- The colour
]]
const function writeColour(writer: Stream.Writer, value: Color3)
	for _, channel in { value.R, value.G, value.B } do
		Stream.WriteByte(writer, math.clamp(math.round(channel * 255), 0, 255))
	end
end

--[[
	Writes which names of a list a value has set, as one byte.

	@param writer Stream.Writer -- The stream
	@param value any -- The value
	@param names { string } -- The names, in the order of their bits
]]
const function writeFlags(writer: Stream.Writer, value: any, names: { string })
	local mask = 0

	for index, name in names do
		if value[name] then
			mask += 2 ^ (index - 1)
		end
	end

	Stream.WriteByte(writer, mask)
end

--[[
	Reads three numbers in single precision.

	@param reader Stream.Reader -- The stream
	@return Vector3 -- The numbers
]]
const function readVector(reader: Stream.Reader): Vector3
	return Vector3.new(Stream.ReadSingle(reader), Stream.ReadSingle(reader), Stream.ReadSingle(reader))
end

--[[
	Reads a colour.

	@param reader Stream.Reader -- The stream
	@return Color3 -- The colour
]]
const function readColour(reader: Stream.Reader): Color3
	return Color3.fromRGB(Stream.ReadByte(reader), Stream.ReadByte(reader), Stream.ReadByte(reader))
end

--[[
	Reads which names of a list were set, as the items of an enum.

	@param reader Stream.Reader -- The stream
	@param names { string } -- The names, in the order of their bits
	@param family any -- The enum that has them
	@return { any } -- The items that were set
]]
const function readFlags(reader: Stream.Reader, names: { string }, family: any): { any }
	const mask = Stream.ReadByte(reader)
	const items: { any } = {}

	for index, name in names do
		if bit32.extract(mask, index - 1) == 1 then
			table.insert(items, family[name])
		end
	end

	return items
end

--[[
	Reads a list of points.

	@param reader Stream.Reader -- The stream
	@param bytes number -- What one point takes
	@param read () -> any -- Reads the next point
	@return any -- The points, in a list
]]
const function readPoints(reader: Stream.Reader, bytes: number, read: () -> any): any
	const count = Stream.ReadCount(reader)
	Stream.ExpectRoom(reader, count, bytes)

	const points: { any } = table.create(count) :: any

	for index = 1, count do
		points[index] = read()
	end

	return points
end

--[[
	Finds an instance by the path it was written as.

	@param path string -- The names from the top, joined by dots
	@return Instance? -- Nothing when it is not here
]]
const function instanceAt(path: string): Instance?
	local current: Instance? = game

	for _, name in string.split(path, ".") do
		current = current and current:FindFirstChild(name)
	end

	return if path == "" then nil else current
end

-- // INITIALIZATION // --
const Layouts: { [string]: Layout } = {
	Vector3 = {
		Tag = 9,
		Write = function(writer: Stream.Writer, value: Vector3)
			Stream.WriteSingles(writer, value.X, value.Y, value.Z)
		end,
		Read = readVector,
	},
	Vector2 = {
		Tag = 10,
		Write = function(writer: Stream.Writer, value: Vector2)
			Stream.WriteSingles(writer, value.X, value.Y)
		end,
		Read = function(reader: Stream.Reader): Vector2
			return Vector2.new(Stream.ReadSingle(reader), Stream.ReadSingle(reader))
		end,
	},
	CFrame = {
		Tag = 11,
		Write = function(writer: Stream.Writer, value: CFrame)
			const axis, angle = value:ToAxisAngle()
			Stream.WriteSingles(writer, value.X, value.Y, value.Z, axis.X, axis.Y, axis.Z, angle)
		end,
		Read = function(reader: Stream.Reader): CFrame
			const position = readVector(reader)
			const axis = readVector(reader)

			return CFrame.fromAxisAngle(axis, Stream.ReadSingle(reader)) + position
		end,
	},
	Color3 = {
		Tag = 12,
		Write = writeColour,
		Read = readColour,
	},
	UDim = {
		Tag = 13,
		Write = function(writer: Stream.Writer, value: UDim)
			Stream.WriteSingles(writer, value.Scale)
			Stream.WriteOffset(writer, value.Offset)
		end,
		Read = function(reader: Stream.Reader): UDim
			return UDim.new(Stream.ReadSingle(reader), Stream.ReadOffset(reader))
		end,
	},
	UDim2 = {
		Tag = 14,
		Write = function(writer: Stream.Writer, value: UDim2)
			Stream.WriteSingles(writer, value.X.Scale, value.Y.Scale)
			Stream.WriteOffset(writer, value.X.Offset)
			Stream.WriteOffset(writer, value.Y.Offset)
		end,
		Read = function(reader: Stream.Reader): UDim2
			const x, y = Stream.ReadSingle(reader), Stream.ReadSingle(reader)

			return UDim2.new(x, Stream.ReadOffset(reader), y, Stream.ReadOffset(reader))
		end,
	},
	Ray = {
		Tag = 15,
		Write = function(writer: Stream.Writer, value: Ray)
			const origin, direction = value.Origin, value.Direction
			Stream.WriteSingles(writer, origin.X, origin.Y, origin.Z, direction.X, direction.Y, direction.Z)
		end,
		Read = function(reader: Stream.Reader): Ray
			const origin = readVector(reader)

			return Ray.new(origin, readVector(reader))
		end,
	},
	Rect = {
		Tag = 16,
		Write = function(writer: Stream.Writer, value: Rect)
			Stream.WriteSingles(writer, value.Min.X, value.Min.Y, value.Max.X, value.Max.Y)
		end,
		Read = function(reader: Stream.Reader): Rect
			return Rect.new(
				Stream.ReadSingle(reader),
				Stream.ReadSingle(reader),
				Stream.ReadSingle(reader),
				Stream.ReadSingle(reader)
			)
		end,
	},
	Region3 = {
		Tag = 17,
		Write = function(writer: Stream.Writer, value: Region3)
			const centre, size = value.CFrame, value.Size
			Stream.WriteSingles(writer, centre.X, centre.Y, centre.Z, size.X, size.Y, size.Z)
		end,
		Read = function(reader: Stream.Reader): Region3
			const centre = readVector(reader)
			const half = readVector(reader) / 2

			return Region3.new(centre - half, centre + half)
		end,
	},
	BrickColor = {
		Tag = 18,
		Write = function(writer: Stream.Writer, value: BrickColor)
			Stream.WriteShorts(writer, value.Number)
		end,
		Read = function(reader: Stream.Reader): BrickColor
			return BrickColor.new(Stream.ReadShort(reader))
		end,
	},
	EnumItem = {
		Tag = 19,
		Write = function(writer: Stream.Writer, value: EnumItem)
			Stream.WriteText(writer, (string.gsub(tostring(value.EnumType), "^Enum%.", "")))
			Stream.WriteCount(writer, value.Value)
		end,
		Read = function(reader: Stream.Reader): EnumItem?
			const family = (Enum :: any)[string.gsub(Stream.ReadText(reader), "^Enum%.", "")]

			return family:FromValue(Stream.ReadCount(reader))
		end,
	},
	ColorSequence = {
		Tag = 20,
		Write = function(writer: Stream.Writer, value: ColorSequence)
			Stream.WriteCount(writer, #value.Keypoints)

			for _, point in value.Keypoints do
				Stream.WriteSingles(writer, point.Time)
				writeColour(writer, point.Value)
			end
		end,
		Read = function(reader: Stream.Reader): ColorSequence
			return (ColorSequence.new :: any)(readPoints(reader, COLOUR_POINT_BYTES, function(): any
				return ColorSequenceKeypoint.new(Stream.ReadSingle(reader), readColour(reader))
			end))
		end,
	},
	NumberSequence = {
		Tag = 21,
		Write = function(writer: Stream.Writer, value: NumberSequence)
			Stream.WriteCount(writer, #value.Keypoints)

			for _, point in value.Keypoints do
				Stream.WriteSingles(writer, point.Time, point.Value, point.Envelope)
			end
		end,
		Read = function(reader: Stream.Reader): NumberSequence
			return (NumberSequence.new :: any)(readPoints(reader, NUMBER_POINT_BYTES, function(): any
				return NumberSequenceKeypoint.new(
					Stream.ReadSingle(reader),
					Stream.ReadSingle(reader),
					Stream.ReadSingle(reader)
				)
			end))
		end,
	},
	DateTime = {
		Tag = 22,
		Write = function(writer: Stream.Writer, value: DateTime)
			Stream.WriteDouble(writer, value.UnixTimestamp)
		end,
		Read = function(reader: Stream.Reader): DateTime
			return DateTime.fromUnixTimestamp(Stream.ReadDouble(reader))
		end,
	},
	PhysicalProperties = {
		Tag = 23,
		Write = function(writer: Stream.Writer, value: PhysicalProperties)
			Stream.WriteSingles(
				writer,
				value.Density,
				value.Friction,
				value.Elasticity,
				value.FrictionWeight,
				value.ElasticityWeight
			)
		end,
		Read = function(reader: Stream.Reader): PhysicalProperties
			return PhysicalProperties.new(
				Stream.ReadSingle(reader),
				Stream.ReadSingle(reader),
				Stream.ReadSingle(reader),
				Stream.ReadSingle(reader),
				Stream.ReadSingle(reader)
			)
		end,
	},
	Font = {
		Tag = 24,
		Write = function(writer: Stream.Writer, value: Font)
			Stream.WriteText(writer, value.Family)
			Stream.WriteCount(writer, value.Weight.Value)
			Stream.WriteCount(writer, value.Style.Value)
		end,
		Read = function(reader: Stream.Reader): Font
			const family = Stream.ReadText(reader)
			const weight = Enum.FontWeight:FromValue(Stream.ReadCount(reader))
			const style = Enum.FontStyle:FromValue(Stream.ReadCount(reader))

			return Font.new(family, weight or Enum.FontWeight.Regular, style or Enum.FontStyle.Normal)
		end,
	},
	NumberRange = {
		Tag = 25,
		Write = function(writer: Stream.Writer, value: NumberRange)
			Stream.WriteSingles(writer, value.Min, value.Max)
		end,
		Read = function(reader: Stream.Reader): NumberRange
			return NumberRange.new(Stream.ReadSingle(reader), Stream.ReadSingle(reader))
		end,
	},
	TweenInfo = {
		Tag = 26,
		Write = function(writer: Stream.Writer, value: TweenInfo)
			Stream.WriteSingles(writer, value.Time, value.DelayTime)
			Stream.WriteByte(writer, value.EasingStyle.Value)
			Stream.WriteByte(writer, value.EasingDirection.Value)
			Stream.WriteByte(writer, if value.Reverses then 1 else 0)
			Stream.WriteOffset(writer, value.RepeatCount)
		end,
		Read = function(reader: Stream.Reader): TweenInfo
			const time, delay = Stream.ReadSingle(reader), Stream.ReadSingle(reader)
			const style = Enum.EasingStyle:FromValue(Stream.ReadByte(reader))
			const direction = Enum.EasingDirection:FromValue(Stream.ReadByte(reader))
			const isReversing = Stream.ReadByte(reader) == 1

			return TweenInfo.new(
				time,
				style or Enum.EasingStyle.Linear,
				direction or Enum.EasingDirection.Out,
				Stream.ReadOffset(reader),
				isReversing,
				delay
			)
		end,
	},
	Axes = {
		Tag = 27,
		Write = function(writer: Stream.Writer, value: Axes)
			writeFlags(writer, value, AXES)
		end,
		Read = function(reader: Stream.Reader): Axes
			return Axes.new(table.unpack(readFlags(reader, AXES, Enum.Axis)))
		end,
	},
	Faces = {
		Tag = 28,
		Write = function(writer: Stream.Writer, value: Faces)
			writeFlags(writer, value, FACES)
		end,
		Read = function(reader: Stream.Reader): Faces
			return Faces.new(table.unpack(readFlags(reader, FACES, Enum.NormalId)))
		end,
	},
	Vector3int16 = {
		Tag = 29,
		Write = function(writer: Stream.Writer, value: Vector3int16)
			Stream.WriteShorts(writer, value.X, value.Y, value.Z)
		end,
		Read = function(reader: Stream.Reader): Vector3int16
			return Vector3int16.new(Stream.ReadShort(reader), Stream.ReadShort(reader), Stream.ReadShort(reader))
		end,
	},
	Vector2int16 = {
		Tag = 30,
		Write = function(writer: Stream.Writer, value: Vector2int16)
			Stream.WriteShorts(writer, value.X, value.Y)
		end,
		Read = function(reader: Stream.Reader): Vector2int16
			return Vector2int16.new(Stream.ReadShort(reader), Stream.ReadShort(reader))
		end,
	},
	Instance = {
		Tag = 31,
		Write = function(writer: Stream.Writer, value: Instance)
			Stream.WriteText(writer, value:GetFullName())
		end,
		Read = function(reader: Stream.Reader): Instance?
			return instanceAt(Stream.ReadText(reader))
		end,
	},
}

return table.freeze(Layouts)
