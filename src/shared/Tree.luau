--[[
	Tree (Twill.Tree) - instances described as data, and built in one go.

	A spec is one table for each instance, and its keys are properties. Six keys
	carry the structure instead.

		const root, refs = Tree.Build({
			ClassName = "Frame",
			Name = "HUD",
			Children = {
				{ ClassName = "TextLabel", Ref = "Title", Text = "Hello" },
			},
		}, playerGui, bag)

	- ClassName is the one key every spec needs.
	- Name, Attributes, Events, and Children carry the rest of the structure.
	- Ref gives an instance a name, under which it is handed back.
	- The tree enters the world only when it is complete.
	- A tree that fails leaves nothing behind.

	Properties come first, then attributes, events, and children, so building a tree
	never calls a handler of its own.
]]

-- // VARIABLES // --
-- | Modules | --
const Bag = require("./Bag")

-- | Configuration | --
const STRUCTURE: { [any]: string } = table.freeze({
	ClassName = "string",
	Name = "string",
	Ref = "string",
	Attributes = "table",
	Events = "table",
	Children = "table",
}) :: any

-- | Types | --
--[[
	One instance. Every other key is a property.

	@field ClassName -- The class to make
	@field Name -- Its name
	@field Ref -- The name under which Build hands it back
	@field Attributes -- Its attributes
	@field Events -- What to connect, by the name of the event
	@field Children -- The instances inside it
]]
export type Spec = {
	ClassName: string,
	Name: string?,
	Ref: string?,
	Attributes: { [string]: any }?,
	Events: { [string]: (...any) -> () }?,
	Children: { Spec }?,
	[string]: any,
}

-- | State Management | --
const Tree = {}

-- // FUNCTIONS // --
-- | Private | --
--[[
	Refuses a spec whose structure cannot be built, instead of leaving a part out.

	@param spec any -- The spec
	@error Bad spec -- Raised with the key that is wrong
]]
const function expectSpec(spec: any)
	assert(type(spec) == "table", "Tree.Build expects a table for every instance")
	assert(type(spec.ClassName) == "string", "Tree.Build expects a ClassName string")
	assert(spec.Parent == nil, "Tree.Build takes the parent as its second argument, not in a spec")

	for key, kind in STRUCTURE do
		const value = spec[key]
		assert(
			value == nil or type(value) == kind,
			`Tree.Build expects {key} of a {spec.ClassName} to be a {kind}, got a {typeof(value)}`
		)
	end
end

--[[
	Builds one instance and everything below it.

	@param spec Spec -- What to build
	@param refs { [string]: Instance } -- Collects the named ones
	@param made { Instance } -- Collects all of them, so that a failure can undo them
	@return Instance -- The instance, not yet in the world
]]
local function build(spec: Spec, refs: { [string]: Instance }, made: { Instance }): Instance
	expectSpec(spec)

	const instance: any = Instance.new(spec.ClassName :: any)
	table.insert(made, instance)

	if spec.Name then
		instance.Name = spec.Name
	end

	for key, value in spec do
		if not STRUCTURE[key] then
			instance[key] = value
		end
	end

	for name, value in spec.Attributes or {} do
		instance:SetAttribute(name, value)
	end

	if spec.Ref then
		assert(not refs[spec.Ref], `Tree.Build was given the ref '{spec.Ref}' twice`)
		refs[spec.Ref] = instance
	end

	for name, callback in spec.Events or {} do
		instance[name]:Connect(callback)
	end

	for _, child in spec.Children or {} do
		build(child, refs, made).Parent = instance
	end

	return instance
end

-- | Public | --
--[[
	Builds a tree and puts it where it belongs.

	@param spec Spec -- What to build
	@param parent Instance? -- Where to put it; nowhere yet when left out
	@param owner Bag? -- A bag that destroys the tree when it closes
	@return Instance -- The top of the tree
	@return { [string]: Instance } -- The instances that were given a ref
	@error Bad spec -- Raised when any part cannot be built, and nothing is left behind
]]
function Tree.Build(spec: Spec, parent: Instance?, owner: Bag.Bag?): (Instance, { [string]: Instance })
	assert(owner == nil or Bag.Is(owner), "Tree.Build expects a bag as the owner, or nothing")
	assert(parent == nil or typeof(parent) == "Instance", "Tree.Build expects an instance as the parent, or nothing")

	const refs: { [string]: Instance } = {}
	const made: { Instance } = {}
	const succeeded, result = pcall(function(): Instance
		const root = build(spec, refs, made)

		if owner then
			owner:Add(root)
		end

		root.Parent = parent

		return root
	end)

	if not succeeded then
		for _, instance in made do
			instance:Destroy()
		end

		error(result, 2)
	end

	return result, refs
end

-- // INITIALIZATION // --
return table.freeze(Tree)
