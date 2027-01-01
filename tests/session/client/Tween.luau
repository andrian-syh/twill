-- // VARIABLES // --
-- | Services | --
const Players = game:GetService("Players")

-- | Modules | --
const Cases = require("@game/ReplicatedStorage/TwillTests/Cases")
const Twill = require("@game/ReplicatedStorage/Twill")

-- // INITIALIZATION // --
return {
	["a client moves its interface without asking, and forgets the tween"] = function(test: Cases.Test)
		const gui = Instance.new("ScreenGui")
		gui.ResetOnSpawn = false
		const frame = Instance.new("Frame")
		frame.Parent = gui
		gui.Parent = (Players.LocalPlayer :: Player):WaitForChild("PlayerGui")
		test.Finally(function()
			gui:Destroy()
		end)

		Twill.Tween.Play(frame, { Position = UDim2.new(0.5, 10, 0.5, -10) }, { Time = 0.1 })
		test.Eventually(function()
			return frame.Position == UDim2.new(0.5, 10, 0.5, -10) and Twill.Tween.Active() == 0
		end, "it landed, and the loop is empty")
	end,
}
