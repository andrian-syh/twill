-- // VARIABLES // --
-- | Services | --
const Workspace = game:GetService("Workspace")

-- | Modules | --
const Cases = require("@game/ReplicatedStorage/TwillTests/Cases")
const Twill = require("@game/ServerScriptService/Twill")

const Bag = Twill.Bag

-- // FUNCTIONS // --
--[[
	Makes a folder in the world, gone again when the case ends.

	@param test Cases.Test -- The case it is for
	@return Folder -- The folder
]]
const function newFolder(test: Cases.Test): Folder
	const folder = Instance.new("Folder")
	folder.Parent = Workspace
	test.Finally(function()
		folder:Destroy()
	end)

	return folder
end

-- // INITIALIZATION // --
return {
	["a bag destroys its instances and ends its connections"] = function(test: Cases.Test)
		const bag = Bag.new()
		const folder = newFolder(test)
		const event = Instance.new("BindableEvent")
		local calls = 0

		const copy = bag:Clone(folder)
		copy.Parent = Workspace
		const connection = bag:Connect(event.Event, function()
			calls += 1
		end)
		event:Fire()
		test.Eventually(function()
			return calls == 1
		end, "the listener runs")

		bag:Destroy()
		event:Fire()
		task.wait()
		test.Equal(copy.Parent, nil, "the copy is gone")
		test.Equal(folder.Parent, Workspace, "the original is not")
		test.Equal(connection.Connected, false, "the connection ended")
		test.Equal(calls, 1, "the listener stopped")
	end,

	["a bag closes when the instance it is attached to goes"] = function(test: Cases.Test)
		const bag = Bag.new()
		const folder = newFolder(test)

		bag:Add(function() end)
		bag:AttachTo(newFolder(test))
		bag:AttachTo(folder)
		test.Equal(bag:Count(), 2, "attaching again replaces the first watch")

		bag:Detach()
		test.Equal(bag:Count(), 1, "detaching keeps the rest")

		bag:AttachTo(folder)
		folder:Destroy()
		test.Eventually(function()
			return bag:IsDestroyed()
		end, "the bag closed")
	end,

	["attaching to an instance that is already gone closes at once"] = function(test: Cases.Test)
		const bag = Bag.new()

		test.Equal(bag:AttachTo(Instance.new("Folder")), nil, "there is nothing to watch")
		test.True(bag:IsDestroyed(), "the bag closed")
		test.Raises(function()
			Bag.new():AttachTo(5 :: any)
		end, "expects an instance")
	end,

	["binding to a frame is refused on a server"] = function(test: Cases.Test)
		test.Raises(function()
			Bag.new():Bind("TwillTest", 1, function() end)
		end, "on a client")
	end,

	["an instance without the named method is refused by name"] = function(test: Cases.Test)
		test.Raises(function()
			Bag.new():Add(Instance.new("Folder"), "Explode")
		end, "no 'Explode' method")
	end,

	["cleaning a bag keeps it attached"] = function(test: Cases.Test)
		const bag = Bag.new()
		const folder = newFolder(test)
		local isClosed = false

		bag:Add(function()
			isClosed = true
		end)
		bag:AttachTo(folder)
		bag:Clean()
		test.True(isClosed and not bag:IsDestroyed(), "it is empty and usable")

		folder:Destroy()
		test.Eventually(function()
			return bag:IsDestroyed()
		end, "it still closes with the instance")
	end,
}
