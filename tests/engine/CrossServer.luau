-- // VARIABLES // --
-- | Services | --
const HttpService = game:GetService("HttpService")

-- | Modules | --
const Cases = require("@game/ReplicatedStorage/TwillTests/Cases")
const Platform: any = require("@game/ServerScriptService/Twill/Platform")
const Twill = require("@game/ServerScriptService/Twill")

const CrossServer = Twill.CrossServer

-- // FUNCTIONS // --
--[[
	Answers for a service of Roblox until the case ends.

	@param test Cases.Test -- The case
	@param name string -- The function of Platform
	@param answer (...any) -> ...any -- What it does
]]
const function answerWith(test: Cases.Test, name: string, answer: (...any) -> ...any)
	const before = Platform[name]
	Platform[name] = answer
	test.Finally(function()
		Platform[name] = before
	end)
end

--[[
	Opens a map that is kept here.

	@param test Cases.Test -- The case
	@return any -- The map
	@return any -- What it holds, and what goes wrong: Kept, and Fail as a list of problems
]]
const function newMap(test: Cases.Test): (any, any)
	const state: any = { Kept = {}, Expiry = {}, Fail = {}, Calls = 0 }
	const backing: any = {}

	const function trip()
		state.Calls += 1
		task.wait()
		const problem = table.remove(state.Fail, 1)

		if problem then
			error(problem, 0)
		end
	end

	function backing.GetAsync(_, key: string): any
		trip()
		return state.Kept[key]
	end

	function backing.SetAsync(_, key: string, value: any, expiry: number)
		trip()
		state.Kept[key], state.Expiry[key] = value, expiry
	end

	function backing.UpdateAsync(_, key: string, transform: (any) -> any, expiry: number): any
		trip()
		transform("a value that changed meanwhile")
		const value = transform(state.Kept[key])

		if value == nil then
			return nil
		end

		state.Kept[key], state.Expiry[key] = value, expiry
		return value
	end

	function backing.RemoveAsync(_, key: string)
		trip()
		state.Kept[key] = nil
	end

	answerWith(test, "OpenMap", function(name: string): any
		test.Equal(name, "Lobbies", "the name")
		return backing
	end)

	return CrossServer.Map("Lobbies"), state
end

-- // INITIALIZATION // --
return {
	["a message is sent, again when it fails"] = function(test: Cases.Test)
		const sent: { any } = {}
		local failures = 2
		answerWith(test, "PublishAsync", function(topic: string, message: any)
			task.wait()

			if failures > 0 then
				failures -= 1
				error("deliberate", 0)
			end

			table.insert(sent, { topic, message })
		end)
		const before = CrossServer.Usage().Publish
		test.True(CrossServer.PublishAsync("News", { Text = "hi" }), "it goes through")
		test.Equal(sent, { { "News", { Text = "hi" } } } :: { any }, "once")
		test.Equal(CrossServer.Usage().Publish - before, 3, "each try counts")
		failures = 3
		test.Equal(CrossServer.PublishAsync("News", 5), false, "three failures are enough")
		test.Equal(#sent, 1, "nothing was sent")
	end,

	["a failure that cannot pass is not tried again"] = function(test: Cases.Test)
		const map, state = newMap(test)
		state.Fail = { "ItemValueSizeTooLarge: too large" }
		test.Equal(map:SetAsync("a", 1, 60), false, "it says no")
		test.Equal(state.Calls, 1, "after one try")
	end,

	["a listener hears, until it stops"] = function(test: Cases.Test)
		local hear: any = nil
		local stops = 0
		answerWith(test, "SubscribeAsync", function(topic: string, callback: (any) -> ()): any
			test.Equal(topic, "News", "the topic")
			task.wait()
			hear = callback
			return {
				Disconnect = function()
					stops += 1
				end,
			}
		end)
		const heard: { any } = {}
		const before = CrossServer.Usage().Listening
		const bag = Twill.Bag.new()
		const connection: any = CrossServer.SubscribeAsync("News", function(data: any, sent: number)
			table.insert(heard, { data, sent })
			assert(data ~= "bad", "deliberate")
		end, bag)
		test.True(connection and connection.Connected, "it listens")
		hear({ Data = "bad", Sent = 1 })
		hear({ Data = "good", Sent = 2 })
		test.Equal(heard, { { "bad", 1 }, { "good", 2 } } :: { any }, "a listener that fails hears the next one")
		test.Equal(CrossServer.Usage().Listening - before, 1, "it counts")
		bag:Destroy()
		test.True(stops == 1 and not connection.Connected, "the bag stops it")
		connection:Disconnect()
		hear({ Data = "late", Sent = 3 })
		test.True(stops == 1 and #heard == 2, "once, and nothing is heard after it")
		test.Equal(CrossServer.Usage().Listening, before, "its place is free")

		const own: any = CrossServer.SubscribeAsync("News", function() end)
		own:Disconnect()
		test.True(stops == 2 and CrossServer.Usage().Listening == before, "it stops without a bag too")
	end,

	["a bag that closes while Roblox decides leaves nothing behind"] = function(test: Cases.Test)
		local stops = 0
		const bag = Twill.Bag.new()
		answerWith(test, "SubscribeAsync", function(): any
			bag:Destroy()
			task.wait()
			return {
				Disconnect = function()
					stops += 1
				end,
			}
		end)
		const before = CrossServer.Usage().Listening
		test.Equal(CrossServer.SubscribeAsync("News", function() end, bag), nil, "it does not listen")
		test.True(stops == 1 and CrossServer.Usage().Listening == before, "and lets go")
	end,

	["who cannot listen is told"] = function(test: Cases.Test)
		answerWith(test, "SubscribeAsync", function()
			error("deliberate", 0)
		end)
		const before = CrossServer.Usage().Listening
		const bag = Twill.Bag.new()
		test.Equal(CrossServer.SubscribeAsync("News", function() end, bag), nil, "with nothing")
		test.True(CrossServer.Usage().Listening == before and bag:IsEmpty(), "and nothing is kept")
	end,

	["memory is read, written, changed, and forgotten"] = function(test: Cases.Test)
		const map, state = newMap(test)
		test.Equal({ map:GetAsync("a") }, { true }, "nothing is there")
		test.True(map:SetAsync("a", { Count = 1 }, 60), "it is written")
		test.True(state.Expiry.a == 60 and state.Kept.a.Count == 1, "for its time")
		const isChanged, now = map:UpdateAsync("a", function(current: any): any
			return { Count = if type(current) == "table" then current.Count + 1 else 0 }
		end, 90)
		test.True(isChanged and now.Count == 2 and state.Expiry.a == 90, "a change starts from what is there")
		test.Equal(
			{ map:UpdateAsync("a", function(): any
				return nil
			end, 90) },
			{ true },
			"a change to nothing leaves it"
		)
		test.Equal(state.Kept.a.Count, 2, "as it was")
		test.True(map:RemoveAsync("a") and state.Kept.a == nil, "it is gone")
		state.Fail = { "deliberate", "deliberate", "deliberate" }
		const hasAnswered, problem = map:GetAsync("a")
		test.True(not hasAnswered and problem == "deliberate", "silence is told apart from nothing")
	end,

	["a change that fails is not written"] = function(test: Cases.Test)
		const map, state = newMap(test)
		state.Kept.a = 1
		const changes: { { any } } = {
			{
				function()
					error("deliberate", 0)
				end,
				"deliberate",
			},
			{
				function()
					task.wait()
				end,
				"yielded",
			},
			{
				function(): any
					return { print }
				end,
				"holds",
			},
		}

		for _, case in changes do
			const calls = state.Calls
			const isChanged, problem = map:UpdateAsync("a", case[1], 60)
			test.True(not isChanged and string.find(problem, case[2], 1, true), `{problem}`)
			test.True(state.Kept.a == 1 and state.Calls == calls + 1, "it stays, and is not tried again")
		end
	end,

	["it uses no more than it may"] = function(test: Cases.Test)
		const map = newMap(test)
		const usage = CrossServer.Usage()
		test.True(usage.MemoryLimit >= 1000 and usage.PublishLimit >= 600, "the limits")
		const before = usage.Memory
		map:UpdateAsync("a", function(): any
			return 1
		end, 60)
		test.Equal(CrossServer.Usage().Memory - before, 2, "a change costs two")
	end,

	["wrong arguments are refused by name"] = function(test: Cases.Test)
		const all: any = CrossServer
		const map = newMap(test)
		const large = string.rep("a", 1100)

		for _, topic in { "", 5, string.rep("a", 81), "\255" } :: { any } do
			test.Raises(function()
				all.PublishAsync(topic, 1)
			end, "CrossServer.PublishAsync expects a topic")
			test.Raises(function()
				all.SubscribeAsync(topic, print)
			end, "CrossServer.SubscribeAsync expects a topic")
		end

		test.Raises(function()
			all.PublishAsync("a", nil)
		end, "expects a value")
		test.Raises(function()
			all.PublishAsync("a", { Deep = print })
		end, "value.Deep")
		test.Raises(function()
			all.PublishAsync("a", large)
		end, `got {#HttpService:JSONEncode(large)}`)
		test.Raises(function()
			all.SubscribeAsync("a", 5)
		end, "expects a function")
		test.Raises(function()
			all.SubscribeAsync("a", print, {})
		end, "expects a bag")
		test.Raises(function()
			all.Map("")
		end, "CrossServer.Map expects a name")

		for _, name in { "GetAsync", "SetAsync", "UpdateAsync", "RemoveAsync" } do
			for _, key in { "", 5, string.rep("a", 129) } :: { any } do
				test.Raises(function()
					map[name](map, key, 1, 1)
				end, `SharedMap:{name} expects a key`)
			end
		end

		for _, expiry in { 0, 1.5, "5", 0 / 0, 3888001 } :: { any } do
			test.Raises(function()
				map:SetAsync("a", 1, expiry)
			end, "SharedMap:SetAsync expects a whole number of seconds")
			test.Raises(function()
				map:UpdateAsync("a", print, expiry)
			end, "SharedMap:UpdateAsync expects a whole number of seconds")
		end

		test.Raises(function()
			map:SetAsync("a", nil, 5)
		end, "SharedMap:SetAsync expects a value")
		test.Raises(function()
			map:UpdateAsync("a", 5, 5)
		end, "SharedMap:UpdateAsync expects a function")
	end,
}
