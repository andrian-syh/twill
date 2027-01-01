-- // VARIABLES // --
-- | Services | --
const Workspace = game:GetService("Workspace")

-- | Modules | --
const Cases = require("@game/ReplicatedStorage/TwillTests/Cases")
const Twill = require("@game/ServerScriptService/Twill")

const Tree = Twill.Tree

-- // INITIALIZATION // --
return {
	["a tree is built as described, and hands back what has a ref"] = function(test: Cases.Test)
		local calls = 0
		const root: any, refs = Tree.Build({
			ClassName = "Folder",
			Name = "TwillTestTree",
			Attributes = { Kind = "test" },
			Children = {
				{
					ClassName = "IntValue",
					Name = "Counter",
					Ref = "counter",
					Value = 7,
					Events = {
						Changed = function()
							calls += 1
						end,
					},
				},
				{ ClassName = "StringValue", Name = "Label", Value = "hello" },
			},
		}, Workspace)
		test.Finally(function()
			root:Destroy()
		end)

		test.Equal(root.Parent, Workspace, "it is where it belongs")
		test.Equal(root:GetAttribute("Kind"), "test", "with its attribute")
		test.Equal(root.Counter.Value, 7, "with a property of a child")
		test.Equal(refs, { counter = root.Counter }, "only what has a ref is handed back")
		task.wait()
		test.Equal(calls, 0, "building called no handler")

		root.Counter.Value = 9
		test.Eventually(function()
			return calls == 1
		end, "a later change does")
	end,

	["a tree closes with its owner"] = function(test: Cases.Test)
		const bag = Twill.Bag.new()
		const root = Tree.Build({ ClassName = "Folder" }, Workspace, bag)

		test.Equal(bag:Count(), 1, "the bag holds it")
		bag:Destroy()
		test.Equal(root.Parent, nil, "it is gone")
	end,

	["a tree that cannot be built leaves nothing behind, and says what is wrong"] = function(test: Cases.Test)
		const gone = Twill.Bag.new()
		gone:Destroy()

		const wrong: { [string]: { any } } = {
			["ClassName string"] = { { Name = "x" } },
			["NoSuchClass"] = { { ClassName = "NoSuchClass" } },
			["NoSuchProperty"] = { { ClassName = "Folder", NoSuchProperty = 1 } },
			["to be a string"] = { { ClassName = "Folder", Name = 5 } },
			["to be a table"] = { { ClassName = "Folder", Children = "none" } },
			["the ref 'a' twice"] = {
				{ ClassName = "Folder", Ref = "a", Children = { { ClassName = "Folder", Ref = "a" } } },
			},
			["second argument"] = { { ClassName = "Folder", Parent = Workspace } },
			["destroyed"] = { { ClassName = "Folder" }, Workspace, gone },
			["a bag as the owner"] = { { ClassName = "Folder" }, Workspace, 5 },
			["an instance as the parent"] = { { ClassName = "Folder" }, "Workspace" },
			["a table for every instance"] = { { ClassName = "Folder", Children = { 5 } } },
		}

		const before = #Workspace:GetChildren()

		for reason, arguments in wrong do
			test.Raises(function()
				(Tree.Build :: any)(table.unpack(arguments, 1, 3))
			end, reason)
		end

		test.Equal(#Workspace:GetChildren(), before, "the world is as it was")
	end,

	["instances made before a failure are destroyed"] = function(test: Cases.Test)
		const held = Instance.new("ObjectValue")
		local made: Instance? = nil

		pcall(
			Tree.Build,
			{
				ClassName = "Folder",
				Children = {
					{
						ClassName = "Folder",
						Events = {
							Destroying = function()
								held.Name = "destroyed"
							end,
						},
					},
					{ ClassName = "NoSuchClass" },
				},
			} :: any
		)
		made = held
		test.Eventually(function()
			return made and made.Name == "destroyed"
		end, "the first child was destroyed")
	end,
}
