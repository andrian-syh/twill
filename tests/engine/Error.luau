-- // VARIABLES // --
-- | Modules | --
const Cases = require("@game/ReplicatedStorage/TwillTests/Cases")
const Twill = require("@game/ServerScriptService/Twill")

-- | Configuration | --
const MARK = "TWILL_DELIBERATE"

-- // FUNCTIONS // --
--[[
	Makes a logger that keeps what it is told.

	@return any -- The logger
	@return { [string]: { string } } -- What it was told, by level
]]
const function newRecorder(): (any, { [string]: { string } })
	const heard: { [string]: { string } } = {}
	const recorder: any = {}

	for _, level in { "Debug", "Info", "Warn", "Error" } do
		heard[level] = {}
		recorder[level] = function(_, message: string)
			table.insert(heard[level], tostring(message))
		end
	end

	return recorder, heard
end

--[[
	Raises an error that nobody catches.

	@param message string -- Its message
]]
const function raise(message: string)
	task.spawn(function()
		error(message, 0)
	end)
end

-- // INITIALIZATION // --
return {
	["an error nobody caught is written once, until the handle is destroyed"] = function(test: Cases.Test)
		const recorder, heard = newRecorder()
		const handle = Twill.Error.Install(recorder)
		test.Finally(function()
			handle:Destroy()
		end)

		raise(`{MARK} first`)
		test.Eventually(function()
			return #heard.Error > 0
		end, "it was written")
		test.Equal(#heard.Error, 1, "once")
		test.True(
			string.find(heard.Error[1], "ServerScriptService.TwillTests.", 1, true),
			`with its script: {heard.Error[1]}`
		)
		test.Equal(#heard.Debug, 1, "with its trace one level lower")

		handle:Destroy()
		handle:Destroy()
		raise(`{MARK} second`)
		task.wait(0.05)
		test.Equal(#heard.Error, 1, "nothing after that")
	end,

	["an error handler that raises too does not go around forever"] = function(test: Cases.Test)
		const handle = Twill.Error.Install(Twill.Log.new("TwillTest"))
		local calls = 0

		Twill.Log.SetErrorHandler(function()
			calls += 1
			error(`{MARK} from the handler`, 0)
		end)
		test.Finally(function()
			Twill.Log.SetErrorHandler(nil)
			handle:Destroy()
		end)

		raise(`{MARK} the first one`)
		task.wait(1)
		test.True(calls > 0 and calls < 100, `the handler was called {calls} times in a second`)
	end,

	["a storm of errors is cut off"] = function(test: Cases.Test)
		const recorder, heard = newRecorder()
		const handle = Twill.Error.Install(recorder)
		test.Finally(function()
			handle:Destroy()
		end)

		for index = 1, 200 do
			raise(`{MARK} storm {index}`)
		end

		test.Eventually(function()
			return #heard.Error >= 20
		end, "the first ones were written")
		test.True(#heard.Error < 100, `{#heard.Error} of 200 were written`)
	end,

	["a report that cannot be posted is told, and one too long is cut whole"] = function(test: Cases.Test)
		const recorder, heard = newRecorder()
		const handle = Twill.Error.Install(recorder, { Webhook = "http://localhost:1/" })
		test.Finally(function()
			handle:Destroy()
		end)

		raise(`{MARK}{string.rep("é", 4000)}`)
		raise(`{MARK} the next one waits its turn`)
		test.Eventually(function()
			return #heard.Warn > 0
		end, "it was told", 20)
		test.True(string.find(heard.Warn[1], "could not post an error report", 1, true), "in words")
		test.True(not string.find(heard.Warn[1], "JSON", 1, true), `the report itself was sound: {heard.Warn[1]}`)
		test.Equal(#heard.Warn, 1, "only one was tried")
	end,

	["a host that turns servers away is told at once"] = function(test: Cases.Test)
		const recorder, heard = newRecorder()
		Twill.Error.Install(recorder, { Webhook = "https://discord.com/api/webhooks/0/none" }):Destroy()
		test.Equal(#heard.Warn, 1, "one warning")
	end,

	["something that is no logger or no address is refused"] = function(test: Cases.Test)
		const install: any = Twill.Error.Install

		for _, logger in { 5, {} } :: { any } do
			test.Raises(function()
				install(logger)
			end, "Error.Install expects a logger")
		end

		for _, webhook in { 5, "", "example.com" } :: { any } do
			test.Raises(function()
				install(newRecorder(), { Webhook = webhook })
			end, "Error.Install expects")
		end
	end,
}
