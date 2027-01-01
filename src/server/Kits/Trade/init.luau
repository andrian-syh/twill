--[[
	Trade (Twill.Kits.Trade on the server) - trades between two players that lose and double nothing.

		Trade.Configure({
			Kinds = {
				Coins = Wallet.Kind("Coins"),
				Items = Inventory.Stacks("Bag"),
				Pets = Trade.Unique("Pets"),
			},
		})

	- Takes invites, offers, and agreements from clients, and decides all of them here.
	- Lets a player agree only to the offers they were shown last, a moment after any change.
	- Shows what an offered item carries, and takes every agreement back when that changes.
	- Checks both offers again when the trade is made, on copies first.
	- Moves both sides at once, writes a record into the data of both, and saves both.
	- Ends a trade when a player leaves.

	A trade changes two saves, and no write covers both. They are saved side by side, so only
	a server that stops in between can split a trade. The record of each player settles that.
]]

-- // VARIABLES // --
-- | Services | --
const HttpService = game:GetService("HttpService")
const Players = game:GetService("Players")
const Workspace = game:GetService("Workspace")

-- | Modules | --
const Common = require("./Common")
const Data = require("../Data")
const Ledger = require("@self/Ledger")
const Link = require("../Link")
const Net = require("../Net")
const Replication = require("../Replication")
const Session = require("@self/Session")

const Shared: any = Link
const Async = Shared.Async
const Delta = Shared["Replication/Delta"]
const Log = Shared.Log
const Remotes = Shared["Kits/Trade/Remotes"]
const Signal = Shared.Signal

-- | Configuration | --
const KEY = Remotes.Key
const MOST_RECORDS = 20
const MOST_INVITES = 10
const SAVE_SECONDS = 20
const ASKS_PER_SECOND = 4
const OFFERS_PER_SECOND = 8
const USER_ID = { "integer", -(2 ^ 53), 2 ^ 53 }
const OPTIONS = table.freeze({
	Kinds = true,
	MaxEntries = true,
	ConfirmDelay = true,
	InviteSeconds = true,
	Cooldown = true,
	LogField = true,
	CanTrade = true,
}) :: any

-- | Types | --
export type Entry = Ledger.Entry
export type Kind = Ledger.Kind

--[[
	What can be traded, and how.

	@field Kinds -- What can be traded, by the name that offers use
	@field MaxEntries -- The most entries in an offer, 32 when left out, which is also the limit
	@field ConfirmDelay -- Seconds after the last change before a player can confirm, 3 when left out
	@field InviteSeconds -- How long an invite stays open, 30 when left out
	@field Cooldown -- Seconds between two trades of a player, 0 when left out
	@field LogField -- The field of player data with the last 20 trades, TradeLog when left out. false keeps none
	@field CanTrade -- Says whether two players may trade this, and why not. It is asked at the invite, at each offer, and at the end, and may wait
]]
export type Config = {
	Kinds: { [string]: Kind },
	MaxEntries: number?,
	ConfirmDelay: number?,
	InviteSeconds: number?,
	Cooldown: number?,
	LogField: (string | false)?,
	CanTrade: ((
		first: Player,
		second: Player,
		firstGives: { Entry },
		secondGives: { Entry }
	) -> (boolean, string?))?,
}

--[[
	A trade that was made.

	@field Id -- Its id, the same in the records of both
	@field First -- The user who invited
	@field Second -- The user who accepted
	@field FirstGave -- What the first one gave
	@field SecondGave -- What the second one gave
	@field Saved -- Whether both saves have it already
]]
export type Completed = {
	Id: string,
	First: number,
	Second: number,
	FirstGave: { Entry },
	SecondGave: { Entry },
	Saved: boolean,
}

-- | State Management | --
const Trade = {}
const logger = Log.new("Twill.Trade")

const sessions: { [Player]: any } = {}
const invites: { [Player]: { [number]: any } } = {}
const outcomes: { [Player]: any } = {}
const notices: { [Player]: string } = {}
const cooling: { [Player]: number } = {}

local held: any = nil

Trade.Currency = Ledger.Currency
Trade.Stack = Ledger.Stack
Trade.Unique = Ledger.Unique
--[[
	Fires after a trade was made, with a Completed.
]]
Trade.OnCompleted = Signal.new() :: typeof(Link.Signal.new())

-- // FUNCTIONS // --
-- | Private | --
--[[
	Returns the time as clients see it too.

	@return number -- The time
]]
const function now(): number
	return Workspace:GetServerTimeNow()
end

--[[
	Says why a player cannot begin a trade.

	@param player Player -- The player
	@return string? -- Why not, or nothing when they can
]]
const function refusalOf(player: Player): string?
	if player.Parent ~= Players or not Data.Get(player) then
		return "cannot trade"
	elseif sessions[player] then
		return "busy"
	end

	return if (cooling[player] or 0) > now() then "cooldown" else nil
end

--[[
	Copies an offer, so that nobody changes it from outside.

	@param entries { Entry } -- The offer
	@return { Entry } -- The copy
]]
const function copyOffer(entries: { Entry }): { Entry }
	return Delta.Copy(entries)
end

--[[
	Asks the game whether two players may trade this.

	@param first Player -- One player
	@param second Player -- The other one
	@param firstGives { Entry } -- What the one gives
	@param secondGives { Entry } -- What the other one gives
	@return string? -- Why not, or nothing when they may
	@yields
]]
const function askGameAsync(first: Player, second: Player, firstGives: { Entry }, secondGives: { Entry }): string?
	if not held.CanTrade then
		return nil
	end

	const succeeded, isAllowed, reason =
		pcall(held.CanTrade, first, second, copyOffer(firstGives), copyOffer(secondGives))

	if not succeeded then
		logger:Error(`CanTrade failed: {tostring(isAllowed)}`)
	elseif isAllowed == true then
		return nil
	end

	return if succeeded and type(reason) == "string" then reason else "not allowed"
end

-- [ Showing ] --
--[[
	Returns what a player offers, with what each item carries now.

	@param session any -- The trade
	@param player Player -- Who offers
	@return any -- The side, as the other player sees it
]]
const function describe(session: any, player: Player): any
	const side = session:Show(player)
	const data = Data.Get(player)

	for _, entry in side.Entries do
		const kind: any = held.Kinds[entry.Kind]

		if kind.Describe and data then
			const succeeded, detail = pcall(function(): any
				return Delta.Copy((kind.Describe :: any)(data, entry.Id))
			end)
			entry.Detail = if succeeded then detail else nil
		end
	end

	return side
end

--[[
	Reports whether an offer is no longer what a player was shown.

	@param shown { any } -- What they were shown
	@param entries { any } -- What it is now
	@return boolean -- Whether it differs
]]
const function hasChanged(shown: { any }, entries: { any }): boolean
	const fresh, removed = Delta.Diff({ Seen = shown }, { Seen = entries })

	return fresh ~= nil or #removed > 0
end

--[[
	Sends a player how things stand for them. When what is offered changed since they were
	shown it, both have to agree again.

	@param player Player -- The player
]]
const function publish(player: Player)
	if player.Parent ~= Players then
		return
	end

	const waiting: { any } = {}
	const session = sessions[player]
	local shown: any = nil
	local isRenewed = false

	for userId, expires in invites[player] or {} do
		if expires > now() then
			table.insert(waiting, { From = userId, Expires = expires })
		end
	end

	table.sort(waiting, function(first: any, second: any): boolean
		return first.Expires < second.Expires
	end)

	if session then
		const other = session:Other(player)
		local theirs = describe(session, other)
		const seen = session.Seen[player]

		if not session.IsLocked then
			if seen and seen.Version == session.Version and hasChanged(seen.Entries, theirs.Entries) then
				session:Renew(now())
				theirs = describe(session, other)
				isRenewed = true
			end

			session.Seen[player] = { Version = session.Version, Entries = theirs.Entries }
		end

		shown = {
			Id = session.Id,
			With = other.UserId,
			Version = session.Version,
			Mine = session:Show(player),
			Theirs = theirs,
			ConfirmAt = session.ConfirmAt,
		}
	end

	Replication.SetFor(player, KEY, {
		Invites = waiting,
		Notice = notices[player],
		Session = shown,
		Last = outcomes[player],
	})

	if isRenewed then
		publish(session:Other(player))
	end
end

--[[
	Tells a player why something did not count, or that it did.

	@param player Player -- The player
	@param reason string? -- Why not, or nothing when it did
	@param other Player? -- Who sees something new when it did
]]
const function answer(player: Player, reason: string?, other: Player?)
	notices[player] = reason :: any
	publish(player)

	if other and not reason then
		publish(other)
	end
end

--[[
	Ends a trade.

	@param session any -- The trade
	@param outcome string -- How it ended
	@param reason string? -- Why
	@param isSaved boolean? -- For a trade that was made, whether both saves have it
]]
const function close(session: any, outcome: string, reason: string?, isSaved: boolean?)
	for _, player in { session.First, session.Second } do
		if sessions[player] ~= session then
			continue
		end

		sessions[player] = nil

		if player.Parent ~= Players then
			continue
		end

		if outcome == "completed" and held.Cooldown > 0 then
			cooling[player] = now() + held.Cooldown
		end

		outcomes[player] = {
			Id = session.Id,
			With = session:Other(player).UserId,
			Outcome = outcome,
			Reason = reason,
			Saved = isSaved,
		}
		answer(player, nil, nil)
	end
end

-- [ Completing ] --
--[[
	Makes the change of a trade in the data of both players. Nothing in it waits after the
	game was asked.

	@param session any -- The trade
	@return string? -- Why it was not made, or nothing when it was
	@yields
]]
const function swapAsync(session: any): string?
	const first: Player, second: Player = session.First, session.Second
	const firstGives, secondGives = session:Offer(first), session:Offer(second)
	const refusal = askGameAsync(first, second, firstGives, secondGives)
	const firstData: any, secondData: any = Data.Get(first), Data.Get(second)

	if refusal then
		return refusal
	elseif first.Parent ~= Players or second.Parent ~= Players or not firstData or not secondData then
		return "left"
	end

	for _, player in { first, second } do
		const seen = session.Seen[session:Other(player)]

		if hasChanged(seen.Entries, describe(session, player).Entries) then
			return "stale offer"
		end
	end

	const at = os.time()
	const isMade, reason = Ledger.Settle(firstData, secondData, function(one: any, other: any)
		Ledger.Exchange(one, other, firstGives, secondGives, held.Kinds)

		if held.LogField then
			Ledger.Note(one, held.LogField, {
				Id = session.Id,
				With = second.UserId,
				Gave = copyOffer(firstGives),
				Got = copyOffer(secondGives),
				At = at,
			}, MOST_RECORDS)
			Ledger.Note(other, held.LogField, {
				Id = session.Id,
				With = first.UserId,
				Gave = copyOffer(secondGives),
				Got = copyOffer(firstGives),
				At = at,
			}, MOST_RECORDS)
		end
	end, function(data: any): (boolean, string?)
		return Data.Check(data)
	end)

	return if isMade then nil else reason or "not allowed"
end

--[[
	Saves both players.

	@param session any -- The trade
	@return boolean -- Whether both are saved
	@yields
]]
const function saveBothAsync(session: any): boolean
	const isInTime, results = Async.All({
		function(): boolean
			return Data.SaveAsync(session.First)
		end,
		function(): boolean
			return Data.SaveAsync(session.Second)
		end,
	}, SAVE_SECONDS)

	return isInTime == true and results[1][2] == true and results[2][2] == true
end

--[[
	Makes a trade that both players agreed to, and ends it.

	@param session any -- The trade
	@yields
]]
const function completeAsync(session: any)
	const first: Player, second: Player = session.First, session.Second
	const succeeded, reason: any = pcall(swapAsync, session)

	if not succeeded then
		logger:Error(`the trade {session.Id} failed, and nothing moved: {tostring(reason)}`)
		close(session, "failed", nil)
		return
	elseif reason == "left" then
		close(session, "cancelled", "left")
		return
	elseif reason then
		const isCode = not string.find(reason, ":%d+:")

		if not isCode then
			logger:Error(`the trade {session.Id} was not made: {reason}`)
		end

		close(session, "refused", if isCode then reason else "not allowed")
		return
	end

	const isSaved = saveBothAsync(session)
	logger:Info(`the trade {session.Id} of {first.UserId} and {second.UserId} was made`)

	if not isSaved then
		logger:Warn(`the trade {session.Id} is not saved for both yet, and goes with their next save`)
	end

	close(session, "completed", nil, isSaved)
	Trade.OnCompleted:Fire({
		Id = session.Id,
		First = first.UserId,
		Second = second.UserId,
		FirstGave = copyOffer(session:Offer(first)),
		SecondGave = copyOffer(session:Offer(second)),
		Saved = isSaved,
	} :: Completed)
end

-- [ Asks ] --
--[[
	Takes an invite.

	@param player Player -- Who invites
	@param userId number -- Whom
	@yields
]]
const function onRequest(player: Player, userId: number)
	const target = Players:GetPlayerByUserId(userId)
	const mine = refusalOf(player)

	if mine then
		return answer(player, mine)
	elseif not target or target == player then
		return answer(player, "cannot invite")
	elseif refusalOf(target) then
		return answer(player, "cannot trade")
	end

	const refusal = askGameAsync(player, target, {}, {}) or refusalOf(player)

	if refusal or target.Parent ~= Players then
		return answer(player, refusal or "cannot trade")
	end

	const waiting = invites[target] or {}
	invites[target] = waiting
	local count = 0

	for from, expires in waiting do
		if expires <= now() then
			waiting[from] = nil
		elseif from ~= player.UserId then
			count += 1
		end
	end

	if count >= MOST_INVITES then
		return answer(player, "too many invites")
	end

	waiting[player.UserId] = now() + held.InviteSeconds

	return answer(player, nil, target)
end

--[[
	Takes the answer to an invite.

	@param player Player -- Who answers
	@param userId number -- Who invited
	@param isAccepted boolean -- Whether they trade
	@yields
]]
const function onRespond(player: Player, userId: number, isAccepted: boolean)
	const waiting = invites[player]
	const expires = if waiting then waiting[userId] else nil
	const inviter = Players:GetPlayerByUserId(userId)

	if not expires then
		return answer(player, "invite closed")
	end

	waiting[userId] = nil

	if expires <= now() or not inviter then
		return answer(player, "invite expired")
	elseif not isAccepted then
		outcomes[inviter] = { With = player.UserId, Outcome = "declined" }
		return answer(player, nil, inviter)
	end

	const refusal = refusalOf(player)
		or (if refusalOf(inviter) then "cannot trade" else nil)
		or askGameAsync(inviter, player, {}, {})

	if refusal then
		return answer(player, refusal)
	elseif refusalOf(player) or refusalOf(inviter) then
		return answer(player, "cannot trade")
	end

	const session = Session.new(HttpService:GenerateGUID(false), inviter, player, held.ConfirmDelay, now())
	session.Seen = {}

	for _, party in { inviter, player } do
		sessions[party] = session
		invites[party] = nil
		outcomes[party] = nil
	end

	notices[inviter] = nil

	return answer(player, nil, inviter)
end

--[[
	Takes an offer.

	@param player Player -- Who offers
	@param entries any -- What
	@yields
]]
const function onOffer(player: Player, entries: any)
	const session = sessions[player]
	const data: any = Data.Get(player)

	if not session then
		return answer(player, "no trade")
	elseif not data then
		return answer(player, "not loaded")
	end

	const offer, problem = Ledger.Read(entries, held.Kinds, held.MaxEntries)

	if not offer then
		return answer(player, problem)
	end

	const succeeded, isCovered = pcall(Ledger.Covers, data, offer, held.Kinds)

	if not succeeded or not isCovered then
		return answer(player, "not enough")
	end

	const other = session:Other(player)
	const isFirst = player == session.First
	const theirs = session:Offer(other)
	const refusal = askGameAsync(
		session.First,
		session.Second,
		if isFirst then offer else theirs,
		if isFirst then theirs else offer
	)

	if sessions[player] ~= session then
		return answer(player, "no trade")
	end

	return answer(player, refusal or session:SetOffer(player, offer, now()), other)
end

--[[
	Takes whether a player likes the offers.

	@param player Player -- The player
	@param isReady boolean -- Whether they do
	@param version number -- The version that they saw
]]
const function onReady(player: Player, isReady: boolean, version: number)
	const session = sessions[player]

	if not session then
		return answer(player, "no trade")
	end

	return answer(player, session:SetReady(player, isReady, version, now()), session:Other(player))
end

--[[
	Takes an agreement, and makes the trade when it is the second one.

	@param player Player -- Who agrees
	@param version number -- The version that they saw
	@yields
]]
const function onConfirm(player: Player, version: number)
	const session = sessions[player]

	if not session then
		return answer(player, "no trade")
	end

	const refusal = session:Confirm(player, version, now())
	const isAgreed = not refusal and session:IsAgreed()

	if isAgreed then
		session:Lock()
		completeAsync(session)
		return
	end

	return answer(player, refusal, session:Other(player))
end

--[[
	Takes that a player leaves the trade.

	@param player Player -- The player
]]
const function onCancel(player: Player)
	const session = sessions[player]

	if not session then
		return answer(player, "no trade")
	elseif session.IsLocked then
		return answer(player, "completing")
	end

	return close(session, "cancelled", nil)
end

--[[
	Forgets a player who leaves the server.

	@param player Player -- The player
]]
const function onLeave(player: Player)
	const session = sessions[player]

	if session and not session.IsLocked then
		sessions[player] = nil
		close(session, "cancelled", "left")
	end

	invites[player] = nil
	outcomes[player] = nil
	notices[player] = nil
	cooling[player] = nil

	for target, waiting in invites do
		if waiting[player.UserId] then
			waiting[player.UserId] = nil
			publish(target)
		end
	end
end

-- | Public | --
--[[
	Opens trading. Call it once, after Data.Configure.

	@param config Config -- What can be traded, the limits, and what the game says to each trade
	@error Bad config -- Raised for a config that cannot be used, for a second call, and before Data.Configure
]]
function Trade.Configure(config: Config)
	const given: any = config
	Common.ExpectConfig("Trade", held ~= nil, given, OPTIONS)
	assert(type(given.Kinds) == "table" and next(given.Kinds) ~= nil, "Kinds of Trade has to name at least one")

	for name, kind in given.Kinds do
		assert(
			type(name) == "string" and name ~= "" and #name <= Remotes.LongestKind and utf8.len(name) ~= nil,
			`'{tostring(name)}' cannot name a kind; it needs 1 to {Remotes.LongestKind} characters`
		)
		assert(type(kind) == "table", `the kind '{name}' has to be a table`)

		for _, part in { "Has", "Take", "Give" } do
			assert(type(kind[part]) == "function", `the kind '{name}' needs a function {part}`)
		end

		assert(
			kind.Describe == nil or type(kind.Describe) == "function",
			`Describe of the kind '{name}' has to be a function`
		)
	end

	const entries = if given.MaxEntries == nil then Remotes.MostEntries else given.MaxEntries
	assert(
		Common.IsWhole(entries, 1) and entries <= Remotes.MostEntries,
		`MaxEntries of Trade has to be a whole number from 1 to {Remotes.MostEntries}`
	)
	const seconds: { [string]: number } = {}

	for name, default in { ConfirmDelay = 3, InviteSeconds = 30, Cooldown = 0 } :: { [string]: number } do
		const value = if given[name] == nil then default else given[name]
		assert(
			type(value) == "number" and value >= 0 and value < math.huge,
			`{name} of Trade has to be zero or more seconds`
		)
		seconds[name] = value
	end

	const logField = if given.LogField == nil then "TradeLog" else given.LogField
	assert(seconds.InviteSeconds > 0, "InviteSeconds of Trade has to be above zero")
	assert(
		logField == false or (type(logField) == "string" and logField ~= ""),
		"LogField of Trade has to be the name of a field, or false"
	)
	assert(given.CanTrade == nil or type(given.CanTrade) == "function", "CanTrade of Trade has to be a function")

	held = table.freeze({
		Kinds = table.freeze(table.clone(given.Kinds)),
		MaxEntries = entries,
		ConfirmDelay = seconds.ConfirmDelay,
		InviteSeconds = seconds.InviteSeconds,
		Cooldown = seconds.Cooldown,
		LogField = logField,
		CanTrade = given.CanTrade,
	})
	Net.Handle(Remotes.Request, onRequest, { Rate = ASKS_PER_SECOND, Schema = { USER_ID } })
	Net.Handle(Remotes.Respond, onRespond, { Rate = ASKS_PER_SECOND, Schema = { USER_ID } })
	Net.Handle(Remotes.Offer, onOffer, { Rate = OFFERS_PER_SECOND })
	Net.Handle(Remotes.Ready, onReady, { Rate = ASKS_PER_SECOND })
	Net.Handle(Remotes.Confirm, onConfirm, { Rate = ASKS_PER_SECOND })
	Net.Handle(Remotes.Cancel, onCancel, { Rate = ASKS_PER_SECOND })
	Players.PlayerRemoving:Connect(onLeave)
end

--[[
	Ends the trade of a player, unless it is being made already.

	@param player Player -- The player
	@param reason string? -- What both players read in Last.Reason, if anything
	@return boolean -- Whether one was ended
]]
function Trade.Cancel(player: Player, reason: string?): boolean
	const session = sessions[player]

	if not session or session.IsLocked then
		return false
	end

	close(session, "cancelled", reason)

	return true
end

--[[
	Tells whether a player is in a trade.

	@param player Player -- The player
	@return boolean -- Whether they are
]]
function Trade.IsTrading(player: Player): boolean
	return sessions[player] ~= nil
end

-- // INITIALIZATION // --
return table.freeze(Trade)
