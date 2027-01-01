--[[
	Pool (Twill.Pool) - parts and models used again instead of made again.

	Clones a template ahead of need, and hands the copies out and back. A waiting
	copy is moved far out of the world and keeps its parent, so taking one and
	returning one are only moves.

		const bullets = Pool.new(template, { Size = 50, Parent = workspace.Effects }, bag)
		const bullet = bullets:Take(muzzle.CFrame)
		bullets:Return(bullet)

	- Grows when it runs dry, up to a ceiling.
	- Forgets a copy that something else destroyed.
	- Anchors a returned copy again where the template is anchored.
	- Destroys every copy it made when it is destroyed.

	A waiting copy is still simulated, so anchor the template. One that is not
	anchored falls while it waits, and is destroyed below the world.
]]

-- // VARIABLES // --
-- | Modules | --
const Bag = require("./Bag")

-- | Configuration | --
const PARK = CFrame.new(0, 1e7, 0)
const DEFAULT_SIZE = 10

-- | Types | --
--[[
	How many copies there are, and where they wait.

	@field Size -- How many are made at once, 10 when left out
	@field Max -- The most there can be. No limit when left out
	@field Parent -- Where the copies live, Workspace when left out
	@field Park -- Where a copy waits; far above the world when left out
]]
export type Options = {
	Size: number?,
	Max: number?,
	Parent: Instance?,
	Park: CFrame?,
}

export type Pool = {
	Take: (self: Pool, at: CFrame?) -> Instance?,
	Return: (self: Pool, instance: Instance) -> (),
	Count: (self: Pool) -> (number, number),
	Destroy: (self: Pool) -> (),
}

-- | State Management | --
const Pool = {}

const pool = {}
pool.__index = pool

-- // FUNCTIONS // --
-- | Private | --
--[[
	Moves a part or model.

	@param instance any -- What to move
	@param at CFrame -- Where to
]]
const function place(instance: any, at: CFrame)
	if instance:IsA("BasePart") then
		instance.CFrame = at
	else
		instance:PivotTo(at)
	end
end

--[[
	Lists the parts of a copy that are anchored.

	@param copy Instance -- The copy
	@return { BasePart } -- The parts
]]
const function anchoredParts(copy: Instance): { BasePart }
	const parts: { BasePart } = {}

	for _, instance in { copy, table.unpack(copy:GetDescendants()) } do
		if instance:IsA("BasePart") and instance.Anchored then
			table.insert(parts, instance)
		end
	end

	return parts
end

--[[
	Forgets a copy that is gone, so that another can be made in its place.

	@param self any -- The pool
	@param copy Instance -- The copy
]]
const function forget(self: any, copy: Instance)
	const watching = self.Copies[copy]

	if not watching then
		return
	end

	self.Copies[copy] = nil
	self.Anchored[copy] = nil
	self.Out[copy] = nil
	self.Gone[copy] = true
	self.Made -= 1

	const at = table.find(self.Free, copy)

	if at then
		table.remove(self.Free, at)
	end

	self.Bag:Release(copy)
	self.Bag:Remove(watching)
end

--[[
	Makes one more copy, waiting out of the world.

	@param self any -- The pool
	@return Instance -- The copy
]]
const function grow(self: any): Instance
	const copy = self.Template:Clone()
	place(copy, self.Park)
	copy.Parent = self.Parent

	self.Made += 1
	self.Anchored[copy] = anchoredParts(copy)
	self.Bag:Add(copy)
	self.Copies[copy] = self.Bag:Connect(copy.Destroying, function()
		forget(self, copy)
	end)

	return copy
end

-- | Public | --
-- [ Pool ] --
--[[
	Hands out a copy, made on the spot when none waits.

	@param at CFrame? -- Where to put it; left out of the world without one
	@return Instance? -- The copy, or nothing at the ceiling or after Destroy
]]
function pool.Take(self: any, at: CFrame?): Instance?
	assert(at == nil or typeof(at) == "CFrame", "Pool:Take expects a CFrame or nothing")

	if self.IsDestroyed then
		return nil
	end

	local copy: any = table.remove(self.Free)

	while copy and not copy.Parent do
		forget(self, copy)
		copy = table.remove(self.Free)
	end

	if not copy then
		if self.Made >= self.Max then
			return nil
		end

		copy = grow(self)
	end

	self.Out[copy] = true

	if at then
		place(copy, at)
	end

	return copy
end

--[[
	Takes a copy back. One that was destroyed while it was out is let go.

	@param instance Instance -- The copy
	@error Not out -- Raised for anything this pool has not handed out
]]
function pool.Return(self: any, instance: Instance)
	if self.IsDestroyed or self.Gone[instance] then
		return
	end

	if not self.Out[instance] then
		error("Pool:Return was given something this pool has not handed out", 2)
	end

	if not instance.Parent then
		instance:Destroy()
		forget(self, instance)
		return
	end

	self.Out[instance] = nil

	for _, part in self.Anchored[instance] do
		part.Anchored = true
	end

	place(instance, self.Park)
	table.insert(self.Free, instance)
end

--[[
	Returns how many copies wait, and how many are out.

	@return number -- The copies that wait
	@return number -- The copies that are out
]]
function pool.Count(self: any): (number, number)
	return #self.Free, self.Made - #self.Free
end

--[[
	Destroys every copy, also those that are out. Does nothing the second time.
]]
function pool.Destroy(self: any)
	if self.IsDestroyed then
		return
	end

	self.IsDestroyed = true

	if self.Owner then
		self.Owner:Release(self)
	end

	self.Bag:Destroy()
	table.clear(self.Free)
	table.clear(self.Out)
	table.clear(self.Copies)
	table.clear(self.Anchored)
end

-- [ Module ] --
--[[
	Makes a pool of copies.

	@param template BasePart | Model -- What to copy
	@param options Options? -- How many, where they live, and where they wait
	@param owner Bag? -- A bag that destroys the pool when it closes
	@return Pool -- The pool, filled
	@error Bad arguments -- Raised on a template or option that cannot be used
]]
function Pool.new(template: BasePart | Model, options: Options?, owner: Bag.Bag?): Pool
	const given: any = options or {}
	const size = given.Size or DEFAULT_SIZE
	const max = given.Max or math.huge
	const isCopyable = typeof(template) == "Instance" and (template:IsA("BasePart") or template:IsA("Model"))

	assert(isCopyable, "Pool.new expects a part or a model as the template")
	assert(template.Archivable, "Pool.new expects a template that can be cloned; it is not Archivable")
	assert(
		type(size) == "number" and size >= 0 and size % 1 == 0,
		"Pool.new expects Size to be a whole number of zero or more"
	)
	assert(
		type(max) == "number" and max >= size and (max == math.huge or max % 1 == 0),
		"Pool.new expects Max to be a whole number no smaller than Size"
	)
	assert(
		given.Parent == nil or typeof(given.Parent) == "Instance",
		"Pool.new expects Parent to be an instance or nothing"
	)
	assert(given.Park == nil or typeof(given.Park) == "CFrame", "Pool.new expects Park to be a CFrame or nothing")
	assert(owner == nil or Bag.Is(owner), "Pool.new expects a bag as the owner, or nothing")

	const self = setmetatable({
		Template = template,
		Parent = given.Parent or workspace,
		Park = given.Park or PARK,
		Max = max,
		Made = 0,
		Free = {},
		Out = {},
		Copies = {},
		Anchored = {},
		Gone = setmetatable({}, { __mode = "k" }),
		Bag = Bag.new(),
		Owner = owner,
		IsDestroyed = false,
	}, pool)

	if owner then
		owner:Add(self)
	end

	for _ = 1, size do
		table.insert(self.Free, grow(self))
	end

	return self :: any
end

-- // INITIALIZATION // --
return table.freeze(Pool)
