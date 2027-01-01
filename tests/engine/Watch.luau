-- // VARIABLES // --
-- | Services | --
const CollectionService = game:GetService("CollectionService")
const Players = game:GetService("Players")
const Workspace = game:GetService("Workspace")

-- | Modules | --
const Cases = require("@game/ReplicatedStorage/TwillTests/Cases")
const Twill = require("@game/ServerScriptService/Twill")

const Watch = Twill.Watch

-- | Configuration | --
const TAG = "TwillTestTag"

-- // FUNCTIONS // --
--[[
	Makes a folder in the world with children, gone again when the case ends.

	@param test Cases.Test -- The case it is for
	@param names { string } -- The children
	@return Folder -- The folder
]]
const function newFolder(test: Cases.Test, names: { string }): Folder
	const folder = Instance.new("Folder")

	for _, name in names do
		const child = Instance.new("Folder")
		child.Name = name
		child.Parent = folder
	end

	folder.Parent = Workspace
	test.Finally(function()
		folder:Destroy()
	end)

	return folder
end

--[[
	Adds a child to a folder.

	@param folder Folder -- Where to add it
]]
const function addChild(folder: Folder)
	const child = Instance.new("Folder")
	child.Parent = folder
end

-- // INITIALIZATION // --
return {
	["everything is announced once, whether it was there or arrives"] = function(test: Cases.Test)
		const folder = newFolder(test, { "standing" })
		const counts: { [string]: number } = {}
		const handle = Watch.Children(folder, function(child: Instance)
			counts[child.Name] = (counts[child.Name] or 0) + 1
		end)
		test.Finally(function()
			handle:Destroy()
		end)

		const arriving = Instance.new("Folder")
		arriving.Name = "arriving"
		arriving.Parent = folder
		test.Eventually(function()
			return counts.arriving
		end, "the new one is announced")
		task.wait()
		test.Equal(counts, { standing = 1, arriving = 1 }, "each once")
	end,

	["the bag of a member closes when it leaves, and a return is a new arrival"] = function(test: Cases.Test)
		const folder = newFolder(test, { "child" })
		const child = folder:FindFirstChild("child") :: Instance
		const bags: { any } = {}
		const handle = Watch.Children(folder, function(_, bag: any)
			table.insert(bags, bag)
		end)
		test.Finally(function()
			handle:Destroy()
		end)

		child.Parent = Workspace
		test.Eventually(function()
			return bags[1]:IsDestroyed()
		end, "the bag closed")
		child.Parent = folder
		test.Eventually(function()
			return #bags == 2
		end, "it is announced again")
		test.True(not bags[2]:IsDestroyed(), "with an open bag")
	end,

	["ending the watch closes every bag and announces nothing more"] = function(test: Cases.Test)
		const folder = newFolder(test, { "a", "b" })
		const owner = Twill.Bag.new()
		const bags: { any } = {}

		const function keep(_: Instance, bag: any)
			table.insert(bags, bag)
		end

		Watch.Children(folder, keep, owner)
		const handle = Watch.Children(folder, keep)
		test.Equal(#bags, 4, "both watches announced both")
		owner:Destroy()
		handle:Destroy()
		handle:Destroy()

		for _, bag in bags do
			test.True(bag:IsDestroyed(), "a bag closed")
		end

		addChild(folder)
		task.wait(0.05)
		test.Equal(#bags, 4, "nothing more came")
	end,

	["a callback that raises or waits holds nobody up"] = function(test: Cases.Test)
		const folder = newFolder(test, { "raises", "waits", "fine" })
		const seen: { [string]: boolean } = {}
		local reports = 0

		Twill.Log.SetErrorHandler(function()
			reports += 1
		end)
		const handle = Watch.Children(folder, function(child: Instance)
			if child.Name == "raises" then
				error("deliberate")
			elseif child.Name == "waits" then
				task.wait(60)
			end

			seen[child.Name] = true
		end)
		test.Finally(function()
			Twill.Log.SetErrorHandler(nil)
			handle:Destroy()
		end)

		test.True(seen.fine, "the last was announced at once")
		test.Equal(reports, 1, "the failure was reported")
	end,

	["a member another callback removed first is not announced"] = function(test: Cases.Test)
		const folder = newFolder(test, { "a", "b" })
		const open: { any } = {}
		const handle = Watch.Children(folder, function(_, bag: any)
			table.insert(open, bag)
			folder:ClearAllChildren()
		end)

		task.wait(0.05)
		test.Equal(#open, 1, "only the first was announced")
		test.True(open[1]:IsDestroyed(), "its bag closed as it left")
		handle:Destroy()
	end,

	["a watch that its own callback ends announces no more"] = function(test: Cases.Test)
		const folder = newFolder(test, { "a", "b", "c" })
		const owner = Twill.Bag.new()
		const bags: { any } = {}

		Watch.Children(folder, function(_, bag: any)
			table.insert(bags, bag)
			owner:Destroy()
		end, owner)

		test.Equal(#bags, 1, "it stopped at the first")
		test.True(bags[1]:IsDestroyed(), "and closed it")
	end,

	["a destroyed owner starts no watch"] = function(test: Cases.Test)
		const folder = newFolder(test, { "a" })
		const owner = Twill.Bag.new()
		local calls = 0

		owner:Destroy()
		test.Raises(function()
			Watch.Children(folder, function()
				calls += 1
			end, owner)
		end, "destroyed")
		addChild(folder)
		task.wait(0.05)
		test.Equal(calls, 0, "nothing was announced")
	end,

	["a tag is followed as it comes and goes"] = function(test: Cases.Test)
		const folder = newFolder(test, { "a", "b" })
		const first = folder:FindFirstChild("a") :: Instance
		const second = folder:FindFirstChild("b") :: Instance
		const bags: { [Instance]: any } = {}

		CollectionService:AddTag(first, TAG)
		const handle = Watch.Tagged(TAG, function(instance: Instance, bag: any)
			bags[instance] = bag
		end)
		test.Finally(function()
			handle:Destroy()
		end)

		test.True(bags[first], "what had the tag")
		CollectionService:AddTag(second, TAG)
		test.Eventually(function()
			return bags[second]
		end, "what gets it")
		CollectionService:RemoveTag(first, TAG)
		test.Eventually(function()
			return bags[first]:IsDestroyed()
		end, "what loses it")
	end,

	["everyone here is announced"] = function(test: Cases.Test)
		const seen: { [Player]: boolean } = {}
		const handle = Watch.Players(function(player: Player)
			seen[player] = true
		end)

		for _, player in Players:GetPlayers() do
			test.True(seen[player], `{player.Name} was announced`)
		end

		handle:Destroy()
		test.True(true, "it ended")
	end,

	["arguments nobody could follow are refused"] = function(test: Cases.Test)
		const watch: any = Watch

		test.Raises(function()
			watch.Children(5, print)
		end, "Watch.Children expects an Instance")
		test.Raises(function()
			watch.Children(Workspace)
		end, "Watch.Children expects a callback")
		test.Raises(function()
			watch.Tagged("", print)
		end, "Watch.Tagged expects a tag name")
		test.Raises(function()
			watch.Players()
		end, "Watch.Players expects a callback")
	end,

	["a tagged member that left the world before its turn is not announced"] = function(test: Cases.Test)
		const folder = newFolder(test, { "a", "b" })
		const open: { any } = {}

		for _, child in folder:GetChildren() do
			CollectionService:AddTag(child, TAG)
		end

		const handle = Watch.Tagged(TAG, function(_, bag: any)
			table.insert(open, bag)

			for _, child in folder:GetChildren() do
				child.Parent = nil
			end
		end)

		task.wait(0.05)
		test.Equal(#open, 1, "only the first was announced")
		test.True(open[1]:IsDestroyed(), "its bag closed as it left")
		handle:Destroy()
	end,
}
