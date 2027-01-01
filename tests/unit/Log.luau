-- // VARIABLES // --
-- | Modules | --
const Cases = require("../harness/Cases")
const Log = require("../../src/shared/Log")

-- // INITIALIZATION // --
return {
	["the level reads back as it was set, and an unknown one changes nothing"] = function(test: Cases.Test)
		const before = Log.GetLevel()
		test.Finally(function()
			Log.SetLevel(before)
		end)

		test.Equal(before, "Info", "it starts at Info")

		for _, level in { "Debug", "Info", "Warn", "Error" } :: { Log.Level } do
			Log.SetLevel(level)
			test.Equal(Log.GetLevel(), level, "it is in force")
		end

		test.Raises(function()
			Log.SetLevel("Loud" :: any)
		end, "unknown level 'Loud'")
		test.Equal(Log.GetLevel(), "Error", "the refused level left it alone")
	end,

	["a logger needs a name"] = function(test: Cases.Test)
		test.Equal(Log.new("Shop").Scope, "Shop", "it carries the name")

		for _, scope in { "", 5 } :: { any } do
			test.Raises(function()
				Log.new(scope)
			end, "non-empty scope")
		end
	end,

	["every error reaches the handler, at any level, until it is cleared"] = function(test: Cases.Test)
		const logger = Log.new("Shop")
		const heard: { any } = {}

		Log.SetErrorHandler(function(scope: string, ...: any)
			table.insert(heard, { scope, ... })
		end)
		test.Finally(function()
			Log.SetErrorHandler(nil)
		end)

		logger:Warn("deliberate")
		test.Equal(#heard, 0, "a warning is no failure")
		logger:Error("deliberate", 5)
		test.Equal(heard, { { "Shop", "deliberate", 5 } }, "the scope and every value arrived")

		Log.SetErrorHandler(nil)
		logger:Error("deliberate")
		test.Equal(#heard, 1, "a cleared handler hears nothing")
	end,

	["only a function can handle errors"] = function(test: Cases.Test)
		test.Raises(function()
			Log.SetErrorHandler(5 :: any)
		end, "Log.SetErrorHandler expects a function or nothing")
	end,

	["a handler that reports an error itself is not called for that one"] = function(test: Cases.Test)
		const logger = Log.new("Shop")
		local calls = 0

		Log.SetErrorHandler(function()
			calls += 1
			logger:Error("deliberate, from the handler")
		end)
		test.Finally(function()
			Log.SetErrorHandler(nil)
		end)

		logger:Error("deliberate")
		test.Equal(calls, 1, "it did not call itself")
		logger:Error("deliberate")
		test.Equal(calls, 2, "it still hears the next one")
	end,
}
