--[[
	Session - one trade between two sides, and who may do what next.

	It knows nothing of players and clocks. A side is any value, and the time is given.
]]

-- // VARIABLES // --
-- | Types | --
export type Entry = {
	Kind: string,
	Id: string,
	Amount: number,
}

type Side = {
	Entries: { Entry },
	Ready: boolean,
	Confirmed: boolean,
}

-- | State Management | --
const Session = {}

const session = {}
session.__index = session

-- // FUNCTIONS // --
-- | Private | --
--[[
	Takes back what both sides agreed to, because something changed.

	@param self any -- The trade
	@param now number -- The time
	@param isOffer boolean -- Whether an offer changed, so that both have to be ready again
]]
const function unsettle(self: any, now: number, isOffer: boolean)
	for _, side: Side in self.Sides do
		side.Confirmed = false
		side.Ready = side.Ready and not isOffer
	end

	self.Version += if isOffer then 1 else 0
	self.ConfirmAt = now + self.Delay
end

-- | Public | --
--[[
	Returns the other side.

	@param party any -- One side
	@return any -- The other one
]]
function session.Other(self: any, party: any): any
	return if party == self.First then self.Second else self.First
end

--[[
	Replaces an offer.

	@param party any -- Whose
	@param entries { Entry } -- The offer
	@param now number -- The time
	@return string? -- Why not, or nothing when it is replaced
]]
function session.SetOffer(self: any, party: any, entries: { Entry }, now: number): string?
	if self.IsLocked then
		return "completing"
	end

	self.Sides[party].Entries = entries
	unsettle(self, now, true)

	return nil
end

--[[
	Says whether a side likes the offers.

	@param party any -- Which side
	@param isReady boolean -- Whether it does
	@param version number -- The version of the offers that it saw
	@param now number -- The time
	@return string? -- Why that does not count, or nothing when it does
]]
function session.SetReady(self: any, party: any, isReady: boolean, version: number, now: number): string?
	const side: Side = self.Sides[party]

	if self.IsLocked then
		return "completing"
	elseif isReady and version ~= self.Version then
		return "stale offer"
	elseif side.Ready ~= isReady then
		side.Ready = isReady
		unsettle(self, now, false)
	end

	return nil
end

--[[
	Agrees to the offers.

	@param party any -- Which side does
	@param version number -- The version of the offers that it saw
	@param now number -- The time
	@return string? -- Why that does not count, or nothing when it does
]]
function session.Confirm(self: any, party: any, version: number, now: number): string?
	const first: Side, second: Side = self.Sides[self.First], self.Sides[self.Second]

	if self.IsLocked then
		return "completing"
	elseif version ~= self.Version then
		return "stale offer"
	elseif not first.Ready or not second.Ready then
		return "not ready"
	elseif #first.Entries == 0 and #second.Entries == 0 then
		return "bad offer"
	elseif now < self.ConfirmAt then
		return "too soon"
	end

	self.Sides[party].Confirmed = true

	return nil
end

--[[
	Tells whether both sides have agreed.

	@return boolean -- Whether they have
]]
function session.IsAgreed(self: any): boolean
	return self.Sides[self.First].Confirmed and self.Sides[self.Second].Confirmed
end

--[[
	Takes every agreement back, because what is offered is no longer what was shown.

	@param now number -- The time
]]
function session.Renew(self: any, now: number)
	unsettle(self, now, true)
end

--[[
	Closes the trade to every change, because it is being made.
]]
function session.Lock(self: any)
	self.IsLocked = true
end

--[[
	Returns what a side offers.

	@param party any -- Which side
	@return { Entry } -- The offer
]]
function session.Offer(self: any, party: any): { Entry }
	return self.Sides[party].Entries
end

--[[
	Returns a side as it can be shown.

	@param party any -- Which side
	@return Side -- A copy
]]
function session.Show(self: any, party: any): Side
	const side: Side = self.Sides[party]
	const entries: { Entry } = {}

	for index, entry in side.Entries do
		entries[index] = table.clone(entry)
	end

	return { Entries = entries, Ready = side.Ready, Confirmed = side.Confirmed }
end

--[[
	Opens a trade.

	@param id string -- Its id
	@param first any -- One side
	@param second any -- The other one
	@param delay number -- How long nothing may change before a side can agree
	@param now number -- The time
	@return any -- The trade
]]
function Session.new(id: string, first: any, second: any, delay: number, now: number): any
	return setmetatable({
		Id = id,
		First = first,
		Second = second,
		Delay = delay,
		ConfirmAt = now + delay,
		Version = 0,
		IsLocked = false,
		Sides = {
			[first] = { Entries = {}, Ready = false, Confirmed = false },
			[second] = { Entries = {}, Ready = false, Confirmed = false },
		},
	}, session)
end

-- // INITIALIZATION // --
return table.freeze(Session)
