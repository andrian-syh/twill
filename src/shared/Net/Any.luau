--[[
	Any (internal to Twill.Net) - a value that nobody declared, written with what it is.

	What a client sends has tighter limits than what the server sends, so that a small
	message cannot cost the server much.
]]

-- // VARIABLES // --
-- | Modules | --
const Stream = require("../Compress/Stream")

-- | Configuration | --
const FROM_CLIENT = table.freeze({ Depth = 16, Parts = 4096, Entries = 4096, Bytes = 65536 })
const FROM_SERVER = table.freeze({ Depth = 64, Parts = 1048576, Entries = 65535, Bytes = 1048576 })
const LARGEST_COUNT = 2 ^ 35 - 1

const NOTHING = 0
const FALSE = 1
const TRUE = 2
const WHOLE = 3
const NUMBER = 4
const TEXT = 5
const BYTES = 6
const LIST = 7
const TABLE = 8
const TABLE_END = 9
const INSTANCE = 10
const ENUM_ITEM = 11
const FIRST_DATATYPE = 12
const DATATYPES = table.freeze({
	"Vector2F32",
	"Vector3F32",
	"CFrame",
	"Color3F32",
	"BrickColor",
	"UDim",
	"UDim2",
	"Rect",
	"Region3",
	"NumberRange",
	"TweenInfo",
	"DateTime",
	"NumberSequence",
	"ColorSequence",
})

-- // INITIALIZATION // --
return function(
	plain: { [string]: any },
	countList: (value: any) -> number?,
	readText: (reader: any, most: number) -> string,
	readBytes: (reader: any, most: number) -> string,
	writeText: (writer: any, value: string, most: number) -> (),
	writeInstance: (writer: any, value: Instance) -> (),
	readInstance: (reader: any) -> Instance?
): (token: any) -> any
	const tags: { [string]: number } = {}
	const carried: { [string]: boolean } = {
		["boolean"] = true,
		["number"] = true,
		["string"] = true,
		["buffer"] = true,
		["table"] = true,
		Instance = true,
		EnumItem = true,
	}

	for index, name in DATATYPES do
		tags[plain[name].Kinds[1]] = FIRST_DATATYPE + index - 1
	end

	const function spend(message: any, limits: any)
		message.Parts = (message.Parts or 0) + 1

		if message.Parts > limits.Parts then
			error(`a value has more than {limits.Parts} parts`, 0)
		end
	end

	const function fail(path: string, problem: string)
		error(`{if path == "" then "the value" else path} {problem}`, 0)
	end

	local writeValue: any

	const function writeTable(writer: any, value: any, path: string, depth: number, isSkipping: boolean)
		const limits = if writer.IsUpstream then FROM_CLIENT else FROM_SERVER
		const open = writer.Open or {}
		writer.Open = open

		if open[value] then
			fail(path, "contains itself")
		elseif depth >= limits.Depth then
			fail(path, `is nested deeper than {limits.Depth} tables`)
		end

		open[value] = true
		const count = countList(value)

		if count and count > 0 then
			if count > limits.Entries then
				fail(path, `has more than {limits.Entries} entries`)
			end

			Stream.WriteByte(writer, LIST)
			Stream.WriteCount(writer, count)

			for index = 1, count do
				writeValue(writer, value[index], `{path}[{index}]`, depth + 1, isSkipping)
			end
		else
			local entries = 0
			Stream.WriteByte(writer, TABLE)

			for key, entry in next, value do
				const kind = typeof(key)
				const isKey = kind == "string"
					or kind == "number"
					or kind == "boolean"
					or kind == "Instance"
					or kind == "EnumItem"
				const where = `{path}.{tostring(key)}`

				if not isKey then
					if isSkipping then
						continue
					end

					fail(where, `has a {kind} as its key, which cannot travel`)
				end

				entries += 1

				if entries > limits.Entries then
					fail(path, `has more than {limits.Entries} entries`)
				end

				writeValue(writer, key, where, depth + 1, isSkipping)
				writeValue(writer, entry, where, depth + 1, isSkipping)
			end

			Stream.WriteByte(writer, TABLE_END)
		end

		open[value] = nil
	end

	writeValue = function(writer: any, value: any, path: string, depth: number, isSkipping: boolean)
		const limits = if writer.IsUpstream then FROM_CLIENT else FROM_SERVER
		const kind = typeof(value)
		spend(writer, limits)

		if kind == "nil" or (isSkipping and not carried[kind] and not tags[kind]) then
			Stream.WriteByte(writer, NOTHING)
		elseif kind == "boolean" then
			Stream.WriteByte(writer, if value then TRUE else FALSE)
		elseif kind == "number" then
			if value % 1 == 0 and value >= 0 and value <= LARGEST_COUNT and 1 / value > 0 then
				Stream.WriteByte(writer, WHOLE)
				Stream.WriteCount(writer, value)
			else
				Stream.WriteByte(writer, NUMBER)
				Stream.WriteDouble(writer, value)
			end
		elseif kind == "string" or kind == "buffer" then
			const bytes = if kind == "string" then value else buffer.tostring(value)

			if #bytes > limits.Bytes then
				fail(path, `is longer than {limits.Bytes} bytes`)
			end

			Stream.WriteByte(writer, if kind == "string" then TEXT else BYTES)
			writeText(writer, bytes, limits.Bytes)
		elseif kind == "table" then
			writeTable(writer, value, path, depth, isSkipping)
		elseif kind == "Instance" then
			Stream.WriteByte(writer, INSTANCE)
			writeInstance(writer, value)
		elseif kind == "EnumItem" then
			Stream.WriteByte(writer, ENUM_ITEM)
			Stream.WriteText(writer, (string.gsub(tostring(value.EnumType), "^Enum%.", "")))
			Stream.WriteCount(writer, value.Value)
		elseif tags[kind] then
			Stream.WriteByte(writer, tags[kind])
			const codec = plain[DATATYPES[tags[kind] - FIRST_DATATYPE + 1]]
			codec.Write(writer, value)
		else
			fail(path, `is a {kind}, which cannot travel`)
		end
	end

	local function readValue(reader: any, depth: number): any
		const limits = if reader.IsUpstream then FROM_CLIENT else FROM_SERVER
		const tag = Stream.ReadByte(reader)
		spend(reader, limits)

		if tag == NOTHING then
			return nil
		elseif tag == FALSE or tag == TRUE then
			return tag == TRUE
		elseif tag == WHOLE then
			return Stream.ReadCount(reader)
		elseif tag == NUMBER then
			return plain.NumberF64.Read(reader)
		elseif tag == TEXT then
			return readText(reader, limits.Bytes)
		elseif tag == BYTES then
			return buffer.fromstring(readBytes(reader, limits.Bytes))
		elseif tag == INSTANCE then
			return readInstance(reader)
		elseif tag == ENUM_ITEM then
			const family: any = (Enum :: any)[readText(reader, limits.Bytes)]

			return family:FromValue(Stream.ReadCount(reader))
		elseif tag ~= LIST and tag ~= TABLE then
			const name = DATATYPES[tag - FIRST_DATATYPE + 1]

			if not name then
				error(`there is no value with the tag {tag}`, 0)
			end

			return plain[name].Read(reader)
		elseif depth >= limits.Depth then
			error(`a value is nested deeper than {limits.Depth} tables`, 0)
		end

		const held: { [any]: any } = {}

		if tag == LIST then
			const count = Stream.ReadCount(reader)
			Stream.ExpectRoom(reader, count, 1)

			for index = 1, count do
				held[index] = readValue(reader, depth + 1)
			end

			return held
		end

		for _ = 0, limits.Entries do
			const at = Stream.Pass(reader, 1)

			if buffer.readu8(reader.Data, at) == TABLE_END then
				return held
			end

			reader.At = at
			const key = readValue(reader, depth + 1)
			const value = readValue(reader, depth + 1)

			if key ~= nil then
				held[key] = value
			end
		end

		error(`a table has more than {limits.Entries} entries`, 0)
	end

	return function(token: any): any
		return {
			Name = if token.IsSkipping then "Any(skip)" else "Any",
			Least = 1,
			Kinds = {},
			Write = function(writer: any, value: any)
				writeValue(writer, value, "", 0, token.IsSkipping)
			end,
			Read = function(reader: any): any
				return readValue(reader, 0)
			end,
		}
	end
end
