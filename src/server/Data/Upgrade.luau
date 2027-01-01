--[[
	Upgrade (internal to Twill.Data) - takes stored data from the version it has to the one a server expects.
]]

-- // VARIABLES // --
-- | Modules | --
const Shared: any = require("../Link")

const Delta = Shared["Replication/Delta"]

-- | Configuration | --
const FIRST_VERSION = 1

-- | Types | --
export type Step = (data: { [string]: any }) -> ()
export type Steps = { [number]: Step }

-- | State Management | --
const Upgrade = {
	Field = "__twillVersion",
	Reserved = "__twill",
}

-- // FUNCTIONS // --
-- | Public | --
--[[
	Runs every step that data has not seen yet, on a copy of it. Data of a newer server
	stays as it is, so that no step runs twice once that server is back.

	@param data { [string]: any } -- The stored data, which is not changed
	@param version number -- The version to reach
	@param steps Steps -- What to do for each version
	@return { [string]: any }? -- The data at that version, or nothing when a step failed
	@return string? -- Why it failed, or what is unusual
]]
function Upgrade.Run(data: { [string]: any }, version: number, steps: Steps): ({ [string]: any }?, string?)
	const from = if data[Upgrade.Field] == nil then FIRST_VERSION else data[Upgrade.Field]
	const copy = Delta.Copy(data)

	if type(from) ~= "number" or from % 1 ~= 0 then
		return nil, `its version is {tostring(from)}, which is no version`
	elseif from > version then
		return copy, `it is at version {from}, and this server only knows {version}; its version stays`
	end

	for step = math.max(from, FIRST_VERSION) + 1, version do
		if not steps[step] then
			continue
		end

		const succeeded, problem = pcall(steps[step], copy)

		if not succeeded then
			return nil, `the migration to version {step} failed: {tostring(problem)}`
		end
	end

	copy[Upgrade.Field] = version
	const hasCopied, result: any = pcall(Delta.Copy, copy)

	if not hasCopied then
		return nil, `the migrations left data that cannot be kept: {tostring(result)}`
	end

	return result, nil
end

--[[
	Refuses a version, or steps that could never run.

	@param version any -- The version
	@param steps any -- The steps
	@param where string -- What they belong to, for the message
	@error Bad version -- Raised when one of them cannot be used
]]
function Upgrade.Expect(version: any, steps: any, where: string)
	const target = if version == nil then FIRST_VERSION else version
	assert(
		type(target) == "number" and target >= FIRST_VERSION and target < math.huge and target % 1 == 0,
		`Version of {where} has to be a whole number of {FIRST_VERSION} or more`
	)
	assert(steps == nil or type(steps) == "table", `Migrations of {where} has to be a table`)

	for step, run in steps or {} do
		assert(
			type(step) == "number" and step % 1 == 0 and step > FIRST_VERSION and step <= target,
			`Migrations of {where} has a step for {tostring(step)}, which would never run; Version is {target}`
		)
		assert(type(run) == "function", `the migration of {where} to version {step} has to be a function`)
	end
end

--[[
	Tells whether a field, or a path that starts with it, belongs to Twill.

	@param field any -- The field
	@return boolean -- Whether it does
]]
function Upgrade.IsReserved(field: any): boolean
	return type(field) == "string" and string.sub(field, 1, #Upgrade.Reserved) == Upgrade.Reserved
end

-- // INITIALIZATION // --
return table.freeze(Upgrade)
