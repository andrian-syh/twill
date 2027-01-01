--[[
	Store (Twill.Store) - keys that one server holds at a time, saved while it holds them.

		const guilds = Store.new("Guilds", { Level = 1 })
		const guild = guilds:StartSessionAsync("guild-4812")

		if guild then
			guild.Data.Level += 1
			guild:EndSessionAsync()
		end

	- Waits for a key that another server holds, asks for it, and takes it when nobody answers.
	- Never writes a key that another server has taken meanwhile.
	- Tries again when storage fails, and gives every key up when the server closes.
	- Leaves a key alone that it cannot read.
	- Sends a change to a key wherever it is held.

	Mock is the same store in memory, for tests and for a place without storage. Data uses
	this module for players, so use it for everything else.
]]

-- // VARIABLES // --
-- | Services | --
const DataStoreService = game:GetService("DataStoreService")
const HttpService = game:GetService("HttpService")

-- | Modules | --
const Bell = require("@self/Bell")
const Envelope = require("@self/Envelope")
const Keep = require("@self/Keep")
const Link = require("./Link")
const Mock = require("@self/Mock")
const Prompt = require("@self/Prompt")
const Queue = require("@self/Queue")
const Session = require("@self/Session")

const Shared: any = Link
const Delta = Shared["Replication/Delta"]
const Log = Shared.Log
const Serialize = Shared.Serialize
const Signal = Shared.Signal

-- | Configuration | --
const LONGEST_KEY = 50
const DEFAULTS: { [string]: any } = table.freeze({
	AutoSave = 180,
	LoadRepeat = 10,
	FirstRepeat = 5,
	StealAfter = 40,
	AssumeDead = 630,
	StartTimeout = 120,
	MaxMail = 1000,
	Attempts = 4,
	Compress = false,
	Messaging = true,
}) :: any

-- | Types | --
export type Reach = Queue.Reach
export type Reason = Keep.Reason
export type Mark = Session.Mark

--[[
	How a store saves and waits. Times are in seconds.

	@field AutoSave -- Time between two saves of a key, 180 when left out
	@field LoadRepeat -- Time between two tries for a key that is held, 10 when left out
	@field FirstRepeat -- Time before the second try, 5 when left out
	@field StealAfter -- How long to wait for a holder that does not answer, 40 when left out
	@field AssumeDead -- How old the last save of a holder is when it counts as gone, 630 when left out. It has to be longer than AutoSave
	@field StartTimeout -- How long StartSessionAsync tries, 120 when left out
	@field MaxMail -- How many letters wait with a key, 1000 when left out. The oldest go first
	@field Attempts -- How often one call to storage is tried, 4 when left out
	@field Compress -- Whether data is stored compressed, false when left out
	@field Messaging -- Whether servers tell each other when a key is wanted, true when left out
	@field Validate -- Says whether data may be saved, and why not. It must not wait
]]
export type Config = {
	AutoSave: number?,
	LoadRepeat: number?,
	FirstRepeat: number?,
	StealAfter: number?,
	AssumeDead: number?,
	StartTimeout: number?,
	MaxMail: number?,
	Attempts: number?,
	Compress: boolean?,
	Messaging: boolean?,
	Validate: ((data: { [string]: any }) -> (boolean, string?))?,
}

--[[
	How a key is taken.

	@field Cancel -- Asked before each try; true stops the wait
	@field Steal -- Whether the key is taken at once. What its holder has not saved is lost
]]
export type Params = {
	Cancel: (() -> boolean)?,
	Steal: boolean?,
}

type Signal<Called> = {
	Connect: (self: Signal<Called>, callback: Called) -> any,
	Once: (self: Signal<Called>, callback: Called) -> any,
	Wait: (self: Signal<Called>, timeout: number?) -> ...any,
}

--[[
	A key that this server holds, or one that it only read.

	@field Data -- What the key holds. Write into it directly
	@field LastSaved -- What was stored last. Read it only
	@field Key -- The key
	@field Users -- The users it is tied to
	@field Marks -- Small facts that DataStores show beside the key
	@field Created -- When it was written first, as os.time gives it
	@field Updated -- When it was written last
	@field Loads -- How many times it was opened
	@field Holder -- The server that holds it, or nothing
	@field Fresh -- Whether the key held nothing before
	@field Size -- How many characters it had when it was stored last
	@field OnSave -- Fires before each save, so that a last change can go with it
	@field OnLastSave -- Fires before the last save, with the reason
	@field OnAfterSave -- Fires after each save, with what was stored
	@field OnSessionEnd -- Fires once this server no longer holds the key
]]
export type Keep = {
	Data: { [string]: any },
	LastSaved: { [string]: any },
	Key: string,
	Users: { number },
	Marks: { [string]: any },
	Created: number,
	Updated: number,
	Loads: number,
	Holder: Mark?,
	Fresh: boolean,
	Size: number,

	OnSave: Signal<() -> ()>,
	OnLastSave: Signal<(reason: Reason) -> ()>,
	OnAfterSave: Signal<(saved: { [string]: any }) -> ()>,
	OnSessionEnd: Signal<() -> ()>,

	IsActive: (self: Keep) -> boolean,
	Reconcile: (self: Keep) -> (),
	SaveAsync: (self: Keep) -> boolean,
	EndSessionAsync: (self: Keep) -> boolean,
	SetAsync: (self: Keep) -> boolean,
	AddUserId: (self: Keep, userId: number) -> (),
	RemoveUserId: (self: Keep, userId: number) -> (),
	MessageHandler: (self: Keep, handler: (body: { [string]: any }, done: () -> ()) -> ()) -> (),
}

export type Query = {
	NextAsync: (self: Query) -> Keep?,
}

--[[
	@field Name -- The name of the data store
	@field Mock -- The same store in memory
	@field VersionQuery -- Walks through what a key held before
]]
export type Store = {
	Name: string,
	Mock: Store,

	StartSessionAsync: (self: Store, key: string, params: Params?) -> Keep?,
	GetAsync: (self: Store, key: string) -> Keep?,
	MessageAsync: (self: Store, key: string, body: { [string]: any }) -> boolean,
	RemoveAsync: (self: Store, key: string) -> boolean,
	CloseAsync: (self: Store, patience: number?) -> number,
	Check: (self: Store, data: { [string]: any }) -> (boolean, string?),
	VersionQuery: (
		self: Store,
		key: string,
		direction: Enum.SortDirection?,
		from: DateTime?,
		until_: DateTime?
	) -> Query,
}

type Attempt = {
	Outcome: Session.Outcome | "unreadable" | "failed",
	Held: Envelope.Held?,
	Holder: Mark?,
}

-- | State Management | --
const Store = {}

const shelf = {}
shelf.__index = shelf

const query = {}
query.__index = query

const logger = Log.new("Twill.Store")
const onOverwrite: any = Signal.new()

--[[
	Fires for each call to storage that failed, with the problem, the store, and the key.
]]
Store.OnTrouble = Queue.OnTrouble :: Signal<(message: string, store: string, key: string) -> ()>

--[[
	Fires with true when storage fails again and again, and with false once it has calmed down.
]]
Store.OnStrained = Queue.OnStrained :: Signal<(isStrained: boolean) -> ()>

--[[
	Fires when a key holds something that this store cannot read and leaves alone, with the
	store and the key.
]]
Store.OnOverwrite = onOverwrite :: Signal<(store: string, key: string) -> ()>

-- // FUNCTIONS // --
-- | Private | --
--[[
	Refuses something that storage cannot use as a key.

	@param key any -- What was given
	@param from string -- Who asks, for the message
]]
const function expectKey(key: any, from: string)
	if type(key) ~= "string" or key == "" or #key > LONGEST_KEY or not utf8.len(key) then
		error(`Store:{from} expects a key of 1 to {LONGEST_KEY} characters`, 3)
	end
end

--[[
	Makes one call to storage for a key.

	@param self any -- The store
	@param key string -- The key
	@param kind Enum.DataStoreRequestType -- What the call does
	@param work (backing: any) -> any -- The call
	@return boolean -- False when every try failed
	@return any -- What it returned
	@yields
]]
const function call(
	self: any,
	key: string,
	kind: Enum.DataStoreRequestType,
	work: (backing: any) -> any
): (boolean, any)
	if not self.IsMock then
		Queue.WaitForReach()
	end

	return Queue.RunAsync({
		Store = self.Name,
		Key = key,
		IsMock = self.IsMock,
		Kind = kind,
		Attempts = self.Config.Attempts,
		Work = function(): any
			return work(self.Backing())
		end,
	})
end

--[[
	Tries once to take a key.

	@param self any -- The store
	@param key string -- The key
	@param mark Mark -- The session that wants it
	@param intent Session.Intent -- How much it wants it
	@param before any -- Collects how the key was before this session touched it
	@return Attempt -- What came of it
	@yields
]]
const function try(self: any, key: string, mark: Mark, intent: Session.Intent, before: any): Attempt
	local attempt: Attempt = { Outcome = "failed", Held = nil, Holder = nil }

	const succeeded = call(self, key, Enum.DataStoreRequestType.UpdateAsync, function(backing: any): any
		return (
			backing:UpdateAsync(key, function(raw: any): ...any
				const known, kind = Envelope.Read(raw)

				if kind == "foreign" or kind == "broken" then
					attempt = { Outcome = "unreadable", Held = nil, Holder = nil }
					return nil
				end

				const held = known or Envelope.Blank(self.Template, os.time())
				const holder = held.Meta.Session

				if not holder or holder.Id ~= mark.Id then
					before.IsNew = kind == "new"
					before.Loads = held.Meta.Loads
				end

				const outcome = Session.Take(held.Meta, mark, os.time(), intent, self.Config.AssumeDead)
				attempt = { Outcome = outcome, Held = held, Holder = holder }

				if outcome == "waiting" then
					return nil
				end

				return Envelope.Write(held, self.Config.Compress), held.Users, held.Marks
			end)
		)
	end)

	if not succeeded then
		attempt.Outcome = "failed"
	end

	return attempt
end

--[[
	Makes the handle of a key that was just taken. What this server still held of it, and
	had not saved, goes on in the new one.

	@param self any -- The store
	@param key string -- The key
	@param mark Mark -- The session that took it
	@param held Envelope.Held -- What is stored
	@param before any -- How the key was before
	@param prior any -- The last session this server had on it
	@return any -- The handle
]]
const function adopt(self: any, key: string, mark: Mark, held: Envelope.Held, before: any, prior: any): any
	const isCarried = prior ~= nil and prior.Loads == before.Loads and not prior.IsSettled
	const handle = Keep.new(self, key, held, mark)
	Keep.Displace(self, key)

	if isCarried then
		logger:Warn(`'{key}' was taken again on this server, and goes on with what was not saved yet`)

		const hasCopied, data = pcall(Delta.Copy, prior.Data)

		if hasCopied and type(data) == "table" then
			handle.Data = data
			handle.Users = prior.Users
			handle.Marks = prior.Marks
			handle.Done = table.clone(prior.Done)
		end
	end

	handle.Fresh = before.IsNew
	Keep.Hold(handle, isCarried)

	return handle
end

--[[
	Takes back the claim of someone who stopped waiting, so that whoever holds the key keeps it.

	@param self any -- The store
	@param key string -- The key
	@param mark Mark -- Who waited
	@yields
]]
const function withdraw(self: any, key: string, mark: Mark)
	call(self, key, Enum.DataStoreRequestType.UpdateAsync, function(backing: any): any
		return (
			backing:UpdateAsync(key, function(raw: any): ...any
				const held = Envelope.Peek(raw)

				if not held or not held.Meta.Claim or held.Meta.Claim.Id ~= mark.Id then
					return nil
				end

				held.Meta.Claim = nil

				return Envelope.Write(held, self.Config.Compress), held.Users, held.Marks
			end)
		)
	end)
end

-- | Public | --
-- [ Query ] --
--[[
	Returns the next older version of the key.

	@return Keep? -- A handle that was only read, or nothing after the last one
	@yields
]]
function query.NextAsync(self: any): any
	const store = self.Store

	while not self.IsOver do
		if not self.Pages then
			const _, pages = call(store, self.Key, Enum.DataStoreRequestType.ListAsync, function(backing: any): any
				return backing:ListVersionsAsync(self.Key, self.Direction, self.From, self.Until)
			end)
			self.Pages = pages
			self.IsOver = pages == nil
			self.Entries = if pages then pages:GetCurrentPage() else {}
			continue
		end

		const entry: any = table.remove(self.Entries, 1)

		if not entry then
			const hasTurned = not self.Pages.IsFinished
				and call(store, self.Key, Enum.DataStoreRequestType.ListAsync, function(): any
					self.Pages:AdvanceToNextPageAsync()
					return true
				end)
			self.IsOver = not hasTurned
			self.Entries = if hasTurned then self.Pages:GetCurrentPage() else {}
			continue
		end

		const succeeded, raw = call(
			store,
			self.Key,
			Enum.DataStoreRequestType.GetVersionAsync,
			function(backing: any): any
				return (backing:GetVersionAsync(self.Key, entry.Version))
			end
		)
		const held = if succeeded then Envelope.Read(raw) else nil

		if held then
			return Keep.new(store, self.Key, held, nil)
		elseif not succeeded then
			logger:Warn(`a version of '{self.Key}' could not be read, and was left out`)
		end
	end

	return nil
end

-- [ Store ] --
--[[
	Takes a key, and waits for whoever holds it.

	@param key string -- The key
	@param params Params? -- Cancel is asked before each try and stops the wait; Steal takes the key at once
	@return Keep? -- The key, or nothing when it cannot be read or was not free in time
	@yields
	@error Bad key -- Raised for a key that storage does not take
]]
function shelf.StartSessionAsync(self: any, key: string, params: Params?): any
	expectKey(key, "StartSessionAsync")

	const given: any = params or {}
	assert(type(given) == "table", "Store:StartSessionAsync expects a table of params, or nothing")
	assert(
		given.Cancel == nil or type(given.Cancel) == "function",
		"Store:StartSessionAsync expects Cancel to be a function"
	)

	const cancel: () -> any = given.Cancel or function(): any
		return false
	end
	const config = self.Config
	const mark: Mark = { Place = game.PlaceId, Job = game.JobId, Id = HttpService:GenerateGUID(false) }
	const before = { IsNew = false, Loads = 0 }
	const started = os.clock()
	local hasAsked = false
	local hasTried = false
	local prior: any = nil

	while not Keep.IsClosing() and not cancel() do
		const waited = os.clock() - started
		const intent: Session.Intent = if given.Steal == true
			then "force"
			elseif not hasAsked then "claim"
			elseif waited >= config.StealAfter then "steal"
			else "wait"
		prior = Keep.Find(self, key) or prior
		hasTried = true
		const attempt = try(self, key, mark, intent, before)
		const outcome = attempt.Outcome

		if outcome == "unreadable" then
			logger:Error(`'{key}' in '{self.Name}' holds something this store cannot read, and was left alone`)
			onOverwrite:Fire(self.Name, key)
			return nil
		elseif outcome == "taken" or outcome == "ours" then
			const handle = adopt(self, key, mark, attempt.Held :: Envelope.Held, before, prior)

			if Keep.IsClosing() then
				handle:EndSessionAsync()
				return nil
			end

			return handle
		elseif outcome == "claimed" then
			hasAsked = true

			if attempt.Holder and config.Messaging and not self.IsMock then
				Bell.Ring(attempt.Holder.Id, "release")
			end
		end

		if os.clock() - started >= config.StartTimeout then
			logger:Warn(`'{key}' in '{self.Name}' was not free within {config.StartTimeout} seconds`)
			break
		end

		task.wait(if waited < config.FirstRepeat then config.FirstRepeat else config.LoadRepeat)
	end

	if hasTried then
		task.spawn(withdraw, self, key, mark)
	end

	return nil
end

--[[
	Reads a key without taking it.

	@param key string -- The key
	@return Keep? -- The key as it is stored, or nothing when it holds nothing or cannot be read
	@yields
	@error Bad key -- Raised for a key that storage does not take
]]
function shelf.GetAsync(self: any, key: string): any
	expectKey(key, "GetAsync")

	const succeeded, raw = call(self, key, Enum.DataStoreRequestType.GetAsync, function(backing: any): any
		return (backing:GetAsync(key))
	end)
	const held = if succeeded then Envelope.Read(raw) else nil

	return if held then Keep.new(self, key, held, nil) else nil
end

--[[
	Leaves a letter with a key. Whoever holds it reads it soon, and otherwise the next
	one who takes it.

	@param key string -- The key
	@param body { [string]: any } -- The letter
	@return boolean -- False when the key holds nothing, storage failed, or the server is closing
	@yields
	@error Bad arguments -- Raised for a key or letter that cannot be stored
]]
function shelf.MessageAsync(self: any, key: string, body: { [string]: any }): boolean
	expectKey(key, "MessageAsync")
	assert(type(body) == "table", "Store:MessageAsync expects a table")
	const place, problem = Serialize.FindUnstorable(body, "body")
	assert(not place, `Store:MessageAsync cannot send '{place}', which holds {problem}`)

	if Keep.IsClosing() then
		return false
	end

	const nonce = HttpService:GenerateGUID(false)
	local holder: Mark? = nil
	local isLeft = false

	const succeeded = call(self, key, Enum.DataStoreRequestType.UpdateAsync, function(backing: any): any
		return (
			backing:UpdateAsync(key, function(raw: any): ...any
				const held = Envelope.Peek(raw)
				isLeft = held ~= nil

				if not held then
					return nil
				end

				const mail = held.Mail
				holder = held.Meta.Session

				for _, letter in mail.Queue do
					if letter.Nonce == nonce then
						return nil
					end
				end

				mail.Next += 1
				table.insert(mail.Queue, { Id = mail.Next, Body = body, Nonce = nonce })

				while #mail.Queue > self.Config.MaxMail do
					table.remove(mail.Queue, 1)
				end

				return Envelope.Write(held, self.Config.Compress), held.Users, held.Marks
			end)
		)
	end)

	if succeeded and isLeft and holder and self.Config.Messaging and not self.IsMock then
		Bell.Ring((holder :: Mark).Id, "mail")
	end

	return succeeded and isLeft
end

--[[
	Removes a key for good, and ends the session this server has on it.

	@param key string -- The key
	@return boolean -- False when storage failed
	@yields
	@error Bad key -- Raised for a key that storage does not take
]]
function shelf.RemoveAsync(self: any, key: string): boolean
	expectKey(key, "RemoveAsync")
	Keep.Displace(self, key)

	return (
		call(self, key, Enum.DataStoreRequestType.SetIncrementAsync, function(backing: any): any
			return (backing:RemoveAsync(key))
		end)
	)
end

--[[
	Gives up every key this server holds in the store.

	@param patience number? -- How many seconds to wait at most, 25 when left out
	@return number -- How many keys are still held
	@yields
	@error Bad time -- Raised for a time that is not above zero
]]
function shelf.CloseAsync(self: any, patience: number?): number
	assert(
		patience == nil or (type(patience) == "number" and patience > 0 and patience < math.huge),
		"Store:CloseAsync expects a number of seconds above zero"
	)

	return Keep.CloseAsync(self, patience)
end

--[[
	Asks Validate about some data. Nothing is written.

	@param data { [string]: any } -- The data
	@return boolean -- False when it is refused, or Validate raised
	@return string? -- Why
]]
function shelf.Check(self: any, data: { [string]: any }): (boolean, string?)
	if not self.Config.Validate then
		return true, nil
	end

	const succeeded, verdict, reason = Prompt.Call(self.Config.Validate, data)

	if not succeeded then
		return false, `Validate failed: {tostring(verdict)}`
	elseif verdict ~= true then
		return false, if type(reason) == "string" then `Validate refused it: {reason}` else "Validate refused it"
	end

	return true, nil
end

--[[
	Walks through what a key held before. The stand-in keeps no versions.

	@param key string -- The key
	@param direction Enum.SortDirection? -- Newest first when left out
	@param from DateTime? -- The earliest version; no limit when left out
	@param until_ DateTime? -- The latest version; no limit when left out
	@return Query -- Gives one version after the other
	@error Bad key -- Raised for a key that storage does not take
]]
function shelf.VersionQuery(
	self: any,
	key: string,
	direction: Enum.SortDirection?,
	from: DateTime?,
	until_: DateTime?
): any
	expectKey(key, "VersionQuery")

	return setmetatable({
		Store = self,
		Key = key,
		Direction = direction or Enum.SortDirection.Descending,
		From = if from then from.UnixTimestampMillis else nil,
		Until = if until_ then until_.UnixTimestampMillis else nil,
		Pages = nil,
		Entries = {},
		IsOver = self.IsMock,
	}, query)
end

-- [ Module ] --
--[[
	Opens a store. Nothing is read or written yet.

	@param name string -- The name of the data store
	@param template { [string]: any }? -- What a key holds that was never written; an empty table when left out
	@param config Config? -- How it saves and waits
	@return Store -- The store, with its stand-in as Mock
	@error Bad arguments -- Raised for a name, template, or option that cannot be used
]]
function Store.new(name: string, template: { [string]: any }?, config: Config?): Store
	const given: any = if config == nil then {} else config
	assert(
		type(name) == "string" and #name >= 1 and #name <= LONGEST_KEY,
		`Store.new expects a name of 1 to {LONGEST_KEY} characters`
	)
	assert(template == nil or type(template) == "table", "Store.new expects a table as the template, or nothing")
	assert(type(given) == "table", "Store.new expects a table of options, or nothing")

	for field in given do
		assert(DEFAULTS[field] ~= nil or field == "Validate", `Store.new has no option '{tostring(field)}'`)
	end

	const chosen: any = { Validate = given.Validate }
	assert(chosen.Validate == nil or type(chosen.Validate) == "function", "Validate of a store has to be a function")

	for field, default in DEFAULTS do
		const value = if given[field] == nil then default else given[field]
		assert(type(value) == type(default), `{field} of a store has to be a {type(default)}`)
		assert(type(value) ~= "number" or (value > 0 and value < math.huge), `{field} of a store has to be above zero`)
		chosen[field] = value
	end

	assert(
		chosen.Attempts % 1 == 0 and chosen.MaxMail % 1 == 0,
		"Attempts and MaxMail of a store have to be whole numbers"
	)
	assert(
		chosen.AssumeDead > chosen.AutoSave,
		"AssumeDead of a store has to be longer than AutoSave, or a session that is alive counts as gone"
	)

	const starts = template or {}
	const place, problem = Serialize.FindUnstorable(starts)
	assert(not place, `the template of '{name}' holds {problem} in '{place}', which cannot be stored`)

	const stand = Mock.new(name)
	local real: any = nil

	return setmetatable({
		Name = name,
		Template = starts,
		Config = table.freeze(chosen),
		IsMock = false,
		Backing = function(): any
			real = real or DataStoreService:GetDataStore(name)

			return real
		end,
		Mock = setmetatable({
			Name = name,
			Template = starts,
			Config = chosen,
			IsMock = true,
			Backing = function(): any
				return stand
			end,
		}, shelf),
	}, shelf) :: any
end

--[[
	Returns whether storage can be reached from here. A live server always can.

	@return Reach -- NotReady until it is known, and otherwise Access, NoAccess, or NoInternet
]]
function Store.Reach(): Reach
	return Queue.Reach()
end

--[[
	Waits until it is known whether storage can be reached.

	@return Reach -- NotReady when storage never said
	@yields
]]
function Store.WaitForReach(): Reach
	return Queue.WaitForReach()
end

--[[
	Reports whether storage fails again and again.

	@return boolean -- True until two minutes after the last failure
]]
function Store.IsStrained(): boolean
	return Queue.IsStrained()
end

--[[
	Reports whether the server is closing, and takes no new keys.

	@return boolean -- True once it closes
]]
function Store.IsClosing(): boolean
	return Keep.IsClosing()
end

-- // INITIALIZATION // --
return table.freeze(Store)
