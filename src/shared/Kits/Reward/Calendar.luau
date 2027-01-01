--[[
	Calendar - the days and streaks of Reward, over plain numbers, the same on both sides.

	A day has a number, and begins at the reset hour in UTC.
]]

-- // VARIABLES // --
-- | Configuration | --
const DAY_SECONDS = 86400
const HOUR_SECONDS = 3600
const LONGEST_NAME = 64
const LARGEST = 2 ^ 53

-- | Types | --
export type Rule = {
	Length: number,
	Miss: "Keep" | "Reset",
	Grace: number,
}

export type State = {
	Last: number,
	Streak: number,
	Total: number,
}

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

export type Claim = {
	Day: number,
	Streak: number,
	Total: number,
	Broke: boolean,
}

-- | State Management | --
const Calendar = {}

-- // FUNCTIONS // --
-- | Private | --
--[[
	Tells whether a value is a whole number in a range.

	@param value any -- The value
	@param least number -- The lowest
	@return boolean -- Whether it is
]]
const function isWhole(value: any, least: number): boolean
	return type(value) == "number" and value % 1 == 0 and value >= least and value <= LARGEST
end

--[[
	Tells whether a streak goes on with a claim today.

	@param rule Rule -- The track
	@param state State -- What was claimed
	@param today number -- The day
	@return boolean -- False when more days were missed than the grace allows
]]
const function goesOn(rule: Rule, state: State, today: number): boolean
	return today - state.Last <= 1 + rule.Grace
end

--[[
	Returns the place in a track.

	@param rule Rule -- The track
	@param streak number -- The streak
	@param total number -- All claims
	@return number -- The place, from 1
]]
const function placeOf(rule: Rule, streak: number, total: number): number
	return ((if rule.Miss == "Reset" then streak else total) - 1) % rule.Length + 1
end

-- | Public | --
--[[
	Returns the number of the day.

	@param now number -- The time, in seconds
	@param resetHour number -- The hour a day begins at
	@return number -- The day
]]
function Calendar.Today(now: number, resetHour: number): number
	return (now - resetHour * HOUR_SECONDS) // DAY_SECONDS
end

--[[
	Returns when a day begins.

	@param day number -- The day
	@param resetHour number -- The hour a day begins at
	@return number -- The time, in seconds
]]
function Calendar.Start(day: number, resetHour: number): number
	return day * DAY_SECONDS + resetHour * HOUR_SECONDS
end

--[[
	Tells whether what is saved of a track can be read.

	@param state any -- What is saved
	@return boolean -- True for nothing, and for a sound state
]]
function Calendar.IsSound(state: any): boolean
	return state == nil
		or (
			type(state) == "table"
			and isWhole(state.Last, -LARGEST)
			and isWhole(state.Streak, 1)
			and isWhole(state.Total, state.Streak)
		)
end

--[[
	Tells how a track stands.

	@param rule Rule -- The track
	@param state State? -- What was claimed
	@param now number -- The time, in seconds
	@param resetHour number -- The hour a day begins at
	@return Status -- What a claim would give, and when the next one opens and the streak breaks
]]
function Calendar.Status(rule: Rule, state: State?, now: number, resetHour: number): Status
	const today = Calendar.Today(now, resetHour)

	if not state then
		return {
			Claimable = true,
			Day = 1,
			Streak = 0,
			Total = 0,
			NextAt = Calendar.Start(today, resetHour),
			BreaksAt = nil,
		}
	end

	const isOpen = today > state.Last
	const isUnbroken = not isOpen or goesOn(rule, state, today)

	return {
		Claimable = isOpen,
		Day = placeOf(rule, if isUnbroken then state.Streak + 1 else 1, state.Total + 1),
		Streak = if isUnbroken then state.Streak else 0,
		Total = state.Total,
		NextAt = Calendar.Start(state.Last + 1, resetHour),
		BreaksAt = Calendar.Start(state.Last + 2 + rule.Grace, resetHour),
	}
end

--[[
	Works out what a claim gives.

	@param rule Rule -- The track
	@param state State? -- What was claimed
	@param today number -- The day
	@return Claim? -- The claim, or nothing when today is claimed
]]
function Calendar.Claim(rule: Rule, state: State?, today: number): Claim?
	if state and today <= state.Last then
		return nil
	end

	const isBroken = state ~= nil and not goesOn(rule, state, today)
	const streak = if state and not isBroken then state.Streak + 1 else 1
	const total = if state then state.Total + 1 else 1

	return { Day = placeOf(rule, streak, total), Streak = streak, Total = total, Broke = isBroken }
end

--[[
	Tells how many days a broken streak missed.

	@param rule Rule -- The track
	@param state State? -- What was claimed
	@param today number -- The day
	@return number? -- The days, or nothing when no streak is broken
]]
function Calendar.Missed(rule: Rule, state: State?, today: number): number?
	if not state or today <= state.Last or goesOn(rule, state, today) then
		return nil
	end

	return today - state.Last - 1
end

--[[
	Checks everything that is saved.

	@param saved any -- What Reward keeps
	@return boolean -- Whether it is sound
	@return string? -- What is wrong, in a sentence
]]
function Calendar.Check(saved: any): (boolean, string?)
	if saved == nil then
		return true, nil
	elseif type(saved) ~= "table" then
		return false, `the rewards are a {type(saved)} and not a table`
	elseif saved.Seen ~= nil and not isWhole(saved.Seen, 0) then
		return false, "Seen of the rewards is no time"
	elseif saved.Tracks ~= nil and type(saved.Tracks) ~= "table" then
		return false, "Tracks of the rewards is not a table"
	end

	for name, state in saved.Tracks or {} do
		if type(name) ~= "string" or name == "" or #name > LONGEST_NAME or not Calendar.IsSound(state) then
			return false, `the track '{tostring(name)}' of the rewards is damaged`
		end
	end

	return true, nil
end

-- // INITIALIZATION // --
return table.freeze(Calendar)
