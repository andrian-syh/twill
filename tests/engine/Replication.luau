-- // VARIABLES // --
-- | Modules | --
const Cases = require("@game/ReplicatedStorage/TwillTests/Cases")
const Shared = require("@game/ReplicatedStorage/Twill")
const Twill = require("@game/ServerScriptService/Twill")

const Replication = Twill.Replication

-- // INITIALIZATION // --
return {
	["a key is read back whole and by path"] = function(test: Cases.Test)
		Replication.Set("EngineRead", { Coins = 5, List = { "a", "b" } })
		test.Equal(Replication.Get("EngineRead.Coins"), 5, "a field")
		test.Equal(Replication.Get("EngineRead.List.2"), "b", "a numbered one")
		test.Equal(Replication.Get("EngineNothing.Any"), nil, "nothing is there")
		Replication.Set("EngineRead", nil)
		test.Equal(Replication.Get("EngineRead"), nil, "cleared")
	end,

	["a field is written and added to in place"] = function(test: Cases.Test)
		test.True(Replication.SetPath("EnginePath", "Stats.Wins", 2), "it makes the key and the tables")
		test.Equal(Replication.Increment("EnginePath", "Stats.Wins", 3), 5, "it adds")
		test.Equal(Replication.Increment("EnginePath", "Stats.Losses", -1), -1, "from zero when nothing is there")
		test.True(not Replication.SetPath("EnginePath", "Stats.Wins.Deep", 1), "a number cannot be entered")
		Replication.SetPath("EnginePath", "Label", "text")
		test.Equal(Replication.Increment("EnginePath", "Label", 1), nil, "text cannot be added to")
		Replication.Set("EngineScalar", 5)
		test.True(not Replication.SetPath("EngineScalar", "Deep", 1), "a key that is a number stays one")
		test.Equal(Replication.Get("EngineScalar"), 5, "untouched")
		Replication.Set("EnginePath", nil)
		Replication.Set("EngineScalar", nil)
	end,

	["a validator sees every way to write, and a refusal leaves nothing"] = function(test: Cases.Test)
		Replication.Set("EngineGuard", { Coins = 1, Inner = { A = 1 } })
		Replication.SetValidator("EngineGuard", function(value: any): boolean
			assert(value.Coins ~= 7, "deliberate")
			return type(value.Coins) == "number" and value.Coins <= 10 and value.Bad == nil
		end)
		const before = { Coins = 1, Inner = { A = 1 } }
		Replication.Set("EngineGuard", { Coins = "text" })
		test.True(not Replication.SetPath("EngineGuard", "Coins", 11), "a path")
		test.True(not Replication.SetPath("EngineGuard", "Coins", 7), "a validator that raises refuses")
		test.True(not Replication.SetPath("EngineGuard", "Bad.Deep", 1), "a branch")
		test.Equal(Replication.Increment("EngineGuard", "Coins", 50), nil, "an addition")
		Replication.Mutate("EngineGuard", function(current: any): any
			current.Coins = 99
			current.Inner.A = 99
			return current
		end)
		test.Equal(Replication.Get("EngineGuard"), before, "nothing changed, also not deep inside")
		test.True(Replication.SetPath("EngineGuard", "Coins", 10), "what is allowed goes through")
		Replication.Set("EngineGuard", nil)
		test.Equal(Replication.Get("EngineGuard"), nil, "clearing is always allowed")
		Replication.SetValidator("EngineGuard", nil)
		Replication.Set("EngineGuard", "anything")
		test.Equal(Replication.Get("EngineGuard"), "anything", "without a validator everything is")
		Replication.Set("EngineGuard", nil)
	end,

	["a mutate replaces the key, and has to return something"] = function(test: Cases.Test)
		Replication.Set("EngineMutate", 5)
		Replication.Mutate("EngineMutate", function(current: any): any
			return current + 1
		end)
		test.Equal(Replication.Get("EngineMutate"), 6, "it did")
		test.Raises(function()
			Replication.Mutate("EngineMutate", function(): any
				return nil
			end)
		end, "to return the value of 'EngineMutate'")
		test.Equal(Replication.Get("EngineMutate"), 6, "a forgotten return clears nothing")
		Replication.Set("EngineMutate", nil)
	end,

	["a listener hears every write that went through"] = function(test: Cases.Test)
		const said: { any } = {}
		const connection = Replication.OnChanged("EngineHeard"):Connect(function(value: any, player: any)
			table.insert(said, { value, player })
		end)
		Replication.Set("EngineHeard", 1)
		Replication.Set("EngineHeard", 1)
		Replication.Set("EngineHeard", nil)
		connection:Disconnect()
		Replication.Set("EngineHeard", 2)
		test.Equal(said, { { 1 }, { 1 }, {} }, "three")
		Replication.Set("EngineHeard", nil)
	end,

	["wrong arguments are refused by name"] = function(test: Cases.Test)
		const all: any = Replication

		for _, name in
			{
				"Set",
				"SetPath",
				"Increment",
				"Mutate",
				"SetValidator",
				"SetThrottle",
				"Freeze",
				"Unfreeze",
				"OnChanged",
			}
		do
			for _, key in { "", "a.b", 5, "\255" } :: { any } do
				test.Raises(function()
					all[name](key, "Path", 1)
				end, `Replication.{name} expects a key`)
			end
		end

		for _, name in { "SetPath", "Increment" } do
			for _, path in { "", "a..b", 5 } :: { any } do
				test.Raises(function()
					all[name]("Key", path, 1)
				end, `Replication.{name} expects a path`)
			end
		end

		for _, name in { "SetFor", "SetPathFor", "IncrementFor", "MutateFor", "GetFor" } do
			test.Raises(function()
				all[name](workspace, "Key", "Path", 1)
			end, `Replication.{name} expects a player`)
		end

		for _, amount in { 0 / 0, math.huge, "1" } :: { any } do
			test.Raises(function()
				Replication.Increment("Key", "Path", amount)
			end, "a finite number")
		end

		for _, seconds in { -1, 0 / 0, math.huge, "1" } :: { any } do
			test.Raises(function()
				Replication.SetThrottle("Key", seconds)
			end, "seconds")
		end

		test.Raises(function()
			Replication.SetValidator("Key", 5 :: any)
		end, "expects a function")
		test.Raises(function()
			Shared.Replication.Get("Key")
		end, "is for a client")
		test.Equal(Replication.Get("Key"), nil, "nothing was written")
	end,
}
