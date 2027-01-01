-- // VARIABLES // --
-- | Services | --
const Players = game:GetService("Players")

-- | Modules | --
const Cases = require("@game/ReplicatedStorage/TwillTests/Cases")
const Twill = require("@game/ReplicatedStorage/Twill")

const Net = Twill.Net
const Replication = Twill.Replication
const Play = Net.Declare("TestPlay", { Net.Types.String })

-- // INITIALIZATION // --
return {
	["everything written before is here, and later changes follow"] = function(test: Cases.Test)
		const steps: { number } = {}
		const stills: { any } = {}
		const wholes: { any } = {}
		const bag = Twill.Bag.new()
		test.Finally(function()
			bag:Destroy()
		end)
		test.True(select(2, Replication.WaitFor("PlayMoving", 20)), "the first value comes")
		Replication.Observe("PlayMoving.Step", function(step: any)
			table.insert(steps, step)
		end, bag)
		Replication.Observe("PlayMoving.Still.Deep", function(value: any)
			table.insert(stills, value or false)
		end, bag)
		Replication.Observe("PlayGone", function(value: any)
			table.insert(wholes, value or false)
		end, bag)
		Play:Fire("ready")
		test.Equal(Replication.WaitFor("PlayMoving.Finished", 25), true, "it ends")

		for index = 2, #steps do
			test.True(steps[index] > steps[index - 1], "steps come in order")
		end

		test.True(#steps >= 2, "a field that moves calls again")
		test.Equal(stills[#stills], false, "a field that is gone says so")
		test.True(#stills <= 2, "a field that stands still calls nobody")
		const moving: any = Replication.Get("PlayMoving")
		test.Equal(moving.Step, 40, "the last step")
		test.Equal(moving.List, {}, "a list that shrank to nothing")
		test.Equal(moving.Key3, { Inner = { 38 } }, "a table that was replaced")
		test.Equal(moving.Key4, nil, "a field that went away")
		test.Eventually(function()
			return Replication.Get("PlayGone") == nil
		end, "a key that is cleared goes away", 12)
		test.Equal(wholes[#wholes], false, "and says so")
		test.True(select(2, Replication.WaitFor("PlayTypes", 12)), "another key")
		test.Equal(Replication.Get("PlayTypes.At"), Vector3.new(1, 2, 3), "Roblox values arrive")
		test.Equal(Replication.Get("PlayTypes.Text"), "\0removed", "no text means something else")
	end,

	["nothing that belongs to another player arrives"] = function(test: Cases.Test)
		const player = Players.LocalPlayer :: Player
		test.Eventually(function()
			return Replication.Get("PlayOwn.Name") == player.Name
		end, "their own is here", 12)

		for _, other in Players:GetPlayers() do
			if other ~= player then
				test.Equal(Replication.Get(`Throttled{other.Name}`), nil, `what {other.Name} has of their own`)
				test.Equal(Replication.Get(`Frozen{other.Name}`), nil, "also when it is held back there")
			end
		end
	end,

	["a player has values of their own"] = function(test: Cases.Test)
		const name = (Players.LocalPlayer :: Player).Name
		test.Equal(Replication.WaitFor("PlayOwn.Name", 20), name, "theirs, and nobody else's")
		test.Equal(Replication.WaitFor("PlayShared", 12), `for {name}`, "it hides the shared one")
		test.Equal(Replication.WaitFor(`Frozen{name}`, 12), "before", "a frozen key arrives with the first view")
		test.Equal(Replication.WaitFor(`Throttled{name}`, 12), "before", "and so does a throttled one")
		test.Equal(Replication.WaitFor("PlayFalse", 12), false, "false is a value of their own too")
		test.Equal(Replication.Get("PlayUnsendable"), nil, "what cannot travel holds up nothing")
		Play:Fire("own")
		test.Eventually(function()
			return Replication.Get("PlayOwn.Coins") == 5 and Replication.Get("PlayOwn.Items.Sword") == true
		end, "it changes", 12)
		test.Eventually(function()
			return Replication.Get("PlayShared") == "for everyone"
		end, "the shared one shows again", 12)
		task.wait(0.3)
		test.Equal(Replication.Get(`Frozen{name}`), "before", "a frozen key stays as it was")
		test.Equal(Replication.Get(`Throttled{name}`), "before", "a throttled one waits")
		Play:Fire("unfreeze")
		test.Eventually(function()
			return Replication.Get(`Frozen{name}`) == "after" and Replication.Get(`Throttled{name}`) == "after"
		end, "then both catch up", 12)
	end,

	["waiting ends, and wrong arguments are refused"] = function(test: Cases.Test)
		const value, isHere = Replication.WaitFor("NeverThere.Field", 0.2)
		test.True(value == nil and isHere == false, "it gives up")
		const all: any = Replication

		for _, name in { "Get", "Observe", "WaitFor" } do
			for _, wrong in { "", "a..b", 5 } :: { any } do
				test.Raises(function()
					all[name](wrong, function() end)
				end, `Replication.{name} expects a key`)
			end
		end

		test.Raises(function()
			Replication.WaitFor("Key", -1)
		end, "expects a time")
		test.Raises(function()
			Replication.Observe("Key", 5 :: any)
		end, "expects a callback")
		test.Equal(all.Set, nil, "a client cannot write")
	end,
}
