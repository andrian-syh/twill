--[[
	Stats (internal to Twill.Net) - what this side sent, received, and refused.

	It counts the bytes that Twill makes, and not what the engine puts around them.
]]

-- // VARIABLES // --
-- | Types | --
export type Reason =
	"Budget"
	| "Malformed"
	| "Unknown"
	| "Unserved"
	| "Rank"
	| "Rate"
	| "Schema"
	| "Validate"
	| "Error"
	| "Deadline"
	| "Unreadable"
	| "Unwritable"
	| "Oversize"
	| "Unsent"
	| "Channel"
	| "Busy"

--[[
	Traffic in one direction.

	@field Messages -- Messages, each with the calls of a frame
	@field Calls -- Calls in them
	@field Bytes -- Their size
	@field Instances -- Instances that went along
]]
export type Traffic = {
	Messages: number,
	Calls: number,
	Bytes: number,
	Instances: number,
}

--[[
	Calls in one direction.

	@field Calls -- How many
	@field Bytes -- How large they were together
]]
export type Flow = {
	Calls: number,
	Bytes: number,
}

--[[
	The traffic of one remote.

	@field Sent -- What this side sent
	@field Received -- What it received
	@field Refused -- How many calls it refused, by reason
]]
export type RemoteStats = {
	Sent: Flow,
	Received: Flow,
	Refused: { [string]: number },
}

--[[
	What this side sent and received.

	@field Seconds -- How long it has been counting
	@field Sent -- What it sent
	@field Received -- What it received
	@field Refused -- How many calls it refused, by reason
	@field Remotes -- The same for each remote, by name
]]
export type Snapshot = {
	Seconds: number,
	Sent: Traffic,
	Received: Traffic,
	Refused: { [string]: number },
	Remotes: { [string]: RemoteStats },
}

type Way = "Sent" | "Received"

-- | State Management | --
const Stats = {}

local counts: Snapshot
local since = 0

-- // FUNCTIONS // --
-- | Private | --
--[[
	Returns the counts of one remote.

	@param name string -- The remote
	@return RemoteStats -- Its counts, which can be changed
]]
const function remoteStats(name: string): RemoteStats
	const known = counts.Remotes[name]

	if known then
		return known
	end

	const made: RemoteStats = {
		Sent = { Calls = 0, Bytes = 0 },
		Received = { Calls = 0, Bytes = 0 },
		Refused = {},
	}
	counts.Remotes[name] = made

	return made
end

--[[
	Copies a table and every table in it.

	@param value any -- The table
	@return any -- The copy
]]
local function copy(value: any): any
	if type(value) ~= "table" then
		return value
	end

	const copied = {}

	for key, entry in value do
		copied[key] = copy(entry)
	end

	return copied
end

-- | Public | --
--[[
	Counts a message.

	@param way Way -- Whether it was sent or received
	@param bytes number -- How long it was
	@param instances number -- How many instances it had
]]
function Stats.Message(way: Way, bytes: number, instances: number)
	const traffic: Traffic = (counts :: any)[way]
	traffic.Messages += 1
	traffic.Bytes += bytes
	traffic.Instances += instances
end

--[[
	Counts a call.

	@param way Way -- Whether it was sent or received
	@param name string? -- The remote, when there is such a one
	@param bytes number -- How long it was
]]
function Stats.Call(way: Way, name: string?, bytes: number)
	const traffic: Traffic = (counts :: any)[way]
	traffic.Calls += 1

	if name then
		const flow: Flow = (remoteStats(name) :: any)[way]
		flow.Calls += 1
		flow.Bytes += bytes
	end
end

--[[
	Counts something that was refused.

	@param reason Reason -- Why
	@param name string? -- The remote, when there is such a one
]]
function Stats.Refused(reason: Reason, name: string?)
	counts.Refused[reason] = (counts.Refused[reason] or 0) + 1

	if name then
		const refused = remoteStats(name).Refused
		refused[reason] = (refused[reason] or 0) + 1
	end
end

--[[
	Returns the counts.

	@return Snapshot -- A copy, safe to keep and to change
]]
function Stats.Snapshot(): Snapshot
	counts.Seconds = os.clock() - since

	return copy(counts)
end

--[[
	Starts every count again.
]]
function Stats.Reset()
	since = os.clock()
	counts = {
		Seconds = 0,
		Sent = { Messages = 0, Calls = 0, Bytes = 0, Instances = 0 },
		Received = { Messages = 0, Calls = 0, Bytes = 0, Instances = 0 },
		Refused = {},
		Remotes = {},
	}
end

-- // INITIALIZATION // --
Stats.Reset()

return table.freeze(Stats)
