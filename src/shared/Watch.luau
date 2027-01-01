--[[
	Watch (Twill.Watch) - runs code for every player, child, or tagged instance, now and later.

	The function runs once for each one that is there already, and once for each that comes.
	Each gets a bag that closes when it goes.

		Watch.Tagged("KillBrick", function(part, bag)
			bag:Connect(part.Touched, onTouched)
		end)

	- Follows the players, the instances with a tag, or the children of an instance.
	- Closes every bag when you stop following.
	- Reports a function that raises, and goes on with the next one.
]]

-- // VARIABLES // --
-- | Services | --
const CollectionService = game:GetService("CollectionService")
const Players = game:GetService("Players")

-- | Modules | --
const Bag = require("./Bag")
const Log = require("./Log")

-- | Types | --
export type Handle = {
	Destroy: (self: Handle) -> (),
}

-- | State Management | --
const Watch = {}

const logger = Log.new("Twill.Watch")

-- // FUNCTIONS // --
-- | Private | --
--[[
	Follows a set, announcing every member exactly once however it got there.

	@param joined RBXScriptSignal -- Fires with an instance entering the set
	@param left RBXScriptSignal -- Fires with an instance leaving it
	@param already () -> { T } -- Returns everything in the set right now
	@param isMember (instance: T) -> boolean -- Whether an instance is still in the set
	@param onAdded (instance: T, bag: Bag.Bag) -> () -- Called once per instance, with a bag that closes when it leaves
	@param owner Bag.Bag? -- The bag the handle belongs to
	@return Handle -- Ends the following, closing every member's bag
]]
const function follow<T>(
	joined: RBXScriptSignal,
	left: RBXScriptSignal,
	already: () -> { T },
	isMember: (instance: T) -> boolean,
	onAdded: (instance: T, bag: Bag.Bag) -> (),
	owner: Bag.Bag?
): Handle
	const bag = if owner then owner:Extend() else Bag.new()
	const seen: { [Instance]: any } = {}

	const function forget(instance: Instance)
		const held = seen[instance]

		if not held then
			return
		end

		seen[instance] = nil
		held:Destroy()
	end

	const function greet(instance: Instance)
		if seen[instance] or bag:IsDestroyed() or not isMember(instance :: any) then
			return
		end

		const held = Bag.new()
		seen[instance] = held

		const greeted, problem = xpcall(onAdded :: any, debug.traceback, instance, held)

		if not greeted then
			logger:Error(`a member could not be greeted and was stepped over: {problem}`)
		end
	end

	bag:Add(function()
		for instance in seen do
			forget(instance)
		end
	end)

	bag:Connect(joined, greet)
	bag:Connect(left, forget)

	for _, instance in already() do
		task.spawn(greet, instance)
	end

	const handle = {}

	function handle.Destroy()
		if not (owner and owner:Remove(bag)) then
			bag:Destroy()
		end
	end

	return handle :: any
end

-- | Public | --
--[[
	Runs a function for every player who is here, and for each who joins.

	@param onAdded (player: Player, bag: Bag.Bag) -> () -- Called once per player, with a bag that closes when they leave
	@param owner Bag.Bag? -- The bag the handle belongs to
	@return Handle -- Ends the following, closing every player's bag
	@error Missing callback -- Raised when no callback is given
]]
function Watch.Players(onAdded: (player: Player, bag: Bag.Bag) -> (), owner: Bag.Bag?): Handle
	assert(type(onAdded) == "function", "Watch.Players expects a callback")

	return follow(Players.PlayerAdded, Players.PlayerRemoving, function()
		return Players:GetPlayers()
	end, function(player: Player)
		return player.Parent == Players
	end, onAdded, owner)
end

--[[
	Runs a function for every instance with a tag, now and later.

	@param tag string -- The tag to follow
	@param onAdded (instance: Instance, bag: Bag.Bag) -> () -- Called once per instance, with a bag that closes when the tag goes
	@param owner Bag.Bag? -- The bag the handle belongs to
	@return Handle -- Ends the following, closing every member's bag
	@error Bad arguments -- Raised when the tag is empty or no callback is given
]]
function Watch.Tagged(tag: string, onAdded: (instance: Instance, bag: Bag.Bag) -> (), owner: Bag.Bag?): Handle
	assert(type(tag) == "string" and tag ~= "", "Watch.Tagged expects a tag name")
	assert(type(onAdded) == "function", "Watch.Tagged expects a callback")

	return follow(
		CollectionService:GetInstanceAddedSignal(tag),
		CollectionService:GetInstanceRemovedSignal(tag),
		function()
			return CollectionService:GetTagged(tag)
		end,
		function(instance: Instance)
			return CollectionService:HasTag(instance, tag) and instance:IsDescendantOf(game)
		end,
		onAdded,
		owner
	)
end

--[[
	Runs a function for every direct child of an instance, now and later.

	@param parent Instance -- Whose children to follow
	@param onAdded (child: Instance, bag: Bag.Bag) -> () -- Called once per child, with a bag that closes when it goes
	@param owner Bag.Bag? -- The bag the handle belongs to
	@return Handle -- Ends the following, closing every child's bag
	@error Bad arguments -- Raised when the parent is not an Instance or no callback is given
]]
function Watch.Children(parent: Instance, onAdded: (child: Instance, bag: Bag.Bag) -> (), owner: Bag.Bag?): Handle
	assert(typeof(parent) == "Instance", "Watch.Children expects an Instance")
	assert(type(onAdded) == "function", "Watch.Children expects a callback")

	return follow(parent.ChildAdded, parent.ChildRemoved, function()
		return parent:GetChildren()
	end, function(child: Instance)
		return child.Parent == parent
	end, onAdded, owner)
end

-- // INITIALIZATION // --
return table.freeze(Watch)
