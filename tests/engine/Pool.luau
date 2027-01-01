-- // VARIABLES // --
-- | Services | --
const Workspace = game:GetService("Workspace")

-- | Modules | --
const Cases = require("@game/ReplicatedStorage/TwillTests/Cases")
const Twill = require("@game/ServerScriptService/Twill")

const Pool = Twill.Pool

-- // FUNCTIONS // --
--[[
	Makes an anchored part to copy.

	@return Part -- The part, not in the world
]]
const function newTemplate(): Part
	const template = Instance.new("Part")
	template.Anchored = true

	return template
end

--[[
	Makes a pool that ends with the case.

	@param test Cases.Test -- The case it is for
	@param template any -- What to copy
	@param options any? -- Its options
	@return any -- The pool
]]
const function newPool(test: Cases.Test, template: any, options: any?): any
	const pool = Pool.new(template, options)
	test.Finally(function()
		pool:Destroy()
	end)

	return pool
end

--[[
	Counts the copies of a pool.

	@param pool any -- The pool
	@return string -- Those that wait, and those that are out
]]
const function countOf(pool: any): string
	const waiting, out = pool:Count()

	return `{waiting} wait, {out} out`
end

-- // INITIALIZATION // --
return {
	["copies are made ahead, handed out in place, and used again"] = function(test: Cases.Test)
		const pool = newPool(test, newTemplate(), { Size = 2, Max = 3 })
		test.Equal(countOf(pool), "2 wait, 0 out", "filled ahead")

		const first = pool:Take(CFrame.new(1, 2, 3))
		test.True(first.Position:FuzzyEq(Vector3.new(1, 2, 3), 1e-3), "it is where it was asked")
		test.Equal(first.Parent, Workspace, "in the world")
		pool:Take()
		pool:Take()
		test.Equal(countOf(pool), "0 wait, 3 out", "it grew to its ceiling")
		test.Equal(pool:Take(), nil, "and no further")

		pool:Return(first)
		test.True(first.Position.Y > 1e6, "a returned copy leaves the world")
		test.Equal(pool:Take(), first, "and is the next to go out")
	end,

	["what the pool has not handed out is refused"] = function(test: Cases.Test)
		const pool = newPool(test, newTemplate(), { Size = 1 })
		const copy = pool:Take()
		pool:Return(copy)

		for _, wrong in { copy, Workspace.Terrain } :: { any } do
			test.Raises(function()
				pool:Return(wrong)
			end, "has not handed out")
		end

		test.Equal(countOf(pool), "1 wait, 0 out", "nothing was counted twice")
	end,

	["a copy destroyed elsewhere is forgotten, and its return is no error"] = function(test: Cases.Test)
		const pool = newPool(test, newTemplate(), { Size = 2, Max = 2 })
		const out = pool:Take()
		out:Destroy()
		test.Eventually(function()
			return countOf(pool) == "1 wait, 0 out"
		end, "the one that was out")
		pool:Return(out)
	end,

	["a copy destroyed while it waits is never handed out"] = function(test: Cases.Test)
		const pool = newPool(test, newTemplate(), { Size = 2, Max = 2 })
		pool:Take()

		const waiting = pool:Take()
		pool:Return(waiting)
		waiting:Destroy()

		const fresh = pool:Take()
		test.True(fresh and fresh ~= waiting and fresh.Parent, "another is made in its place")
		test.Equal(pool:Take(), nil, "and the ceiling still holds")
	end,

	["a returned copy is anchored again as the template is"] = function(test: Cases.Test)
		const model = Instance.new("Model")
		const root = newTemplate()
		const loose = Instance.new("Part")
		loose.Name = "Loose"
		root.Parent = model
		loose.Parent = root
		model.PrimaryPart = root

		const pool = newPool(test, model, { Size = 1 })
		const copy = pool:Take(CFrame.new(0, 50, 0))
		copy.PrimaryPart.Anchored = false
		pool:Return(copy)

		test.True(copy.PrimaryPart.Anchored, "the part that was anchored")
		test.True(not copy.PrimaryPart.Loose.Anchored, "not the one that never was")
	end,

	["a pool closes with its owner, and starts nothing for a closed one"] = function(test: Cases.Test)
		const folder = Instance.new("Folder")
		folder.Parent = Workspace
		test.Finally(function()
			folder:Destroy()
		end)

		const bag = Twill.Bag.new()
		const pool: any = Pool.new(newTemplate(), { Size = 2, Parent = folder }, bag)
		const out = pool:Take()
		bag:Destroy()
		pool:Return(out)
		test.Equal(#folder:GetChildren(), 0, "every copy is gone")
		test.Equal(pool:Take(), nil, "and none is made")

		test.Raises(function()
			Pool.new(newTemplate(), { Parent = folder }, bag)
		end, "destroyed")
		test.Equal(#folder:GetChildren(), 0, "a closed owner gets no copies")
	end,

	["templates and options that cannot work are refused"] = function(test: Cases.Test)
		const locked = newTemplate()
		locked.Archivable = false

		const wrong: { [string]: { any } } = {
			["a part or a model"] = { Instance.new("Folder") },
			["not Archivable"] = { locked },
			["expects Size"] = { newTemplate(), { Size = 1.5 } },
			["expects Max"] = { newTemplate(), { Size = 5, Max = 2 } },
			["expects Parent"] = { newTemplate(), { Parent = "Workspace" } },
			["expects Park"] = { newTemplate(), { Park = Vector3.zero } },
			["a bag as the owner"] = { newTemplate(), nil, {} },
		}

		for reason, arguments in wrong do
			test.Raises(function()
				(Pool.new :: any)(table.unpack(arguments, 1, 3))
			end, reason)
		end
	end,
}
