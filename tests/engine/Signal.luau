-- // VARIABLES // --
-- | Modules | --
const Cases = require("@game/ReplicatedStorage/TwillTests/Cases")
const Twill = require("@game/ServerScriptService/Twill")

const Signal = Twill.Signal

-- // INITIALIZATION // --
return {
	["a wrapped engine signal passes on what it was given, until it is destroyed"] = function(test: Cases.Test)
		const event = Instance.new("BindableEvent")
		const signal = Signal.Wrap(event.Event)
		local heard: any = nil

		signal:Connect(function(word: string)
			heard = word
		end)
		event:Fire("coin")
		test.Eventually(function()
			return heard == "coin"
		end, "the value came through")

		signal:Destroy()
		event:Fire("late")
		task.wait()
		test.Equal(heard, "coin", "nothing came after")
	end,

	["a wait ends together with an engine delay of the same length"] = function(test: Cases.Test)
		const signal = Signal.new()

		for _ = 1, 5 do
			const start = os.clock()
			local delayed: number? = nil

			task.delay(0.1, function()
				delayed = os.clock() - start
			end)

			const values = table.pack(signal:Wait(0.1))
			const waited = os.clock() - start

			test.Equal(values.n, 0, "it returned nothing")
			test.Eventually(function()
				return delayed
			end, "the engine delay ended")
			test.True(
				math.abs(waited - (delayed or 0)) < 0.05,
				`the wait took {waited} seconds and the engine delay {delayed}`
			)
		end

		test.True(signal:IsEmpty(), "nothing is left")
	end,
}
