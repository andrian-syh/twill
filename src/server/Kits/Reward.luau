--[[
	Reward (Twill.Kits.Reward on the server) - daily rewards, streaks, and pay for time away.

		Reward.Configure({
			Tracks = { Daily = { Rewards = { 100, 200, 400 } } },
			Grant = function(player, claim)
				return Wallet.Add(player, "Coins", claim.Reward, "Daily")
			end,
		})

		const isClaimed, reason, claim = Reward.Claim(player, "Daily")

	- Begins every day at one hour in UTC, the same on all servers.
	- Gives a reward and uses up its day in one change, or does neither.
	- Goes through the rewards of a track by streak, or by the number of claims.
	- Mends a streak that broke, at a price that the game takes.
	- Pays once in a visit for the time since the last one, up to a limit.
	- Checks what is saved for the Validate of Data.

	The functions of the game run inside a transaction, so they have to return at once. They
	answer true, or false and why not. To combine a claim with something else in one
	Data.Transact, raise when it answers false, so that all of it is taken back.
]]

-- // VARIABLES // --
-- | Modules | --
const Common = require("./Common")
const Data = require("../Data")
const Link = require("../Link")
const Prompt = require("../Store/Prompt")
const Replication = require("../Replication")

const Shared: any = Link
const Calendar = Shared["Kits/Reward/Calendar"]
const Fields = Shared["Kits/Fields"]
const Loop = Shared.Loop
const Scope = Shared.Scope
const Signal = Shared.Signal

-- | Configuration | --
const FIELD = Fields.Reward
const SEEN_SECONDS = 60
const OPTIONS = table.freeze({
	ResetHour = true,
	Tracks = true,
	Grant = true,
	Mend = true,
	Offline = true,
	Clock = true,
}) :: any

-- | Types | --
--[[
	How a track stands.

	@field Claimable -- Whether there is a claim today
	@field Day -- The place in Rewards that the next claim gives
	@field Streak -- Days in a row up to now
	@field Total -- Claims so far
	@field NextAt -- When the next claim opens, in seconds like os.time
	@field BreaksAt -- When the streak breaks without a claim, or nothing without a streak
]]
export type Status = {
	Claimable: boolean,
	Day: number,
	Streak: number,
	Total: number,
	NextAt: number,
	BreaksAt: number?,
}

--[[
	One row of rewards.

	@field Rewards -- What each day gives, in order. After the last one it begins again
	@field Miss -- "Keep" goes on with the next reward after a missed day, and "Reset" begins at the first. "Keep" when left out
	@field Grace -- How many missed days do not break the streak, 0 when left out
]]
export type Track = {
	Rewards: { any },
	Miss: ("Keep" | "Reset")?,
	Grace: number?,
}

--[[
	What a player claims.

	@field Track -- The track
	@field Day -- The place in Rewards
	@field Streak -- Days in a row, this one included
	@field Total -- Claims so far, this one included
	@field Today -- The number of the day
	@field Broke -- Whether a longer streak broke before this claim
	@field Reward -- What Rewards has at this place
]]
export type Claim = {
	Track: string,
	Day: number,
	Streak: number,
	Total: number,
	Today: number,
	Broke: boolean,
	Reward: any,
}

--[[
	What a mend repairs.

	@field Track -- The track
	@field Missed -- How many days were missed
	@field Streak -- The streak that goes on
]]
export type Mend = {
	Track: string,
	Missed: number,
	Streak: number,
}

--[[
	The time a player was away.

	@field Seconds -- What is paid for, up to Cap
	@field Raw -- How long it was
	@field From -- When they were seen last
	@field To -- Now
]]
export type Away = {
	Seconds: number,
	Raw: number,
	From: number,
	To: number,
}

--[[
	What the kit gives, and when.

	@field ResetHour -- The hour in UTC at which a day begins, 0 when left out
	@field Tracks -- The tracks, by name
	@field Grant -- Gives the reward of a claim. It answers true, or false and why not, and must not wait
	@field Mend -- Takes the price of a repaired streak, and answers like Grant
	@field Offline -- Pays for time away: Cap is the longest time in seconds that counts, and Grant gives it
	@field Clock -- Returns the time, os.time when left out. A test can set it
]]
export type Config = {
	ResetHour: number?,
	Tracks: { [string]: Track }?,
	Grant: ((player: Player, claim: Claim) -> (boolean, string?))?,
	Mend: ((player: Player, mend: Mend) -> (boolean, string?))?,
	Offline: {
		Cap: number,
		Grant: (player: Player, away: Away) -> (boolean, string?),
	}?,
	Clock: (() -> number)?,
}

--[[
	What OnChanged tells. The fields fit the action.

	@field Action -- What happened
	@field Track -- The track
	@field Day -- The place in Rewards
	@field Streak -- Days in a row
	@field Total -- Claims so far
	@field Broke -- Whether a longer streak broke before
	@field Missed -- How many days a mend repaired
	@field Seconds -- How much time away was paid
]]
export type Change = {
	Action: "claimed" | "mended" | "collected",
	Track: string?,
	Day: number?,
	Streak: number?,
	Total: number?,
	Broke: boolean?,
	Missed: number?,
	Seconds: number?,
}

type Visit = {
	Seen: number?,
	Collected: "no" | "maybe" | "yes",
}

-- | State Management | --
const Reward = {}
const freeze: any = table.freeze
const visits: { [Player]: Visit } = {}

local held: any = nil

--[[
	The field of player data that holds the streaks, for Replicate and Template of Data.
]]
Reward.Field = FIELD

--[[
	Fires once a claim, a mend, or pay for time away is certain to stay, with the player
	and a Change.
]]
Reward.OnChanged = Signal.new() :: typeof(Link.Signal.new())

-- // FUNCTIONS // --
-- | Private | --
--[[
	Returns the time by the clock of this kit.

	@return number -- The time, in whole seconds
]]
const function now(): number
	return held.Clock() // 1
end

--[[
	Returns what is saved of a track.

	@param data any -- The data
	@param track string -- The track
	@return any -- What is saved, or nothing
	@return boolean -- Whether it can be read
]]
const function stateOf(data: any, track: string): (any, boolean)
	const all = data[FIELD]
	const tracks = if type(all) == "table" then all.Tracks else nil
	const state = if type(tracks) == "table" then tracks[track] else nil
	const isSound = (all == nil or type(all) == "table")
		and (tracks == nil or type(tracks) == "table")
		and Calendar.IsSound(state)

	return if isSound then state else nil, isSound
end

--[[
	Returns the place where this kit saves, and makes it the first time.

	@param data any -- The data
	@return any -- The place
]]
const function openIn(data: any): any
	const all = data[FIELD] or {}
	data[FIELD] = all
	all.Tracks = all.Tracks or {}

	return all
end

--[[
	Runs a function of the game and writes what follows from it, or takes both back.

	@param player Player -- The player
	@param grant any -- The function
	@param about any -- What it is given
	@param write (data: any) -> () -- Writes down that it happened
	@return boolean -- Whether it stays
	@return string? -- Why not, as the game said it, or "not granted"
]]
const function grantAs(player: Player, grant: any, about: any, write: (data: any) -> ()): (boolean, string?)
	const succeeded, isKept, reason = pcall(Data.Transact, player, function(data: any)
		const isGranted, refusal = grant(player, about)

		if isGranted ~= true then
			error(if type(refusal) == "string" then refusal else "not granted", 0)
		end

		write(data)
	end)

	if not succeeded then
		return false, Prompt.Say(isKept)
	end

	return isKept, reason
end

--[[
	Tells about a change once it is certain to stay.

	@param player Player -- The player
	@param change Change -- What changed
]]
const function announce(player: Player, change: Change)
	Data.Defer(player, function()
		Reward.OnChanged:Fire(player, change)
	end)
end

--[[
	Returns the visit of a player, and begins to write down when they were seen last. When
	they were seen before is read first, or this visit would count as time away.

	@param player Player -- The player
	@param data any -- Their data
	@return Visit -- The visit
]]
const function visitOf(player: Player, data: any): Visit
	const known = visits[player]

	if known then
		return known
	end

	const saved = data[FIELD]
	const seen = if type(saved) == "table" then saved.Seen else nil
	const visit: Visit = { Seen = if Common.IsWhole(seen, 0) then seen else nil, Collected = "no" }
	visits[player] = visit

	const function stamp()
		const live: any = Data.Get(player)
		const all = if live then live[FIELD] else nil

		if type(all) == "table" then
			all.Seen = math.max(if Common.IsWhole(all.Seen, 0) then all.Seen else 0, now())
		end
	end

	const bag = Scope.Player(player)
	bag:Add(function()
		visits[player] = nil
	end)
	bag:Add(stamp)
	Loop.Every(SEEN_SECONDS, stamp, bag)

	return visit
end

-- [ Configuring ] --
--[[
	Reads the tracks of a config.

	@param given any -- The tracks
	@return { [string]: any } -- The rules, with their rewards
	@return { [string]: any } -- The same without them, for clients
	@error Bad tracks -- Raised for some that cannot be used
]]
const function readTracks(given: any): ({ [string]: any }, { [string]: any })
	const tracks: { [string]: any } = {}
	const published: { [string]: any } = {}
	assert(type(given) == "table" and next(given) ~= nil, "Tracks of Reward has to name at least one")

	for name, track in given do
		assert(Common.IsName(name), `'{tostring(name)}' cannot name a track; it needs 1 to 64 characters without a dot`)
		assert(type(track) == "table", `the track '{name}' has to be a table`)

		for field in track do
			assert(
				field == "Rewards" or field == "Miss" or field == "Grace",
				`the track '{name}' has no option '{tostring(field)}'`
			)
		end

		local count = 0

		for key in if type(track.Rewards) == "table" then track.Rewards else {} do
			count += if type(key) == "number" then 1 else math.huge
		end

		assert(
			count > 0 and count == #track.Rewards,
			`Rewards of the track '{name}' has to be a list with something in it`
		)
		assert(
			track.Miss == nil or track.Miss == "Keep" or track.Miss == "Reset",
			`Miss of the track '{name}' has to be "Keep" or "Reset"`
		)
		assert(
			track.Grace == nil or Common.IsWhole(track.Grace, 0),
			`Grace of the track '{name}' has to be a whole number of days`
		)
		const rule = { Length = count, Miss = track.Miss or "Keep", Grace = track.Grace or 0 }
		published[name] = rule
		tracks[name] = table.freeze({
			Length = rule.Length,
			Miss = rule.Miss,
			Grace = rule.Grace,
			Rewards = table.freeze(table.clone(track.Rewards)),
		})
	end

	return tracks, published
end

-- | Public | --
--[[
	Names the tracks, and what time away pays. Call it once, after Data.Configure.

	@param config Config -- The tracks with Grant and Mend, Offline, or both
	@error Bad config -- Raised for a config that cannot be used, for a second call, and before Data.Configure
]]
function Reward.Configure(config: Config)
	const given: any = config
	Common.ExpectConfig("Reward", held ~= nil, given, OPTIONS)
	const resetHour = if given.ResetHour == nil then 0 else given.ResetHour
	const offline = given.Offline
	assert(given.Tracks ~= nil or offline ~= nil, "Reward.Configure expects Tracks, Offline, or both")
	assert(Common.IsWhole(resetHour, 0) and resetHour < 24, "ResetHour of Reward has to be a whole number from 0 to 23")
	assert(given.Clock == nil or type(given.Clock) == "function", "Clock of Reward has to be a function")
	assert(given.Mend == nil or type(given.Mend) == "function", "Mend of Reward has to be a function")
	assert(
		(given.Tracks ~= nil) == (type(given.Grant) == "function") and (given.Tracks ~= nil or given.Mend == nil),
		"Reward needs a Grant function for its Tracks, and takes Grant and Mend only with them"
	)
	local tracks, published = {}, {}

	if given.Tracks ~= nil then
		tracks, published = readTracks(given.Tracks)
	end

	if offline ~= nil then
		assert(type(offline) == "table", "Offline of Reward has to be a table")
		assert(Common.IsWhole(offline.Cap, 1), "Cap of Offline has to be a whole number of seconds above zero")
		assert(type(offline.Grant) == "function", "Grant of Offline has to be a function")
	end

	held = table.freeze({
		ResetHour = resetHour,
		Tracks = table.freeze(tracks),
		Grant = given.Grant,
		Mend = given.Mend,
		Offline = if offline then table.freeze({ Cap = offline.Cap, Grant = offline.Grant }) else nil,
		Clock = given.Clock or os.time,
	})
	Replication.Set(Fields.RewardRules, { ResetHour = resetHour, Tracks = published })
end

-- [ Claims ] --
--[[
	Gives a player the reward of today, once.

	@param player Player -- The player
	@param track string -- The track
	@return boolean -- Whether they have it now
	@return string? -- "not loaded", "unknown track", "already claimed", "damaged", "not granted", or what Grant said
	@return Claim? -- What they got
	@error Bad call -- Raised for no player, and before Configure
]]
function Reward.Claim(player: Player, track: string): (boolean, string?, Claim?)
	const data = Common.DataOf(player, held ~= nil, "Reward.Claim")
	const rule = held.Tracks[track]

	if not data then
		return false, "not loaded", nil
	elseif not rule then
		return false, "unknown track", nil
	end

	const state, isSound = stateOf(data, track)
	const today = Calendar.Today(now(), held.ResetHour)
	const planned = if isSound then Calendar.Claim(rule, state, today) else nil

	if not planned then
		return false, if isSound then "already claimed" else "damaged", nil
	end

	const claim: Claim = freeze({
		Track = track,
		Day = planned.Day,
		Streak = planned.Streak,
		Total = planned.Total,
		Today = today,
		Broke = planned.Broke,
		Reward = rule.Rewards[planned.Day],
	})
	const isKept, reason = grantAs(player, held.Grant, claim, function(live: any)
		openIn(live).Tracks[track] = { Last = today, Streak = claim.Streak, Total = claim.Total }
	end)

	if not isKept then
		return false, reason, nil
	end

	announce(player, {
		Action = "claimed",
		Track = track,
		Day = claim.Day,
		Streak = claim.Streak,
		Total = claim.Total,
		Broke = claim.Broke,
	})

	return true, nil, claim
end

--[[
	Mends a broken streak, so that the claim of today goes on with it.

	@param player Player -- The player
	@param track string -- The track
	@return boolean -- Whether it is mended
	@return string? -- "not loaded", "unknown track", "not configured", "nothing to mend", "damaged", "not granted", or what Mend said
	@return Mend? -- What was mended
	@error Bad call -- Raised for no player, and before Configure
]]
function Reward.Mend(player: Player, track: string): (boolean, string?, Mend?)
	const data = Common.DataOf(player, held ~= nil, "Reward.Mend")
	const rule = held.Tracks[track]

	if not data then
		return false, "not loaded", nil
	elseif not rule then
		return false, "unknown track", nil
	elseif not held.Mend then
		return false, "not configured", nil
	end

	const state, isSound = stateOf(data, track)
	const today = Calendar.Today(now(), held.ResetHour)
	const missed = if isSound then Calendar.Missed(rule, state, today) else nil

	if not missed then
		return false, if isSound then "nothing to mend" else "damaged", nil
	end

	const mended: Mend = freeze({ Track = track, Missed = missed, Streak = state.Streak })
	const isKept, reason = grantAs(player, held.Mend, mended, function(live: any)
		openIn(live).Tracks[track].Last = today - 1
	end)

	if not isKept then
		return false, reason, nil
	end

	announce(player, { Action = "mended", Track = track, Missed = missed, Streak = mended.Streak })

	return true, nil, mended
end

--[[
	Pays a player for the time since they were seen last, once in a visit. Call it when
	they join, also when it may refuse, because it starts to write down when they are seen.

	@param player Player -- The player
	@return boolean -- Whether it is settled, also for no time at all
	@return string? -- "not loaded", "not configured", "already collected", "damaged", "not granted", or what Grant said
	@return number? -- The seconds that were paid
	@error Bad call -- Raised for no player, and before Configure
]]
function Reward.Offline(player: Player): (boolean, string?, number?)
	const data = Common.DataOf(player, held ~= nil, "Reward.Offline")
	const offline = held.Offline

	if not data then
		return false, "not loaded", nil
	elseif not offline then
		return false, "not configured", nil
	elseif data[FIELD] ~= nil and type(data[FIELD]) ~= "table" then
		return false, "damaged", nil
	end

	const visit = visitOf(player, data)

	if visit.Collected == "yes" or (visit.Collected == "maybe" and Common.IsInTransaction(player)) then
		return false, "already collected", nil
	end

	const moment = now()
	const from = visit.Seen or moment
	const seconds = math.clamp(moment - from, 0, offline.Cap)
	const away: Away = freeze({ Seconds = seconds, Raw = moment - from, From = from, To = moment })
	const isKept, reason = grantAs(
		player,
		if seconds > 0
			then offline.Grant
			else function(): boolean
				return true
			end,
		away,
		function(live: any)
			const all = openIn(live)
			all.Seen = math.max(if Common.IsWhole(all.Seen, 0) then all.Seen else 0, moment)
		end
	)

	if not isKept then
		return false, reason, nil
	end

	visit.Collected = "maybe"
	Data.Defer(player, function()
		visit.Collected = "yes"
	end)
	announce(player, { Action = "collected", Seconds = seconds })

	return true, nil, seconds
end

-- [ Reads ] --
--[[
	Tells how a track of a player stands.

	@param player Player -- The player
	@param track string -- The track
	@return Status? -- What a claim would give, or nothing without data, for an unknown track, and for a damaged one
	@error Bad call -- Raised for no player, and before Configure
]]
function Reward.Status(player: Player, track: string): Status?
	const data = Common.DataOf(player, held ~= nil, "Reward.Status")
	const rule = held.Tracks[track]

	if not data or not rule then
		return nil
	end

	const state, isSound = stateOf(data, track)

	return if isSound then Calendar.Status(rule, state, now(), held.ResetHour) else nil
end

--[[
	Returns the number of the day.

	@return number -- The day, which goes up by one at each reset
	@error Too early -- Raised before Configure
]]
function Reward.Today(): number
	assert(held, "Reward.Today was called before Configure")

	return Calendar.Today(now(), held.ResetHour)
end

--[[
	Returns when the next day begins.

	@return number -- The time, as os.time gives it
	@error Too early -- Raised before Configure
]]
function Reward.NextReset(): number
	assert(held, "Reward.NextReset was called before Configure")

	return Calendar.Start(Reward.Today() + 1, held.ResetHour)
end

--[[
	Checks what is saved in some data, for the Validate of Data.

	@param data { [string]: any } -- The data
	@return boolean -- Whether it is sound
	@return string? -- What is wrong, in a sentence for the log
]]
function Reward.Check(data: { [string]: any }): (boolean, string?)
	return Calendar.Check(data[FIELD])
end

-- // INITIALIZATION // --
return table.freeze(Reward)
