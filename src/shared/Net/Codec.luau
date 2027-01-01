--[[
	Codec (internal to Twill.Net) - a type turned into what writes it to bytes and reads it back.

	A codec never trusts what it reads. It reads nothing past the end, makes room for
	nothing the message could not hold, and takes NaN, endless numbers, and broken text
	from a client only where a type says Unchecked.
]]

-- // VARIABLES // --
-- | Modules | --
const Stream = require("../Compress/Stream")
const Types = require("./Types")

-- | Configuration | --
const LARGEST_SINGLE = 3.4028235677973366e38
const LARGEST_HALF = 65519
const LARGEST_COUNT = 2 ^ 35 - 1
const HALF_ROOT = math.sqrt(0.5)
const QUARTER_STEPS = 1023
const RIGID_ERROR = 1e-3

-- | Types | --
export type Writer = {
	Data: buffer,
	At: number,
	Refs: { Instance },
	IsUpstream: boolean,
	[string]: any,
}

export type Reader = {
	Data: buffer,
	At: number,
	Size: number,
	Refs: { [number]: any },
	RefsBase: number,
	IsUpstream: boolean,
	IsStrict: boolean,
	[string]: any,
}

export type Codec = {
	Name: string,
	Least: number,
	Kinds: { string },
	IsWidest: boolean?,
	Holds: ((value: any) -> boolean)?,
	HasPlayer: boolean?,
	Write: (writer: Writer, value: any) -> (),
	Read: (reader: Reader) -> any,
}

-- | State Management | --
const Codec = {}
const plain: { [string]: Codec } = {}
const builders: { [string]: (token: any) -> Codec } = {}

-- // FUNCTIONS // --
-- | Private | --
-- [ Checks ] --
--[[
	Refuses a value that a type cannot carry.

	@param value any -- The value
	@param expected string -- The type
]]
const function refuse(value: any, expected: string)
	const shown = if value == nil
		then "nothing"
		elseif type(value) == "number" then tostring(value)
		else `a {typeof(value)}`
	error(`expected {expected}, got {shown}`, 0)
end

--[[
	Refuses a number from a client that is NaN or endless.

	@param reader Reader -- Where it came from
	@param value number -- The number
	@return number -- The number
]]
const function finite(reader: Reader, value: number): number
	if reader.IsStrict and not math.isfinite(value) then
		error("a number is not finite", 0)
	end

	return value
end

-- [ Numbers ] --
--[[
	Writes a number in single precision. One that would become endless is refused.

	@param writer Writer -- The message
	@param value number -- The number
]]
const function writeSingle(writer: Writer, value: number)
	if math.abs(value) > LARGEST_SINGLE and value ~= math.huge and value ~= -math.huge then
		refuse(value, "a number of single precision")
	end

	const at = Stream.Claim(writer :: any, 4)
	buffer.writef32(writer.Data, at, value)
end

--[[
	Reads a number in single precision.

	@param reader Reader -- The message
	@return number -- The number
]]
const function readSingle(reader: Reader): number
	return finite(reader, buffer.readf32(reader.Data, Stream.Pass(reader :: any, 4)))
end

--[[
	Writes a number in half precision.

	@param writer Writer -- The message
	@param value number -- The number
]]
const function writeHalf(writer: Writer, value: number)
	const size = math.abs(value)
	local bits = if value < 0 or 1 / value < 0 then 0x8000 else 0

	if value ~= value then
		bits = 0x7E00
	elseif size == math.huge then
		bits += 0x7C00
	elseif size > LARGEST_HALF then
		refuse(value, "a number of half precision")
	elseif size > 0 then
		const mantissa, exponent = math.frexp(size)
		bits += if exponent < -13
			then math.round(size * 2 ^ 24)
			else (exponent + 14) * 1024 + math.round((mantissa * 2 - 1) * 1024)
	end

	const at = Stream.Claim(writer :: any, 2)
	buffer.writeu16(writer.Data, at, bits)
end

--[[
	Reads a number in half precision.

	@param reader Reader -- The message
	@return number -- The number
]]
const function readHalf(reader: Reader): number
	const bits = buffer.readu16(reader.Data, Stream.Pass(reader :: any, 2))
	const sign = if bits >= 0x8000 then -1 else 1
	const exponent = bits // 1024 % 32
	const mantissa = bits % 1024

	if exponent == 31 then
		return finite(reader, if mantissa == 0 then sign * math.huge else 0 / 0)
	end

	return if exponent == 0 then sign * mantissa * 2 ^ -24 else sign * (1 + mantissa / 1024) * 2 ^ (exponent - 15)
end

--[[
	Adds a type of whole numbers with a fixed size.

	@param name string -- The type
	@param bytes number -- Its size
	@param least number -- The smallest number it holds
	@param most number -- The largest
	@param write (data: buffer, at: number, value: number) -> () -- Writes one
	@param read (data: buffer, at: number) -> number -- Reads one
]]
const function addWhole(
	name: string,
	bytes: number,
	least: number,
	most: number,
	write: (data: buffer, at: number, value: number) -> (),
	read: (data: buffer, at: number) -> number
)
	plain[name] = {
		Name = name,
		Least = bytes,
		Kinds = { "number" },
		Write = function(writer: Writer, value: any)
			if type(value) ~= "number" or value % 1 ~= 0 or not (value >= least and value <= most) then
				refuse(value, `a whole number from {least} to {most}`)
			end

			const at = Stream.Claim(writer :: any, bytes)
			write(writer.Data, at, value)
		end,
		Read = function(reader: Reader): any
			return read(reader.Data, Stream.Pass(reader :: any, bytes))
		end,
	}
end

--[[
	Adds a type of whole numbers that is short when they are small.

	@param name string -- The type
	@param least number -- The smallest number it holds
	@param most number -- The largest
	@param write (writer: any, value: number) -> () -- Writes one
	@param read (reader: any) -> number -- Reads one
]]
const function addVariable(
	name: string,
	least: number,
	most: number,
	write: (writer: any, value: number) -> (),
	read: (reader: any) -> number
)
	plain[name] = {
		Name = name,
		Least = 1,
		Kinds = { "number" },
		Write = function(writer: Writer, value: any)
			if type(value) ~= "number" or value % 1 ~= 0 or not (value >= least and value <= most) then
				refuse(value, `a whole number from {least} to {most}`)
			end

			write(writer, value)
		end,
		Read = read,
	}
end

--[[
	Adds a type that is made of numbers of one kind.

	@param name string -- The type
	@param kind string -- What typeof says of its values
	@param bytes number -- What one of its numbers takes
	@param split (value: any) -> { number } -- Takes a value apart
	@param join (...number) -> any -- Puts one together
	@param isWidest boolean -- Whether it carries everything its kind can hold
	@param count number -- How many numbers there are
]]
const function addParts(
	name: string,
	kind: string,
	bytes: number,
	split: (value: any) -> { number },
	join: (...number) -> any,
	isWidest: boolean,
	count: number
)
	const write: any = if bytes == 2 then writeHalf else writeSingle
	const read: any = if bytes == 2 then readHalf else readSingle

	plain[name] = {
		Name = name,
		Least = bytes * count,
		Kinds = { kind },
		IsWidest = isWidest,
		Write = function(writer: Writer, value: any)
			if typeof(value) ~= kind then
				refuse(value, `a {kind}`)
			end

			for _, number in split(value) do
				write(writer, number)
			end
		end,
		Read = function(reader: Reader): any
			const numbers: { number } = table.create(count) :: any

			for index = 1, count do
				numbers[index] = read(reader)
			end

			return join(table.unpack(numbers, 1, count))
		end,
	}
end

-- [ Rotations ] --
--[[
	Writes a rotation in four bytes: the three smaller parts of its quaternion.

	@param writer Writer -- The message
	@param value CFrame -- A CFrame that only moves and turns
]]
const function writeRotation(writer: Writer, value: CFrame)
	const right, up, back = value.RightVector, value.UpVector, -value.LookVector
	const isRigid = math.abs(right.Magnitude - 1) <= RIGID_ERROR
		and math.abs(up.Magnitude - 1) <= RIGID_ERROR
		and (right:Cross(up) - back).Magnitude <= RIGID_ERROR

	if not isRigid then
		error("expected a CFrame that only moves and turns, and this one also scales, skews, or mirrors", 0)
	end

	const axis, angle = value:ToAxisAngle()
	const turn = axis * math.sin(angle / 2)
	const parts = { turn.X, turn.Y, turn.Z, math.cos(angle / 2) }
	local largest = 1

	for index = 2, 4 do
		if math.abs(parts[index]) > math.abs(parts[largest]) then
			largest = index
		end
	end

	const sign = if parts[largest] < 0 then -1 else 1
	local bits = largest - 1

	for index, part in parts do
		if index ~= largest then
			const step = math.round((part * sign / HALF_ROOT + 1) / 2 * QUARTER_STEPS)
			bits = bits * 1024 + math.clamp(step, 0, QUARTER_STEPS)
		end
	end

	const at = Stream.Claim(writer :: any, 4)
	buffer.writeu32(writer.Data, at, bits)
end

--[[
	Reads a rotation, and puts it at a position.

	@param reader Reader -- The message
	@param position Vector3 -- Where it is
	@return CFrame -- The CFrame
]]
const function readRotation(reader: Reader, position: Vector3): CFrame
	const bits = buffer.readu32(reader.Data, Stream.Pass(reader :: any, 4))
	const largest = bits // 2 ^ 30 + 1
	const parts: { number } = {}
	local left = bits
	local sum = 0

	for index = 4, 1, -1 do
		if index ~= largest then
			const part = (left % 1024 / QUARTER_STEPS * 2 - 1) * HALF_ROOT
			left //= 1024
			parts[index] = part
			sum += part * part
		end
	end

	parts[largest] = math.sqrt(math.max(1 - sum, 0))

	return CFrame.new(position.X, position.Y, position.Z, parts[1], parts[2], parts[3], parts[4])
end

--[[
	Adds a type for a CFrame that only moves and turns.

	@param name string -- The type
	@param bytes number -- What one number of its position takes
]]
const function addRigid(name: string, bytes: number)
	const write: any = if bytes == 2 then writeHalf else writeSingle
	const read: any = if bytes == 2 then readHalf else readSingle

	plain[name] = {
		Name = name,
		Least = bytes * 3 + 4,
		Kinds = { "CFrame" },
		Write = function(writer: Writer, value: any)
			if typeof(value) ~= "CFrame" then
				refuse(value, "a CFrame")
			end

			write(writer, value.X)
			write(writer, value.Y)
			write(writer, value.Z)
			writeRotation(writer, value)
		end,
		Read = function(reader: Reader): any
			const x, y, z = read(reader), read(reader), read(reader)

			return readRotation(reader, Vector3.new(x, y, z))
		end,
	}
end

-- [ Text and bytes ] --
--[[
	Writes bytes after their count.

	@param writer Writer -- The message
	@param value string -- The bytes
	@param most number -- How many are allowed
]]
const function writeText(writer: Writer, value: string, most: number)
	if #value > most then
		error(`expected at most {most} bytes, got {#value}`, 0)
	end

	Stream.WriteText(writer :: any, value)
end

--[[
	Reads bytes after their count.

	@param reader Reader -- The message
	@param most number -- How many are allowed
	@return string -- The bytes
]]
const function readBytes(reader: Reader, most: number): string
	const count = Stream.ReadCount(reader :: any)

	if count > most then
		error(`a text is longer than {most} bytes`, 0)
	end

	return buffer.readstring(reader.Data, Stream.Pass(reader :: any, count), count)
end

--[[
	Reads text, and refuses broken text from a client.

	@param reader Reader -- The message
	@param most number -- How many bytes are allowed
	@return string -- The text
]]
const function readText(reader: Reader, most: number): string
	const text = readBytes(reader, most)

	if reader.IsStrict and not utf8.len(text) then
		error("a text is not valid UTF-8", 0)
	end

	return text
end

--[[
	Writes an instance: its place among those that travel beside the message.

	@param writer Writer -- The message
	@param value Instance -- The instance
]]
const function writeInstance(writer: Writer, value: Instance)
	table.insert(writer.Refs, value)
	Stream.WriteCount(writer :: any, #writer.Refs)
end

--[[
	Reads an instance.

	@param reader Reader -- The message
	@return Instance? -- Nothing when it does not exist on this side
]]
const function readInstance(reader: Reader): Instance?
	const place = Stream.ReadCount(reader :: any)

	return reader.Refs[reader.RefsBase + place]
end

-- | Public | --
--[[
	Makes the codec of a type.

	@param token Types.Token -- The type
	@return Codec -- Its codec
	@error Unusable -- Raised for anything that is no type, or one that can never work
]]
function Codec.Compile(token: any): Codec
	assert(Types.Is(token), `expected a type from Net.Types, got a {typeof(token)}`)

	const known = plain[token.Kind]

	if known then
		return known
	end

	const build = builders[token.Kind]
	assert(build, `Net has no type '{token.Kind}'`)

	return build(token)
end

--[[
	Writes the arguments of a call.

	@param codecs { Codec } -- Their codecs
	@param writer Writer -- The message
	@param ... any -- The arguments
	@error Unwritable -- Raised with the place of the argument that cannot travel
]]
function Codec.Write(codecs: { Codec }, writer: Writer, ...: any)
	if select("#", ...) > #codecs then
		error(`it takes {#codecs} value(s), and was given {select("#", ...)}`, 0)
	end

	for index, codec in codecs do
		writer.Argument = index
		codec.Write(writer, (select(index, ...)))
	end

	writer.Argument = nil
end

--[[
	Reads the arguments of a call.

	@param codecs { Codec } -- Their codecs
	@param reader Reader -- The message
	@return { any } -- The arguments; those that are missing leave a gap
	@error Unreadable -- Raised when the bytes are not such arguments
]]
function Codec.Read(codecs: { Codec }, reader: Reader): { any }
	const values: { any } = table.create(#codecs) :: any

	for index, codec in codecs do
		values[index] = codec.Read(reader)
	end

	return values
end

-- // INITIALIZATION // --
addWhole("NumberU8", 1, 0, 255, buffer.writeu8, buffer.readu8)
addWhole("NumberU16", 2, 0, 65535, buffer.writeu16, buffer.readu16)
addWhole("NumberU32", 4, 0, 4294967295, buffer.writeu32, buffer.readu32)
addWhole("NumberI8", 1, -128, 127, buffer.writei8, buffer.readi8)
addWhole("NumberI16", 2, -32768, 32767, buffer.writei16, buffer.readi16)
addWhole("NumberI32", 4, -2147483648, 2147483647, buffer.writei32, buffer.readi32)
addVariable("NumberVarU", 0, LARGEST_COUNT, Stream.WriteCount, Stream.ReadCount)
addVariable("NumberVarI", -(LARGEST_COUNT + 1) / 2, LARGEST_COUNT // 2, Stream.WriteOffset, Stream.ReadOffset)

for name, codec in { NumberF16 = { 2, writeHalf, readHalf }, NumberF32 = { 4, writeSingle, readSingle } } :: any do
	plain[name] = {
		Name = name,
		Least = codec[1],
		Kinds = { "number" },
		Write = function(writer: Writer, value: any)
			if type(value) ~= "number" then
				refuse(value, "a number")
			end

			codec[2](writer, value)
		end,
		Read = codec[3],
	}
end

plain.NumberF64 = {
	Name = "NumberF64",
	Least = 8,
	Kinds = { "number" },
	IsWidest = true,
	Write = function(writer: Writer, value: any)
		if type(value) ~= "number" then
			refuse(value, "a number")
		end

		Stream.WriteDouble(writer :: any, value)
	end,
	Read = function(reader: Reader): any
		return finite(reader, Stream.ReadDouble(reader :: any))
	end,
}

plain.Boolean = {
	Name = "Boolean",
	Least = 1,
	Kinds = { "boolean" },
	Write = function(writer: Writer, value: any)
		if type(value) ~= "boolean" then
			refuse(value, "a boolean")
		end

		Stream.WriteByte(writer :: any, if value then 1 else 0)
	end,
	Read = function(reader: Reader): any
		return Stream.ReadByte(reader :: any) == 1
	end,
}

plain.Nil = {
	Name = "Nil",
	Least = 0,
	Kinds = { "nil" },
	Write = function(_writer: Writer, value: any)
		if value ~= nil then
			refuse(value, "nothing")
		end
	end,
	Read = function(): any
		return nil
	end,
}

for name, bytes in { Vector2F16 = 2, Vector2F32 = 4 } :: { [string]: number } do
	addParts(name, "Vector2", bytes, function(value: Vector2): { number }
		return { value.X, value.Y }
	end, function(...: number): any
		return (Vector2.new :: any)(...)
	end, bytes == 4, 2)
end

for name, bytes in { Vector3F16 = 2, Vector3F32 = 4 } :: { [string]: number } do
	addParts(name, "Vector3", bytes, function(value: Vector3): { number }
		return { value.X, value.Y, value.Z }
	end, function(...: number): any
		return (Vector3.new :: any)(...)
	end, bytes == 4, 3)
end

addParts("CFrame", "CFrame", 4, function(value: CFrame): { number }
	return { value:GetComponents() }
end, function(...: number): any
	return (CFrame.new :: any)(...)
end, true, 12)
addRigid("CFrameRot", 4)
addRigid("CFrameRotF16", 2)

addParts("Color3F32", "Color3", 4, function(value: Color3): { number }
	return { value.R, value.G, value.B }
end, function(...: number): any
	return (Color3.new :: any)(...)
end, true, 3)

plain.Color3 = {
	Name = "Color3",
	Least = 3,
	Kinds = { "Color3" },
	Write = function(writer: Writer, value: any)
		if typeof(value) ~= "Color3" then
			refuse(value, "a Color3")
		end

		for _, channel in { value.R, value.G, value.B } do
			Stream.WriteByte(
				writer :: any,
				if channel == channel then math.clamp(math.round(channel * 255), 0, 255) else 0
			)
		end
	end,
	Read = function(reader: Reader): any
		const red, green = Stream.ReadByte(reader :: any), Stream.ReadByte(reader :: any)

		return Color3.fromRGB(red, green, Stream.ReadByte(reader :: any))
	end,
}

plain.BrickColor = {
	Name = "BrickColor",
	Least = 2,
	Kinds = { "BrickColor" },
	Write = function(writer: Writer, value: any)
		if typeof(value) ~= "BrickColor" then
			refuse(value, "a BrickColor")
		end

		Stream.WriteShorts(writer :: any, value.Number)
	end,
	Read = function(reader: Reader): any
		return BrickColor.new(Stream.ReadShort(reader :: any))
	end,
}

plain.UDim = {
	Name = "UDim",
	Least = 5,
	Kinds = { "UDim" },
	Write = function(writer: Writer, value: any)
		if typeof(value) ~= "UDim" then
			refuse(value, "a UDim")
		end

		writeSingle(writer, value.Scale)
		Stream.WriteOffset(writer :: any, value.Offset)
	end,
	Read = function(reader: Reader): any
		return UDim.new(readSingle(reader), Stream.ReadOffset(reader :: any))
	end,
}

plain.UDim2 = {
	Name = "UDim2",
	Least = 10,
	Kinds = { "UDim2" },
	Write = function(writer: Writer, value: any)
		if typeof(value) ~= "UDim2" then
			refuse(value, "a UDim2")
		end

		plain.UDim.Write(writer, value.X)
		plain.UDim.Write(writer, value.Y)
	end,
	Read = function(reader: Reader): any
		const x = plain.UDim.Read(reader)

		return (UDim2.new :: any)(x, plain.UDim.Read(reader))
	end,
}

addParts("Rect", "Rect", 4, function(value: Rect): { number }
	return { value.Min.X, value.Min.Y, value.Max.X, value.Max.Y }
end, function(...: number): any
	return (Rect.new :: any)(...)
end, true, 4)

addParts("Region3", "Region3", 4, function(value: Region3): { number }
	const centre, half = value.CFrame.Position, value.Size / 2
	const least, most = centre - half, centre + half

	return { least.X, least.Y, least.Z, most.X, most.Y, most.Z }
end, function(...: number): any
	const x, y, z, toX, toY, toZ = ...

	return Region3.new(Vector3.new(x, y, z), Vector3.new(toX, toY, toZ))
end, true, 6)

addParts("NumberRange", "NumberRange", 4, function(value: NumberRange): { number }
	return { value.Min, value.Max }
end, function(...: number): any
	return (NumberRange.new :: any)(...)
end, true, 2)

plain.TweenInfo = {
	Name = "TweenInfo",
	Least = 12,
	Kinds = { "TweenInfo" },
	Write = function(writer: Writer, value: any)
		if typeof(value) ~= "TweenInfo" then
			refuse(value, "a TweenInfo")
		end

		writeSingle(writer, value.Time)
		writeSingle(writer, value.DelayTime)
		Stream.WriteByte(writer :: any, value.EasingStyle.Value)
		Stream.WriteByte(writer :: any, value.EasingDirection.Value)
		Stream.WriteByte(writer :: any, if value.Reverses then 1 else 0)
		Stream.WriteOffset(writer :: any, value.RepeatCount)
	end,
	Read = function(reader: Reader): any
		const time, delay = readSingle(reader), readSingle(reader)
		const style = Enum.EasingStyle:FromValue(Stream.ReadByte(reader :: any))
		const direction = Enum.EasingDirection:FromValue(Stream.ReadByte(reader :: any))
		const reverses = Stream.ReadByte(reader :: any) == 1

		if not style or not direction then
			error("an easing does not exist", 0)
		end

		return TweenInfo.new(time, style, direction, Stream.ReadOffset(reader :: any), reverses, delay)
	end,
}

plain.DateTime = {
	Name = "DateTime",
	Least = 8,
	Kinds = { "DateTime" },
	Write = function(writer: Writer, value: any)
		if typeof(value) ~= "DateTime" then
			refuse(value, "a DateTime")
		end

		Stream.WriteDouble(writer :: any, value.UnixTimestampMillis)
	end,
	Read = function(reader: Reader): any
		const moment = Stream.ReadDouble(reader :: any)

		if not math.isfinite(moment) then
			error("a moment is not finite", 0)
		end

		return DateTime.fromUnixTimestampMillis(moment)
	end,
}

--[[
	Adds a type that is a row of points over time.

	@param name string -- The type
	@param bytes number -- What one point takes
	@param split (point: any) -> { number } -- Takes a point apart
	@param join (numbers: { number }) -> any -- Puts one together
]]
const function addSequence(
	name: string,
	bytes: number,
	split: (point: any) -> { number },
	join: (numbers: { number }) -> any
)
	plain[name] = {
		Name = name,
		Least = 1,
		Kinds = { name },
		Write = function(writer: Writer, value: any)
			if typeof(value) ~= name then
				refuse(value, `a {name}`)
			end

			Stream.WriteCount(writer :: any, #value.Keypoints)

			for _, point in value.Keypoints do
				for _, number in split(point) do
					writeSingle(writer, number)
				end
			end
		end,
		Read = function(reader: Reader): any
			const count = Stream.ReadCount(reader :: any)
			Stream.ExpectRoom(reader :: any, count, bytes)

			const points: { any } = table.create(count) :: any

			for index = 1, count do
				const numbers: { number } = {}

				for _ = 1, bytes // 4 do
					table.insert(numbers, readSingle(reader))
				end

				points[index] = join(numbers)
			end

			return if name == "NumberSequence"
				then (NumberSequence.new :: any)(points)
				else (ColorSequence.new :: any)(points)
		end,
	}
end

addSequence("NumberSequence", 12, function(point: any): { number }
	return { point.Time, point.Value, point.Envelope }
end, function(numbers: { number }): any
	return NumberSequenceKeypoint.new(numbers[1], numbers[2], numbers[3])
end)

addSequence("ColorSequence", 16, function(point: any): { number }
	return { point.Time, point.Value.R, point.Value.G, point.Value.B }
end, function(numbers: { number }): any
	return ColorSequenceKeypoint.new(numbers[1], Color3.new(numbers[2], numbers[3], numbers[4]))
end)

builders.String = function(token: any): Codec
	return {
		Name = `String({token.Maximum})`,
		Least = 1,
		Kinds = { "string" },
		Write = function(writer: Writer, value: any)
			if type(value) ~= "string" then
				refuse(value, "text")
			end

			writeText(writer, value, token.Maximum)
		end,
		Read = function(reader: Reader): any
			return readText(reader, token.Maximum)
		end,
	}
end

builders.Buffer = function(token: any): Codec
	return {
		Name = `Buffer({token.Maximum})`,
		Least = 1,
		Kinds = { "buffer" },
		Write = function(writer: Writer, value: any)
			if type(value) ~= "buffer" then
				refuse(value, "a buffer")
			end

			writeText(writer, buffer.tostring(value), token.Maximum)
		end,
		Read = function(reader: Reader): any
			return buffer.fromstring(readBytes(reader, token.Maximum))
		end,
	}
end

--[[
	Makes the codec of an instance.

	@param className string? -- The class it has to be, or any
	@param hasPlayer boolean -- Whether it was declared as a player
	@return Codec -- The codec
]]
const function instanceCodec(className: string?, hasPlayer: boolean): Codec
	const expected = className or "Instance"

	return {
		Name = `Instance({expected})`,
		Least = 1,
		Kinds = { "Instance" },
		HasPlayer = hasPlayer,
		Write = function(writer: Writer, value: any)
			if typeof(value) ~= "Instance" or not (value :: Instance):IsA(expected :: any) then
				refuse(value, `an instance of {expected}`)
			end

			writeInstance(writer, value)
		end,
		Read = function(reader: Reader): any
			const instance = readInstance(reader)

			if instance and not instance:IsA(expected :: any) then
				error(`an instance is a {instance.ClassName} and not a {expected}`, 0)
			end

			return instance
		end,
	}
end

plain.Player = instanceCodec("Player", true)

builders.Instance = function(token: any): Codec
	return instanceCodec(token.ClassName, false)
end

builders.Vector3Fixed = function(token: any): Codec
	const short = plain.NumberI16

	return {
		Name = `Vector3Fixed({token.Scale})`,
		Least = 6,
		Kinds = { "Vector3" },
		Write = function(writer: Writer, value: any)
			if typeof(value) ~= "Vector3" then
				refuse(value, "a Vector3")
			end

			for _, number in { value.X, value.Y, value.Z } do
				short.Write(writer, math.round(number * token.Scale))
			end
		end,
		Read = function(reader: Reader): any
			const x, y = short.Read(reader), short.Read(reader)

			return Vector3.new(x, y, short.Read(reader)) / token.Scale
		end,
	}
end

builders.Enum = function(token: any): Codec
	const enumType: any = token.EnumType

	return {
		Name = `Enum({enumType})`,
		Least = 1,
		Kinds = { "EnumItem" },
		Holds = function(value: any): boolean
			return value.EnumType == enumType
		end,
		Write = function(writer: Writer, value: any)
			if typeof(value) ~= "EnumItem" or value.EnumType ~= enumType then
				refuse(value, `an item of {enumType}`)
			end

			Stream.WriteCount(writer :: any, value.Value)
		end,
		Read = function(reader: Reader): any
			return enumType:FromValue(Stream.ReadCount(reader :: any))
				or error(`an item of {enumType} does not exist`, 0)
		end,
	}
end

builders.Static = function(token: any): Codec
	const shown: { string } = {}
	const kinds: { string } = {}

	for index, value in token.Values do
		shown[index] = `{type(value)} {value}`

		if not table.find(kinds, type(value)) then
			table.insert(kinds, type(value))
		end
	end

	return {
		Name = `Static({table.concat(shown, ", ")})`,
		Least = 1,
		Kinds = kinds,
		Holds = function(value: any): boolean
			return token.Places[value] ~= nil
		end,
		Write = function(writer: Writer, value: any)
			const place = if value ~= nil then token.Places[value] else nil

			if not place then
				error(`'{tostring(value)}' is not one of the values that were declared`, 0)
			end

			Stream.WriteCount(writer :: any, place)
		end,
		Read = function(reader: Reader): any
			const value = token.Values[Stream.ReadCount(reader :: any)]

			if value == nil then
				error("a value was never declared", 0)
			end

			return value
		end,
	}
end

--[[
	Makes the codec of a list of booleans, eight to a byte.

	@param most number -- The most items it can have
	@return Codec -- The codec
]]
const function flagsCodec(most: number): Codec
	return {
		Name = `Array(Boolean, {most})`,
		Least = 1,
		Kinds = { "table" },
		Write = function(writer: Writer, value: any)
			const count = #value
			Stream.WriteCount(writer :: any, count)

			for first = 1, count, 8 do
				local byte = 0

				for index = first, math.min(first + 7, count) do
					if type(value[index]) ~= "boolean" then
						refuse(value[index], "a boolean")
					end

					byte += if value[index] then 2 ^ (index - first) else 0
				end

				Stream.WriteByte(writer :: any, byte)
			end
		end,
		Read = function(reader: Reader): any
			const count = Stream.ReadCount(reader :: any)
			Stream.ExpectRoom(reader :: any, count, 1 / 8)

			const list: { boolean } = table.create(count) :: any

			for first = 1, count, 8 do
				const byte = Stream.ReadByte(reader :: any)

				for index = first, math.min(first + 7, count) do
					list[index] = bit32.extract(byte, index - first) == 1
				end
			end

			return list
		end,
	}
end

--[[
	Counts a list, and refuses a table that is not only one.

	@param value any -- The table
	@return number? -- How many items it has, or nothing when it is no list
]]
const function countList(value: any): number?
	local count = 0

	for key in next, value do
		if type(key) ~= "number" then
			return nil
		end

		count += 1
	end

	return if count == #value then count else nil
end

builders.Array = function(token: any): Codec
	const element = Codec.Compile(token.Element)
	const most = token.Maximum
	const isFlags = element == plain.Boolean
	const items: Codec = if isFlags
		then flagsCodec(most)
		else {
			Name = `Array({element.Name}, {most})`,
			Least = 1,
			Kinds = { "table" },
			Write = function(writer: Writer, value: any)
				Stream.WriteCount(writer :: any, #value)

				for index = 1, #value do
					element.Write(writer, value[index])
				end
			end,
			Read = function(reader: Reader): any
				const count = Stream.ReadCount(reader :: any)
				Stream.ExpectRoom(reader :: any, count, element.Least)

				const list: { any } = table.create(count) :: any

				for index = 1, count do
					list[index] = element.Read(reader)
				end

				return list
			end,
		}

	assert(element.Least > 0, "an array of nothing would let a small message fill the memory")

	return {
		Name = items.Name,
		Least = 1,
		Kinds = { "table" },
		HasPlayer = element.HasPlayer,
		Write = function(writer: Writer, value: any)
			const count = if type(value) == "table" then countList(value) else nil

			if not count then
				error("expected a list without gaps or names", 0)
			elseif count > most then
				error(`expected at most {most} items, got {count}`, 0)
			end

			items.Write(writer, value)
		end,
		Read = function(reader: Reader): any
			const at = reader.At

			if Stream.ReadCount(reader :: any) > most then
				error(`a list has more than {most} items`, 0)
			end

			reader.At = at

			return items.Read(reader)
		end,
	}
end

builders.Struct = function(token: any): Codec
	const codecs: { Codec } = {}
	const shown: { string } = {}
	local least = 0
	local hasPlayer = false

	for index, name in token.Names do
		const codec = Codec.Compile(token.Fields[name])
		codecs[index] = codec
		shown[index] = `{name}: {codec.Name}`
		least += codec.Least
		hasPlayer = hasPlayer or codec.HasPlayer == true
	end

	return {
		Name = `Struct({table.concat(shown, ", ")})`,
		Least = least,
		Kinds = { "table" },
		HasPlayer = hasPlayer,
		Write = function(writer: Writer, value: any)
			if type(value) ~= "table" then
				refuse(value, "a table")
			end

			for index, codec in codecs do
				writer.Field = token.Names[index]
				codec.Write(writer, value[token.Names[index]])
			end

			writer.Field = nil
		end,
		Read = function(reader: Reader): any
			const held: { [string]: any } = {}

			for index, codec in codecs do
				held[token.Names[index]] = codec.Read(reader)
			end

			return held
		end,
	}
end

builders.Map = function(token: any): Codec
	const key = Codec.Compile(token.Key)
	const value = Codec.Compile(token.Value)
	const most = token.Maximum
	assert(key.Least > 0, "a map needs keys that are something")

	return {
		Name = `Map({key.Name}, {value.Name}, {most})`,
		Least = 1,
		Kinds = { "table" },
		HasPlayer = key.HasPlayer or value.HasPlayer,
		Write = function(writer: Writer, held: any)
			if type(held) ~= "table" then
				refuse(held, "a table")
			end

			local count = 0

			for _ in next, held do
				count += 1
			end

			if count > most then
				error(`expected at most {most} pairs, got {count}`, 0)
			end

			Stream.WriteCount(writer :: any, count)

			for name, entry in next, held do
				key.Write(writer, name)
				value.Write(writer, entry)
			end
		end,
		Read = function(reader: Reader): any
			const count = Stream.ReadCount(reader :: any)

			if count > most then
				error(`a map has more than {most} pairs`, 0)
			end

			Stream.ExpectRoom(reader :: any, count, key.Least + value.Least)

			const held: { [any]: any } = {}

			for _ = 1, count do
				const name = key.Read(reader)
				const entry = value.Read(reader)

				if name ~= nil then
					held[name] = entry
				end
			end

			return held
		end,
	}
end

builders.Optional = function(token: any): Codec
	const inner = Codec.Compile(token.Inner)
	const kinds = table.clone(inner.Kinds)
	table.insert(kinds, "nil")

	return {
		Name = `Optional({inner.Name})`,
		Least = 1,
		Kinds = kinds,
		HasPlayer = inner.HasPlayer,
		Holds = inner.Holds and function(value: any): boolean
			return value == nil or (inner.Holds :: any)(value)
		end,
		Write = function(writer: Writer, value: any)
			Stream.WriteByte(writer :: any, if value == nil then 0 else 1)

			if value ~= nil then
				inner.Write(writer, value)
			end
		end,
		Read = function(reader: Reader): any
			return if Stream.ReadByte(reader :: any) == 0 then nil else inner.Read(reader)
		end,
	}
end

builders.Unchecked = function(token: any): Codec
	const inner = Codec.Compile(token.Inner)

	return {
		Name = `Unchecked({inner.Name})`,
		Least = inner.Least,
		Kinds = inner.Kinds,
		IsWidest = inner.IsWidest,
		Holds = inner.Holds,
		HasPlayer = inner.HasPlayer,
		Write = inner.Write,
		Read = function(reader: Reader): any
			const wasStrict = reader.IsStrict
			reader.IsStrict = false
			const value = inner.Read(reader)
			reader.IsStrict = wasStrict

			return value
		end,
	}
end

builders.Union = function(token: any): Codec
	const members: { Codec } = {}
	const shown: { string } = {}
	const kinds: { string } = {}
	const byKind: { [string]: number } = {}
	const closed: { number } = {}
	local hasPlayer = false

	for index, entry in token.Members do
		const member = Codec.Compile(entry)
		assert(entry.Kind ~= "Any", "Any in a union carries everything, so the union is not needed")
		members[index] = member
		shown[index] = member.Name
		hasPlayer = hasPlayer or member.HasPlayer == true

		if member.Holds then
			table.insert(closed, index)
		end

		for _, kind in member.Kinds do
			if not table.find(kinds, kind) then
				table.insert(kinds, kind)
			end

			if member.Holds then
				continue
			end

			const other = byKind[kind]
			assert(
				not other or (member.IsWidest == true) ~= (members[other].IsWidest == true),
				`{if other then members[other].Name else ""} and {member.Name} cannot be told apart by their values`
			)

			if not other or member.IsWidest then
				byKind[kind] = index
			end
		end
	end

	const function memberFor(value: any): number?
		for _, index in closed do
			const member = members[index]

			if table.find(member.Kinds, typeof(value)) and (member.Holds :: any)(value) then
				return index
			end
		end

		return byKind[typeof(value)]
	end

	return {
		Name = `Union({table.concat(shown, ", ")})`,
		Least = 1,
		Kinds = kinds,
		HasPlayer = hasPlayer,
		Write = function(writer: Writer, value: any)
			const index = memberFor(value)

			if not index then
				refuse(value, `one of {table.concat(shown, ", ")}`)
				return
			end

			Stream.WriteCount(writer :: any, index)
			members[index].Write(writer, value)
		end,
		Read = function(reader: Reader): any
			const member = members[Stream.ReadCount(reader :: any)]

			if not member then
				error("a union has no such member", 0)
			end

			return member.Read(reader)
		end,
	}
end

builders.Any = require("./Any")(plain, countList, readText, readBytes, writeText, writeInstance, readInstance)

return table.freeze(Codec)
