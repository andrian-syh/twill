-- // VARIABLES // --
-- | Services | --
const RunService = game:GetService("RunService")

-- | Modules | --
const Cases = require("@game/ReplicatedStorage/TwillTests/Cases")
const Twill = require("@game/ReplicatedStorage/Twill")

-- // INITIALIZATION // --
return {
	["a client binds a callback to its frames, until the bag closes"] = function(test: Cases.Test)
		const bag = Twill.Bag.new()
		local frames = 0

		bag:Bind("TwillTest", Enum.RenderPriority.First.Value, function()
			frames += 1
		end)
		RunService.RenderStepped:Wait()
		RunService.RenderStepped:Wait()
		test.True(frames >= 1, "it runs with the frames of the engine")
		bag:Destroy()

		const last = frames
		RunService.RenderStepped:Wait()
		RunService.RenderStepped:Wait()
		test.Equal(frames, last, "it stopped")
	end,
}
