--[[
	Mock (internal to Twill.Store) - storage that is only in memory, and as strict as the real one.

	It refuses what storage refuses, waits a frame for each call, and can be told to
	fail before or after it has written, or to run a transform twice.
]]

-- // VARIABLES // --
-- | Services | --
const HttpService = game:GetService("HttpService")

-- | Modules | --
const Prompt = require("./Prompt")
const Shared: any = require("../Link")

const Delta = Shared["Replication/Delta"]
const Serialize = Shared.Serialize

-- | Configuration | --
const MOST_CHARACTERS = 4194304

-- | Types | --
type Entry = {
	Value: any,
	Users: { number },
	Marks: { [string]: any },
	Created: number,
	Updated: number,
	Version: number,
}

-- | State Management | --
const Mock = {}

const store = {}
store.__index = store

const kept: { [string]: { [string]: Entry } } = {}
const faults = { Before = 0, After = 0, Twice = 0 }

-- // FUNCTIONS // --
-- | Private | --
--[[
	Makes what storage says about a key beside its value.

	@param entry Entry -- The key
	@return any -- The facts
]]
const function factsOf(entry: Entry): any
	return {
		Version = tostring(entry.Version),
		CreatedTime = entry.Created,
		UpdatedTime = entry.Updated,
		GetUserIds = function(): { number }
			return table.clone(entry.Users)
		end,
		GetMetadata = function(): { [string]: any }
			return Delta.Copy(entry.Marks)
		end,
	}
end

--[[
	Fails when it was told to.

	@param point string -- Before or after the write
]]
const function trip(point: string)
	if (faults :: any)[point] > 0 then
		(faults :: any)[point] -= 1
		error(`deliberate, storage failed {string.lower(point)} the write`, 0)
	end
end

--[[
	Runs a transform, and refuses one that waits.

	@param transform (...any) -> ...any -- The transform
	@param entry Entry? -- What the key holds
	@return ...any -- What it returned
]]
const function transformed(transform: (...any) -> ...any, entry: Entry?): ...any
	const results: any = table.pack(
		Prompt.Call(transform, if entry then Delta.Copy(entry.Value) else nil, if entry then factsOf(entry) else nil)
	)

	if not results[1] then
		error(results[2], 0)
	end

	return table.unpack(results, 2, results.n)
end

-- | Public | --
-- [ Store ] --
--[[
	Changes a key with a transform.

	@param key string -- The key
	@param transform (...any) -> ...any -- Receives the value, and returns the next with its users and marks
	@return any -- What is stored now, or nothing when the transform returned nothing
	@return any -- The facts
	@yields
]]
function store.UpdateAsync(self: any, key: string, transform: (...any) -> ...any): (any, any)
	task.wait()
	trip("Before")

	const held = kept[self.Name] or {}
	kept[self.Name] = held
	const entry: Entry? = held[key]

	if faults.Twice > 0 then
		faults.Twice -= 1
		transformed(transform, entry)
	end

	const value, users, marks = transformed(transform, entry)

	if value == nil then
		return nil, nil
	end

	const place, problem = Serialize.FindUnstorable(value)

	if place then
		error(`'{place}' holds {problem}, which cannot be stored`, 0)
	end

	const encoded = HttpService:JSONEncode(value)

	if #encoded > MOST_CHARACTERS then
		error(`{#encoded} characters do not fit into a key`, 0)
	end

	const now = os.time()
	const written: Entry = {
		Value = HttpService:JSONDecode(encoded),
		Users = table.clone(users or (if entry then entry.Users else {})),
		Marks = Delta.Copy(marks or (if entry then entry.Marks else {})),
		Created = if entry then entry.Created else now,
		Updated = now,
		Version = if entry then entry.Version + 1 else 1,
	}
	held[key] = written
	task.wait()
	trip("After")

	return Delta.Copy(written.Value), factsOf(written)
end

--[[
	Reads a key.

	@param key string -- The key
	@return any -- A copy of the value, or nothing
	@return any -- The facts
	@yields
]]
function store.GetAsync(self: any, key: string): (any, any)
	task.wait()
	trip("Before")

	const entry = (kept[self.Name] or {})[key]

	if not entry then
		return nil, nil
	end

	return Delta.Copy(entry.Value), factsOf(entry)
end

--[[
	Removes a key.

	@param key string -- The key
	@return any -- What it held, or nothing
	@return any -- The facts
	@yields
]]
function store.RemoveAsync(self: any, key: string): (any, any)
	const value, facts = store.GetAsync(self, key)

	if value ~= nil then
		kept[self.Name][key] = nil :: any
	end

	return value, facts
end

-- [ Module ] --
--[[
	Opens a store. Two of one name share their keys.

	@param name string -- Its name
	@return any -- The store
]]
function Mock.new(name: string): any
	return setmetatable({ Name = name }, store)
end

--[[
	Makes the next calls fail.

	@param count number -- How many
	@param isAfter boolean? -- Whether they write first, and then say that they failed
]]
function Mock.Fail(count: number, isAfter: boolean?)
	if isAfter then
		faults.After += count
	else
		faults.Before += count
	end
end

--[[
	Makes the next writes run their transform twice, as storage does when two servers
	write at once.

	@param count number -- How many
]]
function Mock.Rerun(count: number)
	faults.Twice += count
end

--[[
	Ends every fault.
]]
function Mock.Steady()
	faults.Before = 0
	faults.After = 0
	faults.Twice = 0
end

-- // INITIALIZATION // --
return table.freeze(Mock)
