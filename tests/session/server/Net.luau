-- // VARIABLES // --
-- | Services | --
const Players = game:GetService("Players")
const Workspace = game:GetService("Workspace")

-- | Modules | --
const Cases = require("@game/ReplicatedStorage/TwillTests/Cases")
const Remotes = require("@game/ReplicatedStorage/TwillTests/Remotes")
const Twill = require("@game/ServerScriptService/Twill")

const Net = Twill.Net

-- | State Management | --
const heard: { [string]: { string } } = {}

-- // FUNCTIONS // --
--[[
	Answers nothing but a refusal.

	@return boolean -- Always false
]]
const function refuse(): boolean
	return false
end

--[[
	Writes down who called with what.

	@param player Player -- Who called
	@param text string -- What they said
]]
const function record(player: Player, text: string)
	const list = heard[player.Name] or {}
	heard[player.Name] = list
	table.insert(list, text)
end

-- // INITIALIZATION // --
Net.Handle(Remotes.Record, record, { Rate = 200 })
Net.Handle(Remotes.Loose, record, { Rate = 100 })
Net.Handle(Remotes.Differs, record)

Net.Handle(Remotes.Double, function(_, number: number): number
	return number * 2
end, {
	Rate = 100,
	Reject = function(): number
		return 0
	end,
})

Net.Handle(Remotes.Refusing, function(): string
	return "handled"
end, {
	Rate = 100,
	Schema = { { "integer", 0, 10 } },
	Validate = function(_, number: number): boolean
		assert(number ~= 3, "deliberate")
		return number ~= 2
	end,
	Reject = function(player: Player, number: number): string
		assert(number ~= 4 and number ~= 20, "deliberate")
		return `{player.Name} {number}`
	end,
})

Net.Handle(Remotes.Failing, function()
	error("deliberate")
end, {
	Reject = function(): string
		return "rejected"
	end,
})

Net.Handle(Remotes.Broken, function(): any
	return "no number"
end, { Reject = refuse })

Net.Handle(Remotes.Slow, function(_, tenths: number): boolean
	task.wait(tenths / 10)
	return true
end, { Rate = 100, Reject = refuse })

Net.Handle(Remotes.Rare, function(): boolean
	return true
end, { Rate = 0.1, Reject = refuse })

Net.Handle(Remotes.Ranked, function(): string
	return "allowed"
end, {
	Rate = 100,
	MinimumRank = 50,
	Reject = function(): string
		return "rejected"
	end,
})

Net.Handle(Remotes.Echo, function(_, value: any): any
	return value
end, { Rate = 100, Reject = refuse })

Net.Handle(Remotes.Name, function(_, part: BasePart?): string?
	return if part then part.Name else nil
end, {
	Rate = 100,
	Reject = function() end,
})

Net.Handle(Remotes.Start, function(player: Player, what: string)
	if what == "push" then
		for number = 1, 300 do
			Remotes.Push:FireClient(player, "in order", number)
		end

		Remotes.PushLoose:FireClient(player, 7)
	elseif what == "late" then
		const late = Remotes.DeclareLate()

		if not Net.IsHandled(late) then
			Net.Handle(late, function(caller: Player, value: any)
				record(caller, `late {value.Count}`)
			end)
		end
	elseif what == "large" then
		Remotes.Push:FireClient(player, string.rep("a", 60000), 1)
		Remotes.Push:FireClient(player, string.rep("b", 60000), 2)
	elseif what == "everyone" then
		Remotes.Push:FireClient(Players:GetPlayers(), `from {player.Name}`, 1)
	elseif what == "instances" then
		const here = Instance.new("Folder")
		here.Name = "TwillSeen"
		here.Parent = Workspace
		const hidden = Instance.new("Folder")
		Remotes.Point:FireClient(player, hidden)
		Remotes.Point:FireClient(player, here)
		Remotes.Point:FireClient(player, nil)
	end
end, { Rate = 100 })

return {
	["what the clients did wrong was refused and counted, and nothing else"] = function(test: Cases.Test)
		test.Eventually(function()
			const finished = heard

			for _, player in Players:GetPlayers() do
				const list = finished[player.Name]

				if not list or not table.find(list, "finished") then
					return false
				end
			end

			return true
		end, "every client finished", 25)

		const stats = Net.GetStats()
		const clients = #Players:GetPlayers()

		for reason, least in
			{ Unknown = 1, Channel = 1, Malformed = 3, Unreadable = 2, Budget = 1, Unserved = 1 } :: { [string]: number }
		do
			test.True(
				(stats.Refused[reason] or 0) >= least * clients,
				`{reason} was counted {stats.Refused[reason]} time(s)`
			)
		end

		test.Equal(stats.Remotes.TestRefusing.Refused, {
			Schema = 2 * clients,
			Validate = 3 * clients,
		}, "each refusal has its reason")
		test.Equal(stats.Remotes.TestDiffers, nil, "a remote that differs was never called")

		for name, list in heard do
			for index = 1, 60 do
				test.Equal(list[index], `call {index}`, `the calls of {name} came in order`)
			end

			test.True(table.find(list, "held before the network"), "a call made too early came too")
			const first = table.find(list, "late 1") or 0
			test.Equal(
				{ list[first], list[first + 1], list[first + 2] },
				{ "late 1", "late 2", "late 3" },
				"calls wait for a remote that the server declares later"
			)
			test.True(not table.find(list, "bad"), "a call that was refused never came")
		end
	end,
}
