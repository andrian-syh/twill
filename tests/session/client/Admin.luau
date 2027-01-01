-- // VARIABLES // --
-- | Services | --
const Players = game:GetService("Players")
const ReplicatedStorage = game:GetService("ReplicatedStorage")

-- | Modules | --
const Cases = require("@game/ReplicatedStorage/TwillTests/Cases")
const Remotes = require("@game/ReplicatedStorage/TwillTests/Remotes")
const Twill = require("@game/ReplicatedStorage/Twill")

const Admin = Twill.Admin
const Messages = Admin.Messages

-- | Configuration | --
const RESOLVED = 20
const PATIENT = 15

-- // FUNCTIONS // --
--[[
	Has the server give this player a rank.

	@param test Cases.Test -- The case
	@param rank number -- The rank
	@yields
]]
const function hold(test: Cases.Test, rank: number)
	Remotes.SetRank:Fire(rank)
	test.Eventually(function()
		return Twill.Authorization.GetRank(Players.LocalPlayer :: Player) == rank
	end, `the rank {rank} comes`, PATIENT)
end

--[[
	Sends a line to the server past the checks of this side, as a cheater does.

	@param text any -- The line
	@return any -- The answer
	@yields
]]
const function send(text: any): any
	task.wait(0.4)

	return (ReplicatedStorage :: any).CmdrClient.CmdrFunction:InvokeServer(text, { Data = 5 })
end

-- // INITIALIZATION // --
return {
	["the console opens for a rank, whatever a client does"] = function(test: Cases.Test)
		const player = Players.LocalPlayer :: Player
		test.Eventually(function()
			return Twill.Authorization.GetRank(player) > 0 or player:GetAttribute("TwillRank") == 0
		end, "a rank was decided", PATIENT)
		task.wait(0.5)
		local finished = 0

		for _ = 1, 2 do
			task.spawn(function()
				Admin.StartAsync()
				finished += 1
			end)
		end

		test.Eventually(function()
			return finished == 2
		end, "the console comes once, however often it is asked for", PATIENT)
		const cmdr = Admin.Cmdr
		test.Eventually(function()
			return cmdr.Registry:GetCommand("moderation") and cmdr.Registry:GetCommand("greet")
		end, "with the commands of Twill and of the game", PATIENT)

		hold(test, 40)
		test.Equal(
			cmdr.Dispatcher:EvaluateAndRun("greet Ann"),
			Messages.NotAllowedCommand,
			"a low rank is refused here"
		)
		test.Equal(send("greet Ann"), Messages.NotAllowedHere, "and on the server")
		player:SetAttribute("TwillRank", 1000)
		test.Equal(send("greet Ann"), Messages.NotAllowedHere, "also with a rank that it gave itself")

		hold(test, 60)
		test.Equal(cmdr.Dispatcher:EvaluateAndRun("greet Ann"), `hello Ann, from {player.Name}`, "a command runs")
		test.Equal(send("saveall"), "", "one that names this very rank does")

		for _, line in { "moderation kick #555 reason", "mod kick #555 reason" } do
			test.Equal(cmdr.Dispatcher:EvaluateAndRun(line), Messages.NotAllowedCommand, `'{line}' is refused here`)
			test.Equal(send(line), Messages.NotAllowedCommand, "and on the server, by each of its names")
		end

		test.Equal(send(5), Messages.NotText, "a number is no command")
		test.Equal(send(string.rep("a", 8001)), Messages.TooLong, "nor is a book")
		const said: { [string]: number } = {}

		for _ = 1, 30 do
			task.spawn(function()
				const answer = (ReplicatedStorage :: any).CmdrClient.CmdrFunction:InvokeServer("greet Ann")
				said[answer] = (said[answer] or 0) + 1
			end)
		end

		test.Eventually(function()
			return (said[Messages.TooFast] or 0) > 10
		end, "too many at once are refused", PATIENT)
		task.wait(1)
		hold(test, RESOLVED)
	end,
}
