-- // VARIABLES // --
-- | Services | --
const Workspace = game:GetService("Workspace")

-- | Modules | --
const Cases = require("@game/ReplicatedStorage/TwillTests/Cases")
const Twill = require("@game/ServerScriptService/Twill")

const Navigation = Twill.Navigation

-- | Configuration | --
const PLACE = Vector3.new(500, 100, 500)
const PATIENT = 15
const SETTLED = 0.5

-- // FUNCTIONS // --
--[[
	Makes a floor in the world, away from everything else.

	@param test Cases.Test -- The case it is for
	@param part any? -- What to change on it
	@return Part -- The floor
]]
const function newPart(test: Cases.Test, part: any?): Part
	const made: any = Instance.new("Part")
	made.Anchored = true
	made.Size = Vector3.new(120, 1, 120)
	made.Position = PLACE

	for name, value in (part or {}) :: any do
		made[name] = value
	end

	made.Parent = Workspace
	test.Finally(function()
		made:Destroy()
	end)

	return made
end

--[[
	Makes an agent that jumps to wherever it is told to go.

	@param test Cases.Test -- The case it is for
	@param options any? -- More options
	@param owner any? -- A bag
	@return any -- The agent
	@return { string } -- What it said, in order
	@return { Vector3 } -- Where it was told to go
]]
const function newAgent(test: Cases.Test, options: any?, owner: any?): (any, { string }, { Vector3 })
	const model = Instance.new("Model")
	const body = Instance.new("Part")
	body.Anchored = true
	body.CanCollide = false
	body.CanQuery = false
	body.Size = Vector3.one * 2
	body.CFrame = CFrame.new(PLACE + Vector3.new(0, 3, 0))
	body.Parent = model
	model.PrimaryPart = body
	model.Parent = Workspace

	const moves: { Vector3 } = {}
	const settings = if options then table.clone(options) else {}
	settings.Move = settings.Move
		or function(position: Vector3)
			table.insert(moves, position)
			model:PivotTo(CFrame.new(position + Vector3.new(0, 3, 0)))
		end

	const agent = Navigation.new(model, settings, owner)
	const said: { string } = {}
	agent.OnArrived:Connect(function(partial: boolean)
		table.insert(said, if partial then "partly" else "arrived")
	end)
	agent.OnFailed:Connect(function(reason: string)
		table.insert(said, reason)
	end)
	agent.OnCancelled:Connect(function()
		table.insert(said, "cancelled")
	end)
	test.Finally(function()
		agent:Destroy()
		model:Destroy()
	end)

	return agent, said, moves
end

--[[
	Waits until an agent has said a number of things.

	@param test Cases.Test -- The case it is for
	@param said { string } -- What it says
	@param count number -- How many
	@yields
]]
const function awaitWords(test: Cases.Test, said: { string }, count: number)
	test.Eventually(function()
		return #said >= count
	end, `it said {count} things`, PATIENT)
end

-- // INITIALIZATION // --
return {
	["an agent walks to a point, a part, and a model"] = function(test: Cases.Test)
		newPart(test)
		const mark =
			newPart(test, { Size = Vector3.one, Position = PLACE + Vector3.new(-20, 1, 20), CanCollide = false })
		const agent, said, moves = newAgent(test)
		test.True(not agent.Moving and agent.Index == 0 and agent.Goal == nil, "it stands still at first")
		const goals: { any } = { PLACE + Vector3.new(24, 1, 0), mark, agent.Model }

		for _, goal in goals do
			table.clear(said)
			agent:GoTo(goal)
			test.True(agent.Goal == goal, "the goal is known at once")
			awaitWords(test, said, 2)
			test.Equal(said, { "cancelled", "arrived" }, `it got to {tostring(goal)}`)
			test.True(not agent.Moving and agent.Index == 0, "and stands still")
		end

		test.True(#moves > 0, "it was told where to go")
		const stats = Navigation.GetStats()
		test.True(stats.Computed >= 3, "routes are counted")
		test.Equal({ stats.Waiting, stats.Working, stats.Listed }, { 0, 0, 0 }, "nothing goes on")
	end,

	["a goal that cannot be walked to is refused with the reason"] = function(test: Cases.Test)
		newPart(test)
		const agent, said = newAgent(test)
		const before = Navigation.GetStats().Refused
		agent:GoTo(PLACE + Vector3.new(40000, 0, 0))
		awaitWords(test, said, 2)
		newPart(test, { Size = Vector3.new(10, 1, 10), Position = PLACE + Vector3.new(400, 0, 0) })
		agent:GoTo(PLACE + Vector3.new(400, 1, 0))
		awaitWords(test, said, 4)
		test.Equal(said, { "cancelled", "too far", "cancelled", "unreachable" }, "both")
		test.Equal(Navigation.GetStats().Refused, before + 2, "and counted")

		for _, wrong in
			{ "there", 5, Vector3.new(0 / 0, 0, 0), Vector3.new(math.huge, 0, 0), Instance.new("Folder") } :: { any }
		do
			test.Raises(function()
				agent:GoTo(wrong)
			end, "Agent:GoTo expects")
		end
	end,

	["a stop ends a journey at any point, and nothing walks afterwards"] = function(test: Cases.Test)
		newPart(test)
		const agent, said, moves = newAgent(test)
		agent:GoTo(PLACE + Vector3.new(40, 1, 0))
		agent:Stop()
		test.Equal(said, { "cancelled", "cancelled" }, "before its route was asked for")
		test.Equal(Navigation.GetStats().Waiting, 0, "it left the queue")
		agent:GoTo(PLACE + Vector3.new(40, 1, 0))
		test.Eventually(function()
			return Navigation.GetStats().Working > 0 or agent.Moving
		end, "its route is worked out")
		agent:Stop()
		const count = #moves
		task.wait(0.5)
		test.Equal(#moves, count, "it never set out")
		test.Equal(#said, 4, "and said no more")
	end,

	["a new goal replaces the old one, also from a listener"] = function(test: Cases.Test)
		newPart(test)
		const agent, said = newAgent(test)
		const last = PLACE + Vector3.new(18, 1, 0)
		agent:GoTo(PLACE + Vector3.new(30, 1, 30))
		test.Eventually(function()
			return Navigation.GetStats().Working > 0
		end, "its route is worked out", PATIENT)
		agent:GoTo(PLACE + Vector3.new(-30, 1, 30))
		agent:GoTo(last)
		local most = 0
		test.Eventually(function()
			most = math.max(most, Navigation.GetStats().Working)
			return #said >= 4
		end, "it ends", PATIENT)
		test.Equal(most, 1, "one agent asks for one route at a time")
		task.wait(0.5)
		test.Equal(said, { "cancelled", "cancelled", "cancelled", "arrived" }, "only the last one arrives")
		test.True((agent.Model:GetPivot().Position - last).Magnitude < 8, "at the last goal")

		local turns = 0
		agent.OnArrived:Connect(function()
			turns += 1

			if turns == 1 then
				agent:GoTo(PLACE + Vector3.new(-18, 1, 0))
			end
		end)
		agent:GoTo(PLACE + Vector3.new(0, 1, 18))
		test.Eventually(function()
			return turns == 2
		end, "an arrival can set the next goal", PATIENT)
	end,

	["an agent that gets no nearer gives up"] = function(test: Cases.Test)
		newPart(test)
		local calls = 0
		const agent, said = newAgent(test, {
			Patience = 0.4,
			Move = function()
				calls += 1
			end,
		})
		agent:GoTo(PLACE + Vector3.new(30, 1, 0))
		awaitWords(test, said, 2)
		test.Equal(said, { "cancelled", "stuck" }, "it says so")
		const count = calls
		task.wait(0.4)
		test.True(count > 1 and calls == count and not agent.Moving, "and is told nothing more")
	end,

	["a Move that raises or waits troubles that agent only"] = function(test: Cases.Test)
		newPart(test)
		local calls = 0
		const broken, brokenSaid = newAgent(test, {
			Move = function()
				error("TWILL_DELIBERATE")
			end,
		})
		const slow, slowSaid = newAgent(test, {
			Patience = 4,
			Move = function()
				calls += 1
				task.wait(60)
			end,
		})
		const healthy, healthySaid = newAgent(test)

		slow:GoTo(PLACE + Vector3.new(30, 1, 0))
		test.Eventually(function()
			return calls > 1
		end, "it is asked again while it waits", PATIENT)
		broken:GoTo(PLACE + Vector3.new(30, 1, 0))
		healthy:GoTo(PLACE + Vector3.new(30, 1, 0))

		awaitWords(test, brokenSaid, 2)
		awaitWords(test, healthySaid, 2)
		test.True(slow.Moving, "nobody waited for the slow one")
		awaitWords(test, slowSaid, 2)
		test.Equal(brokenSaid, { "cancelled", "faulted" }, "the broken one")
		test.Equal(slowSaid, { "cancelled", "stuck" }, "the slow one")
		test.Equal(healthySaid, { "cancelled", "arrived" }, "the healthy one")
	end,

	["a way that is blocked ahead is walked around"] = function(test: Cases.Test)
		newPart(test)
		local model: any = nil
		local isHeld = false
		const agent, said = newAgent(test, {
			Repath = 0,
			Patience = 10,
			Move = function(position: Vector3)
				if not isHeld and model then
					const from = model:GetPivot().Position
					const way = (position - from) * Vector3.new(1, 0, 1)
					model:PivotTo(CFrame.new(from + way.Unit * math.min(way.Magnitude, 1)))
				end
			end,
		})
		model = agent.Model
		agent:GoTo(PLACE + Vector3.new(50, 1, 0))
		test.Eventually(function()
			return agent.Moving and agent.Index > 2
		end, "it is on its way", PATIENT)
		isHeld = true
		local isBlocked = false
		const connection = agent.Path.Blocked:Connect(function()
			isBlocked = true
		end)
		test.Finally(function()
			connection:Disconnect()
		end)
		local route: any = nil

		for try = 1, 4 do
			task.wait(SETTLED * try)
			route = agent.Route
			const wall = newPart(test, { Size = Vector3.new(2, 20, 30), Position = PLACE + Vector3.new(35, 10, 0) })
			const placed = os.clock()

			while not isBlocked and os.clock() - placed < 2 do
				task.wait()
			end

			if isBlocked then
				break
			end

			wall:Destroy()
			agent:GoTo(PLACE + Vector3.new(50, 1, 0))
			test.Eventually(function()
				return agent.Moving
			end, "it has a new route, because the engine said nothing about the wall", PATIENT)
		end

		test.True(isBlocked, "the engine tells that a wall stands in the way")
		test.Eventually(function()
			return agent.Route ~= route
		end, "it asks for another route", PATIENT)
		const words = #said
		isHeld = false
		local furthest = 0
		test.Eventually(function()
			furthest = math.max(furthest, math.abs(model:GetPivot().Position.Z - PLACE.Z))
			return #said > words
		end, "it ends", 30)
		test.True(#said == words + 1 and said[#said] == "arrived", "it arrives, without a word of the change")
		test.True(furthest > 14, "around the wall")
	end,

	["a route is thinned without cutting corners, and what is blocked behind is left alone"] = function(
		test: Cases.Test
	)
		newPart(test)
		newPart(test, { Size = Vector3.new(2, 20, 30), Position = PLACE + Vector3.new(20, 10, 0) })
		local model: any = nil
		const agent, said = newAgent(test, {
			Agent = { WaypointSpacing = 1 },
			Repath = 0,
			Patience = 20,
			Move = function(position: Vector3)
				if model.PrimaryPart.Position.X < PLACE.X + 30 then
					model:PivotTo(CFrame.new(position + Vector3.new(0, 3, 0)))
				end
			end,
		})
		model = agent.Model
		agent:GoTo(PLACE + Vector3.new(50, 1, 0))
		local furthest = 0
		test.Eventually(function()
			furthest = math.max(furthest, math.abs(model:GetPivot().Position.Z - PLACE.Z))
			return model.PrimaryPart.Position.X >= PLACE.X + 30
		end, "it passes the wall", 30)
		test.True(furthest > 14, "around it")

		const route = agent.Route
		const passed = route[agent.Index - 6].Position

		for index = 2, #route - 1 do
			test.True((route[index].Position - route[index + 1].Position).Magnitude >= 2, `waypoint {index} is apart`)
		end

		newPart(test, { Size = Vector3.new(6, 20, 6), Position = passed + Vector3.new(0, 10, 0) })
		task.wait(2)
		test.True(agent.Route == route and agent.Moving, "it keeps its route")
		test.Equal(said, { "cancelled" }, "and says nothing")
	end,

	["a stop while a new route is worked out holds"] = function(test: Cases.Test)
		newPart(test)
		local moves = 0
		const agent, said = newAgent(test, {
			Repath = 0,
			Patience = 20,
			Move = function()
				moves += 1
			end,
		})
		agent:GoTo(PLACE + Vector3.new(50, 1, 0))
		test.Eventually(function()
			return agent.Moving
		end, "it is on its way", PATIENT)
		task.wait(SETTLED)
		newPart(test, { Size = Vector3.new(2, 20, 30), Position = PLACE + Vector3.new(35, 10, 0) })
		test.Eventually(function()
			return Navigation.GetStats().Working > 0
		end, "another route is worked out", PATIENT)
		agent:Stop()
		const count = moves
		task.wait(0.7)
		test.Equal(moves, count, "it stays")
		test.Equal(said, { "cancelled", "cancelled" }, "and says nothing else")
		test.Equal(Navigation.GetStats().Listed, 0, "nobody walks")
	end,

	["a jump is asked for, and may end the journey"] = function(test: Cases.Test)
		newPart(test, { Size = Vector3.new(30, 1, 30) })
		newPart(test, { Size = Vector3.new(30, 1, 30), Position = PLACE + Vector3.new(36, 0, 0) })
		local jumps = 0
		local walker: any = nil
		local steps: { Vector3 } = {}
		local atStop = 0
		const agent, said, moves = newAgent(test, {
			Jump = function()
				jumps += 1

				if jumps == 2 then
					walker:Stop()
					atStop = #steps
				end
			end,
		})
		walker = agent
		steps = moves
		agent:GoTo(PLACE + Vector3.new(40, 1, 0))
		awaitWords(test, said, 2)
		test.Equal(said, { "cancelled", "arrived" }, "over the gap")
		test.Equal(jumps, 1, "with one jump")
		agent:GoTo(PLACE + Vector3.new(0, 1, 0))
		awaitWords(test, said, 4)
		task.wait(0.3)
		test.Equal(said, { "cancelled", "arrived", "cancelled", "cancelled" }, "a stop from the jump holds")
		test.Equal(#moves, atStop, "it goes nowhere after")
	end,

	["a route is shown when asked, and taken down after"] = function(test: Cases.Test)
		newPart(test)
		const agent, said = newAgent(test, { Visualize = true, Patience = 0.5, Move = function() end })
		agent:GoTo(PLACE + Vector3.new(30, 1, 0))
		test.Eventually(function()
			return agent.Moving
		end, "it is on its way", PATIENT)
		const folder: any = Workspace:FindFirstChild("TwillNavigation")
		test.Finally(function()
			folder:Destroy()
		end)
		test.Equal(#folder:GetChildren(), #agent.Route, "a marker for each waypoint")
		awaitWords(test, said, 2)
		test.Equal(#folder:GetChildren(), 0, "none is left")
	end,

	["no more routes are worked out at once than the budget says"] = function(test: Cases.Test)
		newPart(test)
		Navigation.SetBudget(1)
		test.Finally(function()
			Navigation.SetBudget(4)
		end)
		const words: { { string } } = {}

		for index = 1, 6 do
			const agent, said = newAgent(test)
			agent:GoTo(PLACE + Vector3.new(20, 1, index * 5))
			table.insert(words, said)
		end

		local most = 0
		test.Eventually(function()
			most = math.max(most, Navigation.GetStats().Working)

			for _, said in words do
				if #said < 2 then
					return false
				end
			end

			return true
		end, "each of them arrives", PATIENT)
		test.True(most <= 1, "one at a time")

		for _, wrong in { 0, -1, 2.5, 0 / 0, math.huge, "4" } :: { any } do
			test.Raises(function()
				Navigation.SetBudget(wrong)
			end, "whole number")
		end
	end,

	["an agent ends with its model, its bag, or by hand"] = function(test: Cases.Test)
		newPart(test)
		const orphan, said = newAgent(test)
		orphan:GoTo(PLACE + Vector3.new(30, 1, 0))
		orphan.Model:Destroy()
		awaitWords(test, said, 2)
		test.Raises(function()
			orphan:GoTo(PLACE)
		end, "destroyed")
		test.Equal(said, { "cancelled", "cancelled" }, "and says so")

		const lost, lostSaid = newAgent(test, { Move = function() end })
		lost:GoTo(PLACE + Vector3.new(30, 1, 0))
		test.Eventually(function()
			return lost.Moving
		end, "it walks", PATIENT)
		lost.Model.Parent = nil
		awaitWords(test, lostSaid, 2)
		test.Equal(lostSaid, { "cancelled", "gone" }, "one that left the world")

		const bag = Twill.Bag.new()
		const owned = newAgent(test, nil, bag)
		newAgent(test, nil, bag):Destroy()
		test.Equal(bag:Count(), 1, "a bag lets go of one that ended")
		owned:GoTo(PLACE + Vector3.new(30, 1, 0))
		bag:Destroy()
		test.Equal(Navigation.GetStats().Waiting, 0, "with its bag")
		owned:Destroy()
		owned:Stop()
		test.Raises(function()
			owned:GoTo(PLACE)
		end, "destroyed")
	end,

	["a humanoid walks by itself, on the server"] = function(test: Cases.Test)
		newPart(test)
		const rig = Instance.new("Model")
		const root = Instance.new("Part")
		root.Name = "HumanoidRootPart"
		root.Size = Vector3.new(2, 2, 1)
		root.CFrame = CFrame.new(PLACE + Vector3.new(0, 3.5, 0))
		root.Parent = rig
		const head = Instance.new("Part")
		head.Name = "Head"
		head.Size = Vector3.one
		head.CFrame = root.CFrame + Vector3.new(0, 1.5, 0)
		head.Parent = rig
		const weld = Instance.new("WeldConstraint")
		weld.Part0 = root
		weld.Part1 = head
		weld.Parent = root
		const humanoid = Instance.new("Humanoid")
		humanoid.HipHeight = 2
		humanoid.Parent = rig
		rig.PrimaryPart = root
		rig.Parent = Workspace
		const agent = Navigation.new(rig)
		test.Finally(function()
			agent:Destroy()
			rig:Destroy()
		end)
		local outcome: any = nil
		agent.OnArrived:Connect(function()
			outcome = "arrived"
		end)
		agent.OnFailed:Connect(function(reason: string)
			outcome = reason
		end)
		agent:GoTo(PLACE + Vector3.new(20, 1, 0))
		test.Eventually(function()
			return outcome
		end, "it ends", PATIENT)
		test.Equal(outcome, "arrived", "at the goal")
		test.True(not root:GetNetworkOwnershipAuto() and root:GetNetworkOwner() == nil, "simulated by the server")
	end,

	["arguments that cannot be used are refused"] = function(test: Cases.Test)
		const model = Instance.new("Model")
		const function move() end

		for _, wrong in { nil :: any, 5, Workspace.Terrain } :: { any } do
			test.Raises(function()
				Navigation.new(wrong)
			end, "expects a model")
		end

		test.Raises(function()
			Navigation.new(model)
		end, "Humanoid, or a Move")

		const refused: { [string]: { any } } = {
			Arrival = { 0, -1, 0 / 0, math.huge, "3" },
			Patience = { 0, -1, 0 / 0, math.huge, "3" },
			Repath = { -1, 0 / 0, math.huge, "3" },
			Jump = { 5 },
			Move = { 5 },
		}

		for name, values in refused do
			for _, value in values do
				test.Raises(function()
					const options: any = { Move = move }
					options[name] = value
					Navigation.new(model, options)
				end, name)
			end
		end

		test.Raises(function()
			Navigation.new(model, { Move = move }, {} :: any)
		end, "bag as the owner")
		model:Destroy()
	end,
}
