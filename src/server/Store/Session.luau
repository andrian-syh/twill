--[[
	Session (internal to Twill.Store) - who may write a key, decided from what is stored in it.

	A key names its holder, and counts how often it was taken. A server may write only
	while both are as they were when it took the key.
]]

-- // VARIABLES // --
-- | Types | --
--[[
	A server that holds a key.

	@field Place -- Its place id
	@field Job -- Its job id
	@field Id -- The id of this one session
]]
export type Mark = {
	Place: number,
	Job: string,
	Id: string,
}

export type Meta = {
	Created: number,
	Loads: number,
	Updated: number,
	Session: Mark?,
	Claim: Mark?,
}

export type Intent = "wait" | "claim" | "steal" | "force"
export type Outcome = "ours" | "taken" | "claimed" | "waiting"

-- | State Management | --
const Session = {}

-- // FUNCTIONS // --
-- | Private | --
--[[
	Reports whether two marks come from one server.

	@param first Mark? -- One
	@param second Mark -- The other
	@return boolean -- False also when there is no first one
]]
const function isSameServer(first: Mark?, second: Mark): boolean
	return first ~= nil and first.Place == second.Place and first.Job == second.Job
end

-- | Public | --
--[[
	Tries to take a key, and writes down what came of it.

	@param meta Meta -- What is stored about the key; it is changed
	@param mark Mark -- Who wants it
	@param now number -- The time
	@param intent Intent -- To ask for it, wait for it, take it after waiting, or take it now
	@param assumeDead number -- How long a holder may be silent before it counts as gone
	@return Outcome -- Whether it is ours, and whether anything has to be stored
]]
function Session.Take(meta: Meta, mark: Mark, now: number, intent: Intent, assumeDead: number): Outcome
	const holder = meta.Session
	const isOurs = isSameServer(holder, mark)
	const isSilent = meta.Updated > 0 and now - meta.Updated > assumeDead

	if
		holder == nil
		or isOurs
		or isSilent
		or intent == "force"
		or (intent == "steal" and isSameServer(meta.Claim, mark))
	then
		meta.Session = mark
		meta.Claim = nil
		meta.Loads += 1
		meta.Updated = now

		return if isOurs then "ours" else "taken"
	end

	if intent == "claim" then
		meta.Claim = mark

		return "claimed"
	end

	return "waiting"
end

--[[
	Reports whether a server may still write a key. A last write may be made again
	after it was given up, because storage can report a failure for a write that landed.

	@param meta Meta -- What is stored about the key
	@param mark Mark -- Who wants to write
	@param loads number -- The count when they took it
	@param isEnding boolean -- Whether it is their last write
	@return boolean -- False once somebody else took it
]]
function Session.Owns(meta: Meta, mark: Mark, loads: number, isEnding: boolean): boolean
	const isHeld = if meta.Session == nil then isEnding else isSameServer(meta.Session, mark)

	return isHeld and meta.Loads == loads
end

--[[
	Gives a key up.

	@param meta Meta -- What is stored about the key; it is changed
]]
function Session.Release(meta: Meta)
	meta.Session = nil
	meta.Claim = nil
end

--[[
	Tells whether another server waits for a key.

	@param meta Meta -- What is stored about the key
	@param mark Mark -- Who holds it
	@return boolean -- Whether one does
]]
function Session.IsWanted(meta: Meta, mark: Mark): boolean
	return meta.Claim ~= nil and not isSameServer(meta.Claim, mark)
end

-- // INITIALIZATION // --
return table.freeze(Session)
