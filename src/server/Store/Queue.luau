--[[
	Queue (internal to Twill.Store) - calls to storage, one after the other for each key, tried again when they fail.

	A call runs in a thread of its own. When the thread that asked is stopped, the call
	still ends, and the key is free for the next one.
]]

-- // VARIABLES // --
-- | Services | --
const DataStoreService = game:GetService("DataStoreService")
const RunService = game:GetService("RunService")

-- | Modules | --
const Shared: any = require("../Link")

const Log = Shared.Log
const Signal = Shared.Signal

-- | Configuration | --
const FIRST_WAIT = 1
const LONGEST_WAIT = 30
const BUDGET_SECONDS = 10
const BUDGET_POLL = 0.5
const TROUBLE_COUNT = 5
const TROUBLE_SECONDS = 120
const PROBE_STORE = "__TwillStoreProbe"
const PROBE_SECONDS = 10
const REFUSALS = table.freeze({
	["403"] = "NoAccess",
	["must publish"] = "NoAccess",
	["ConnectFail"] = "NoInternet",
}) :: { [string]: Reach }

-- | Types | --
export type Reach = "NotReady" | "NoInternet" | "NoAccess" | "Access"

export type Call = {
	Store: string,
	Key: string,
	IsMock: boolean,
	Kind: Enum.DataStoreRequestType,
	Attempts: number,
	Work: () -> any,
}

-- | State Management | --
const Queue = {}

const logger = Log.new("Twill.Store")
const lines: { [string]: { thread } } = {}
const troubles: { number } = {}
const probed = Signal.new()

local reach: Reach = "NotReady"
local isProbing = false
local isStrained = false
local mostAttempts = math.huge

Queue.OnTrouble = Signal.new()
Queue.OnStrained = Signal.new()

-- // FUNCTIONS // --
-- | Private | --
--[[
	Waits until storage has room for a call, but not forever, because storage may take
	it anyway.

	@param kind Enum.DataStoreRequestType -- What the call does
	@yields
]]
const function awaitBudget(kind: Enum.DataStoreRequestType)
	const deadline = os.clock() + BUDGET_SECONDS

	while DataStoreService:GetRequestBudgetForRequestType(kind) <= 0 and os.clock() < deadline do
		task.wait(BUDGET_POLL)
	end
end

--[[
	Ends the strain once nothing has failed for a while, and looks again later otherwise.
]]
local function relax()
	const left = (troubles[#troubles] or 0) + TROUBLE_SECONDS - os.clock()

	if left > 0 then
		task.delay(left + 0.1, relax)
	else
		isStrained = false
		Queue.OnStrained:Fire(false)
	end
end

--[[
	Remembers a call that failed, and says so when many do.

	@param call Call -- The call
	@param problem string -- Why it failed
]]
const function noteTrouble(call: Call, problem: string)
	const now = os.clock()
	table.insert(troubles, now)

	while now - troubles[1] > TROUBLE_SECONDS or #troubles > TROUBLE_COUNT do
		table.remove(troubles, 1)
	end

	Queue.OnTrouble:Fire(problem, call.Store, call.Key)

	if not isStrained and #troubles >= TROUBLE_COUNT then
		isStrained = true
		logger:Warn(`storage fails again and again, the last time with: {problem}`)
		Queue.OnStrained:Fire(true)
		relax()
	end
end

--[[
	Makes a call when its key is free, and tries again when it fails.

	@param call Call -- The call
	@return boolean -- False when every try failed
	@return any -- What the call returned
	@yields
]]
const function carryOut(call: Call): (boolean, any)
	const name = `{if call.IsMock then "mock" else "real"}/{call.Store}/{call.Key}`
	const line = lines[name]

	if line then
		table.insert(line, coroutine.running())
		coroutine.yield()
	else
		lines[name] = {}
	end

	local pause = FIRST_WAIT
	local attempt = 0
	local succeeded = false
	local result: any = nil

	repeat
		if attempt > 0 then
			task.wait(pause * (0.75 + math.random() * 0.75))
			pause = math.min(pause * 2, LONGEST_WAIT)
		end

		if not call.IsMock then
			awaitBudget(call.Kind)
		end

		attempt += 1
		succeeded, result = pcall(call.Work)

		if not succeeded then
			noteTrouble(call, tostring(result))
		end
	until succeeded or attempt >= math.min(call.Attempts, mostAttempts)

	const following = table.remove(lines[name], 1)

	if following then
		task.spawn(following)
	else
		lines[name] = nil
	end

	return succeeded, if succeeded then result else nil
end

--[[
	Finds out whether storage can be written from here. Only Studio can say no.
	@yields
]]
const function probe()
	local answer: Reach = "Access"

	if RunService:IsStudio() then
		const succeeded, problem = pcall(function()
			DataStoreService:GetDataStore(PROBE_STORE):SetAsync(PROBE_STORE, os.time())
		end)

		if not succeeded then
			for fragment, meaning in REFUSALS do
				if string.find(tostring(problem), fragment, 1, true) then
					answer = meaning
				end
			end
		end
	end

	reach = answer

	if reach ~= "Access" then
		logger:Warn(`storage cannot be written from here ({reach}), so nothing is saved`)
	end

	probed:Fire()
end

-- | Public | --
--[[
	Makes a call to storage and waits for it.

	@param call Call -- The call
	@return boolean -- False when every try failed
	@return any -- What the call returned
	@yields
]]
function Queue.RunAsync(call: Call): (boolean, any)
	const finished = Signal.new()
	local isFinished = false
	local succeeded = false
	local result: any = nil

	task.spawn(function()
		succeeded, result = carryOut(call)
		isFinished = true
		finished:Fire()
	end)

	if not isFinished then
		finished:Wait()
	end

	return succeeded, result
end

--[[
	Lowers how often every call is tried, for a server that is about to close.

	@param attempts number -- How often
]]
function Queue.Tighten(attempts: number)
	mostAttempts = math.min(mostAttempts, attempts)
end

--[[
	Returns whether storage can be reached, and starts to find out.

	@return Reach -- NotReady until it is known
]]
function Queue.Reach(): Reach
	if not isProbing then
		isProbing = true
		task.spawn(probe)
	end

	return reach
end

--[[
	Waits until it is known whether storage can be reached.

	@return Reach -- NotReady when storage never said
	@yields
]]
function Queue.WaitForReach(): Reach
	if Queue.Reach() == "NotReady" then
		probed:Wait(PROBE_SECONDS)
	end

	return reach
end

--[[
	Reports whether storage fails again and again.

	@return boolean -- True until two minutes after the last failure
]]
function Queue.IsStrained(): boolean
	return isStrained
end

-- // INITIALIZATION // --
return table.freeze(Queue)
