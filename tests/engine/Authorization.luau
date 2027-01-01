-- // VARIABLES // --
-- | Services | --
const Players = game:GetService("Players")

-- | Modules | --
const Cases = require("@game/ReplicatedStorage/TwillTests/Cases")
const Ranks = require("@game/ServerScriptService/Twill/Authorization/Ranks")

-- // FUNCTIONS // --
--[[
	Makes something that holds a rank as a player does.

	@param userId number -- Its user id
	@param rank any -- What stands where its rank is
	@return any -- The stand-in, with its rank in Held.TwillRank
]]
const function standIn(userId: number, rank: any): any
	const player: any = { Name = `User{userId}`, UserId = userId, Parent = Players, Held = { TwillRank = rank } }

	function player.GetAttribute(self: any, name: string): any
		return self.Held[name]
	end

	function player.SetAttribute(self: any, name: string, value: any)
		self.Held[name] = value
	end

	return player
end

-- // INITIALIZATION // --
return {
	["a player starts with the rank of their user id, or the default"] = function(test: Cases.Test)
		const rules: Ranks.Rules = { Default = 5, Users = { [7] = 100, [8] = 0 }, Resolve = nil }

		for _, case in { { 7, 100 }, { 8, 0 }, { 9, 5 } } do
			const player = standIn(case[1], nil)
			Ranks.Decide(player, rules)
			test.Equal(player.Held.TwillRank, case[2], `user {case[1]}`)
		end

		for _, broken in { "99", 0 / 0, math.huge, true } :: { any } do
			const player = standIn(9, broken)
			Ranks.Decide(player, rules)
			test.Equal(player.Held.TwillRank, 5, `{tostring(broken)} is no rank`)
		end
	end,

	["a rank that was given before is not decided again"] = function(test: Cases.Test)
		const player = standIn(7, 3)
		local isAsked = false
		Ranks.Decide(player, {
			Default = 5,
			Users = { [7] = 100 },
			Resolve = function(): number
				isAsked = true
				return 50
			end,
		})
		test.True(player.Held.TwillRank == 3 and not isAsked, "it stays")
	end,

	["Resolve may take its time, and may leave the rank as it is"] = function(test: Cases.Test)
		const cases: { { any } } = {
			{ 50, 50 },
			{ 0, 0 },
			{ -1, -1 },
			{ nil, 5 },
			{ "50", 5 },
			{ 0 / 0, 5 },
			{ math.huge, 5 },
			{ true, 5 },
		}

		for index = 1, #cases do
			const player = standIn(9, nil)
			local during: any = nil
			Ranks.Decide(player, {
				Default = 5,
				Users = {},
				Resolve = function(): any
					task.wait()
					during = player.Held.TwillRank
					return cases[index][1]
				end,
			})
			test.Equal(during, 5, "they hold the first rank meanwhile")
			test.Equal(player.Held.TwillRank, cases[index][2], `case {index}`)
		end

		const player = standIn(9, nil)
		Ranks.Decide(player, {
			Default = 5,
			Users = {},
			Resolve = function(): number
				error("deliberate")
			end,
		})
		test.Equal(player.Held.TwillRank, 5, "a Resolve that fails changes nothing")
	end,

	["a rank that is given while Resolve runs stays"] = function(test: Cases.Test)
		for _, given in { 33, 5 } do
			const player = standIn(9, nil)
			Ranks.Decide(player, {
				Default = 5,
				Users = {},
				Resolve = function(): number
					Ranks.Set(player, given)
					task.wait()
					return 77
				end,
			})
			test.Equal(player.Held.TwillRank, given, `{given}, also when it is the one they had`)
		end
	end,

	["nothing is decided for who has left"] = function(test: Cases.Test)
		const player = standIn(9, nil)
		Ranks.Decide(player, {
			Default = 5,
			Users = {},
			Resolve = function(): number
				player.Parent = nil
				return 77
			end,
		})
		test.Equal(player.Held.TwillRank, 5, "it comes too late")
	end,
}
