-- // VARIABLES // --
-- | Modules | --
const Cases = require("../harness/Cases")
const Log = require("../../src/shared/Log")
const Signal = require("../../src/shared/Signal")

-- // FUNCTIONS // --
--[[
	Collects words in the order they are said.

	@return (word: string) -> () -- Says a word
	@return () -> string -- Everything said so far, joined by commas
]]
const function newDiary(): ((word: string) -> (), () -> string)
	const words: { string } = {}

	return function(word: string)
		table.insert(words, word)
	end, function(): string
		return table.concat(words, ",")
	end
end

--[[
	Fires a signal twice while its listeners let each other go and take each other
	back, and tells who was called.

	@param plans { { { Target: number, IsBack: boolean } } } -- What each listener does when it is called
	@return string -- The listeners in the order they were called
]]
const function playSignal(plans: { { { Target: number, IsBack: boolean } } }): string
	const signal = Signal.new()
	const say, said = newDiary()
	const connections: { any } = {}

	for index, plan in plans do
		connections[index] = signal:Connect(function()
			say(tostring(index))

			for _, step in plan do
				if step.IsBack then
					connections[step.Target]:Reconnect()
				else
					connections[step.Target]:Disconnect()
				end
			end
		end)
	end

	signal:Fire()
	say("again")
	signal:Fire()

	return `{said()} of {signal:Count()}`
end

--[[
	Tells who a signal should call, by the plainest list that keeps the promise: a
	firing calls whoever listened when it began and has not left since.

	@param plans { { { Target: number, IsBack: boolean } } } -- What each listener does when it is called
	@return string -- The listeners in the order they have to be called
]]
const function playList(plans: { { { Target: number, IsBack: boolean } } }): string
	const say, said = newDiary()
	const list: { { Index: number } } = {}
	const places: { [number]: { Index: number } } = {}

	const function join(index: number)
		if not places[index] then
			places[index] = { Index = index }
			table.insert(list, places[index])
		end
	end

	const function leave(index: number)
		if places[index] then
			table.remove(list, table.find(list, places[index]))
			places[index] = nil
		end
	end

	const function fire()
		for _, place in table.clone(list) do
			if places[place.Index] ~= place then
				continue
			end

			say(tostring(place.Index))

			for _, step in plans[place.Index] do
				if step.IsBack then
					join(step.Target)
				else
					leave(step.Target)
				end
			end
		end
	end

	for index in plans do
		join(index)
	end

	fire()
	say("again")
	fire()

	return `{said()} of {#list}`
end

-- // INITIALIZATION // --
return {
	["listeners run in the order they connected, with what was fired"] = function(test: Cases.Test)
		const signal = Signal.new()
		const say, said = newDiary()

		signal:Connect(function(word: string, count: number)
			say(`a {word} {count}`)
		end)
		signal:Connect(function(word: string, count: number)
			say(`b {word} {count}`)
		end)
		signal:Fire("coin", 2)

		test.Equal(said(), "a coin 2,b coin 2", "both heard it, in order")
	end,

	["a disconnected listener is not called, and counts again once reconnected"] = function(test: Cases.Test)
		const signal = Signal.new()
		local calls = 0
		const connection = signal:Connect(function()
			calls += 1
		end)

		connection:Disconnect()
		connection:Disconnect()
		signal:Fire()
		test.Equal(calls, 0, "it was let go")
		test.Equal(signal:Count(), 0, "letting go twice counts once")
		test.Equal(connection.Connected, false, "the connection says so")

		connection:Reconnect()
		connection:Reconnect()
		signal:Fire()
		test.Equal(calls, 1, "it is called once after coming back")
		test.Equal(signal:Count(), 1, "coming back twice counts once")
	end,

	["a listener that raises is reported, and the rest still run"] = function(test: Cases.Test)
		const signal = Signal.new()
		const say, said = newDiary()
		local report = ""

		Log.SetErrorHandler(function(_scope: string, message: any)
			report = tostring(message)
		end)
		test.Finally(function()
			Log.SetErrorHandler(nil)
		end)

		signal:Connect(function()
			say("before")
		end)
		signal:Connect(function()
			error("deliberate")
		end)
		signal:Connect(function()
			say("after")
		end)
		signal:Fire()
		signal:Fire()

		test.Equal(said(), "before,after,before,after", "nobody was skipped, twice")
		test.True(string.find(report, "deliberate", 1, true), "the failure was reported")
	end,

	["a listener that yields holds nobody up, and finishes later"] = function(test: Cases.Test)
		const signal = Signal.new()
		const say, said = newDiary()

		signal:Connect(function()
			say("slow")
			task.wait(0.05)
			say("done")
		end)
		signal:Connect(function()
			say("fast")
		end)
		signal:Fire()

		test.Equal(said(), "slow,fast", "the second did not wait")
		test.Eventually(function()
			return said() == "slow,fast,done"
		end, "the first finished")
	end,

	["a listener connected during a firing waits for the next one"] = function(test: Cases.Test)
		const signal = Signal.new()
		local late = 0

		signal:Once(function()
			signal:Connect(function()
				late += 1
			end)
		end)

		signal:Fire()
		test.Equal(late, 0, "it sat the first one out")
		signal:Fire()
		test.Equal(late, 1, "it heard the second one")
	end,

	["a listener let go during a firing is not reached"] = function(test: Cases.Test)
		const signal = Signal.new()
		const say, said = newDiary()
		local second: any = nil
		local last: any = nil

		signal:Connect(function()
			second:Disconnect()
			last:Disconnect()
			say("first")
		end)
		second = signal:Connect(function()
			say("second")
		end)
		signal:Connect(function()
			say("third")
		end)
		last = signal:Connect(function()
			say("last")
		end)
		signal:Fire()

		test.Equal(said(), "first,third", "only those still listening ran")
	end,

	["moving the next listener to the back skips only that one"] = function(test: Cases.Test)
		const signal = Signal.new()
		const say, said = newDiary()
		local second: any = nil

		signal:Connect(function()
			say("first")
			second:Disconnect()
			second:Reconnect()
		end)
		second = signal:Connect(function()
			say("second")
		end)
		signal:Connect(function()
			say("third")
		end)
		signal:Fire()

		test.Equal(said(), "first,third", "the third was still reached")
	end,

	["firing from inside a listener runs there and then, up to a limit"] = function(test: Cases.Test)
		const signal = Signal.new()
		const say, said = newDiary()

		signal:Connect(function(depth: number)
			say(`in{depth}`)

			if depth < 3 then
				signal:Fire(depth + 1)
			end

			say(`out{depth}`)
		end)
		signal:Fire(1)
		test.Equal(said(), "in1,in2,in3,out3,out2,out1", "each level finished inside the one above")

		const endless = Signal.new()
		local calls = 0
		local refusal = ""

		endless:Connect(function()
			calls += 1

			const succeeded, problem = pcall(function()
				endless:Fire()
			end)

			if not succeeded then
				refusal = tostring(problem)
			end
		end)
		endless:Fire()

		test.Equal(calls, 50, "it stopped at the limit")
		test.True(string.find(refusal, "50 levels deep", 1, true), "the refusal says why")

		endless:Fire()
		test.Equal(calls, 100, "the signal works again afterwards")
	end,

	["a one-shot listener runs once and lets itself go"] = function(test: Cases.Test)
		const signal = Signal.new()
		local calls = 0

		signal:Once(function()
			calls += 1
			signal:Fire()
		end)
		signal:Fire()
		signal:Fire()

		test.Equal(calls, 1, "it ran once, also when it fires the signal itself")
		test.True(signal:IsEmpty(), "nothing is left")
	end,

	["a wait returns what was fired, and leaves nothing behind"] = function(test: Cases.Test)
		const signal = Signal.new()
		local word: any = nil
		local count: any = nil

		task.spawn(function()
			word, count = signal:Wait()
		end)
		test.Equal(signal:Count(), 1, "a wait counts as listening")
		signal:Fire("coin", 2)

		test.Equal(word, "coin", "the first value came through")
		test.Equal(count, 2, "the second value came through")
		test.True(signal:IsEmpty(), "nothing is left")
	end,

	["a wait gives up with nothing when its time runs out"] = function(test: Cases.Test)
		const signal = Signal.new()
		const values = table.pack(signal:Wait(0.05))

		test.Equal(values.n, 0, "it returned no values")
		test.True(signal:IsEmpty(), "nothing is left")
	end,

	["a wait refuses a time that is no number of seconds"] = function(test: Cases.Test)
		const signal = Signal.new()

		for _, timeout in { "1", -1, 0 / 0 } :: { any } do
			test.Raises(function()
				signal:Wait(timeout)
			end, "seconds")
		end

		test.True(signal:IsEmpty(), "a refused wait does not listen")
	end,

	["destroying a signal wakes its waits once, and never again"] = function(test: Cases.Test)
		const signal = Signal.new()
		const other = Signal.new()
		local isAwake = false
		local waited = 0

		task.spawn(function()
			signal:Wait(0.05)
			isAwake = true

			const start = os.clock()
			other:Wait(0.2)
			waited = os.clock() - start
		end)
		signal:Destroy()
		test.True(isAwake, "the wait ended at once")
		test.Eventually(function()
			return waited > 0
		end, "the later wait ended")
		test.True(waited > 0.15, "the old timeout did not end the later wait")
	end,

	["letting every listener go keeps the signal usable"] = function(test: Cases.Test)
		const signal = Signal.new()
		local calls = 0
		const connection = signal:Connect(function()
			calls += 1
		end)

		signal:DisconnectAll()
		signal:Fire()
		test.Equal(calls, 0, "nobody is listening")
		test.Equal(connection.Connected, false, "the connection knows it")

		connection:Reconnect()
		signal:Fire()
		test.Equal(calls, 1, "it takes listeners again")
	end,

	["a destroyed signal refuses every use, and names the call"] = function(test: Cases.Test)
		const signal: any = Signal.new()
		const connection = signal:Connect(function() end)

		signal:Destroy()
		signal:Destroy()
		test.True(signal:IsDestroyed(), "it says so")

		for _, method in { "Connect", "Once", "Wait", "Fire" } do
			test.Raises(function()
				signal[method](signal, function() end)
			end, `Signal:{method}`)
		end

		test.Raises(function()
			connection:Reconnect()
		end, "Connection:Reconnect")
	end,

	["connecting something that is no function is refused"] = function(test: Cases.Test)
		const signal: any = Signal.new()

		test.Raises(function()
			signal:Connect(5)
		end, "Signal:Connect expects a function")
		test.Raises(function()
			signal:Once(nil)
		end, "Signal:Once expects a function")
	end,

	["a signal is told apart from anything else"] = function(test: Cases.Test)
		test.True(Signal.Is(Signal.new()), "a signal is one")
		test.True(not Signal.Is({}) and not Signal.Is(nil) and not Signal.Is(5), "nothing else is")
		test.Raises(function()
			Signal.Wrap({} :: any)
		end, "Signal.Wrap expects an engine signal")
	end,

	["any mix of leaving and coming back during a firing matches a plain list"] = function(test: Cases.Test)
		local seed = 7

		const function random(size: number): number
			seed = (seed * 1103515245 + 12345) % 2 ^ 31
			return seed // 65536 % size + 1
		end

		for round = 1, 3000 do
			const size = 3 + random(4)
			const plans: { { { Target: number, IsBack: boolean } } } = {}

			for index = 1, size do
				plans[index] = {}
			end

			for _ = 1, 2 + random(4) do
				const actor = if random(3) == 1 then random(size) else 1
				table.insert(plans[actor], { Target = random(size), IsBack = random(2) == 1 })
			end

			test.Equal(playSignal(plans), playList(plans), `round {round}`)
		end
	end,

	["a wait where nothing may wait is refused, and listens to nothing"] = function(test: Cases.Test)
		const signal = Signal.new()
		const proxy: any = setmetatable({}, {
			__index = function()
				return signal:Wait()
			end,
		})

		test.Raises(function()
			return proxy.anything
		end, "Signal:Wait was called where a thread cannot wait")
		test.True(signal:IsEmpty(), "no listener stays behind")
	end,
}
