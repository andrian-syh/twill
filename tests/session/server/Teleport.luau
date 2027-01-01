-- // VARIABLES // --
-- | Services | --
const Players = game:GetService("Players")
const Workspace = game:GetService("Workspace")

-- | Modules | --
const Cases = require("@game/ReplicatedStorage/TwillTests/Cases")
const Platform: any = require("@game/ServerScriptService/Twill/Platform")
const Twill = require("@game/ServerScriptService/Twill")

const Teleport = Twill.Teleport
const Token = Twill.Token

-- | Configuration | --
const PLACE = 4321
const PATIENT = 20

-- | State Management | --
local failAfterwards: any = nil

-- // FUNCTIONS // --
--[[
	Stands in for the teleports and the memory of Roblox until the case ends.

	@param test Cases.Test -- The case
	@return any -- What was sent in Sent, what memory holds in Kept, and problems to raise in Fail and FailMemory
]]
const function newWorld(test: Cases.Test): any
	const world: any = { Sent = {}, Kept = {}, Fail = {}, FailMemory = 0, Carried = nil }
	const before = table.clone(Platform)
	test.Finally(function()
		for name, value in before do
			Platform[name] = value
		end
	end)

	const function trip()
		task.wait()

		if world.FailMemory > 0 then
			world.FailMemory -= 1
			error("InvalidRequest: deliberate", 0)
		end
	end

	Platform.OpenMap = function(name: string): any
		test.Equal(name, "TwillTeleport", "the map that other servers read")
		return {
			GetAsync = function(_, key: string): any
				trip()
				return world.Kept[key]
			end,
			SetAsync = function(_, key: string, value: any)
				trip()
				world.Kept[key] = value
			end,
			RemoveAsync = function(_, key: string)
				trip()
				world.Kept[key] = nil
			end,
		}
	end
	Platform.TeleportAsync = function(placeId: number, players: { Player }, options: any)
		task.wait()
		const problem = table.remove(world.Fail, 1)

		if problem then
			error(problem, 0)
		end

		table.insert(world.Sent, { Place = placeId, Players = table.clone(players), Options = options })
	end
	Platform.OnTeleportFailed = function(callback: any)
		failAfterwards = callback
	end
	Platform.GetTeleportData = function(): any
		return world.Carried
	end

	return world
end

--[[
	Hears which players stay until the case ends.

	@param test Cases.Test -- The case
	@return { any } -- The player, the result, and why, for each
]]
const function hearFailures(test: Cases.Test): { any }
	const failures: { any } = {}
	const connection = Teleport.OnFailed:Connect(function(player: Player, result: any, problem: string)
		table.insert(failures, { player, result, problem })
	end)
	test.Finally(function()
		connection:Disconnect()
	end)

	return failures
end

-- // INITIALIZATION // --
return {
	["players are sent, each of them once"] = function(test: Cases.Test)
		const world = newWorld(test)
		const player = Players:GetPlayers()[1]
		test.Equal({ Teleport.SendAsync(PLACE, { player, player }) }, { true }, "it goes through")
		test.Equal(#world.Sent, 1, "in one call")
		test.Equal(world.Sent[1].Players, { player }, "with one player")
		test.Equal(world.Sent[1].Place, PLACE, "to the place")
		test.Equal({ Teleport.SendAsync(PLACE, {}) }, { false, "nobody to send" } :: { any }, "an empty list")
	end,

	["a reserved server has a code that leads there again"] = function(test: Cases.Test)
		const world = newWorld(test)
		const players = Players:GetPlayers()
		const isSent, code: any = Teleport.SendAsync(PLACE, players, { Reserve = true })
		test.True(isSent and code and world.Sent[1].Options.ReservedServerId == code, "it has an id of its own")
		test.Equal({ Teleport.SendAsync(PLACE, players, { AccessCode = code }) }, { true }, "others can follow")
		test.Equal(world.Sent[2].Options.ReservedServerId, code, "to the same server")
		Teleport.SendAsync(PLACE, players, { AccessCode = "an old code" })
		test.Equal(world.Sent[3].Options.ReservedServerAccessCode, "an old code", "a code of ReserveServerAsync works")
		Teleport.SendAsync(PLACE, players, { ServerId = "a-job" })
		test.Equal(world.Sent[4].Options.ServerInstanceId, "a-job", "one server can be named")
	end,

	["a call that fails is made again, unless it cannot pass"] = function(test: Cases.Test)
		const world = newWorld(test)
		const failures = hearFailures(test)
		const player = Players:GetPlayers()[1]
		world.Fail = { "deliberate", "deliberate" }
		test.True(Teleport.SendAsync(PLACE, { player }), "the third one goes through")
		test.Equal(#failures, 0, "nobody hears of the others")
		world.Fail = { "Invalid placeId" }
		test.Equal({ Teleport.SendAsync(PLACE, { player }) }, { false, "some not sent" } :: { any }, "a wrong place")
		test.Eventually(function()
			return #failures == 1
		end, "is told")
		test.Equal(failures[1], { player, Enum.TeleportResult.Failure, "Invalid placeId" }, "with who and why")
		test.Equal(#world.Fail, 0, "after one try")
	end,

	["a teleport that fails after it began is tried again"] = function(test: Cases.Test)
		const world = newWorld(test)
		const failures = hearFailures(test)
		const player = Players:GetPlayers()[1]
		Teleport.SendAsync(PLACE, { player })
		const options = world.Sent[1].Options
		task.spawn(failAfterwards, player, Enum.TeleportResult.Failure, "later", PLACE, options)
		test.Eventually(function()
			return #world.Sent == 2
		end, "another call", PATIENT)
		test.True(world.Sent[2].Options == options and #failures == 0, "to the same server")
		task.spawn(failAfterwards, player, Enum.TeleportResult.Unauthorized, "never", PLACE, options)
		test.Eventually(function()
			return #failures == 1
		end, "what cannot pass is told")
		test.True(#world.Sent == 2 and failures[1][2] == Enum.TeleportResult.Unauthorized, "and not tried")
		task.spawn(failAfterwards, player, Enum.TeleportResult.Failure, "a stranger", PLACE, options)
		task.wait(1.5)
		test.True(#world.Sent == 2 and #failures == 1, "a teleport that is not ours is left alone")

		Teleport.SendAsync(PLACE, { player })
		world.Fail = { "deliberate", "deliberate", "deliberate", "deliberate" }
		task.spawn(failAfterwards, player, Enum.TeleportResult.Failure, "later", PLACE, options)
		test.Eventually(function()
			return #failures == 2
		end, "it gives up in the end", PATIENT)
		test.Equal(#world.Fail, 0, "after five tries in all")
	end,

	["what a player carries is handed over once"] = function(test: Cases.Test)
		const world = newWorld(test)
		const player = Players:GetPlayers()[1]
		const key = tostring(player.UserId)
		Twill.Scope.Player(player):Clean()
		test.True(Teleport.SendAsync(PLACE, { player }, { Data = { Mode = "ranked" } }), "it goes through")
		const ticket = world.Sent[1].Options:GetTeleportData()
		test.True(ticket.__twillTicket and ticket.Mode == nil, "the client carries a ticket only")
		test.Equal({ Teleport.ReceiveAsync(player) }, { nil, "none" } :: { any }, "somebody without one")
		world.Carried = ticket
		world.FailMemory = 1
		test.Equal({ Teleport.ReceiveAsync(player) }, { nil, "unreachable" } :: { any }, "memory is silent")
		test.Equal({ Teleport.ReceiveAsync(player) }, { { Mode = "ranked" } } :: { any }, "then it answers")
		test.Equal({ Teleport.ReceiveAsync(player) }, { nil, "taken" } :: { any }, "once")
		test.Eventually(function()
			return world.Kept[key] == nil
		end, "and nothing stays behind")
		Twill.Scope.Player(player):Clean()
		test.Equal({ Teleport.ReceiveAsync(player) }, { nil, "missing" } :: { any }, "the same ticket later")
	end,

	["a ticket that is not good gives nothing"] = function(test: Cases.Test)
		const world = newWorld(test)
		const player = Players:GetPlayers()[1]
		const key = tostring(player.UserId)
		const audience = "twill.teleport"
		world.Kept[key] = { Id = "right", Data = "secret" }
		const cases: { { any } } = {
			{ "text", "none" },
			{ { __twillTicket = 5 }, "none" },
			{ { __twillTicket = "nonsense" }, "malformed" },
			{ { __twillTicket = `{Token.Issue(audience, { Id = "right" })}0` }, "forged" },
			{ { __twillTicket = Token.Issue("other", { Id = "right" }) }, "wrong audience" },
			{ { __twillTicket = Token.Issue(audience, "right") }, "malformed" },
			{ { __twillTicket = Token.Issue(audience, { Id = "wrong" }) }, "missing" },
		}

		for index, case in cases do
			Twill.Scope.Player(player):Clean()
			world.Carried = case[1]
			test.Equal({ Teleport.ReceiveAsync(player) }, { nil, case[2] } :: { any }, `case {index}`)
		end

		test.True(world.Kept[key], "what is kept stays for the right one")
		Twill.Scope.Player(player):Clean()
	end,

	["nobody leaves when what they carry cannot be kept"] = function(test: Cases.Test)
		const world = newWorld(test)
		world.FailMemory = 1
		test.Equal(
			{ Teleport.SendAsync(PLACE, Players:GetPlayers(), { Data = 5 }) },
			{ false, "data not kept" } :: { any },
			"it says so"
		)
		test.Equal(#world.Sent, 0, "before anybody is sent")
	end,

	["wrong arguments are refused by name"] = function(test: Cases.Test)
		newWorld(test)
		const all: any = Teleport
		const players = Players:GetPlayers()

		for _, place in { "5", 0, 1.5, 0 / 0 } :: { any } do
			test.Raises(function()
				all.SendAsync(place, players)
			end, "Teleport.SendAsync expects the id of a place")
		end

		const wrong: { { any } } = {
			{ 5, nil, "expects a list of players" },
			{ { Workspace }, nil, "item 1 is none" },
			{ players, 5, "expects a table of options" },
			{ players, { Reserved = true }, "no option 'Reserved'" },
			{ players, { Reserve = 1 }, "Reserve of a teleport" },
			{ players, { AccessCode = "" }, "AccessCode of a teleport" },
			{ players, { Reserve = true, ServerId = "a" }, "takes one of" },
			{ players, { Data = { print } }, "cannot carry" },
		}

		for _, case in wrong do
			test.Raises(function()
				all.SendAsync(PLACE, case[1], case[2])
			end, case[3])
		end

		test.Raises(function()
			all.ReceiveAsync(Workspace)
		end, "Teleport.ReceiveAsync expects a player")
	end,
}
