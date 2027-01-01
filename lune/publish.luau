--[[
	lune run publish [registry]

	Publishes the two Wally packages in build/wally, the shared half first, because the
	server half depends on it. A package that is there already is left alone, so a run
	that stopped halfway can be started again.

	wally publish reports success also when the registry refuses, so this asks the
	registry afterwards.
]]

-- // VARIABLES // --
-- | Modules | --
const fs = require("@lune/fs")
const net = require("@lune/net")
const process = require("@lune/process")
const serde = require("@lune/serde")
const task = require("@lune/task")

const Project = require("./lib/Project")

-- | Configuration | --
const REGISTRY = process.args[1] or "https://api.wally.run"
const PACKAGES = { "twill", "twill-server" }
const TRIES = 12
const WAIT_SECONDS = 5

-- // FUNCTIONS // --
--[[
	Asks the registry whether it has a package.

	@param name string -- The package, with its scope
	@param version string -- The version
	@return boolean -- Whether it does
	@error Unreachable -- Raised when the registry gives no clear answer
	@yields
]]
const function isPublished(name: string, version: string): boolean
	const response = net.request({
		url = `{REGISTRY}/v1/package-metadata/{name}`,
		headers = { ["Wally-Version"] = "0.3.2" },
	})

	if not response.ok then
		assert(
			string.find(response.body, "could not open package", 1, true),
			`the registry answered {response.statusCode} for {name}: {response.body}`
		)
		return false
	end

	for _, manifest in serde.decode("json", response.body).versions do
		if manifest.package.version == version then
			return true
		end
	end

	return false
end

-- // INITIALIZATION // --
for _, folder in PACKAGES do
	const path = `build/wally/{folder}`
	const manifest = serde.decode("toml", fs.readFile(`{path}/wally.toml`)).package

	if isPublished(manifest.name, manifest.version) then
		print(`{manifest.name}@{manifest.version} is published already`)
		continue
	end

	const output = Project.Must("wally", { "publish", "--project-path", path })
	local isThere = false

	for _ = 1, TRIES do
		isThere = isPublished(manifest.name, manifest.version)

		if isThere then
			break
		end

		task.wait(WAIT_SECONDS)
	end

	assert(isThere, `the registry does not have {manifest.name}@{manifest.version}:\n{output}`)
	print(`published {manifest.name}@{manifest.version}`)
end
