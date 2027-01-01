-- // VARIABLES // --
-- | Services | --
const LogService = game:GetService("LogService")

-- | Modules | --
const Cases = require("@game/ReplicatedStorage/TwillTests/Cases")
const Twill = require("@game/ServerScriptService/Twill")

-- | Configuration | --
const MARK = "deliberate, from the spec of Log"

-- // INITIALIZATION // --
return {
	["a warning names the script it came from, not Twill"] = function(test: Cases.Test)
		const messages: { string } = {}
		const connection = LogService.MessageOut:Connect(function(message: string)
			if string.find(message, MARK, 1, true) then
				table.insert(messages, message)
			end
		end)
		test.Finally(function()
			connection:Disconnect()
		end)

		Twill.Log.new("Shop"):Warn(MARK)
		test.Eventually(function()
			return #messages > 0
		end, "the warning was written")
		test.True(string.find(messages[1], "[Shop]", 1, true), "it carries the scope")
		test.True(
			string.find(messages[1], "(from ServerScriptService.TwillTests.Engine.Log:", 1, true),
			`it names this script: {messages[1]}`
		)
	end,

	["a level silences what ranks below it"] = function(test: Cases.Test)
		const quiet = `{MARK}, quiet`
		const loud = `{MARK}, loud`
		const heard: { [string]: boolean } = {}
		const before = Twill.Log.GetLevel()
		const connection = LogService.MessageOut:Connect(function(message: string)
			for _, text in { quiet, loud } do
				if string.find(message, text, 1, true) then
					heard[text] = true
				end
			end
		end)
		test.Finally(function()
			Twill.Log.SetLevel(before)
			connection:Disconnect()
		end)

		Twill.Log.SetLevel("Warn")
		const logger = Twill.Log.new("Shop")
		logger:Info(quiet)
		logger:Warn(loud)
		test.Eventually(function()
			return heard[loud]
		end, "the warning was written")
		test.Equal(heard[quiet], nil, "the information was not")
	end,
}
