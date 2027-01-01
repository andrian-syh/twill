--[[
	lune run docs

	Writes the pages of the documentation site that come from other files: the guides
	from docs, the start and the list of modules from README.md, the changelog, and the
	reference from the comments in src. The site itself is in site.
]]

-- // VARIABLES // --
-- | Modules | --
const fs = require("@lune/fs")
const serde = require("@lune/serde")

const Reference = require("./lib/Reference")

-- | Configuration | --
const BASE = "/twill"
const PAGES = "site/src/content/docs"
const SIDEBAR = "site/src/sidebar.json"
const REPOSITORY = "https://github.com/andrian-syh/twill/blob/main"
const START = { "Install", "Two halves", "A first game" }
const FOR_CONTRIBUTORS = { ["testing.md"] = true }
const SIDES = { Server = "Server", Client = "Client", Shared = "Both sides" }
const ORDER = { Shared = 0, Server = 1, Client = 2 }
const KINDS = { "Functions", "Methods", "Events and values" }

-- | State Management | --
const guides: { [string]: string } = {}
const pages: { [string]: { Reference.Part } } = {}
local written = 0

-- // FUNCTIONS // --
--[[
	Reads a text file with the line endings of the repository.

	@param path string -- The file
	@return string -- Its text
]]
const function read(path: string): string
	return (string.gsub(fs.readFile(path), "\r\n", "\n"))
end

--[[
	Writes a page.

	@param path string -- Where it is, below the pages of the site
	@param title string -- Its title
	@param description string -- What a search engine and a preview show
	@param body string -- Its Markdown
	@param more string? -- Other settings of the page, as YAML
]]
const function write(path: string, title: string, description: string, body: string, more: string?)
	const front = { `title: {serde.encode("json", title)}`, `description: {serde.encode("json", description)}`, more }
	fs.writeFile(`{PAGES}/{path}.md`, `---\n{table.concat(front, "\n")}\n---\n\n{body}\n`)
	written += 1
end

--[[
	Points the links of a document of the repository at the site, or at GitHub.

	@param text string -- The document
	@param folder string -- Where it is, such as "docs/"
	@return string -- The same, with other links
]]
const function link(text: string, folder: string): string
	const used: { string } = {}
	const pointed = string.gsub(text, "%]%(([^%)]+)%)", function(target: string): string?
		if string.match(target, "^%a+:") or string.match(target, "^[#/]") then
			return nil
		end

		const path, anchor = string.match(target, "^([^#]+)(.*)$")
		const full = if string.match(path :: string, "^%.%./") then string.sub(path :: string, 4) else `{folder}{path}`
		const guide = string.match(full, "^docs/(.+)%.md$")

		if full == "CHANGELOG.md" then
			return `]({BASE}/changelog/{anchor})`
		elseif guide and guides[guide] then
			return `]({BASE}/guides/{guide}/{anchor})`
		end

		table.insert(used, full)

		return `]({REPOSITORY}/{full}{anchor})`
	end)

	for _, path in used do
		assert(fs.isFile(path), `a document links to {path}, and there is no such file`)
	end

	return pointed
end

--[[
	Returns a chapter of a document.

	@param text string -- The document
	@param title string -- The heading of the chapter
	@return string -- What stands below the heading
]]
const function chapter(text: string, title: string): string
	const _, first = string.find(text, `\n## {title}\n`, 1, true)
	assert(first, `there is no chapter '{title}'`)
	const last = string.find(text, "\n## ", first, true)

	return string.match(string.sub(text, first, (last or 0) - 1), "^%s*(.-)%s*$") :: string
end

--[[
	Returns the first sentence of a text, without formatting.

	@param text string -- The text
	@return string -- The sentence
]]
const function sentence(text: string): string
	const line = string.match(text, "^%s*([^\n]+)") or ""

	return (string.gsub(string.match(line, "^(.-%.) ") or line, "[`%*]", ""))
end

--[[
	Writes a member of a module.

	@param out { string } -- Receives the lines
	@param member Reference.Member -- The member
]]
const function describe(out: { string }, member: Reference.Member)
	const isFunction = string.find(member.Signature, "(", 1, true) ~= nil
	table.insert(out, `### {member.Name}\n`)

	if isFunction then
		table.insert(out, `\`\`\`luau wrap\n{member.Signature}\n\`\`\`\n`)
	end

	table.insert(out, `{Reference.Escape(member.Text)}\n`)

	if member.Side then
		table.insert(out, `Only the {member.Side} can call this.\n`)
	end

	if member.Yields then
		table.insert(out, "This call can wait.\n")
	end

	if #member.Parameters > 0 then
		table.insert(out, "**Takes**\n")

		for _, tag in member.Parameters do
			table.insert(out, `- \`{tag.Name}\`: {Reference.Escape(tag.Text)}`)
		end

		table.insert(out, "")
	end

	if #member.Returns > 0 then
		table.insert(out, "**Returns**\n")

		for _, tag in member.Returns do
			table.insert(out, `- \`{tag.Name}\`: {Reference.Escape(tag.Text)}`)
		end

		table.insert(out, "")
	end

	if #member.Errors > 0 then
		table.insert(out, "**Raises an error**\n")

		for _, tag in member.Errors do
			const cause = string.gsub(tag.Text, "^Raised ", "")
			table.insert(out, `- {Reference.Escape(tag.Name)}: {Reference.Escape(cause)}`)
		end

		table.insert(out, "")
	end
end

--[[
	Returns the kind of a member.

	@param member Reference.Member -- The member
	@return number -- Its place in KINDS
]]
const function kindOf(member: Reference.Member): number
	if not string.find(member.Signature, "(", 1, true) then
		return 3
	end

	return if string.find(member.Name, ":", 1, true) then 2 else 1
end

--[[
	Says where a part stands on the page of its module: the module itself first, and what
	both sides have before what one of them has.

	@param part Reference.Part -- The part
	@param name string -- The module
	@return string -- Sorts by this
]]
const function rankOf(part: Reference.Part, name: string): string
	return `{if part.Place == name then 0 else 1}{(ORDER :: any)[part.Side]}{part.Place}`
end

--[[
	Writes the page of a module, with one chapter for each part when it has several.

	@param name string -- The module
	@param parts { Reference.Part } -- Its parts
	@param path string -- Where the page is
]]
const function writeModule(name: string, parts: { Reference.Part }, path: string)
	const out: { string } = {}
	const isSplit = #parts > 1

	for _, part in parts do
		const purpose = string.gsub(part.Purpose, "^%l", string.upper)

		if isSplit then
			const place = string.gsub(part.Place, "^Kits%.", "")
			const where = if part.Side == "Shared" then "on both sides" else `on the {string.lower(part.Side)}`
			table.insert(out, `## {if string.find(place, ".", 1, true) then place else `{place} {where}`}\n`)
		else
			table.insert(out, `<p class="side">{SIDES[part.Side]}</p>\n`)
		end

		table.insert(out, `{Reference.Escape(purpose)}\n`)
		table.insert(out, `{part.Intro}\n`)

		for kind, title in KINDS do
			local isFirst = true

			for _, member in part.Members do
				if kindOf(member) ~= kind then
					continue
				elseif isFirst and not isSplit then
					table.insert(out, `## {title}\n`)
				end

				isFirst = false
				describe(out, member)
			end
		end

		if #part.Types > 0 and not isSplit then
			table.insert(out, "## Types\n")
		end

		if part.Values then
			table.insert(out, `\`\`\`luau\n{part.Values}\n\`\`\`\n`)
		end

		for _, shape in part.Types do
			table.insert(out, `### {shape.Name}\n`)

			if shape.Text ~= "" then
				table.insert(out, `{Reference.Escape(shape.Text)}\n`)
			end

			table.insert(out, `\`\`\`luau\n{shape.Signature}\n\`\`\`\n`)

			for _, tag in shape.Parameters do
				table.insert(out, `- \`{tag.Name}\`: {Reference.Escape(tag.Text)}`)
			end

			table.insert(out, "")
		end
	end

	const purpose = string.gsub(parts[1].Purpose, "^%l", string.upper)
	write(path, name, purpose, table.concat(out, "\n"))
end

-- // INITIALIZATION // --
for _, folder in { "", "/guides", "/reference", "/reference/kits" } do
	fs.writeDir(`{PAGES}{folder}`)
end

const readme = read("README.md")
const changelog = read("CHANGELOG.md")
const parts, problems = Reference.Read()
assert(#problems == 0, table.concat(problems, "\n"))

-- | Guides | --
const sidebarGuides: { any } = {}

for title, path in string.gmatch(chapter(readme, "Guides"), "%- %[([^%]]+)%]%(docs/([^%)]+)%.md%)") do
	guides[path] = title
	table.insert(sidebarGuides, { label = title, slug = `guides/{path}` })
end

for _, name in fs.readDir("docs") do
	assert(
		guides[string.gsub(name, "%.md$", "")] or FOR_CONTRIBUTORS[name],
		`README.md does not list docs/{name} as a guide`
	)
end

for path, title in guides do
	const text = read(`docs/{path}.md`)
	const body = string.match(text, "^# [^\n]+\n+(.+)$") :: string
	write(`guides/{path}`, title, sentence(body), link(body, "docs/"))
end

-- | Start and changelog | --
const start: { string } = {}

for _, title in START do
	table.insert(start, `## {title}\n\n{chapter(readme, title)}\n`)
end

write("start", "Get started", "Install Twill, and make a first game that saves.", link(table.concat(start, "\n"), ""))
write(
	"changelog",
	"Changelog",
	"What each release of Twill changes.",
	link(string.match(changelog, "^# [^\n]+\n+(.+)$") :: string, "")
)

-- | Reference | --
for _, part in parts do
	const name = string.match(part.Place, "^Kits%.%w+") or string.match(part.Place, "^%w+") :: string
	pages[name] = pages[name] or {}
	table.insert(pages[name], part)
end

for name, its in pages do
	table.sort(its, function(first: Reference.Part, second: Reference.Part): boolean
		return rankOf(first, name) < rankOf(second, name)
	end)
end

const list = chapter(readme, "Modules")
const listed: { [string]: boolean } = {}
const sidebarModules: { any } = {}

for group, rows in string.gmatch(`{list}\n### `, "### ([^\n]+)\n(.-)%f[#\0]") do
	const items: { any } = {}

	for name in string.gmatch(rows, "\n| `(%w+)` |") do
		assert(pages[name], `README.md lists {name}, and src has no such module`)
		listed[name] = true
		table.insert(items, { label = name, slug = `reference/{string.lower(name)}` })
		writeModule(name, pages[name], `reference/{string.lower(name)}`)

		if name == "Kits" then
			for _, kit in { "Wallet", "Inventory", "Reward", "Trade" } do
				const path = `reference/kits/{string.lower(kit)}`
				listed[`Kits.{kit}`] = true
				table.insert(items, { label = `Kits.{kit}`, slug = path })
				writeModule(`Kits.{kit}`, pages[`Kits.{kit}`], path)
			end
		end
	end

	table.insert(sidebarModules, { label = group, items = items })
end

for name in pages do
	assert(listed[name], `src has a module {name}, and README.md does not list it`)
end

const linked = string.gsub(string.gsub(list, "\n### ", "\n## "), "\n| `(%w+)` |", function(name: string): string
	return `\n| [\`{name}\`]({BASE}/reference/{string.lower(name)}/) |`
end)
write("reference", "Modules", "Every module of Twill, and what it does.", link(linked, ""))

-- | Front page | --
const about = string.match(readme, "\n(Twill is [^\n]+)") :: string
const facts = string.match(readme, "\n\n(%- .-)\n\n") :: string
const game = chapter(readme, "A first game")
const examples: { string } = {}
const groups: { string } = {}

for example in string.gmatch(game, "```luau\n.-\n```") do
	table.insert(examples, example)
end

for _, group in sidebarModules do
	const names: { string } = {}

	for _, item in group.items do
		table.insert(names, `[{item.label}]({BASE}/{item.slug}/)`)
	end

	table.insert(groups, `<div>\n\n### {group.label}\n\n{table.concat(names, ", ")}\n\n</div>\n`)
end

write(
	"index",
	"A Luau framework for Roblox",
	sentence(about),
	table.concat({
		`<div class="pair">\n\n{examples[1]}\n\n{examples[3]}\n\n</div>\n`,
		`A player gets a coin each second. They are saved when the player leaves, and the client sees every change. [Get started]({BASE}/start/) has the rest of this game.\n`,
		`## What you can count on\n\n{facts}\n`,
		`## Modules\n\n<div class="modules">\n\n{table.concat(groups, "\n")}\n</div>`,
	}, "\n"),
	table.concat({
		"template: splash",
		"hero:",
		"  title: Twill",
		`  tagline: {serde.encode("json", about)}`,
		"  image:",
		"    light: ../../assets/logo-light.svg",
		"    dark: ../../assets/logo-dark.svg",
		'    alt: ""',
		"  actions:",
		`    - text: Get started\n      link: {BASE}/start/\n      icon: right-arrow`,
		`    - text: Modules\n      link: {BASE}/reference/\n      variant: minimal`,
	}, "\n")
)

-- | Sidebar | --
fs.writeFile(SIDEBAR, `{serde.encode("json", { guides = sidebarGuides, modules = sidebarModules }, true)}\n`)
print(`{PAGES}: {written} page(s)`)
