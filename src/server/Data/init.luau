--[[
	Data (Twill.Data) - what players keep, loaded when they join and saved while they play.

		Data.Configure({ Store = "PlayerData", Template = { Coins = 0 } })
		Lifecycle.SetPlayerGate(Data.Gate)

		const data = Data.Get(player)
		const hasBought, reason = Data.Transact(player, function(data)
			assert(data.Coins >= 250, "not enough")
			data.Coins -= 250
			data.Owned.Sword = true
		end)

	- Turns a player away whose data cannot be loaded, and never writes a template over it.
	- Brings older data to the version the server expects, all of it or nothing.
	- Makes several changes as one, and takes all of them back when one fails.
	- Changes the data of anybody, wherever they play.
	- Keeps large or rare data in branches, which are loaded when they are asked for.

	In a Studio that cannot reach storage, everything is in memory and is forgotten.
]]

-- // VARIABLES // --
-- | Services | --
const Players = game:GetService("Players")
const RunService = game:GetService("RunService")

-- | Modules | --
const Link = require("./Link")
const Store = require("./Store")
const Prompt = require("./Store/Prompt")
const Snapshot = require("@self/Snapshot")
const Upgrade = require("@self/Upgrade")

const Shared: any = Link
const Async = Shared.Async
const Delta = Shared["Replication/Delta"]
const Log = Shared.Log
const Scope = Shared.Scope
const Serialize = Shared.Serialize
const Signal = Shared.Signal

-- | Configuration | --
const MAIN = "main"
const SAVE_SECONDS = 30
const VIEW_SECONDS = 0.1
const VIEW_KEY = "Data"
const EDIT_FIELD = "__twillEdit"
const LOAD_FAILED = "Your saved data could not be loaded.\n\nYou have not lost anything. Please rejoin."
const SESSION_ENDED = "Your data was opened on another server.\n\nPlease rejoin."
const OPTIONS: { [any]: boolean } = table.freeze({
	Store = true,
	Template = true,
	Version = true,
	Migrations = true,
	Branches = true,
	Replicate = true,
	Validate = true,
}) :: any
const BRANCH_OPTIONS: { [any]: boolean } = table.freeze({
	Template = true,
	Version = true,
	Migrations = true,
	Validate = true,
}) :: any

-- | Types | --
export type Validator = (data: { [string]: any }) -> (boolean, string?)

--[[
	A part of the data with a key of its own.

	@field Template -- What a player starts with, and what fills fields that a save does not have
	@field Version -- The version of its fields, 1 when left out
	@field Migrations -- The step that brings the data to each version, by number
	@field Validate -- Says whether it may be saved, and why not. It must not wait
]]
export type Branch = {
	Template: { [string]: any },
	Version: number?,
	Migrations: Upgrade.Steps?,
	Validate: Validator?,
}

--[[
	What players keep, and where.

	@field Store -- The name of the DataStore. Another name later leaves every save behind
	@field Template -- What a player starts with, and what fills fields that a save does not have
	@field Version -- The version of the fields, 1 when left out
	@field Migrations -- The step that brings the data to each version, by number
	@field Branches -- Large or rare data with keys of its own, by name
	@field Replicate -- The fields that a player sees on their own client, under the key Data
	@field Validate -- Says whether the data may be saved, and why not. It must not wait
]]
export type Config = {
	Store: string,
	Template: { [string]: any },
	Version: number?,
	Migrations: Upgrade.Steps?,
	Branches: { [string]: Branch }?,
	Replicate: { string }?,
	Validate: Validator?,
}

export type Outcome = "applied" | "queued" | "blocked" | "refused" | "unknown" | "unsupported" | "failed"

--[[
	What is known about the data of a user.

	@field Holder -- The server that holds it, or nothing
	@field Created -- When it was written first, as os.time gives it
	@field Updated -- When it was written last
	@field Loads -- How many times it was opened
	@field Users -- The users it is tied to
]]
export type Inspection = {
	Holder: Store.Mark?,
	Created: number,
	Updated: number,
	Loads: number,
	Users: { number },
}

export type Data<T> = {
	Configure: (config: Config) -> (),
	Typed: <U>(template: U) -> Data<U>,
	Gate: (player: Player, ready: (data: T) -> ()) -> (),
	Check: (data: { [string]: any }, branch: string?) -> (boolean, string?),

	Get: (player: Player) -> T?,
	GetOfflineAsync: (userId: number, branch: string?) -> { [string]: any }?,
	Transact: (player: Player, change: (data: T) -> ()) -> (boolean, string?),
	Defer: (player: Player, effect: () -> ()) -> (),
	Save: (player: Player) -> (),
	SaveAsync: (player: Player, verify: ((saved: { [string]: any }) -> boolean)?, timeout: number?) -> boolean,
	SaveAll: () -> (),

	LoadBranchAsync: (player: Player, name: string) -> any,
	GetBranch: (player: Player, name: string) -> any,
	UnloadBranch: (player: Player, name: string) -> (),
	ListBranches: () -> { string },

	EditAsync: (userId: number, path: string, value: any, branch: string?) -> Outcome,
	ResetAsync: (userId: number, scope: string, path: string?) -> Outcome,
	InspectAsync: (userId: number, branch: string?) -> Inspection?,
	Versions: (userId: number, branch: string?) -> Store.Query?,
}

type Part = {
	Name: string,
	Store: any,
	Template: { [string]: any },
	Version: number,
	Steps: Upgrade.Steps,
	Validate: Validator?,
}

type Loading = {
	Finished: any,
	IsUnwanted: boolean,
}

-- | State Management | --
const Data = {}

const logger = Log.new("Twill.Data")
const parts: { [string]: Part } = {}
const sessions: { [Player]: { [string]: any } } = {}
const loadings: { [Player]: { [string]: Loading } } = {}
const effects: { [Player]: { () -> () } } = {}

local isConfigured = false
local isInMemory: boolean? = nil
local typedTemplate: any = nil
local viewed: { string } = {}
local sinceView = 0

-- // FUNCTIONS // --
-- | Private | --
-- [ Arguments ] --
--[[
	Refuses something that is no player.

	@param player any -- What was given
	@param from string -- Who asks, for the message
]]
const function expectPlayer(player: any, from: string)
	if typeof(player) ~= "Instance" or not (player :: Instance):IsA("Player") then
		error(`Data.{from} expects a player`, 3)
	end
end

--[[
	Refuses something that is no user id. Players of a test in Studio have ids below zero.

	@param userId any -- What was given
	@param from string -- Who asks, for the message
]]
const function expectUser(userId: any, from: string)
	if type(userId) ~= "number" or userId % 1 ~= 0 then
		error(`Data.{from} expects a user id`, 3)
	end
end

--[[
	Returns the main data or a branch of it, by name.

	@param name any -- The branch, or nothing for the main data
	@param from string -- Who asks, for the message
	@return Part -- How it is stored
]]
const function partOf(name: any, from: string): Part
	if not isConfigured then
		error(`Data.{from} was called before Data.Configure`, 3)
	end

	const part = parts[if name == nil then MAIN else name]

	if not part then
		error(`Data.{from} has no branch named '{tostring(name)}'`, 3)
	end

	return part
end

--[[
	Returns the branch of a name, and refuses the main data.

	@param name any -- The branch
	@param from string -- Who asks, for the message
	@return Part -- How it is stored
]]
const function branchOf(name: any, from: string): Part
	if name == nil or name == MAIN then
		error(`Data.{from} expects the name of a branch`, 3)
	elseif not isConfigured or not parts[name] then
		error(`Data.{from} has no branch named '{tostring(name)}'`, 3)
	end

	return parts[name]
end

-- [ Sessions ] --
--[[
	Returns the session of a player that can still be written.

	@param player Player? -- The player
	@param name string -- The main data, or a branch
	@return any -- The held key, or nothing
]]
const function sessionOf(player: Player?, name: string): any
	const held = if player then sessions[player] else nil
	const keep = if held then held[name] else nil

	return if keep and keep:IsActive() then keep else nil
end

--[[
	Returns where a part is stored. In a Studio without storage that is its stand-in.

	@param part Part -- The part
	@return any -- The store
	@yields
]]
const function storeOf(part: Part): any
	if isInMemory == nil then
		const reach = if RunService:IsStudio() then Store.WaitForReach() else "Access"

		if isInMemory == nil then
			isInMemory = reach == "NoAccess" or reach == "NoInternet"

			if isInMemory then
				logger:Warn(`storage cannot be reached from this Studio ({reach}), so data is forgotten when it stops`)
			end
		end
	end

	return if isInMemory then part.Store.Mock else part.Store
end

--[[
	Forgets a session, and gives its key up when it is still held.

	@param player Player -- The player
	@param name string -- The main data, or a branch
]]
const function release(player: Player, name: string)
	const held = sessions[player]
	const keep = if held then held[name] else nil

	if not keep then
		return
	end

	held[name] = nil

	if next(held) == nil then
		sessions[player] = nil
	end

	task.spawn(keep.EndSessionAsync, keep)
end

-- [ Changing ] --
--[[
	Tells whether a table can stay where it is while what it holds changes.

	@param held { [any]: any } -- The table
	@param used { [any]: boolean } -- The tables that hold their part already
	@return boolean -- False for one that stands elsewhere too, or cannot be changed
]]
const function canKeep(held: { [any]: any }, used: { [any]: boolean }): boolean
	return not used[held] and not table.isfrozen(held)
end

--[[
	Makes a table hold what another one does, and stay the same table.

	@param live { [any]: any } -- The table
	@param wanted { [any]: any } -- What it should hold
	@param used { [any]: boolean } -- The tables that hold their part already
]]
local function become(live: { [any]: any }, wanted: { [any]: any }, used: { [any]: boolean })
	used[live] = true

	for key in live do
		if wanted[key] == nil then
			live[key] = nil
		end
	end

	for key, value in wanted do
		if type(value) == "table" and type(live[key]) == "table" and canKeep(live[key], used) then
			become(live[key], value, used)
		else
			live[key] = value
		end
	end
end

--[[
	Asks whether data could be saved.

	@param part Part -- The part it belongs to
	@param data { [string]: any } -- The data
	@return string? -- What the check of the game says, or invalid; nothing when it is fine
]]
const function faultOf(part: Part, data: { [string]: any }): string?
	const place, problem = Serialize.FindUnstorable(data)

	if place then
		logger:Warn(`'{place}' of '{part.Name}' would hold {problem}, which cannot be stored`)
		return "invalid"
	end

	if not part.Validate then
		return nil
	end

	const succeeded, verdict, reason = Prompt.Call(part.Validate, data)

	if not succeeded then
		logger:Error(`Validate of '{part.Name}' failed: {tostring(verdict)}`)
	end

	if succeeded and verdict == true then
		return nil
	end

	return if succeeded and type(reason) == "string" then reason else "invalid"
end

--[[
	Makes the change of an edit in a copy, and keeps it when the result can be saved.

	@param keep any -- The held key
	@param part Part -- The part it belongs to
	@param message { [string]: any } -- The edit
	@return Outcome -- What came of it
]]
const function amend(keep: any, part: Part, message: { [string]: any }): Outcome
	const steps = if message.Path == nil then nil else Delta.Steps(message.Path)
	const hasCopied, trial: any = pcall(Delta.Copy, keep.Data)

	if steps and Upgrade.IsReserved(steps[1]) then
		return "blocked"
	elseif not hasCopied then
		logger:Warn(`an edit of '{keep.Key}' in '{part.Name}' was refused: {tostring(trial)}`)
		return "refused"
	end

	if message[EDIT_FIELD] == "reset" and message.Path == nil then
		const fresh = Delta.Copy(part.Template)

		for key, value in trial do
			if Upgrade.IsReserved(key) then
				fresh[key] = value
			end
		end

		fresh[Upgrade.Field] = part.Version
		become(trial, fresh, {})
	else
		const value = if message[EDIT_FIELD] == "reset" and steps
			then Delta.Resolve(part.Template, steps)
			else message.Value

		if not steps or not Delta.Write(trial, steps, Delta.Copy(value)) then
			return "blocked"
		end
	end

	const fault = faultOf(part, trial)

	if fault then
		logger:Warn(`an edit of '{keep.Key}' in '{part.Name}' was refused: {fault}`)
		return "refused"
	end

	become(keep.Data, trial, {})

	return "applied"
end

--[[
	Changes the data of a user here, or leaves the change with their key.

	@param userId number -- The user
	@param name string -- The main data, or a branch
	@param message { [string]: any } -- The edit
	@return Outcome -- What came of it
	@yields
]]
const function changeAsync(userId: number, name: string, message: { [string]: any }): Outcome
	const part = parts[name]

	if not part then
		return "unknown"
	elseif Upgrade.IsReserved(message.Path) then
		return "blocked"
	end

	const keep = sessionOf(Players:GetPlayerByUserId(userId), name)

	if keep then
		const outcome = amend(keep, part, message)

		if outcome == "applied" then
			keep:SaveAsync()
		end

		return outcome
	end

	return if storeOf(part):MessageAsync(tostring(userId), message) then "queued" else "failed"
end

-- [ Loading ] --
--[[
	Makes the data of a key that was just taken ready for the game.

	@param keep any -- The held key
	@param part Part -- The part it belongs to
	@param player Player -- Whose it is
	@return boolean -- False when it cannot be brought to the version of this server
]]
const function prepare(keep: any, part: Part, player: Player): boolean
	const data, problem = Upgrade.Run(keep.Data, part.Version, part.Steps)

	if not data then
		logger:Error(`'{part.Name}' of {player.Name} was left as it is: {problem}`)
		return false
	elseif problem then
		logger:Warn(`'{part.Name}' of {player.Name}: {problem}`)
	end

	keep.Data = data
	keep:AddUserId(player.UserId)
	keep:Reconcile()
	keep:MessageHandler(function(message: { [string]: any }, done: () -> ())
		if message[EDIT_FIELD] == nil then
			return
		end

		const outcome = amend(keep, part, message)
		done()
		logger:Info(`an edit that waited for {player.Name} in '{part.Name}': {outcome}`)
	end)

	return true
end

--[[
	Watches a session. When it is lost, nobody gets to see its data any more, and a
	player who lost their main data has to rejoin.

	@param keep any -- The held key
	@param name string -- The main data, or a branch
	@param player Player -- Whose it is
]]
const function follow(keep: any, name: string, player: Player)
	const bag = Scope.Player(player)

	const function letGo()
		release(player, name)
	end

	bag:Add(letGo)
	keep.OnSessionEnd:Connect(function()
		bag:Release(letGo)

		const held = sessions[player]

		if not held or held[name] ~= keep then
			return
		end

		release(player, name)

		if Store.IsClosing() then
			return
		elseif name == MAIN and player.Parent == Players then
			player:Kick(SESSION_ENDED)
		else
			logger:Warn(`'{name}' of {player.Name} was opened on another server`)
		end
	end)
end

--[[
	Opens a part of the data of a player. Everyone who asks meanwhile waits for the same.

	@param player Player -- The player
	@param part Part -- The part
	@return any -- The held key, or nothing
	@yields
]]
const function openAsync(player: Player, part: Part): any
	const name = part.Name
	const underway: { [string]: any } = loadings[player] or {}

	if sessionOf(player, name) then
		return sessionOf(player, name)
	elseif underway[name] then
		underway[name].Finished:Wait()
		return sessionOf(player, name)
	end

	const loading: Loading = { Finished = Signal.new(), IsUnwanted = false }
	underway[name] = loading
	loadings[player] = underway

	const function isUnwanted(): boolean
		return loading.IsUnwanted or player.Parent ~= Players
	end

	const succeeded, keep: any = pcall(function(): any
		return storeOf(part):StartSessionAsync(tostring(player.UserId), { Cancel = isUnwanted })
	end)

	if not succeeded then
		logger:Error(`'{name}' of {player.Name} could not be opened: {tostring(keep)}`)
	elseif keep and prepare(keep, part, player) and not isUnwanted() and keep:IsActive() then
		const held = sessions[player] or {}
		sessions[player] = held
		held[name] = keep
		follow(keep, name, player)
	elseif keep then
		task.spawn(keep.EndSessionAsync, keep)
	end

	underway[name] = nil

	if next(underway) == nil then
		loadings[player] = nil
	end

	loading.Finished:Fire()

	return sessionOf(player, name)
end

-- [ Showing ] --
--[[
	Shows players the fields of their data that they may see.
]]
const function showViews()
	const Replication = (require :: any)("./Replication")

	for player, held in sessions do
		if not held[MAIN] then
			continue
		end

		const view: { [string]: any } = {}

		for _, field in viewed do
			view[field] = held[MAIN].Data[field]
		end

		Replication.SetFor(player, VIEW_KEY, view)
	end
end

-- [ Configuring ] --
--[[
	Checks how a part is configured, and opens its store.

	@param name string -- The main data, or a branch
	@param given any -- How it is configured
	@param storeName string -- The name of its store
	@return Part -- The part
]]
const function newPart(name: string, given: any, storeName: string): Part
	const where = if name == MAIN then "Data" else `the branch '{name}'`
	assert(type(given.Template) == "table", `Template of {where} has to be a table`)
	assert(given.Validate == nil or type(given.Validate) == "function", `Validate of {where} has to be a function`)
	Upgrade.Expect(given.Version, given.Migrations, where)

	for key in given.Template do
		assert(
			type(key) == "string" and not Upgrade.IsReserved(key),
			`the template of {where} has the field '{tostring(key)}'; fields need names, and those that start with {Upgrade.Reserved} belong to Twill`
		)
	end

	const version = given.Version or 1
	const starts = table.clone(given.Template)
	starts[Upgrade.Field] = version

	return {
		Name = name,
		Store = Store.new(storeName, starts, { Validate = given.Validate }),
		Template = given.Template,
		Version = version,
		Steps = table.clone(given.Migrations or {}),
		Validate = given.Validate,
	}
end

-- | Public | --
-- [ Main data ] --
--[[
	Says what players keep and where. Call it once, in Init.

	@param config Config -- The store, the template, and what else there is
	@error Bad config -- Raised when anything cannot be used, and then nothing is kept
]]
function Data.Configure(config: Config)
	const given: any = config
	assert(not isConfigured, "Data.Configure was called already")
	assert(type(given) == "table", "Data.Configure expects a table")

	for field in given do
		assert(OPTIONS[field], `Data.Configure has no option '{tostring(field)}'`)
	end

	assert(type(given.Store) == "string" and given.Store ~= "", "Store of Data has to be a name")
	assert(
		typedTemplate == nil or typedTemplate == given.Template,
		"Template of Data has to be the table that was given to Data.Typed"
	)
	assert(given.Branches == nil or type(given.Branches) == "table", "Branches of Data has to be a table")
	assert(given.Replicate == nil or type(given.Replicate) == "table", "Replicate of Data has to be a list of fields")

	for _, field in given.Replicate or {} do
		assert(type(field) == "string", "Replicate of Data has to be a list of fields")
	end

	const made: { [string]: Part } = { [MAIN] = newPart(MAIN, given, given.Store) }

	for name, branch in given.Branches or {} do
		assert(type(name) == "string" and name ~= "" and name ~= MAIN, `a branch cannot be named '{tostring(name)}'`)
		assert(type(branch) == "table", `the branch '{name}' has to be a table`)

		for field in branch do
			assert(BRANCH_OPTIONS[field], `the branch '{name}' has no option '{tostring(field)}'`)
		end

		made[name] = newPart(name, branch, `{given.Store}_{name}`)
	end

	for name, part in made do
		parts[name] = part
	end

	isConfigured = true
	viewed = table.clone(given.Replicate or {})

	if #viewed > 0 then
		RunService.Heartbeat:Connect(function(delta: number)
			sinceView += delta

			if sinceView >= VIEW_SECONDS then
				sinceView = 0
				showViews()
			end
		end)
	end

	pcall(function()
		(game :: any).ServerRestartScheduled:Connect(Data.SaveAll)
	end)
end

--[[
	Returns this module with the type of a template, so that a field with a wrong name is
	found before the game runs. Nothing else changes.

	@param template T -- The template that Configure gets; it has to come from another module
	@return Data<T> -- This module
	@error Another template -- Raised when a different one is in use
]]
function Data.Typed<T>(template: T): Data<T>
	const inUse = if isConfigured then parts[MAIN].Template else typedTemplate
	assert(type(template) == "table", "Data.Typed expects the template")
	assert(inUse == nil or inUse == template, "Data.Typed was given another template than the one in use")
	typedTemplate = template

	return Data :: any
end

--[[
	Holds a player back until their data is loaded. Give it to Lifecycle.SetPlayerGate.

	@param player Player -- Who joins
	@param ready (data: any) -> () -- Lets them in with their data
	@yields
	@error Not configured -- Raised before Configure
]]
function Data.Gate(player: Player, ready: (data: any) -> ())
	expectPlayer(player, "Gate")
	const part = partOf(nil, "Gate")
	const keep = openAsync(player, part)

	if keep then
		ready(keep.Data)
	elseif player.Parent == Players then
		logger:Error(`the data of {player.Name} could not be loaded, so they are turned away`)
		player:Kick(LOAD_FAILED)
	end
end

--[[
	Asks the Validate of the game about some data. Nothing is saved.

	@param data { [string]: any } -- The data
	@param branch string? -- The branch it is for; the main data when left out
	@return boolean -- False when it could not be saved
	@return string? -- Why
	@error Bad arguments -- Raised for data that is no table, or an unknown branch
]]
function Data.Check(data: { [string]: any }, branch: string?): (boolean, string?)
	const part = partOf(branch, "Check")
	assert(type(data) == "table", "Data.Check expects a table")
	const fault = faultOf(part, data)

	return fault == nil, fault
end

--[[
	Returns the data of a player. Write into it directly; it is saved by itself. Ask again
	after a wait, because the session can be lost meanwhile.

	@param player Player -- The player
	@return any -- The data, or nothing when it is not loaded, or no longer saved
	@error Not a player -- Raised for anything else
]]
function Data.Get(player: Player): any
	expectPlayer(player, "Get")
	const keep = sessionOf(player, MAIN)

	return if keep then keep.Data else nil
end

--[[
	Returns the data of any user: the live table when they play here, and otherwise a
	copy that nobody saves.

	@param userId number -- The user
	@param branch string? -- The branch; the main data when left out
	@return { [string]: any }? -- The data, or nothing when there is none, or it cannot be read
	@yields
	@error Bad arguments -- Raised for anything that is no user id, or an unknown branch
]]
function Data.GetOfflineAsync(userId: number, branch: string?): { [string]: any }?
	expectUser(userId, "GetOfflineAsync")
	const part = partOf(branch, "GetOfflineAsync")
	const live = sessionOf(Players:GetPlayerByUserId(userId), part.Name)

	if live then
		return live.Data
	end

	const view = storeOf(part):GetAsync(tostring(userId))

	if not view or next(view.Data) == nil then
		return nil
	end

	const data, problem = Upgrade.Run(view.Data, part.Version, part.Steps)

	if not data then
		logger:Warn(`'{part.Name}' of {userId} could not be read: {problem}`)
		return nil
	end

	view.Data = data
	view:Reconcile()

	return data
end

--[[
	Makes several changes to the data of a player as one. They all stay, or none does.
	The function must not wait. One transaction inside another belongs to the outer one,
	and raises when it fails.

	@param player Player -- The player
	@param change (data: any) -> () -- Changes the live data; an error takes everything back
	@return boolean -- True when the changes stay
	@return string? -- not loaded, yielded, invalid, or what the function or Validate said
	@error Bad arguments -- Raised for anything that is no player, or without a function
]]
function Data.Transact(player: Player, change: (data: any) -> ()): (boolean, string?)
	expectPlayer(player, "Transact")
	assert(type(change) == "function", "Data.Transact expects a function")
	const keep = sessionOf(player, MAIN)

	if not keep then
		return false, "not loaded"
	end

	const data = keep.Data

	if effects[player] then
		change(data)
		return true, nil
	end

	const before = Snapshot.Take(data)
	const later: { () -> () } = {}
	effects[player] = later
	const succeeded, problem = Prompt.Call(change, data)
	const reason = if succeeded then faultOf(parts[MAIN], data) else Prompt.Say(problem)
	effects[player] = nil

	if not succeeded then
		logger:Debug(`a transaction of {player.Name} was taken back: {tostring(problem)}`)
	end

	if reason then
		Snapshot.Restore(before)
		return false, reason
	end

	for _, effect in later do
		task.spawn(effect)
	end

	return true, nil
end

--[[
	Runs something once the transaction of a player is certain to stay, and at once
	without a transaction. After one that is taken back it never runs.

	@param player Player -- The player
	@param effect () -> () -- What to run
	@error Bad arguments -- Raised for anything that is no player, or without a function
]]
function Data.Defer(player: Player, effect: () -> ())
	expectPlayer(player, "Defer")
	assert(type(effect) == "function", "Data.Defer expects a function")

	if effects[player] then
		table.insert(effects[player], effect)
	else
		task.spawn(effect)
	end
end

--[[
	Has the data of a player saved soon, without waiting for it.

	@param player Player -- The player
	@error Not a player -- Raised for anything else
]]
function Data.Save(player: Player)
	expectPlayer(player, "Save")
	const keep = sessionOf(player, MAIN)

	if keep then
		task.spawn(keep.SaveAsync, keep)
	end
end

--[[
	Saves the data of a player, and waits until it is certain. A change made before the
	call is in what is saved.

	@param player Player -- The player
	@param verify ((saved: { [string]: any }) -> boolean)? -- Receives what was saved, and says whether that will do. Every save does when left out
	@param timeout number? -- How many seconds to wait at most, 30 when left out
	@return boolean -- True when it is saved, and verify agrees
	@yields
	@error Bad arguments -- Raised for anything that is no player, function, or time
]]
function Data.SaveAsync(player: Player, verify: ((saved: { [string]: any }) -> boolean)?, timeout: number?): boolean
	expectPlayer(player, "SaveAsync")
	assert(verify == nil or type(verify) == "function", "Data.SaveAsync expects a function, or nothing")
	const keep = sessionOf(player, MAIN)

	if not keep then
		return false
	end

	const isInTime, isSaved = Async.Timeout(timeout or SAVE_SECONDS, function(): boolean
		return keep:SaveAsync()
	end)

	if not isInTime or not isSaved then
		return false
	elseif not verify then
		return true
	end

	const succeeded, verdict = pcall(verify, keep.LastSaved)

	if not succeeded then
		logger:Error(`what was saved could not be verified: {tostring(verdict)}`)
	end

	return succeeded and verdict == true
end

--[[
	Has everything saved soon that is loaded, all of it side by side.
]]
function Data.SaveAll()
	for _, held in sessions do
		for _, keep in held do
			task.spawn(keep.SaveAsync, keep)
		end
	end
end

-- [ Branches ] --
--[[
	Loads a branch of a player, unless it is loaded already.

	@param player Player -- The player
	@param name string -- The branch
	@return any -- Its data, or nothing when it could not be loaded
	@yields
	@error Bad arguments -- Raised for anything that is no player, or an unknown branch
]]
function Data.LoadBranchAsync(player: Player, name: string): any
	expectPlayer(player, "LoadBranchAsync")
	const keep = openAsync(player, branchOf(name, "LoadBranchAsync"))

	return if keep then keep.Data else nil
end

--[[
	Returns a branch of a player that is loaded.

	@param player Player -- The player
	@param name string -- The branch
	@return any -- Its data, or nothing when it is not loaded, or no longer saved
	@error Bad arguments -- Raised for anything that is no player, or an unknown branch
]]
function Data.GetBranch(player: Player, name: string): any
	expectPlayer(player, "GetBranch")
	const keep = sessionOf(player, branchOf(name, "GetBranch").Name)

	return if keep then keep.Data else nil
end

--[[
	Saves a branch a last time and lets it go, without waiting for it. One that is still
	loading is let go once it is there.

	@param player Player -- The player
	@param name string -- The branch
	@error Bad arguments -- Raised for anything that is no player, or an unknown branch
]]
function Data.UnloadBranch(player: Player, name: string)
	expectPlayer(player, "UnloadBranch")
	branchOf(name, "UnloadBranch")
	const loading = if loadings[player] then loadings[player][name] else nil

	if loading then
		loading.IsUnwanted = true
	end

	release(player, name)
end

--[[
	Returns the branches there are.

	@return { string } -- Their names, sorted, in a new list
]]
function Data.ListBranches(): { string }
	const names: { string } = {}

	for name in parts do
		if name ~= MAIN then
			table.insert(names, name)
		end
	end

	table.sort(names)

	return names
end

-- [ Anybody ] --
--[[
	Writes one field of the data of any user. When they play elsewhere, or not at all,
	the change waits with their data.

	@param userId number -- The user
	@param path string -- The field, such as Stats.Coins
	@param value any -- The value; nothing removes the field
	@param branch string? -- The branch; the main data when left out
	@return Outcome -- What came of it
	@yields
	@error Bad arguments -- Raised for anything that is no user id or path
]]
function Data.EditAsync(userId: number, path: string, value: any, branch: string?): Outcome
	expectUser(userId, "EditAsync")
	partOf(nil, "EditAsync")
	assert(Delta.Steps(path), "Data.EditAsync expects a path such as Stats.Coins")
	assert(
		not parts[path],
		`Data.EditAsync expects a path and got '{path}', which names a branch; the branch is the last argument`
	)

	const place, problem = Serialize.FindUnstorable(value, path)

	if place then
		logger:Warn(`'{place}' cannot be set for {userId}, because it holds {problem}; Serialize.Encode helps`)
		return "unsupported"
	end

	return changeAsync(userId, branch or MAIN, { [EDIT_FIELD] = "edit", Path = path, Value = value })
end

--[[
	Puts one field of any user, or everything, back to the template.

	@param userId number -- The user
	@param scope string -- "main", or a branch; it is never left out, so that nobody loses everything by accident
	@param path string? -- The field; everything when left out
	@return Outcome -- What came of it
	@yields
	@error Bad arguments -- Raised for anything that is no user id, scope, or path
]]
function Data.ResetAsync(userId: number, scope: string, path: string?): Outcome
	expectUser(userId, "ResetAsync")
	partOf(nil, "ResetAsync")
	assert(type(scope) == "string", `Data.ResetAsync expects "{MAIN}", or the name of a branch`)
	assert(path == nil or Delta.Steps(path), "Data.ResetAsync expects a path such as Stats.Coins, or nothing")

	return changeAsync(userId, scope, { [EDIT_FIELD] = "reset", Path = path })
end

--[[
	Returns who holds the data of a user, and what else is known about it.

	@param userId number -- The user
	@param branch string? -- The branch; the main data when left out
	@return Inspection? -- The facts, or nothing when there is no data
	@yields
	@error Bad arguments -- Raised for anything that is no user id, or an unknown branch
]]
function Data.InspectAsync(userId: number, branch: string?): Inspection?
	expectUser(userId, "InspectAsync")
	const view = storeOf(partOf(branch, "InspectAsync")):GetAsync(tostring(userId))

	if not view then
		return nil
	end

	return {
		Holder = view.Holder,
		Created = view.Created,
		Updated = view.Updated,
		Loads = view.Loads,
		Users = view.Users,
	}
end

--[[
	Walks through what a user had before, newest first.

	@param userId number -- The user
	@param branch string? -- The branch; the main data when left out
	@return Query -- Gives one version after the other, as it was stored
	@error Bad arguments -- Raised for anything that is no user id, or an unknown branch
]]
function Data.Versions(userId: number, branch: string?): Store.Query
	expectUser(userId, "Versions")
	const part = partOf(branch, "Versions")
	local walk: any = nil

	return {
		NextAsync = function(): any
			walk = walk or storeOf(part):VersionQuery(tostring(userId))

			return walk:NextAsync()
		end,
	} :: any
end

-- // INITIALIZATION // --
return (table.freeze(Data) :: any) :: Data<any>
