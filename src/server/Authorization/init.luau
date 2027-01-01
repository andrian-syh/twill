--[[
	Authorization (Twill.Authorization on the server) - who may do what, decided in one place.

		Authorization.Configure({
			Default = Ranks.Player,
			Users = { [123456] = Ranks.Owner },
			Resolve = function(player)
				return if Authorization.InGroupAsync(player, 1234567, 250) then Ranks.Moderator else nil
			end,
		})

	- Gives everyone a rank when they come in: the one of their user id, or the default.
	- Lets the game decide it more slowly, while the player holds that first rank.
	- Changes the rank of a player for as long as they stay.
	- Reads what a player is in a group, once for each of their visits.

	Nothing here is saved, and the list of users never reaches a client. Whatever fails
	leaves a player with the rank they have.
]]

-- // VARIABLES // --
-- | Modules | --
const Link = require("./Link")
const Platform = require("./Platform")
const Ranks = require("@self/Ranks")

const Shared: any = Link
const Log = Shared.Log
const Scope = Shared.Scope
const SharedAuthorization = Shared.Authorization
const Watch = Shared.Watch

-- | Configuration | --
const OPTIONS: { [any]: boolean } = table.freeze({
	Default = true,
	Users = true,
	Resolve = true,
}) :: any

-- | Types | --
--[[
	Who holds which rank.

	@field Default -- The rank of everybody who is not named, 0 when left out
	@field Users -- The rank of single users, by user id. It counts at once, until Resolve gives them another
	@field Resolve -- Decides the rank of a player, and may wait. When it returns nothing, they keep the one they have
]]
export type Config = {
	Default: number?,
	Users: { [number]: number }?,
	Resolve: ((player: Player) -> number?)?,
}

--[[
	What a player is in a group.

	@field IsMember -- Whether they are in it
	@field Ranks -- The numbers of their roles, from 0 to 255
	@field Roles -- The names of their roles
]]
export type GroupStanding = {
	IsMember: boolean,
	Ranks: { number },
	Roles: { string },
}

export type Authorization = {
	GetRank: typeof(Link.Authorization.GetRank),
	AtLeast: typeof(Link.Authorization.AtLeast),
	OnChanged: typeof(Link.Authorization.OnChanged),
	Configure: (config: Config) -> (),
	SetRank: (player: Player, rank: number) -> (),
	GetUserRank: (userId: number) -> number?,
	GetGroupStandingAsync: (player: Player, groupId: number) -> GroupStanding?,
	InGroupAsync: (player: Player, groupId: number, minimumRank: number?) -> boolean,
}

-- | State Management | --
const Authorization = {}
const logger = Log.new("Twill.Authorization")

const standings: { [Player]: { [number]: GroupStanding } } = {}

local held: Ranks.Rules? = nil

-- // FUNCTIONS // --
-- | Private | --
--[[
	Refuses anything but a player.

	@param player any -- What was given
	@param from string -- The function that was called
	@error Bad player -- Raised when it is no player
]]
const function expectPlayer(player: any, from: string)
	if typeof(player) ~= "Instance" or not (player :: Instance):IsA("Player") then
		error(`Authorization.{from} expects a player`, 3)
	end
end

--[[
	Returns what is known about the groups of a player, until they leave.

	@param player Player -- The player
	@return { [number]: GroupStanding } -- Their standing by group
]]
const function standingsOf(player: Player): { [number]: GroupStanding }
	const known = standings[player]

	if known then
		return known
	end

	const made: { [number]: GroupStanding } = {}
	standings[player] = made
	Scope.Player(player):Add(function()
		standings[player] = nil
	end)

	return made
end

--[[
	Reads what Roblox says about a user in a group.

	@param answer any -- What it said
	@return GroupStanding? -- Their standing, which cannot be changed, or nothing when it cannot be read
]]
const function readStanding(answer: any): GroupStanding?
	if type(answer) ~= "table" or type(answer.IsMember) ~= "boolean" then
		return nil
	end

	const ranks: { number } = {}
	const roles: { string } = {}

	for _, role in if type(answer.Roles) == "table" then answer.Roles else {} do
		if type(role) == "table" and type(role.Rank) == "number" and type(role.Name) == "string" then
			table.insert(ranks, role.Rank)
			table.insert(roles, role.Name)
		end
	end

	return table.freeze({
		IsMember = answer.IsMember,
		Ranks = table.freeze(ranks),
		Roles = table.freeze(roles),
	}) :: any
end

-- | Public | --
-- [ Ranks ] --
--[[
	Says who holds which rank. Call it once, before anything asks for a rank.

	@param config Config -- The rank of everybody, of some users, and a function that decides more slowly
	@error Bad config -- Raised for a config that cannot be used, and for a second call
]]
function Authorization.Configure(config: Config)
	const given: any = config
	assert(not held, "Authorization.Configure was called already")
	assert(type(given) == "table", "Authorization.Configure expects a table")

	for field in given do
		assert(OPTIONS[field], `Authorization.Configure has no option '{tostring(field)}'`)
	end

	assert(given.Default == nil or Ranks.Is(given.Default), "Default of Authorization has to be a number")
	assert(given.Users == nil or type(given.Users) == "table", "Users of Authorization has to be a table")
	assert(given.Resolve == nil or type(given.Resolve) == "function", "Resolve of Authorization has to be a function")

	for userId, rank in given.Users or {} do
		assert(
			type(userId) == "number" and userId % 1 == 0,
			`Users of Authorization has '{tostring(userId)}', which is no user id`
		)
		assert(Ranks.Is(rank), `the rank of the user {userId} has to be a number`)
	end

	const rules: Ranks.Rules = {
		Default = given.Default or 0,
		Users = table.clone(given.Users or {}),
		Resolve = given.Resolve,
	}
	held = rules
	Watch.Players(function(player: Player)
		Ranks.Decide(player, rules)
	end)
end

--[[
	Gives a player a rank for as long as they stay. It is not saved, and it stands above
	what Resolve still decides.

	@param player Player -- The player
	@param rank number -- The rank
	@error Bad arguments -- Raised when it is no player, or no finite number
]]
function Authorization.SetRank(player: Player, rank: number)
	expectPlayer(player, "SetRank")
	assert(Ranks.Is(rank), "Authorization.SetRank expects a finite number as the rank")
	Ranks.Set(player, rank)
end

--[[
	Returns the rank that Users names for a user, who does not have to be here.

	@param userId number -- The user
	@return number? -- Their rank, or nothing when they are not named
	@error Bad user id -- Raised when it is not a whole number
]]
function Authorization.GetUserRank(userId: number): number?
	assert(type(userId) == "number" and userId % 1 == 0, "Authorization.GetUserRank expects a user id")

	return if held then held.Users[userId] else nil
end

-- [ Groups ] --
--[[
	Returns what a player is in a group. The answer is kept until they leave, and a
	failure is not.

	@param player Player -- The player
	@param groupId number -- The group
	@return GroupStanding? -- Their standing, or nothing when Roblox did not say
	@error Bad arguments -- Raised when it is no player, or no group id
	@yields
]]
function Authorization.GetGroupStandingAsync(player: Player, groupId: number): GroupStanding?
	expectPlayer(player, "GetGroupStandingAsync")
	assert(
		type(groupId) == "number" and groupId % 1 == 0 and groupId > 0,
		"Authorization.GetGroupStandingAsync expects a group id"
	)

	const known = standingsOf(player)

	if known[groupId] then
		return known[groupId]
	end

	const succeeded, answer = pcall(Platform.GetRolesInGroupAsync, player.UserId, groupId)
	const standing = if succeeded then readStanding(answer) else nil

	if not standing then
		logger:Warn(
			`the group {groupId} of {player.Name} could not be read: {if succeeded
				then "the answer makes no sense"
				else tostring(answer)}`
		)
		return nil
	end

	known[groupId] = standing

	return standing
end

--[[
	Tells whether a player is in a group. When Roblox does not say, the answer is no.

	@param player Player -- The player
	@param groupId number -- The group
	@param minimumRank number? -- The lowest rank in the group that counts, or nothing for every member
	@return boolean -- Whether they are
	@error Bad arguments -- Raised when an argument cannot be used
	@yields
]]
function Authorization.InGroupAsync(player: Player, groupId: number, minimumRank: number?): boolean
	expectPlayer(player, "InGroupAsync")
	assert(
		type(groupId) == "number" and groupId % 1 == 0 and groupId > 0,
		"Authorization.InGroupAsync expects a group id"
	)
	assert(
		minimumRank == nil or Ranks.Is(minimumRank),
		"Authorization.InGroupAsync expects a number as the rank, or nothing"
	)

	const standing = Authorization.GetGroupStandingAsync(player, groupId)

	if not standing or not standing.IsMember then
		return false
	elseif not minimumRank then
		return true
	end

	for _, rank in standing.Ranks do
		if rank >= minimumRank then
			return true
		end
	end

	return false
end

-- // INITIALIZATION // --
return (table.freeze(setmetatable(Authorization, { __index = SharedAuthorization })) :: any) :: Authorization
