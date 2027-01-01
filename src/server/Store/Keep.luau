--[[
	Keep (internal to Twill.Store) - a key that this server holds, or one that it only read.

	What a held key has in Data is saved by itself every few minutes, when it is given
	up, and when the server closes. A write is refused once another server has taken the
	key, so that two servers never write over each other.
]]

-- // VARIABLES // --
-- | Services | --
const HttpService = game:GetService("HttpService")
const RunService = game:GetService("RunService")

-- | Modules | --
const Bell = require("./Bell")
const Envelope = require("./Envelope")
const Queue = require("./Queue")
const Session = require("./Session")
const Shared: any = require("../Link")

const Delta = Shared["Replication/Delta"]
const Log = Shared.Log
const Serialize = Shared.Serialize
const Signal = Shared.Signal

-- | Configuration | --
const CLOSING_ATTEMPTS = 2
const CLOSING_SECONDS = 25
const MOST_CHARACTERS = 4194304
const HEAVY_CHARACTERS = 3000000
const UPDATE = Enum.DataStoreRequestType.UpdateAsync

-- | Types | --
export type Reason = "Manual" | "External" | "Shutdown"

type Result = {
	Kind: "nothing" | "lost" | "refused" | "saved",
	Why: string,
	IsQuiet: boolean,
	IsWanted: boolean,
	Data: any,
	Mail: Envelope.Mail?,
}

-- | State Management | --
const Keep = {}

const keep = {}
keep.__index = keep

const logger = Log.new("Twill.Store")
const open: { any } = {}

local isWatching = false
local isClosing = false

-- // FUNCTIONS // --
-- | Private | --
-- [ Ending ] --
--[[
	Lets a key go. From here on nothing is written to it.

	@param self any -- The key
]]
const function finish(self: any)
	if not self.IsHeld then
		return
	end

	self.IsHeld = false
	self.Holder = nil

	self.StopListening()

	const at = table.find(open, self)

	if at then
		table.remove(open, at)
	end

	self.OnSessionEnd:Fire()
end

-- [ Mail ] --
--[[
	Hands every letter to the handler that is neither done nor being handled.

	@param self any -- The key
]]
const function deliver(self: any)
	const handler = self.Handler

	if not handler then
		return
	end

	for _, letter in table.clone(self.Mail.Queue) do
		const id = letter.Id

		if self.Done[id] or self.InHand[id] then
			continue
		end

		self.InHand[id] = true
		task.spawn(function()
			const succeeded, problem = pcall(handler, letter.Body, function()
				self.Done[id] = true
			end)
			self.InHand[id] = nil

			if not succeeded then
				logger:Error(`the mail of '{self.Key}' could not be handled: {tostring(problem)}`)
			end
		end)
	end
end

--[[
	Takes over the mail as it is stored now, and forgets which letters were done once
	they are gone.

	@param self any -- The key
	@param mail Envelope.Mail -- The mail
]]
const function receive(self: any, mail: Envelope.Mail)
	const done: { [number]: boolean } = {}

	for _, letter in mail.Queue do
		done[letter.Id] = self.Done[letter.Id]
	end

	self.Mail = mail
	self.Done = done
	deliver(self)
end

-- [ Writing ] --
--[[
	Copies the data of a key, and says why when it cannot be stored.

	@param self any -- The key
	@return any -- The copy, or nothing
	@return string -- What is wrong with it
]]
const function snapshot(self: any): (any, string)
	const hasCopied, copy: any = pcall(Delta.Copy, self.Data)

	if not hasCopied then
		return nil, tostring(copy)
	elseif type(copy) ~= "table" then
		return nil, `Data is a {typeof(copy)} and not a table`
	end

	const place, problem = Serialize.FindUnstorable(copy)

	if place then
		return nil, `'{place}' holds {problem}, which cannot be stored`
	end

	const isValid, reason = self.Shelf:Check(copy)

	if not isValid then
		return nil, reason or "Validate refused it"
	end

	return copy, ""
end

--[[
	Measures what was written, and warns once when a key gets close to its limit.

	@param self any -- The key
	@param written any -- What is stored
]]
const function weigh(self: any, written: any)
	self.Size = #HttpService:JSONEncode(written)

	if self.Size > HEAVY_CHARACTERS and not self.HasWarned then
		self.HasWarned = true
		logger:Warn(
			`'{self.Key}' in '{self.Shelf.Name}' has {self.Size} of the {MOST_CHARACTERS} characters that fit into a key`
		)
	end
end

--[[
	Works out what a key becomes. Storage can run this more than once for one write.

	@param self any -- The key
	@param raw any -- What is stored
	@param isEnding boolean -- Whether the key is given up with it
	@return Result -- What happens
	@return any -- What to store, or nothing
]]
const function compose(self: any, raw: any, isEnding: boolean): (Result, any)
	const result: Result = { Kind = "nothing", Why = "", IsQuiet = false, IsWanted = false, Data = nil, Mail = nil }

	if not self.IsHeld then
		return result, nil
	end

	const stored = Envelope.Peek(raw)

	if not stored or not Session.Owns(stored.Meta, self.Mark, self.Loads, isEnding) then
		result.Kind = "lost"
		result.IsQuiet = stored ~= nil and stored.Meta.Session == nil
		result.Why = if stored then "another server has taken it" else "it holds nothing of this store any more"

		return result, nil
	end

	const data, problem = snapshot(self)

	if data then
		stored.Data = data
		stored.Users = self.Users
		stored.Marks = self.Marks
		stored.Meta.Updated = os.time()

		for index = #stored.Mail.Queue, 1, -1 do
			if self.Done[stored.Mail.Queue[index].Id] then
				table.remove(stored.Mail.Queue, index)
			end
		end

		result.Kind = "saved"
		result.Data = data
		result.Mail = stored.Mail
		result.IsWanted = not isEnding and Session.IsWanted(stored.Meta, self.Mark)
	else
		result.Kind = "refused"
		result.Why = problem

		if not isEnding then
			return result, nil
		end
	end

	if isEnding then
		Session.Release(stored.Meta)
	end

	return result, stored
end

--[[
	Writes a key once, and deals with whatever came of it.

	@param self any -- The key
	@param isEnding boolean -- Whether to give it up
	@param reason Reason -- Why it is given up
	@param job any -- What others wait for who ask for the same save
	@return boolean -- True when the data is stored
	@yields
]]
const function write(self: any, isEnding: boolean, reason: Reason, job: any): boolean
	const shelf = self.Shelf
	local result: Result = { Kind = "nothing", Why = "", IsQuiet = false, IsWanted = false, Data = nil, Mail = nil }

	if isEnding then
		if self.IsEnding then
			return false
		end

		self.IsEnding = true
	end

	self.OnSave:Fire()

	if isEnding then
		self.OnLastSave:Fire(reason)
	end

	const succeeded, written = Queue.RunAsync({
		Store = shelf.Name,
		Key = self.Key,
		IsMock = shelf.IsMock,
		Kind = UPDATE,
		Attempts = shelf.Config.Attempts,
		Work = function(): any
			return (
				shelf.Backing():UpdateAsync(self.Key, function(raw: any): ...any
					if self.Saving == job then
						self.Saving = nil
					end

					local stored: any
					result, stored = compose(self, raw, isEnding)

					if not stored then
						return nil
					end

					return Envelope.Write(stored, shelf.Config.Compress), stored.Users, stored.Marks
				end)
			)
		end,
	})

	if result.Kind == "lost" then
		if not result.IsQuiet then
			logger:Warn(`'{self.Key}' in '{shelf.Name}' could not be saved: {result.Why}`)
		end

		finish(self)
		return false
	end

	if result.Kind == "refused" then
		logger:Warn(`'{self.Key}' in '{shelf.Name}' was not saved, and stays as it was stored before: {result.Why}`)
	end

	if not succeeded then
		self.IsEnding = if isEnding then false else self.IsEnding

		if isEnding then
			self.Leaving = reason
			self.NextSave = os.clock() + shelf.Config.LoadRepeat
		end

		return false
	end

	if result.Kind == "saved" then
		self.LastSaved = result.Data
		weigh(self, written)
		self.OnAfterSave:Fire(self.LastSaved)
		receive(self, result.Mail :: Envelope.Mail)
	end

	if isEnding then
		self.IsSettled = true
		finish(self)
	elseif result.IsWanted then
		self.Leaving = "External"
		self.NextSave = 0
	end

	return result.Kind == "saved"
end

--[[
	Saves a key. Everyone who asks before the data was read shares one write.

	@param self any -- The key
	@param isEnding boolean -- Whether to give it up
	@param reason Reason -- Why it is given up
	@return boolean -- True when the data is stored
	@yields
]]
const function persist(self: any, isEnding: boolean, reason: Reason): boolean
	if not self.IsHeld then
		return false
	elseif not isEnding and self.Saving then
		return self.Saving:Wait() == true
	end

	const job = Signal.new()
	local isFinished = false
	local isStored = false

	if not isEnding then
		self.Saving = job
	end

	task.spawn(function()
		isStored = write(self, isEnding, reason, job)
		isFinished = true

		if self.Saving == job then
			self.Saving = nil
		end

		job:Fire(isStored)
	end)

	return if isFinished then isStored else job:Wait() == true
end

--[[
	Gives keys up, and waits until each of them is free.

	@param keys { any } -- The keys
	@param seconds number -- How long to wait at most
	@param reason Reason -- Why they are given up
	@return number -- How many are still held
	@yields
]]
const function settle(keys: { any }, seconds: number, reason: Reason): number
	const deadline = os.clock() + seconds

	for _, self in keys do
		task.spawn(persist, self, true, reason)
	end

	while true do
		local left = 0

		for _, self in keys do
			left += if self.IsHeld then 1 else 0
		end

		if left == 0 or os.clock() >= deadline then
			return left
		end

		task.wait()
	end
end

--[[
	Starts saving keys by themselves, and giving them up when the server closes. It does
	so with the first key that is held.
]]
const function watch()
	if isWatching then
		return
	end

	isWatching = true

	RunService.Heartbeat:Connect(function()
		const now = os.clock()

		for _, self in table.clone(open) do
			if self.IsHeld and now >= self.NextSave then
				const reason = self.Leaving
				self.NextSave = now + (if reason then self.Shelf.Config.LoadRepeat else self.Shelf.Config.AutoSave)
				task.spawn(persist, self, reason ~= nil, reason or "Manual")
			end
		end
	end)

	game:BindToClose(function()
		isClosing = true
		Queue.Tighten(CLOSING_ATTEMPTS)
		const left = settle(table.clone(open), CLOSING_SECONDS, "Shutdown")

		if left > 0 then
			logger:Error(`the server closes while {left} key(s) could not be saved`)
		end
	end)
end

--[[
	Refuses a method that a key which was only read does not have, or the other way round.

	@param self any -- The key
	@param isForHeld boolean -- Whether the method is for a held key
	@param name string -- The method
	@param hint string -- What to use instead
]]
const function expectKind(self: any, isForHeld: boolean, name: string, hint: string)
	if (self.Mark ~= nil) ~= isForHeld then
		error(`Keep:{name} is for a key that {if isForHeld then "is held" else "was only read"}; {hint}`, 3)
	end
end

-- | Public | --
-- [ Keep ] --
--[[
	Reports whether this server still holds the key.

	@return boolean -- True until the next wait at least
]]
function keep.IsActive(self: any): boolean
	return self.IsHeld
end

--[[
	Fills in what the template has and the data does not. What is there stays.
]]
function keep.Reconcile(self: any)
	const function fill(target: { [any]: any }, source: { [any]: any })
		for key, value in source do
			if target[key] == nil then
				target[key] = Delta.Copy(value)
			elseif type(target[key]) == "table" and type(value) == "table" then
				fill(target[key], value)
			end
		end
	end

	fill(self.Data, self.Shelf.Template)
end

--[[
	Saves the key now.

	@return boolean -- True when the data is stored
	@yields
	@error Only read -- Raised for a key that is not held
]]
function keep.SaveAsync(self: any): boolean
	expectKind(self, true, "SaveAsync", "SetAsync writes this one")
	self.NextSave = os.clock() + self.Shelf.Config.AutoSave

	return persist(self, false, "Manual")
end

--[[
	Saves the key a last time and gives it up. When storage fails the key stays held, and
	is given up as soon as storage works again.

	@return boolean -- True when the data is stored
	@yields
	@error Only read -- Raised for a key that is not held
]]
function keep.EndSessionAsync(self: any): boolean
	expectKind(self, true, "EndSessionAsync", "there is nothing to give up")

	return persist(self, true, "Manual")
end

--[[
	Writes a key back that was only read, and ends whatever session holds it.

	@return boolean -- True when the data is stored
	@yields
	@error Held -- Raised for a key that is held
]]
function keep.SetAsync(self: any): boolean
	expectKind(self, false, "SetAsync", "SaveAsync writes this one")

	const shelf = self.Shelf
	local problem = ""
	local saved: any = nil

	const succeeded, written = Queue.RunAsync({
		Store = shelf.Name,
		Key = self.Key,
		IsMock = shelf.IsMock,
		Kind = UPDATE,
		Attempts = shelf.Config.Attempts,
		Work = function(): any
			return (
				shelf.Backing():UpdateAsync(self.Key, function(raw: any): ...any
					const known, kind = Envelope.Peek(raw)
					saved, problem = snapshot(self)

					if kind == "foreign" then
						problem = "it holds something this store did not write"
					end

					if not saved or kind == "foreign" then
						return nil
					end

					const stored = known or Envelope.Blank({}, os.time())
					stored.Data = saved
					stored.Users = self.Users
					stored.Marks = self.Marks
					stored.Meta.Updated = os.time()
					Session.Release(stored.Meta)

					return Envelope.Write(stored, shelf.Config.Compress), stored.Users, stored.Marks
				end)
			)
		end,
	})

	if not succeeded or written == nil then
		if problem ~= "" then
			logger:Warn(`'{self.Key}' in '{shelf.Name}' was not written: {problem}`)
		end

		return false
	end

	self.LastSaved = saved

	return true
end

--[[
	Ties the key to a user, so that a request to erase them finds it.

	@param userId number -- The user
	@error Not a user -- Raised for anything that is no whole number
]]
function keep.AddUserId(self: any, userId: number)
	assert(type(userId) == "number" and userId % 1 == 0, "Keep:AddUserId expects a user id")

	if not table.find(self.Users, userId) then
		table.insert(self.Users, userId)
	end
end

--[[
	Unties the key from a user.

	@param userId number -- The user
]]
function keep.RemoveUserId(self: any, userId: number)
	const at = table.find(self.Users, userId)

	if at then
		table.remove(self.Users, at)
	end
end

--[[
	Sets what deals with the mail of the key, now and after each save. A letter comes
	again until it is done, also in a later session.

	@param handler (body: { [string]: any }, done: () -> ()) -> () -- Receives a letter, and calls done once it is dealt with
	@error Missing handler -- Raised without a function
]]
function keep.MessageHandler(self: any, handler: (body: { [string]: any }, done: () -> ()) -> ())
	assert(type(handler) == "function", "Keep:MessageHandler expects a function")
	self.Handler = handler
	deliver(self)
end

-- [ Module ] --
--[[
	Makes the handle of a key.

	@param shelf any -- The store
	@param key string -- The key
	@param held Envelope.Held -- What is stored
	@param mark Session.Mark? -- The session that holds it, or nothing for one that was only read
	@return any -- The handle
]]
function Keep.new(shelf: any, key: string, held: Envelope.Held, mark: Session.Mark?): any
	return setmetatable({
		Data = held.Data,
		LastSaved = Delta.Copy(held.Data),
		Key = key,
		Users = held.Users,
		Marks = held.Marks,
		Created = held.Meta.Created,
		Updated = held.Meta.Updated,
		Loads = held.Meta.Loads,
		Holder = held.Meta.Session,
		Fresh = false,
		Size = 0,

		OnSave = Signal.new(),
		OnLastSave = Signal.new(),
		OnAfterSave = Signal.new(),
		OnSessionEnd = Signal.new(),

		Shelf = shelf,
		Mark = mark,
		Mail = held.Mail,
		Done = {},
		InHand = {},
		Handler = nil,
		StopListening = function() end,
		Saving = nil,
		Leaving = nil,
		NextSave = 0,
		IsHeld = mark ~= nil,
		IsEnding = false,
		IsSettled = false,
		HasWarned = false,
	}, keep)
end

--[[
	Returns what this server holds of a key.

	@param shelf any -- The store
	@param key string -- The key
	@return any -- The handle, or nothing
]]
function Keep.Find(shelf: any, key: string): any
	for _, self in open do
		if self.Shelf.Name == shelf.Name and self.Shelf.IsMock == shelf.IsMock and self.Key == key then
			return self
		end
	end

	return nil
end

--[[
	Ends what this server holds of a key, without saving it.

	@param shelf any -- The store
	@param key string -- The key
]]
function Keep.Displace(shelf: any, key: string)
	const held = Keep.Find(shelf, key)

	if held then
		finish(held)
	end
end

--[[
	Starts to look after a held key: it is saved by itself, and other servers can ask for it.

	@param self any -- The key
	@param isSavedSoon boolean -- Whether it has changes that are not stored yet
]]
function Keep.Hold(self: any, isSavedSoon: boolean)
	const config = self.Shelf.Config
	const wait = if isSavedSoon then 0 else config.AutoSave * (0.5 + math.random() * 0.5)
	self.NextSave = os.clock() + wait
	table.insert(open, self)
	watch()

	if config.Messaging and not self.Shelf.IsMock then
		self.StopListening = Bell.Listen(self.Mark.Id, function(word: any)
			persist(self, word == "release", "External")
		end)
	end
end

--[[
	Gives up every key of a store.

	@param shelf any -- The store
	@param seconds number? -- How long to wait at most
	@return number -- How many are still held
	@yields
]]
function Keep.CloseAsync(shelf: any, seconds: number?): number
	const keys: { any } = {}

	for _, self in open do
		if self.Shelf == shelf then
			table.insert(keys, self)
		end
	end

	return settle(keys, seconds or CLOSING_SECONDS, "Manual")
end

--[[
	Reports whether the server is closing.

	@return boolean -- True once it takes no new keys
]]
function Keep.IsClosing(): boolean
	return isClosing
end

-- // INITIALIZATION // --
return table.freeze(Keep)
