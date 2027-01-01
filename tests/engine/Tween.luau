-- // VARIABLES // --
-- | Services | --
const RunService = game:GetService("RunService")
const Workspace = game:GetService("Workspace")

-- | Modules | --
const Cases = require("@game/ReplicatedStorage/TwillTests/Cases")
const Twill = require("@game/ServerScriptService/Twill")

const Tween = Twill.Tween

-- | Configuration | --
const SHORT = 0.15
const LONG = 60
const newColour: any = Color3.new

-- // FUNCTIONS // --
--[[
	Makes something in the world that goes away with the case.

	@param test Cases.Test -- The case it is for
	@param class string -- Its class
	@return any -- The instance
]]
const function newInstance(test: Cases.Test, class: string): any
	const instance: any = Instance.new(class :: any)

	if instance:IsA("BasePart") then
		instance.Anchored = true
	end

	instance.Parent = Workspace
	test.Finally(function()
		instance:Destroy()
	end)

	return instance
end

--[[
	Plays a tween on an instance until it ends.

	@param test Cases.Test -- The case it is for
	@param target any -- What moves
	@param values any -- Where to
	@param options any? -- More options
	@yields
]]
const function finish(test: Cases.Test, target: any, values: any, options: any?)
	const settings = if options then table.clone(options) else {}
	settings.Time = settings.Time or SHORT
	settings.AllowServer = true
	const tween = Tween.new(target, values, settings)
	local hasArrived = false
	local reason: string? = nil
	tween.OnCompleted:Connect(function()
		hasArrived = true
	end)
	tween.OnStopped:Connect(function(why: string)
		reason = why
	end)
	tween:Play()
	test.Eventually(function()
		return hasArrived or reason
	end, "it ended")
	test.Equal(reason, nil, "it was not stopped")
	tween:Destroy()
end

--[[
	Records how a tween ends.

	@param tween any -- The tween
	@return { string } -- What it said, in order
]]
const function listen(tween: any): { string }
	const said: { string } = {}
	tween.OnCompleted:Connect(function()
		table.insert(said, "completed")
	end)
	tween.OnStopped:Connect(function(reason: string)
		table.insert(said, reason)
	end)

	return said
end

--[[
	Waits a number of frames of the loop.

	@param count number -- How many
	@yields
]]
const function waitFrames(count: number)
	for _ = 1, count do
		RunService.PostSimulation:Wait()
	end
end

-- // INITIALIZATION // --
return {
	["every type lands exactly where it was told, also past its end on the way"] = function(test: Cases.Test)
		const ends: { { any } } = {
			{ 0.1, 0.7 },
			{ Vector2.new(0.1, 2), Vector2.new(5.3, 8) },
			{ Vector3.new(0.1, 2, 3), Vector3.new(-4.7, 0, 7) },
			{ UDim.new(0, 10), UDim.new(0.3, 41) },
			{ UDim2.fromScale(0, 0), UDim2.new(1, 20, 0.7, -8) },
			{ CFrame.identity, CFrame.new(4.1, 5, 6) * CFrame.Angles(0, 1.2, 0) },
			{ Color3.new(0, 0, 0), newColour(-1, 0.25, 2) },
			{ NumberRange.new(1, 1), NumberRange.new(2, 2.1) },
			{ false, true },
		}

		for _, both in ends do
			const holder = { Value = both[1] }
			finish(test, holder, { Value = both[2] }, { EasingStyle = "Back" })
			test.True(holder.Value == both[2], `a {typeof(both[1])} lands`)
			const back = Tween.new(holder, { Value = both[1] })
			back:Reset()
			test.True(holder.Value == both[2], `a {typeof(both[1])} goes back`)
			back:Destroy()
		end
	end,

	["values are in between on the way, and a curve leaves the straight line"] = function(test: Cases.Test)
		const function halfway(alpha: number): number
			return if alpha == 0 or alpha == 1 then alpha else 0.5
		end
		const holder: any = {
			Number = 0,
			Scale = UDim2.new(),
			Arc = Vector3.zero,
			Wave = Vector2.zero,
			Panel = UDim2.new(),
			Turn = CFrame.identity,
			Mix = Color3.new(0, 0, 1),
			Switch = false,
		}
		const tween = Tween.Play(holder, {
			Number = 10,
			Scale = UDim2.new(1, 100, 0, 0),
			Arc = { Vector3.new(10, 0, 0), Vector3.new(5, 10, 0) },
			Wave = { Vector2.new(8, 0), Vector2.new(0, 8), Vector2.new(8, 8) },
			Panel = { UDim2.new(1, 100, 0, 0), UDim2.new(0, 0, 1, 100) },
			Turn = { CFrame.new(10, 0, 0), CFrame.new(5, 10, 0) },
			Mix = Color3.new(1, 1, 0),
			Switch = true,
		}, { Time = LONG, EasingStyle = halfway })
		test.Finally(function()
			tween:Destroy()
		end)
		test.Eventually(function()
			return holder.Number ~= 0 and holder.Switch
		end, "it moved")

		test.Equal(holder.Number, 5, "a number")
		test.True(holder.Scale == UDim2.new(0.5, 50, 0, 0), "a UDim2")
		test.True(holder.Arc:FuzzyEq(Vector3.new(5, 5, 0), 1e-4), "one control point")
		test.True((holder.Wave - Vector2.new(4, 6)).Magnitude < 1e-4, "two control points")
		test.True(holder.Panel == UDim2.new(0.25, 25, 0.5, 50), "a curved UDim2")
		test.True(holder.Turn.Position:FuzzyEq(Vector3.new(5, 5, 0), 1e-4), "a curved CFrame")
		test.True(holder.Mix.G > holder.Mix.R, "blue to yellow goes through green and not grey")
	end,

	["properties, attributes, pivots, and scales all move"] = function(test: Cases.Test)
		const model = newInstance(test, "Model")
		const part = newInstance(test, "Part")
		part.Parent = model
		part:SetAttribute("Heat", 0)
		const zoom = newInstance(test, "UIScale")
		const mesh = newInstance(test, "SpecialMesh")

		finish(test, part, { Transparency = 0.5, ["@Heat"] = 10 })
		test.Equal(part.Transparency, 0.5, "a property")
		test.Equal(part:GetAttribute("Heat"), 10, "an attribute")
		finish(test, zoom, { Scale = 2 })
		test.Equal(zoom.Scale, 2, "a scale that is a property")
		finish(test, mesh, { Scale = Vector3.new(2, 3, 4) })
		test.True(mesh.Scale == Vector3.new(2, 3, 4), "a scale that is a vector")
		finish(test, model, { Scale = 0.02, Pivot = CFrame.new(0, 50, 0) }, { EasingStyle = "Back" })
		test.True(math.abs(model:GetScale() - 0.02) < 1e-4, "a model shrinks, past the end and back")
		test.True(model:GetPivot().Position:FuzzyEq(Vector3.new(0, 50, 0), 1e-3), "a pivot")
		const plain = { Scale = 1, Pivot = 0, ["@Heat"] = 0 }
		finish(test, plain, { Scale = -3, Pivot = 4, ["@Heat"] = 5 })
		test.Equal(plain, { Scale = -3, Pivot = 4, ["@Heat"] = 5 }, "a table has plain fields only")
	end,

	["a pause holds, a cancel forgets, and a reset goes back"] = function(test: Cases.Test)
		const holder = { Coins = 0 }
		const tween = Tween.new(holder, { Coins = 100 }, { Time = SHORT * 4, EasingStyle = "Linear" })
		const said = listen(tween)
		test.Finally(function()
			tween:Destroy()
		end)
		test.True(not tween:IsPlaying() and holder.Coins == 0, "it waits for Play")
		tween:Play()
		test.True(tween:Play() == tween, "a second Play does nothing")
		test.Equal(Tween.Active(), 1, "it plays once")
		test.Eventually(function()
			return holder.Coins > 5
		end, "it moves")
		tween:Pause()
		const held = holder.Coins
		test.True(held < 100 and not tween:IsPlaying(), "it paused on the way")
		task.wait(SHORT * 5)
		test.Equal(holder.Coins, held, "nothing moves, however long")
		tween:Play()
		waitFrames(1)
		test.True(holder.Coins >= held and holder.Coins < 100, "it goes on, without the time it was paused")
		test.Eventually(function()
			return #said > 0
		end, "it arrives")
		test.Equal(said, { "completed" }, "said once, and a pause said nothing")
		test.Equal(holder.Coins, 100, "at the end")

		tween:Play()
		waitFrames(2)
		test.True(holder.Coins < 100, "it starts over")
		tween:Cancel()
		const left = holder.Coins
		waitFrames(2)
		test.Equal(holder.Coins, left, "a cancel leaves the value")
		tween:Cancel()
		tween:Reset()
		test.Equal(holder.Coins, 0, "a reset does not")
		test.Equal(said, { "completed", "cancelled" }, "only what played was cancelled")
		test.Equal(Tween.Active(), 0, "the loop is empty")
	end,

	["it waits, turns, and repeats as told"] = function(test: Cases.Test)
		const waiting = { Coins = 0 }
		const started = os.clock()
		const tween = Tween.new(waiting, { Coins = 50 }, { Time = SHORT, DelayTime = SHORT })
		tween:Play()
		waitFrames(1)
		test.True(waiting.Coins == 0 or os.clock() - started > SHORT, "a delay comes first")
		test.Eventually(function()
			return waiting.Coins == 50
		end, "then it goes")
		test.True(os.clock() - started >= SHORT * 2, "both take their time")
		tween:Destroy()

		const returning = { Coins = 0 }
		local most = 0
		const there = Tween.new(returning, { Coins = 80 }, {
			Time = SHORT,
			Reverses = true,
			RepeatCount = 1,
			EasingStyle = "Linear",
		})
		const said = listen(there)
		local peaks = 0
		there:Play()
		test.Eventually(function()
			if returning.Coins == 80 and most ~= 80 then
				peaks += 1
			end
			most = returning.Coins
			return #said > 0
		end, "it ends")
		test.Equal(returning.Coins, 0, "where it began")
		test.Equal(peaks, 2, "after two rounds")
		there:Destroy()

		const endless = { Coins = 0 }
		const forever = Tween.new(endless, { Coins = 1 }, { Time = 1e-9, RepeatCount = -1 })
		const heard = listen(forever)
		forever:Play()
		waitFrames(10)
		test.True(forever:IsPlaying() and #heard == 0, "below zero never ends")
		forever:Destroy()
	end,

	["a low rate writes less often, and still lands"] = function(test: Cases.Test)
		local writes = 0
		const holder = setmetatable({}, {
			__index = function()
				return 0
			end,
			__newindex = function()
				writes += 1
			end,
		})
		finish(test, holder, { Coins = 1 }, { Time = SHORT * 2, FPS = 0.001 })
		test.Equal(writes, 2, "the proof and the end")
	end,

	["the newest tween takes a value, and only that value"] = function(test: Cases.Test)
		const holder = { Coins = 0, Gems = 0 }
		const other = { Coins = 0 }
		const older = Tween.new(holder, { Coins = 100, Gems = 100 }, { Time = LONG })
		const beside = Tween.new(other, { Coins = 100 }, { Time = LONG })
		const newer = Tween.new(holder, { Coins = 20, Gems = 20 }, { Time = SHORT })
		const said = listen(older)
		test.Finally(function()
			older:Destroy()
			beside:Destroy()
			newer:Destroy()
		end)
		older:Play()
		beside:Play()
		newer:Play()
		test.Equal(said, { "cancelled" }, "the older one ends")
		test.True(beside:IsPlaying(), "another target goes on")
		test.Eventually(function()
			return holder.Coins == 20
		end, "the newer one lands")

		older.OnStopped:Once(function()
			older:Play()
		end)
		older:Play()
		newer:Play()
		test.True(older:IsPlaying() and not newer:IsPlaying(), "one that starts again right away is the newest")

		const quick = Tween.new(other, { Coins = 100 }, { Time = SHORT * 4, EasingStyle = "Linear" })
		const from = other.Coins
		quick:Play()
		test.Eventually(function()
			return other.Coins > 40
		end, "it is on its way")
		quick.OnStopped:Once(function()
			quick:Play()
		end)
		quick:Cancel()
		waitFrames(2)
		test.True(quick:IsPlaying() and from < 40 and other.Coins < 40, "one that starts again starts over")
		quick:Destroy()
	end,

	["a bag ends its tweens, and lets go of those that ended"] = function(test: Cases.Test)
		const bag = Twill.Bag.new()
		const holder = { Coins = 0 }
		const tween = Tween.new(holder, { Coins = 1 }, { Time = LONG }, bag)
		tween:Play()
		Tween.new(holder, { Coins = 1 }, nil, bag):Destroy()
		Tween.Play({ Coins = 0 }, { Coins = 1 }, { Time = SHORT }, bag)
		test.Eventually(function()
			return bag:Count() == 1
		end, "the forgotten one and the destroyed one left the bag")
		bag:Destroy()
		test.Equal(Tween.Active(), 0, "none plays")
		tween:Pause():Cancel():Reset()
		tween:Destroy()
		test.Raises(function()
			tween:Play()
		end, "destroyed")
		test.Raises(function()
			Tween.Play(holder, { Coins = 1 }, nil, bag)
		end, "Tween.Play")
		test.Equal(Tween.Active(), 0, "a closed bag starts nothing")
	end,

	["a target that leaves the world ends its tween"] = function(test: Cases.Test)
		for _, leave in { "Remove", "Destroy" } do
			const part = newInstance(test, "Part")
			const tween = Tween.new(part, { Transparency = 1 }, { Time = LONG, AllowServer = true })
			const said = listen(tween)
			tween:Play()

			if leave == "Remove" then
				part.Parent = nil
			else
				part:Destroy()
			end

			test.Eventually(function()
				return #said > 0
			end, leave)
			test.Equal(said, { "gone" }, leave)
			test.Equal(Tween.Active(), 0, "nothing is left")
			tween:Destroy()
		end
	end,

	["listeners and setters may stop, destroy, and start tweens"] = function(test: Cases.Test)
		const boxes: { any } = {}
		const tweens: { any } = {}

		for index = 1, 5 do
			boxes[index] = { Coins = 0 }
			tweens[index] = Tween.new(boxes[index], { Coins = 1 }, { Time = if index == 2 then LONG else SHORT })
		end

		tweens[4].OnCompleted:Connect(function()
			tweens[2]:Cancel()
			tweens[4]:Destroy()
		end)

		for _, tween in tweens do
			tween:Play()
		end

		test.Eventually(function()
			return Tween.Active() == 0
		end, "all of them end")

		for index, box in boxes do
			test.True(index == 2 or box.Coins == 1, `number {index} was not skipped`)
		end

		local mine: any = nil
		local writes = 0
		const trap = setmetatable({}, {
			__index = function()
				return 0
			end,
			__newindex = function()
				if mine then
					writes += 1
					mine:Destroy()
				end
			end,
		})
		mine = Tween.new(trap, { Coins = 1, Gems = 1 }, { Time = SHORT })
		mine:Play()
		test.Eventually(function()
			return Tween.Active() == 0
		end, "one destroyed by its own write ends")
		test.Equal(writes, 1, "and writes nothing more")

		const again = Tween.Play({ Coins = 0 }, { Coins = 1 }, { Time = SHORT })
		local rounds = 0
		again.OnCompleted:Connect(function()
			rounds += 1

			if rounds == 1 then
				again:Play()
			end
		end)
		test.Eventually(function()
			return rounds == 2 and Tween.Active() == 0
		end, "a forgotten one that starts again is kept until it ends")
		test.Raises(function()
			again:Play()
		end, "destroyed")

		const revived = Tween.Play({ Coins = 0 }, { Coins = 1 }, { Time = LONG })
		revived.OnStopped:Once(function()
			revived:Play()
		end)
		revived:Cancel()
		test.True(revived:IsPlaying(), "one that starts again when it is cancelled is kept too")
		revived:Destroy()
	end,

	["a tween that fails is stopped, and the others go on"] = function(test: Cases.Test)
		local writes = 0
		const fragile = setmetatable({}, {
			__index = function()
				return 0
			end,
			__newindex = function()
				writes += 1

				if writes > 1 then
					error("TWILL_DELIBERATE")
				end
			end,
		})
		local calls = 0
		const healthy = Tween.new({ Coins = 0 }, { Coins = 5 }, { Time = SHORT })
		const breaking = Tween.new(fragile, { Coins = 1 }, { Time = SHORT })
		const drifting = Tween.new({ Coins = 0 }, { Coins = 1 }, {
			Time = LONG,
			EasingStyle = function(): number
				calls += 1
				return if calls > 5 then 0 / 0 else 0
			end,
		})
		const heard = { listen(healthy), listen(breaking), listen(drifting) }
		healthy:Play()
		breaking:Play()
		drifting:Play()
		test.Eventually(function()
			return Tween.Active() == 0
		end, "all of them end")
		test.Equal(heard, { { "completed" }, { "faulted" }, { "faulted" } }, "each in its own way")
		healthy:Destroy()
		breaking:Destroy()
		drifting:Destroy()
	end,

	["what cannot be moved is refused, and nothing changes"] = function(test: Cases.Test)
		const part = newInstance(test, "Part")
		const model = newInstance(test, "Model")
		const rest = part.CFrame
		const nan = 0 / 0
		const holder = { Coins = 0, Name = "text" }
		const refused: { { any } } = {
			{ 5, { Coins = 1 } },
			{ holder, 5 },
			{ holder, {} },
			{ holder, { Nope = 1 } },
			{ holder, { Coins = Vector3.zero } },
			{ holder, { Coins = nan } },
			{ holder, { Coins = {} } },
			{ holder, { Coins = { 1, 2 } } },
			{ holder, { Name = "other" } },
			{ holder, { 1 } },
			{ table.freeze({ Coins = 0 }), { Coins = 1 } },
			{ part, { Position = Vector3.new(math.huge, 0, -math.huge) } },
			{ part, { Position = { Vector3.one, 5 } } },
			{ part, { Position = { Vector3.one, Vector3.new(nan, 0, 0) } } },
			{ part, { Position = { Vector3.one, Vector3.one, Vector3.one, Vector3.one } } },
			{ part, { CFrame = CFrame.new(0, 0, 0, nan, 0, 0, 0, 1, 0, 0, 0, 1) } },
			{ part, { Color = newColour(nan, 0, 0) } },
			{ part, { AssemblyMass = 5 } },
			{ part, { Scale = 2 } },
			{ part, { ["@Missing"] = 1 } },
			{ model, { Scale = 0 } },
			{ model, { Scale = -1 } },
		}

		for index, case in refused do
			test.Raises(function()
				Tween.new(case[1], case[2], { AllowServer = true })
			end, "Tween.new: ")
			test.True(part.CFrame == rest, `case {index} left the part alone`)
		end

		test.Raises(function()
			Tween.new(holder, { Name = "other" })
		end, "'Name' is a string")
		test.Raises(function()
			Tween.new(part, { Transparency = 1 })
		end, "needs AllowServer")
		test.Equal(Tween.Active(), 0, "nothing plays")
	end,

	["options that cannot be used are refused by name"] = function(test: Cases.Test)
		const nan = 0 / 0
		const refused: { [string]: { any } } = {
			Time = { 0, -1, nan, math.huge, "1" },
			DelayTime = { -1, nan, math.huge, "1" },
			RepeatCount = { 1.5, nan, math.huge, -math.huge, "1" },
			FPS = { 0, -1, nan, math.huge, "1" },
			Reverses = { "yes", 1 },
			EasingStyle = { "Nope", 5 },
			EasingDirection = { "Sideways", 5 },
		}

		for name, values in refused do
			for _, value in values do
				test.Raises(function()
					Tween.new({ Coins = 0 }, { Coins = 1 }, { [name] = value } :: any)
				end, `Tween.new: {name}`)
			end
		end

		for _, wrong in { 5, "bag", {} } :: { any } do
			test.Raises(function()
				Tween.new({ Coins = 0 }, { Coins = 1 }, nil, wrong)
			end, "bag as the owner")
		end
	end,

	["only a tween is a tween"] = function(test: Cases.Test)
		const tween = Tween.new({ Coins = 0 }, { Coins = 1 })
		test.True(Tween.Is(tween), "one is")
		test.True(not Tween.Is({}) and not Tween.Is(5) and not Tween.Is(nil), "others are not")
		tween:Destroy()
	end,
}
