--[[
	Teleport (Twill.Teleport) - moves players to another server, with what they carry kept from them.

		const isSent, code = Teleport.SendAsync(ARENA, squad, {
			Reserve = true,
			Party = true,
			Data = { Mode = "ranked" },
		})

		const data, reason = Teleport.ReceiveAsync(player)

	- Sends any number of players to one place, one server, or a server of their own.
	- Brings along the party of whoever goes.
	- Tries again when a failure can pass, and tells which players stayed.
	- Leaves what they carry in memory, and hands it over once, to the player it is for.

	To carry something, every place needs Token with the same secret. It is kept for ten
	minutes. Studio can teleport only from a published place, and within its own game.
]]

-- // VARIABLES // --
-- | Services | --
const HttpService = game:GetService("HttpService")
const Players = game:GetService("Players")

-- | Modules | --
const CrossServer = require("./CrossServer")
const Link = require("./Link")
const Platform = require("./Platform")
const Seal = require("./Token/Seal")
const Token = require("./Token")

const Shared: any = Link
const Async = Shared.Async
const Log = Shared.Log
const Scope = Shared.Scope
const Serialize = Shared.Serialize
const Signal = Shared.Signal

-- | Configuration | --
const MAP = "TwillTeleport"
const AUDIENCE = "twill.teleport"
const TICKET = "__twillTicket"
const CARRY_SECONDS = 600
const MOST_AT_ONCE = 50
const ATTEMPTS = 5
const WAIT_SECONDS = 1
const FLOODED_SECONDS = 15
const SERVER_ID = `^{string.rep("%x", 8)}%-{string.rep(`{string.rep("%x", 4)}%-`, 3)}{string.rep("%x", 12)}$`
const FINAL = table.freeze({
	"Invalid placeId",
	"Players empty",
	"incorrect",
	"not of correct type",
	"Incompatible Parameters",
	"called from Client",
})
const OPTIONS: { [any]: string } = table.freeze({
	Data = "any",
	Reserve = "boolean",
	Party = "boolean",
	AccessCode = "string",
	ServerId = "string",
}) :: any

-- | Types | --
--[[
	Where to, and with what. Leave all of it out for any server of the place.

	@field Data -- What the players carry. ReceiveAsync returns it once, on the server they reach
	@field Reserve -- Whether they get a reserved server of their own
	@field AccessCode -- The code of a reserved server that SendAsync gave before
	@field ServerId -- The job id of one public server
	@field Party -- Whether the parties of the players come along
]]
export type Options = {
	Data: any?,
	Reserve: boolean?,
	AccessCode: string?,
	ServerId: string?,
	Party: boolean?,
}

export type Reason =
	"none"
	| "malformed"
	| "forged"
	| "expired"
	| "wrong audience"
	| "missing"
	| "unreachable"
	| "taken"

-- | State Management | --
const Teleport = {}
const logger = Log.new("Twill.Teleport")

const tries: { [Player]: number } = {}
const received: { [Player]: boolean } = {}

local isListening = false

--[[
	Fires for each player who stays here after the last try, with the player, the
	Enum.TeleportResult, and what Roblox said.
]]
Teleport.OnFailed = Signal.new() :: typeof(Link.Signal.new())

-- // FUNCTIONS // --
-- | Private | --
-- [ Arguments ] --
--[[
	Refuses options that cannot be used.

	@param given any -- The options
	@error Bad options -- Raised for them
]]
const function expectOptions(given: any)
	assert(type(given) == "table", "Teleport.SendAsync expects a table of options, or nothing")

	for field, value in given do
		const kind = OPTIONS[field]
		assert(kind, `Teleport.SendAsync has no option '{tostring(field)}'`)
		assert(kind == "any" or (type(value) == kind and value ~= ""), `{field} of a teleport has to be a {kind}`)
	end

	const targets = (if given.Reserve then 1 else 0)
		+ (if given.AccessCode then 1 else 0)
		+ (if given.ServerId then 1 else 0)
	assert(targets <= 1, "a teleport takes one of Reserve, AccessCode, and ServerId")

	if given.Data ~= nil then
		const place, problem = Serialize.FindUnstorable(given.Data, "Data")
		assert(not place, `a teleport cannot carry '{place}', which holds {problem}`)
		assert(Seal.IsSet(), "a teleport carries Data only after Token.Configure")
	end
end

--[[
	Returns who goes, each of them once.

	@param players any -- The players that were named
	@param isParty boolean -- Whether their parties come along
	@return { Player } -- Everybody who is still here
	@error Bad list -- Raised when something in it is no player
]]
const function gather(players: any, isParty: boolean): { Player }
	assert(type(players) == "table", "Teleport.SendAsync expects a list of players")
	const going: { Player } = {}
	const parties: { [string]: boolean } = {}

	const function add(player: Player)
		if player.Parent == Players and not table.find(going, player) then
			table.insert(going, player)
		end
	end

	for index, player in players do
		assert(
			typeof(player) == "Instance" and player:IsA("Player"),
			`Teleport.SendAsync expects a list of players, and item {tostring(index)} is none`
		)
		add(player)
		parties[player.PartyId] = isParty and player.PartyId ~= ""
	end

	for _, player in Players:GetPlayers() do
		if parties[player.PartyId] then
			add(player)
		end
	end

	return going
end

-- [ Sending ] --
--[[
	Tells whether a failure can pass.

	@param problem string -- What Roblox said
	@return boolean -- False when the same call would fail again
]]
const function canPass(problem: string): boolean
	for _, name in FINAL do
		if string.find(problem, name, 1, true) then
			return false
		end
	end

	return true
end

--[[
	Tells that a player stays.

	@param player Player -- The player
	@param result Enum.TeleportResult -- Why, as Roblox names it
	@param problem string -- Why, in its words
]]
const function giveUp(player: Player, result: Enum.TeleportResult, problem: string)
	tries[player] = nil
	logger:Warn(`{player.Name} was not sent ({result.Name}): {problem}`)
	Teleport.OnFailed:Fire(player, result, problem)
end

--[[
	Sends a player again after Roblox took the call and then failed.

	@param player Player -- The player
	@param result Enum.TeleportResult -- Why it failed
	@param problem string -- Why, in the words of Roblox
	@param placeId number -- Where to
	@param options TeleportOptions? -- What the first call had
	@yields
]]
const function sendAgainAsync(
	player: Player,
	result: Enum.TeleportResult,
	problem: string,
	placeId: number,
	options: any
)
	while tries[player] do
		const canTry = result == Enum.TeleportResult.Flooded or result == Enum.TeleportResult.Failure
		tries[player] += 1

		if not canTry or tries[player] > ATTEMPTS then
			giveUp(player, result, problem)
			return
		end

		task.wait(if result == Enum.TeleportResult.Flooded then FLOODED_SECONDS else WAIT_SECONDS)

		if player.Parent ~= Players or not tries[player] then
			return
		end

		const succeeded, answer = pcall(Platform.TeleportAsync, placeId, { player }, options)

		if succeeded then
			return
		end

		result, problem = Enum.TeleportResult.Failure, tostring(answer)
	end
end

--[[
	Hears of teleports that fail after they began.
]]
const function listen()
	if isListening then
		return
	end

	isListening = true
	Platform.OnTeleportFailed(sendAgainAsync)
	Players.PlayerRemoving:Connect(function(player: Player)
		tries[player] = nil
	end)
end

--[[
	Sends some players with one call.

	@param placeId number -- Where to
	@param batch { Player } -- Who
	@param options TeleportOptions -- Which server, and the ticket
	@return boolean -- Whether Roblox took it
	@yields
]]
const function launchAsync(placeId: number, batch: { Player }, options: any): boolean
	const here: { Player } = {}

	const succeeded, problem = Async.Retry(function()
		table.clear(here)

		for _, player in batch do
			if player.Parent == Players then
				tries[player] = 1
				table.insert(here, player)
			end
		end

		if #here > 0 then
			Platform.TeleportAsync(placeId, here, options)
		end
	end, { Attempts = ATTEMPTS, Delay = WAIT_SECONDS, Growth = 1, Ceiling = WAIT_SECONDS, ShouldRetry = canPass })

	if not succeeded then
		for _, player in here do
			giveUp(player, Enum.TeleportResult.Failure, tostring(problem))
		end
	end

	return succeeded
end

--[[
	Leaves in memory what each player carries.

	@param going { Player } -- The players
	@param data any -- What they carry
	@return string? -- The ticket that asks for it, or nothing when memory did not take it
	@yields
]]
const function leaveAsync(going: { Player }, data: any): string?
	const id = HttpService:GenerateGUID(false)
	const memory = CrossServer.Map(MAP)

	for _, player in going do
		if not memory:SetAsync(tostring(player.UserId), { Id = id, Data = data }, CARRY_SECONDS) then
			return nil
		end
	end

	return Token.Issue(AUDIENCE, { Id = id }, CARRY_SECONDS)
end

-- | Public | --
--[[
	Sends players to a place.

	@param placeId number -- The place
	@param players { Player } -- Who goes
	@param options Options? -- Which server, what they carry, and whether their party comes along
	@return boolean -- Whether Roblox took everybody. OnFailed tells who fails after that
	@return string? -- The code of a reserved server, for AccessCode, or why it failed: "nobody to send", "data not kept", or "some not sent"
	@error Bad arguments -- Raised when an argument cannot be used
	@yields
]]
function Teleport.SendAsync(placeId: number, players: { Player }, options: Options?): (boolean, string?)
	const given: any = if options == nil then {} else options
	assert(
		type(placeId) == "number" and placeId > 0 and placeId % 1 == 0,
		"Teleport.SendAsync expects the id of a place"
	)
	expectOptions(given)
	const going = gather(players, given.Party == true)

	if #going == 0 then
		return false, "nobody to send"
	end

	const code: string? = if given.Reserve then HttpService:GenerateGUID(false) else given.AccessCode
	const ticket = if given.Data ~= nil then leaveAsync(going, given.Data) else nil

	if given.Data ~= nil and not ticket then
		return false, "data not kept"
	end

	const details = Platform.NewTeleportOptions()

	if code and string.find(code, SERVER_ID) then
		details.ReservedServerId = code
	elseif code then
		details.ReservedServerAccessCode = code
	elseif given.ServerId then
		details.ServerInstanceId = given.ServerId
	end

	if ticket then
		details:SetTeleportData({ [TICKET] = ticket })
	end

	listen()
	local isForAll = true

	for first = 1, #going, MOST_AT_ONCE do
		const batch = table.move(going, first, math.min(first + MOST_AT_ONCE - 1, #going), 1, {})
		isForAll = launchAsync(placeId, batch, details) and isForAll
	end

	if not isForAll then
		return false, "some not sent"
	end

	return true, if given.Reserve then code else nil
end

--[[
	Returns what a player carried here, once.

	@param player Player -- The player
	@return any -- What they carried, or nothing when there is a reason
	@return Reason? -- Why there is nothing: "none" when they carried nothing, "taken" when it was handed over before, "unreachable" when memory did not answer and it can be asked again, and otherwise why it is not good
	@error Bad player -- Raised when it is no player
	@yields
]]
function Teleport.ReceiveAsync(player: Player): (any, Reason?)
	assert(typeof(player) == "Instance" and player:IsA("Player"), "Teleport.ReceiveAsync expects a player")

	if received[player] then
		return nil, "taken"
	end

	const carried = Platform.GetTeleportData(player)
	const ticket = if type(carried) == "table" then carried[TICKET] else nil

	if type(ticket) ~= "string" then
		return nil, "none"
	elseif not Seal.IsSet() then
		logger:Warn(`{player.Name} carries something, and nothing can read it before Token.Configure`)
		return nil, "forged"
	end

	const claim, reason = Token.Read(AUDIENCE, ticket)

	if reason then
		return nil, reason
	elseif type(claim) ~= "table" or type(claim.Id) ~= "string" then
		return nil, "malformed"
	end

	received[player] = true
	Scope.Player(player):Add(function()
		received[player] = nil
	end)
	const memory = CrossServer.Map(MAP)
	const key = tostring(player.UserId)
	const hasAnswered, entry = memory:GetAsync(key)

	if not hasAnswered then
		received[player] = nil
		return nil, "unreachable"
	elseif type(entry) ~= "table" or entry.Id ~= claim.Id then
		return nil, "missing"
	end

	task.spawn(memory.RemoveAsync, memory, key)

	return entry.Data, nil
end

-- // INITIALIZATION // --
return table.freeze(Teleport)
