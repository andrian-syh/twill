--[[
	Reference - reads the public functions, events, and types of Twill out of its sources.

	- Takes every file whose first line names a place in Twill, such as (Twill.Store).
	- Keeps the block above a function as its contract, tag by tag.
	- Names each public member that has no block.
]]

-- // VARIABLES // --
-- | Modules | --
const fs = require("@lune/fs")

const Project = require("./Project")

-- | Configuration | --
const METHODS_ELSEWHERE = { ["src/server/Store/Keep.luau"] = "Store" }
const NAMES_OF_OBJECTS = {
	["src/server/Store/init.luau"] = { shelf = "Store" },
	["src/server/CrossServer.luau"] = { map = "SharedMap" },
	["src/shared/Chance.luau"] = { pool = "Chance" },
}
const ONLY_INSIDE = { ["src/server/Net.luau"] = { side = true } }
const PLAIN_TYPES: { { string } } = {
	{ "typeof%(Link%.Signal%.new%(%)%)", "Signal" },
	{ "typeof%(Link%.Bag%.new%(%)%)", "Bag" },
	{ "fallback<Called, Signature>", "Called" },
}

-- | Types | --
export type Tag = { Name: string, Text: string }

export type Member = {
	Name: string,
	Signature: string,
	Text: string,
	Parameters: { Tag },
	Returns: { Tag },
	Errors: { Tag },
	Side: string?,
	Yields: boolean,
}

export type Part = {
	Name: string,
	Place: string,
	Side: "Server" | "Client" | "Shared",
	Path: string,
	Purpose: string,
	Intro: string,
	Members: { Member },
	Types: { Member },
	Values: string?,
}

-- | State Management | --
const Reference = {}

-- // FUNCTIONS // --
-- | Private | --
--[[
	Leaves out where a type comes from, so that a reader sees its name alone.

	@param text string -- A signature or a type
	@return string -- The same, shorter
]]
const function plain(text: string): string
	for _, pair in PLAIN_TYPES do
		text = string.gsub(text, pair[1], pair[2])
	end

	return (
		string.gsub(text, "%f[%w](%u%w+)%.(%u%w+)", function(first: string, second: string): string
			return if first == "Enum" then `{first}.{second}` else second
		end)
	)
end

--[[
	Reads a block of comments.

	@param lines { string } -- Its lines
	@param name string -- The member below it
	@param signature string -- How it is written
	@return Member -- What the block promises
]]
const function readBlock(lines: { string }, name: string, signature: string): Member
	const member: Member = {
		Name = name,
		Signature = signature,
		Text = "",
		Parameters = {},
		Returns = {},
		Errors = {},
		Yields = false,
	}
	const text: { string } = {}
	local hasTag = false

	for _, raw in lines do
		const line = string.match(raw, "^%s*(.-)%s*$") or ""
		const tag, rest = string.match(line, "^@(%a+)%s*(.*)$")

		if not tag then
			assert(not hasTag or line == "", `{name}: the text of a tag has to stay on its line`)
			table.insert(text, line)
			continue
		end

		hasTag = true
		const head, tail = string.match(rest :: string, "^(.-) %-%- (.+)$")

		if tag == "yields" then
			member.Yields = true
		elseif tag == "client" or tag == "server" then
			member.Side = tag
		elseif tag == "param" or tag == "field" then
			table.insert(
				member.Parameters,
				{ Name = string.match(head :: string, "^%S+") :: string, Text = tail :: string }
			)
		elseif tag == "return" then
			table.insert(member.Returns, { Name = plain(head :: string), Text = tail :: string })
		elseif tag == "error" then
			table.insert(member.Errors, { Name = head :: string, Text = tail :: string })
		else
			error(`{name}: there is no tag @{tag}`, 0)
		end
	end

	member.Text = string.match(table.concat(text, "\n"), "^%s*(.-)%s*$") or ""

	return member
end

--[[
	Turns what stands at the top of a file into Markdown.

	@param lines { string } -- The lines after the first one
	@return string -- The Markdown
]]
const function readIntro(lines: { string }): string
	const out: { string } = {}
	local isCode = false

	for index, raw in lines do
		const line = string.gsub(raw, "^\t", "")
		const isIndented = string.match(line, "^\t") ~= nil

		if isIndented and not isCode then
			isCode = true
			table.insert(out, "```luau")
		elseif isCode and not isIndented then
			local ahead = index

			while lines[ahead] == "" do
				ahead += 1
			end

			if not lines[ahead] or not string.match(lines[ahead], "^\t\t") then
				isCode = false
				table.insert(out, "```")
			end
		end

		table.insert(out, if isCode then (string.gsub(line, "^\t", "")) else Reference.Escape(line))
	end

	if isCode then
		table.insert(out, "```")
	end

	return string.match(table.concat(out, "\n"), "^%s*(.-)%s*$") or ""
end

--[[
	Returns the lines of a file that belong to one statement.

	@param lines { string } -- The file
	@param first number -- Where the statement begins
	@param closing string -- What the first character of its last line can be, when it has several
	@return string -- The statement
]]
const function statement(lines: { string }, first: number, closing: string): string
	const taken = { lines[first] }

	if string.match(lines[first], "[%(%{]$") then
		for index = first + 1, #lines do
			table.insert(taken, lines[index])

			if string.match(lines[index], `^[{closing}]`) then
				break
			end
		end
	else
		for index = first + 1, #lines do
			if not string.match(lines[index], "^\t") or string.match(lines[first], "^function") then
				break
			end

			table.insert(taken, lines[index])
		end
	end

	return table.concat(taken, "\n")
end

--[[
	Finds what a type is that only points at one of another file.

	@param written string -- The type as it is written
	@param sources { [string]: string } -- Every source, by path
	@return string -- The type itself, or what was written when there is none
	@return string? -- The file it is in, when that is another one
	@return number? -- The line it is on there
]]
const function follow(written: string, sources: { [string]: string }): (string, string?, number?)
	const name, file, other = string.match(written, "^export type (%w+) = (%w+)%.(%w+)$")

	if not name then
		return written, nil, nil
	end

	for path, source in sources do
		if string.match(path, `/{file}%.luau$`) or string.match(path, `/{file}/init%.luau$`) then
			const lines = string.split(source, "\n")

			for index, line in lines do
				if string.match(line, `^export type {other} =`) then
					const found = statement(lines, index, "}")

					const whole, deeper, at =
						follow((string.gsub(found, `^export type {other}`, `export type {name}`, 1)), sources)

					return whole, deeper or path, at or index
				end
			end
		end
	end

	return written, nil, nil
end

--[[
	Returns the block above a line.

	@param lines { string } -- The file
	@param index number -- The line
	@return { string } -- What is in it, and nothing without one
]]
const function blockAbove(lines: { string }, index: number): { string }
	if lines[index - 1] ~= "]]" then
		return {}
	end

	local top = index - 1

	while lines[top] ~= "--[[" do
		top -= 1
	end

	return table.move(lines, top + 1, index - 2, 1, {})
end

--[[
	Names the fields of a type that its block leaves out. A method is told where it is
	written, and a type without fields needs no words.

	@param shape Member -- The type
	@return { string } -- The fields
]]
const function unnamedFields(shape: Member): { string }
	const named: { [string]: boolean } = {}
	const missing: { string } = {}

	for _, tag in shape.Parameters do
		named[tag.Name] = true
	end

	for _, line in string.split(shape.Signature, "\n") do
		const field, rest = string.match(line, "^\t(%w+): (.+)$")

		if field and not string.find(rest :: string, "(self: ", 1, true) and not named[field :: string] then
			table.insert(missing, field :: string)
		end
	end

	return missing
end

-- | Public | --
--[[
	Escapes what Markdown would read as formatting, outside of code.

	@param text string -- Text of a comment
	@return string -- The same, for Markdown
]]
function Reference.Escape(text: string): string
	const parts = string.split(text, "`")

	for index = 1, #parts, 2 do
		parts[index] = string.gsub(parts[index], "[_%*<]", { _ = "\\_", ["*"] = "\\*", ["<"] = "&lt;" })
	end

	return table.concat(parts, "`")
end

--[[
	Reads every source.

	@return { Part } -- What each public file gives out, in the order of their places
	@return { string } -- The public members without a block
	@error Bad block -- Raised for a block that cannot be read
]]
function Reference.Read(): ({ Part }, { string })
	const sources: { [string]: string } = {}
	const paths = Project.LuauFiles("src", true)
	const found: { [string]: Part } = {}
	const parts: { Part } = {}
	const problems: { string } = {}

	for _, path in paths do
		sources[path] = string.gsub(string.gsub(fs.readFile(path), "\r\n", "\n"), "[ \t]+\n", "\n")
	end

	for path in METHODS_ELSEWHERE do
		table.remove(paths, table.find(paths, path))
		table.insert(paths, path)
	end

	for _, path in paths do
		const lines = string.split(sources[path], "\n")
		const name, place, purpose = string.match(lines[2] or "", "^\t(%w+) %((Twill%.[%w%.]+).-%) %- (.+)$")
		const owner = METHODS_ELSEWHERE[path]

		if not name and not owner then
			continue
		end

		local part = if owner then found[`Server Twill.{owner}`] else nil
		local block: { string }? = nil
		local index = 1

		if not part then
			local ending = 3

			while lines[ending] ~= "]]" do
				ending += 1
			end

			local intro = 3
			local whole = purpose :: string

			while lines[intro] ~= "" and intro < ending do
				whole ..= ` {string.match(lines[intro], "^%s*(.-)$")}`
				intro += 1
			end

			const made: Part = {
				Name = name :: string,
				Place = string.sub(place :: string, #"Twill." + 1),
				Side = if string.match(path, "^src/server")
					then "Server"
					elseif string.match(lines[2], "on a client") then "Client"
					else "Shared",
				Path = path,
				Purpose = whole,
				Intro = readIntro(table.move(lines, intro, ending - 1, 1, {})),
				Members = {},
				Types = {},
				Values = string.match(sources[path], "\nreturn table%.freeze%((%b{})%)"),
			}
			part = made
			found[`{made.Side} {place}`] = made
			table.insert(parts, made)
			index = ending + 1
		end

		const into = part :: Part
		const public = into.Name
		const helpers: { [string]: boolean } = {}

		while index <= #lines do
			const line = lines[index]
			const object, member = string.match(line, "^function (%w+)%.(%w+)")
			const holder, field = string.match(line, "^(%u%w*)%.(%u%w*) = ")
			const type = string.match(line, "^export type (%w+)")
			const isInside = (ONLY_INSIDE :: any)[path] and (ONLY_INSIDE :: any)[path][object]

			if line == "--[[" then
				const taken: { string } = {}
				index += 1

				while lines[index] ~= "]]" do
					table.insert(taken, lines[index])
					index += 1
				end

				block = taken
			elseif object and not isInside and (object == public or string.match(object, "^%l")) then
				local shown = object

				if object ~= public then
					shown = ((NAMES_OF_OBJECTS :: any)[path] or {})[object]
						or `{string.upper(string.sub(object, 1, 1))}{string.sub(object, 2)}`
				end

				const isMethod = object ~= public
				const title = `{shown}{if isMethod then ":" else "."}{member}`
				local signature = plain(string.gsub(statement(lines, index, "%)"), "^function %w+%.%w+", "", 1))
				signature = string.gsub(signature, "^(%b<>)%(%s*self: any,?%s*", "%1(")
				signature = string.gsub(signature, "^%(%s*self: any,?%s*", "(")

				if isMethod and string.match(signature, "%): any$") then
					const typed =
						string.match(sources[path], `\n\t{member}: [^\n]*%(self: {shown}[^\n]* %-> ([^\n]+),\n`)
					signature = string.gsub(signature, "any$", if typed then plain(typed) else "any")
				end

				if block then
					table.insert(into.Members, readBlock(block, title, `{title}{signature}`))
				else
					table.insert(problems, `{path}: {title} has no block above it`)
				end

				block = nil
			elseif holder == public and field then
				const title = `{holder}.{field}`
				const kept, other = string.match(line, "= (%u%w+)%.(%u%w+)$")

				if block then
					table.insert(into.Members, readBlock(block, title, title))
				elseif kept and other then
					local isFound = false

					for candidate, source in sources do
						if string.match(candidate, `/{kept}%.luau$`) then
							const its = string.split(source, "\n")

							for at, text in its do
								if string.match(text, `^function {kept}%.{other}%(`) then
									local top = at - 1

									while its[top] ~= "--[[" do
										top -= 1
									end

									const taken = table.move(its, top + 1, at - 2, 1, {})
									const signature = plain(string.gsub(text, `^function {kept}%.{other}`, title, 1))
									table.insert(into.Members, readBlock(taken, title, signature))
									isFound = true
								end
							end
						end
					end

					if not isFound then
						table.insert(problems, `{path}: {title} has no block above it`)
					end
				else
					table.insert(problems, `{path}: {title} has no block above it`)
				end

				block = nil
			elseif type and not owner then
				const whole, origin, at = follow(statement(lines, index, "}"), sources)
				const isList = type == public and not string.find(whole, "self: ", 1, true)
				const isShared = string.find(whole, "typeof(Link.", 1, true) and not string.match(whole, "{\n")
				const first, second = string.match(line, "^export type %w+ = (%w+)%.(%w+)$")
				const isElsewhere = first ~= nil and first == second

				const function take(name: string, code: string, where: { string }, position: number)
					const written = string.gsub(code, "^export ", "", 1)
					const isPointer = string.match(written, "^type (%w+) = %w+%.(%w+)<") == name
					const shape =
						readBlock(blockAbove(where, position), name, if isPointer then written else plain(written))
					table.insert(into.Types, shape)

					for _, field in unnamedFields(shape) do
						table.insert(problems, `{path}: the block above the type {name} says nothing about {field}`)
					end
				end

				if not isList and not isShared and not isElsewhere then
					take(
						type :: string,
						whole,
						if origin then string.split(sources[origin], "\n") else lines,
						at or index
					)
				end

				for kept in string.gmatch(if origin then sources[origin] else "", "\nexport type (%w+) =") do
					if
						string.find(whole, `%f[%w]{kept}%f[%W]`)
						and not string.find(sources[path], `\nexport type {kept}%f[%W]`)
						and not helpers[kept]
					then
						helpers[kept] = true
						const its = string.split(sources[origin :: string], "\n")

						for position, text in its do
							if string.match(text, `^export type {kept} =`) then
								take(kept, statement(its, position, "}"), its, position)
							end
						end
					end
				end
			elseif string.match(line, `^type {public} = `) and string.find(into.Place, ".", 1, true) then
				table.insert(into.Types, readBlock({}, public, plain(statement(lines, index, "}"))))
			elseif line ~= "" then
				block = nil
			end

			index += 1
		end
	end

	return parts, problems
end

-- // INITIALIZATION // --
return table.freeze(Reference)
