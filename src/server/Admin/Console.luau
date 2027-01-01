--[[
	Console (Twill.Admin.Console) - how a command answers, so that all of them look alike.

		Console.Line(context, "Gave 50 coins.", Console.Done)
		Console.Field(context, "to", player.Name)
		return Console.Finish(context, "Gave 50 coins.")

	A command that the server itself runs has nobody to write lines to, and answers with
	its summary only.
]]

-- // VARIABLES // --
-- | Services | --
const HttpService = game:GetService("HttpService")
const Players = game:GetService("Players")
const RunService = game:GetService("RunService")

-- | Modules | --
const Platform = require("../Platform")
const Shared: any = require("../Link")

const BigNumber = Shared.BigNumber
const Format = Shared.Format
const Values = Shared["Admin/Values"]

-- | Configuration | --
const LABEL_COLOR = "#8FA0B3"
const LABEL_WIDTH = 9
const LEAST_WIDTH = 12
const MOST_WIDTH = 34
const MOST_ROWS = 40
const MOST_VALUES = 200
const INDENT = "    "

-- | State Management | --
const Console = {
	Refused = Color3.fromRGB(255, 110, 110),
	Caution = Color3.fromRGB(255, 228, 26),
	Done = Color3.fromRGB(130, 220, 130),
	Detail = Color3.fromRGB(226, 230, 238),
}

-- // FUNCTIONS // --
-- | Private | --
--[[
	Makes text safe to stand in rich text.

	@param text string -- The text
	@return string -- The same, as it is read
]]
const function escape(text: string): string
	return (string.gsub(text, "[&<>]", { ["&"] = "&amp;", ["<"] = "&lt;", [">"] = "&gt;" }))
end

--[[
	Writes text as JSON does.

	@param text string -- The text
	@return string -- The text in quotes
]]
const function quote(text: string): string
	const succeeded, written = pcall(HttpService.JSONEncode, HttpService, text)

	return if succeeded then written else string.format("%q", text)
end

--[[
	Tells whether a value is shown as one, and not looked into.

	@param value any -- The value
	@return boolean -- False for a table that holds something else than a big number
]]
const function isPlain(value: any): boolean
	return type(value) ~= "table" or BigNumber.Is(value)
end

--[[
	Returns the keys of a table in the order they are shown.

	@param value { [any]: any } -- The table
	@return { any } -- Its keys
	@return boolean -- Whether it is a list
]]
const function keysOf(value: { [any]: any }): ({ any }, boolean)
	const keys: { any } = {}
	local isList = true

	for key in value do
		table.insert(keys, key)
		isList = isList and type(key) == "number"
	end

	isList = isList and #keys == #value
	table.sort(keys, function(first: any, second: any): boolean
		return if type(first) == "number" and type(second) == "number"
			then first < second
			else tostring(first) < tostring(second)
	end)

	return keys, isList
end

--[[
	Writes a value as JSON over several lines.

	@param value any -- The value
	@param indent string -- What stands before each line
	@param head string -- What stands before the value
	@param tail string -- What stands after it
	@param lines { string } -- Receives the lines
]]
local function write(value: any, indent: string, head: string, tail: string, lines: { string })
	if isPlain(value) then
		const shown = Console.Readable(value)
		table.insert(lines, `{indent}{head}{if BigNumber.Is(value) then quote(shown) else shown}{tail}`)
		return
	end

	const keys, isList = keysOf(value)

	if #keys == 0 then
		table.insert(lines, `{indent}{head}\{}{tail}`)
		return
	end

	table.insert(lines, `{indent}{head}{if isList then "[" else "{"}`)

	for index, key in keys do
		write(
			value[key],
			indent .. INDENT,
			if isList then "" else `{quote(tostring(key))}: `,
			if index == #keys then "" else ",",
			lines
		)
	end

	table.insert(lines, `{indent}{if isList then "]" else "}"}{tail}`)
end

--[[
	Collects every value in a table with its path.

	@param value any -- The table
	@param path string -- Where it stands
	@param rows { { string } } -- Receives a path and a value for each
]]
local function flatten(value: any, path: string, rows: { { string } })
	const keys = if isPlain(value) then {} else keysOf(value)

	if isPlain(value) then
		table.insert(rows, { if path == "" then "(value)" else path, Console.Readable(value) })
	elseif #keys == 0 then
		table.insert(rows, { if path == "" then "(all)" else path, "(empty)" })
	end

	for _, key in keys do
		flatten(value[key], if path == "" then tostring(key) else `{path}.{key}`, rows)
	end
end

-- | Public | --
--[[
	Writes a line to whoever ran the command.

	@param context any -- The command
	@param message string -- The line
	@param color Color3 -- Its color, such as Console.Done
]]
function Console.Line(context: any, message: string, color: Color3)
	if context.Executor then
		context:Reply(message, color)
	end
end

--[[
	Writes a label and a value to whoever ran the command.

	@param context any -- The command
	@param label string -- The label
	@param value string -- The value
	@param width number? -- How many characters the label takes at least
]]
function Console.Field(context: any, label: string, value: string, width: number?)
	if not context.Executor then
		return
	end

	const padding = string.rep(" ", math.max((width or LABEL_WIDTH) - #label, 1))
	context:Reply(`  <font color="{LABEL_COLOR}">{escape(label)}{padding}</font>{escape(value)}`, {
		Color = Console.Detail,
		RichText = true,
	})
end

--[[
	Writes a value as it can be typed again.

	@param value any -- The value
	@return string -- Its text
]]
function Console.Readable(value: any): string
	if BigNumber.Is(value) then
		return `{Values.BigMark}{BigNumber.ToString(value)}`
	end

	return if type(value) == "string" then quote(value) else tostring(value)
end

--[[
	Shows a value: a row for each part of a small one, and JSON for a larger one. One that
	nobody would read is not shown.

	@param context any -- The command
	@param value any -- The value
	@param path string? -- Where it stands
]]
function Console.Value(context: any, value: any, path: string?)
	const rows: { { string } } = {}
	flatten(value, path or "", rows)

	if #rows > MOST_VALUES then
		Console.Line(context, `  {Format.Plural(#rows, "value")} are too many to show. Give a path.`, Console.Caution)
	elseif #rows > MOST_ROWS then
		const lines: { string } = {}
		write(value, "  ", "", "", lines)

		for _, line in lines do
			Console.Line(context, line, Console.Detail)
		end
	else
		local width = LEAST_WIDTH

		for _, row in rows do
			width = math.max(width, #row[1] + 2)
		end

		for _, row in rows do
			Console.Field(context, row[1], row[2], math.min(width, MOST_WIDTH))
		end
	end
end

--[[
	Prints a value to the output of Studio, where it can be copied. It does nothing in a
	live server.

	@param value any -- The value
	@param heading string? -- What stands above it
]]
function Console.Echo(value: any, heading: string?)
	if not RunService:IsStudio() then
		return
	end

	const lines = { `{heading or "value"}:` }
	write(value, "", "", "", lines)
	print(table.concat(lines, "\n"))
end

--[[
	Returns what a command answers with. Whoever ran it has read the lines already.

	@param context any -- The command
	@param summary string -- What happened, for a command that the server ran
	@return string -- The answer
]]
function Console.Finish(context: any, summary: string): string
	return if context.Executor then "" else summary
end

--[[
	Says that a command did nothing.

	@param context any -- The command
	@param message string -- Why
	@return string -- What the command returns
]]
function Console.Refuse(context: any, message: string): string
	Console.Line(context, message, Console.Refused)

	return Console.Finish(context, message)
end

--[[
	Returns the name and the id of a user, who does not have to be here.

	@param userId number -- The user
	@return string -- Both, with "unknown" for a name that Roblox did not give
	@yields
]]
function Console.UserAsync(userId: number): string
	const player = Players:GetPlayerByUserId(userId)

	if player then
		return `{player.Name} ({userId})`
	end

	const succeeded, name = pcall(Platform.GetNameAsync, userId)

	return `{if succeeded then name else "unknown"} ({userId})`
end

-- // INITIALIZATION // --
return table.freeze(Console)
