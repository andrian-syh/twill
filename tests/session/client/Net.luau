-- // VARIABLES // --
-- | Services | --
const Players = game:GetService("Players")
const Workspace = game:GetService("Workspace")

-- | Modules | --
const Cases = require("@game/ReplicatedStorage/TwillTests/Cases")
const Hub = require("@game/ReplicatedStorage/Twill/Net/Hub")
const Remotes = require("@game/ReplicatedStorage/TwillTests/Remotes")
const Twill = require("@game/ReplicatedStorage/Twill")

const Net = Twill.Net
const Types = Net.Types

-- // FUNCTIONS // --
--[[
	Collects what the server pushes until the case ends.

	@param test Cases.Test -- The case
	@return { { any } } -- The arguments of each call
]]
const function collectPushes(test: Cases.Test): { { any } }
	const pushes: { { any } } = {}
	const connection = Remotes.Push:Connect(function(text: string, number: number)
		table.insert(pushes, { text, number })
	end)
	test.Finally(function()
		connection:Disconnect()
	end)

	return pushes
end

--[[
	Sends bytes to the server without Net, as a cheater can.

	@param isUnreliable boolean -- Which channel
	@param payload any -- The bytes, or something else
	@param refs any? -- The instances, or something else
]]
const function cheat(isUnreliable: boolean, payload: any, refs: any?)
	const channel: any = Hub.Home:WaitForChild(if isUnreliable then Hub.Unreliable else Hub.Reliable)
	channel:FireServer(payload, refs)
end

--[[
	Returns the number of a remote as one byte.

	@param remote any -- The remote
	@return string -- The byte
]]
const function idOf(remote: any): string
	return string.char(remote.Id)
end

-- // INITIALIZATION // --
const wasHeld = Remotes.Record:Fire("call 1")

for index = 2, 60 do
	Remotes.Record:Fire(`call {index}`)
end

Remotes.Record:Fire("held before the network")

return {
	["it gets ready, and a call made too early is kept"] = function(test: Cases.Test)
		test.True(wasHeld, "the call is on its way")
		test.True(Net.WaitForReady(20) and Net.IsReady(), "the network is up")
		local isCalled = false
		Net.OnReady(function()
			isCalled = true
		end)
		test.True(isCalled, "a callback runs at once then")
	end,

	["a question is answered, refused, or says why it was not"] = function(test: Cases.Test)
		const name = (Players.LocalPlayer :: Player).Name
		const cases: { { any } } = {
			{ { Remotes.Double:AskAsync(21) }, { "Answered", 42 } },
			{ { Remotes.Refusing:AskAsync(1) }, { "Answered", "handled" } },
			{ { Remotes.Refusing:AskAsync(11) }, { "Refused", `{name} 11` } },
			{ { Remotes.Refusing:AskAsync(20) }, { "Refused" } },
			{ { Remotes.Refusing:AskAsync(2) }, { "Refused", `{name} 2` } },
			{ { Remotes.Refusing:AskAsync(3) }, { "Refused", `{name} 3` } },
			{ { Remotes.Refusing:AskAsync(2) }, { "Refused", `{name} 2` } },
			{ { Remotes.Refusing:AskAsync(4) }, { "Answered", "handled" } },
			{ { Remotes.Failing:AskAsync() }, { "Refused", "rejected" } },
			{ { Remotes.Broken:AskAsync() }, { "Refused" } },
			{ { Remotes.Unserved:AskAsync() }, { "Refused" } },
			{ { Remotes.Double:AskAsync(0.5) }, { "Unsent" } },
		}

		for index, case in cases do
			test.Equal(case[1], case[2], `question {index}`)
		end

		test.Equal({ Remotes.Rare:AskAsync() }, { "Answered", true }, "the first of a rare one")
		test.Equal({ Remotes.Rare:AskAsync() }, { "Refused" }, "the second is too soon")
		test.Raises(function()
			Remotes.Record:AskAsync("x")
		end, "declared without an answer")
	end,

	["many questions are open at once, and each gets its own answer"] = function(test: Cases.Test)
		const answers: { any } = {}
		local finished = 0

		for index = 1, 50 do
			task.spawn(function()
				answers[index] = { Remotes.Double:AskAsync(index) }
				finished += 1
			end)
		end

		test.Eventually(function()
			return finished == 50
		end, "all of them end", 12)

		for index = 1, 50 do
			test.Equal(answers[index], { "Answered", index * 2 }, `question {index}`)
		end
	end,

	["a slow answer holds nobody up, and only so many may be open"] = function(test: Cases.Test)
		const outcomes: { [string]: number } = {}

		const function ask(count: number)
			for _ = 1, count do
				task.spawn(function()
					const outcome = Remotes.Slow:AskAsync(30)
					outcomes[outcome] = (outcomes[outcome] or 0) + 1
				end)
			end
		end

		task.wait(3)
		ask(15)
		test.Equal(Remotes.Double:AskAsync(1), "Answered", "another question passes")
		test.True(not outcomes.Answered, "while the slow ones wait")
		ask(5)
		test.Eventually(function()
			return (outcomes.Answered or 0) + (outcomes.Refused or 0) == 20
		end, "all of them end", 12)
		test.Equal(outcomes, { Answered = 16, Refused = 4 }, "sixteen at a time")
	end,

	["a handler that takes too long is answered in its place"] = function(test: Cases.Test)
		const started = os.clock()
		const outcome = Remotes.Slow:AskAsync(120)
		test.Equal(outcome, "Refused", "the server says so before the client gives up")
		test.True(os.clock() - started < 13, "in time")
	end,

	["a call to a remote the server has not declared yet waits for it"] = function(test: Cases.Test)
		const late = Remotes.DeclareLate()
		const value = { Count = 0 }

		for count = 1, 3 do
			value.Count = count
			test.True(late:Fire(value), "it is kept")
		end

		value.Count = 99
		Remotes.Start:Fire("late")
		test.Eventually(function()
			return late.Id
		end, "the server declares it", 12)
	end,

	["a table arrives as it was when it was sent"] = function(test: Cases.Test)
		const value = { Coins = 5, List = { 1, 2 }, At = Vector3.new(1, 2, 3) }
		local answer: any = nil
		task.spawn(function()
			answer = { Remotes.Echo:AskAsync(value) }
		end)
		value.Coins = 99
		test.Eventually(function()
			return answer
		end, "it is answered", 12)
		test.Equal(
			answer,
			{ "Answered", { Coins = 5, List = { 1, 2 }, At = Vector3.new(1, 2, 3) } },
			"before the change"
		)
	end,

	["calls of the server come in order, and are not lost in a crowd"] = function(test: Cases.Test)
		const pushes = collectPushes(test)
		local loose: any = nil
		const connection = Remotes.PushLoose:Connect(function(number: number)
			loose = number
		end)
		test.Finally(function()
			connection:Disconnect()
		end)
		Remotes.Start:Fire("push")
		test.Eventually(function()
			local count = 0

			for _, push in pushes do
				count += if push[1] == "in order" then 1 else 0
			end

			return count >= 300
		end, "all of them come", 12)
		local last = 0

		for _, push in pushes do
			if push[1] == "in order" then
				last += 1
				test.Equal(push[2], last, "one after the other")
			end
		end

		test.True(loose == nil or loose == 7, "an unreliable one comes as it was, or not")
	end,

	["a long call of the server gets a message of its own"] = function(test: Cases.Test)
		const pushes = collectPushes(test)
		Remotes.Start:Fire("large")
		test.Eventually(function()
			local count = 0

			for _, push in pushes do
				count += if #push[1] == 60000 then 1 else 0
			end

			return count == 2
		end, "both come", 12)
	end,

	["a call to several players reaches each of them"] = function(test: Cases.Test)
		const pushes = collectPushes(test)
		const name = (Players.LocalPlayer :: Player).Name
		Remotes.Start:Fire("everyone")
		test.Eventually(function()
			for _, push in pushes do
				if push[1] == `from {name}` then
					return true
				end
			end

			return false
		end, "also the one who asked for it", 12)
	end,

	["an instance that is not here arrives as nothing"] = function(test: Cases.Test)
		const points: { any } = {}
		const connection = Remotes.Point:Connect(function(instance: Instance?)
			table.insert(points, instance or false)
		end)
		test.Finally(function()
			connection:Disconnect()
		end)
		Remotes.Start:Fire("instances")
		test.Eventually(function()
			return #points >= 3
		end, "all three come", 12)
		test.Equal(points[1], false, "one the client cannot see")
		test.True(points[2] == false or points[2].Name == "TwillSeen", "one it can see, once it is here")
		test.Equal(points[3], false, "nothing at all")

		const mine = Instance.new("Part")
		test.Equal({ Remotes.Name:AskAsync(mine) }, { "Answered" }, "the server cannot see one of the client")
		mine:Destroy()
	end,

	["it can listen once, wait, and give up"] = function(test: Cases.Test)
		local calls = 0
		Remotes.Push:Once(function()
			calls += 1
		end)
		task.delay(0.1, function()
			Remotes.Start:Fire("everyone")
			Remotes.Start:Fire("everyone")
		end)
		const text = Remotes.Push:Wait(12)
		test.True(type(text) == "string", "it heard one")
		task.wait(0.5)
		test.Equal(calls, 1, "once is once")
		test.Equal(Remotes.PushLoose:Wait(0.2), nil, "it gives up")
	end,

	["a remote that the server declares in another way stays silent"] = function(test: Cases.Test)
		Net.WaitForReady(20)
		test.True(not Remotes.Differs:Fire(5), "it says so")
		test.True(not (Remotes.Differs :: any).Id, "it has no number")
	end,

	["what is too long for a message is refused here"] = function(test: Cases.Test)
		test.True(not Remotes.Record:Fire(string.rep("a", 16500)), "a reliable one")
		test.True(not Remotes.Loose:Fire(string.rep("a", 900)), "an unreliable one")
		test.True(not Remotes.Record:Fire(5), "and a value of another type")
		test.Raises(function()
			Remotes.Record:FireClient(Players.LocalPlayer :: Player, "x")
		end, "for the server only")
	end,

	["a cheater is refused, and the honest calls go on"] = function(test: Cases.Test)
		Net.WaitForReady(20)
		const record = idOf(Remotes.Record)
		const double = idOf(Remotes.Double)
		const bytes: { string } = {
			"\255\255\255\255\255\255",
			`{record}\0\200`,
			`{record}\0\4\9bad`,
			`{record}\0\5\4bad\255`,
			"\250\1\0\0",
			"\0\0\0",
			`{double}\0\0`,
			`{double}\0\3\1\0\1`,
			`{record}\255\255\255\255\127\0`,
		}

		for _, text in bytes do
			cheat(false, buffer.fromstring(text))
		end

		cheat(false, "no buffer")
		cheat(false, nil)
		cheat(false, buffer.create(1), 5)
		cheat(false, buffer.create(1), { "no instance" })
		cheat(false, buffer.create(1), { Hidden = Workspace })
		cheat(true, buffer.fromstring(`{record}\0\4\3bad`))
		cheat(false, buffer.fromstring(string.rep("\250\1\0\0", 300)))
		test.Eventually(function()
			return Remotes.Double:AskAsync(4) == "Answered"
		end, "an honest question is answered", 12)

		for _ = 1, 12 do
			cheat(false, buffer.create(8000))
		end

		task.wait(4)
		test.Eventually(function()
			return Remotes.Double:AskAsync(4) == "Answered"
		end, "also after a flood", 20)
		Remotes.Record:Fire("finished")
	end,

	["it counts what it sent and heard"] = function(test: Cases.Test)
		Net.WaitForReady(20)
		Remotes.Double:AskAsync(1)
		const stats = Net.GetStats()
		test.True(stats.Seconds > 0 and stats.Sent.Bytes > 0 and stats.Received.Messages > 0, "in total")
		test.True(stats.Remotes.TestDouble.Sent.Calls > 0, "for each remote")
		test.True(stats.Remotes["(replies)"].Received.Calls > 0, "and the answers")
		test.True(Net.List().TestDouble, "it lists what is declared")
		test.True(Types.Is(Types.String), "and knows the types")
	end,
}
