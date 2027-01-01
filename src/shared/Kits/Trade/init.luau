--[[
	Trade (Twill.Kits.Trade on a client) - lets this player ask for a trade, and shows how it stands.

		Trade.Observe(draw, bag)
		Trade.Request(other.UserId)
		Trade.Offer({ { Kind = "Coins", Id = "", Amount = 50 } })

	Every function asks the server and returns at once. What came of it is in the view: a
	refusal in Notice, the open trade in Session, and how the last one ended in Last.
]]

-- // VARIABLES // --
-- | Modules | --
const Bag = require("../Bag")
const Remotes = require("@self/Remotes")
const Replication = require("../Replication")

-- | Types | --
--[[
	One thing in an offer.

	@field Kind -- The name that Kinds gives it on the server
	@field Id -- Which one, or empty text for a currency
	@field Amount -- How many
	@field Detail -- What an item carries. The server fills it in, so leave it out of an offer
]]
export type Entry = {
	Kind: string,
	Id: string,
	Amount: number,
	Detail: any?,
}

--[[
	What one player offers.

	@field Entries -- The offer
	@field Ready -- Whether they like both offers
	@field Confirmed -- Whether they agreed
]]
export type Side = {
	Entries: { Entry },
	Ready: boolean,
	Confirmed: boolean,
}

--[[
	An invite that waits.

	@field From -- The user who invites
	@field Expires -- When it ends, to compare with Workspace:GetServerTimeNow()
]]
export type Invite = {
	From: number,
	Expires: number,
}

export type Outcome = "completed" | "declined" | "cancelled" | "refused" | "failed"

--[[
	How things stand for this player.

	@field Invites -- The invites that wait for an answer
	@field Notice -- Why the last ask did not count, or nothing when it did
	@field Session -- The open trade: With is the other user, Mine and Theirs are the offers, and Confirm counts from ConfirmAt
	@field Last -- How the last trade ended. Saved is false when a save still has to catch up
]]
export type View = {
	Invites: { Invite },
	Notice: string?,
	Session: {
		Id: string,
		With: number,
		Version: number,
		Mine: Side,
		Theirs: Side,
		ConfirmAt: number,
	}?,
	Last: {
		Id: string?,
		With: number?,
		Outcome: Outcome,
		Reason: string?,
		Saved: boolean?,
	}?,
}

-- | State Management | --
const Trade = {}

-- // FUNCTIONS // --
-- | Private | --
--[[
	Returns the version of the offers that this player sees. The server takes a yes only for
	the newest one.

	@return number -- The version
]]
const function seenVersion(): number
	const view: any = Replication.Get(Remotes.Key)

	return if view and view.Session then view.Session.Version else 0
end

-- | Public | --
-- [ Asking ] --
--[[
	Invites a player.

	@param userId number -- The player
]]
function Trade.Request(userId: number)
	Remotes.Request:Fire(userId)
end

--[[
	Answers an invite.

	@param userId number -- Who invited
	@param accept boolean -- Whether to trade
]]
function Trade.Respond(userId: number, accept: boolean)
	Remotes.Respond:Fire(userId, accept)
end

--[[
	Replaces what this player offers. Both players have to be ready again after it.

	@param entries { Entry } -- The whole offer
]]
function Trade.Offer(entries: { Entry })
	Remotes.Offer:Fire(entries)
end

--[[
	Says whether this player likes the offers that they see.

	@param ready boolean -- Whether they do
]]
function Trade.Ready(ready: boolean)
	Remotes.Ready:Fire(ready, seenVersion())
end

--[[
	Agrees to the offers that this player sees. It counts from ConfirmAt, once both are ready.
]]
function Trade.Confirm()
	Remotes.Confirm:Fire(seenVersion())
end

--[[
	Leaves the trade.
]]
function Trade.Cancel()
	Remotes.Cancel:Fire()
end

-- [ Showing ] --
--[[
	Returns how things stand.

	@return View? -- The view, or nothing before the server has sent one
]]
function Trade.Get(): View?
	return Replication.Get(Remotes.Key) :: any
end

--[[
	Runs a callback with the view now, when there is one, and whenever it changes.

	@param callback (view: View?) -> () -- Receives the view
	@param owner Bag? -- Stops it when it closes
	@return Connection -- Stops it as well
]]
function Trade.Observe(callback: (view: View?) -> (), owner: Bag.Bag?): Replication.Connection
	return Replication.Observe(Remotes.Key, callback :: any, owner)
end

-- // INITIALIZATION // --
return table.freeze(Trade)
