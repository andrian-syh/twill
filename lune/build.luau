--[[
	lune run build

	Puts together everything a release carries, in build/: the model, the starter
	place, and the two Wally packages. Then opens the model and the place again and
	checks what is inside.
]]

-- // VARIABLES // --
-- | Modules | --
const fs = require("@lune/fs")
const roblox = require("@lune/roblox")

const Project = require("./lib/Project")

-- | Configuration | --
const OUTPUT = "build"
const NOTICES = { "LICENSE", "README.md", "THIRD-PARTY-NOTICES.md" }
const WALLY_LINK = [[
-- The Wally form of this module: Wally places a link to the shared half beside
-- the server half.
return require("../Twill")
]]

-- // FUNCTIONS // --
-- | Private | --
--[[
	Raises when a built file does not hold exactly the two halves of this version.

	@param root any -- What holds ReplicatedStorage and ServerScriptService
	@param version string -- The version both halves have to carry
	@param label string -- The file, for the message
]]
const function inspect(root: any, version: string, label: string)
	for _, path in { "ReplicatedStorage", "ServerScriptService" } do
		const container = root:FindFirstChild(path)
		const half = container and container:FindFirstChild("Twill")
		assert(half and half.ClassName == "ModuleScript", `{label}: {path}.Twill is missing`)
	end

	const release = root.ReplicatedStorage.Twill:FindFirstChild("Release")
	assert(release and string.find(release.Source, `"{version}"`, 1, true), `{label}: the shared half is not {version}`)

	for _, instance in root:GetDescendants() do
		assert(
			not string.find(instance.Name, "Tests", 1, true),
			`{label}: it carries the tests, at {instance:GetFullName()}`
		)
	end
end

--[[
	Lays out one Wally package, ready to publish.

	@param half string -- The folder in src and in packages
	@param name string -- The name of the package
]]
const function stage(half: string, name: string)
	const target = `{OUTPUT}/wally/{name}`
	fs.writeDir(target)

	for _, file in fs.readDir(`packages/{half}`) do
		fs.copy(`packages/{half}/{file}`, `{target}/{file}`, true)
	end

	for _, file in NOTICES do
		fs.copy(file, `{target}/{file}`, true)
	end

	fs.copy(`src/{half}`, `{target}/src`, true)
end

-- // INITIALIZATION // --
if fs.isDir(OUTPUT) then
	fs.removeDir(OUTPUT)
end
fs.writeDir(`{OUTPUT}/wally`)

const version = Project.Version()
const model = `{OUTPUT}/Twill-v{version}.rbxm`
const place = `{OUTPUT}/Twill-Starter-v{version}.rbxl`

Project.Must("rojo", { "build", "model.project.json", "--output", model })
Project.Must("rojo", { "build", "starter.project.json", "--output", place })

inspect(roblox.deserializeModel(fs.readFile(model))[1], version, model)
inspect(roblox.deserializePlace(fs.readFile(place)), version, place)

stage("shared", "twill")
stage("server", "twill-server")
fs.writeFile(`{OUTPUT}/wally/twill-server/src/Link.luau`, WALLY_LINK)

for _, name in { "twill", "twill-server" } do
	Project.Must(
		"wally",
		{ "package", "--project-path", `{OUTPUT}/wally/{name}`, "--output", `{OUTPUT}/wally/{name}.zip` }
	)
end

print(`built {model}, {place}, and two Wally packages`)
