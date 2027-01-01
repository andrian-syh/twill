--[[
	Scope (Twill.Scope) - bags that close by themselves when their owner goes.

	Ask for the bag that lives as long as a thing should, put what you made into
	it, and never disconnect anything by hand. Asking again gives the same bag.

		Scope.Player(player):Connect(someSignal, onSomething)
		Scope.Alive(character):Add(aura)

	- Player closes when that player leaves.
	- Character closes when the model goes, at respawn and not at death.
	- Alive closes at the moment of death.
	- Framework stays open as long as the server or client runs.
]]

-- // VARIABLES // --
-- | Services | --
const Players = game:GetService("Players")

-- | Modules | --
const Bag = require("./Bag")
const Registry = require("@self/Registry")

-- | Configuration | --
const LIFE = table.freeze({ "life" })

-- | Types | --
export type Bag = Bag.Bag

-- | State Management | --
const Scope = {}

const framework = Bag.new()

-- // FUNCTIONS // --
-- | Private | --
--[[
	Reports whether a value is an instance of a class.

	@param value any -- What was given
	@param class string -- The class it should be
	@return boolean -- True when it is
]]
const function isA(value: any, class: string): boolean
	return typeof(value) == "Instance" and (value :: Instance):IsA(class)
end

--[[
	Closes the character bags of a player as the characters go.

	@param player Player -- The player to watch
]]
const function watch(player: Player)
	Scope.Player(player):Connect(player.CharacterRemoving, function(character: Model)
		Registry.Close(Registry.Characters, character)
	end)
end

--[[
	Runs a callback when a humanoid dies, or at the end of the frame when it is
	dead already. Running out of health is a death, also for a model without a
	body, which the engine never reports as died.

	@param humanoid Humanoid -- Who to follow
	@param bag Bag -- What the following ends with
	@param callback () -> () -- What to run; it may run more than once
]]
const function onDeath(humanoid: Humanoid, bag: Bag, callback: () -> ())
	if humanoid.Health <= 0 or humanoid:GetState() == Enum.HumanoidStateType.Dead then
		task.defer(callback)
		return
	end

	bag:Connect(humanoid.Died, callback)
	bag:Connect(humanoid.HealthChanged, function(health: number)
		if health <= 0 then
			callback()
		end
	end)
end

-- | Public | --
--[[
	Returns the bag that stays open as long as this server or client runs.

	@return Bag -- The same bag for everyone
]]
function Scope.Framework(): Bag
	return framework
end

--[[
	Returns the bag that closes when a player leaves. For a player who has left
	already it closes a moment later, so nothing put into it stays behind.

	@param player Player -- Whose bag
	@return Bag -- The same bag for everyone who asks
	@error Not a player -- Raised when given anything else
]]
function Scope.Player(player: Player): Bag
	assert(isA(player, "Player"), "Scope.Player expects a Player")

	const existing = Registry.Players[player]

	if existing then
		return existing
	end

	const bag = Bag.new()

	if player.Parent ~= Players or Registry.Leaving[player] then
		task.defer(bag.Destroy, bag)
		return bag
	end

	Registry.Players[player] = bag

	return bag
end

--[[
	Returns the bag that closes when a character goes, at respawn and not at death.

	@param character Model -- Whose bag
	@return Bag -- The same bag for everyone who asks
	@error Not a model -- Raised when given anything else
]]
function Scope.Character(character: Model): Bag
	assert(isA(character, "Model"), "Scope.Character expects a Model")

	const existing = Registry.Characters[character]

	if existing then
		return existing
	end

	const bag = Bag.new()
	Registry.Characters[character] = bag

	bag:Add(function()
		Registry.Characters[character] = nil
	end)
	bag:Connect(character.Destroying, function()
		bag:Destroy()
	end)

	return bag
end

--[[
	Returns the bag that closes the moment a character dies, or goes. For one that
	is dead already it closes at the end of the frame.

	@param character Model -- Whose bag
	@return Bag -- The same bag for everyone who asks
	@error Not a model -- Raised when given anything else
]]
function Scope.Alive(character: Model): Bag
	assert(isA(character, "Model"), "Scope.Alive expects a Model")

	const existing = Registry.Lives[character]

	if existing then
		return existing
	end

	const bag = Bag.new()

	const function close()
		bag:Destroy()
	end

	Scope.Character(character):Add(bag, nil, LIFE)
	Registry.Lives[character] = bag

	bag:Add(function()
		Registry.Lives[character] = nil
	end)

	const humanoid = character:FindFirstChildOfClass("Humanoid")

	if humanoid then
		onDeath(humanoid, bag, close)
	else
		bag:Connect(character.ChildAdded, function(child: Instance)
			if child:IsA("Humanoid") then
				onDeath(child, bag, close)
			end
		end)
	end

	return bag
end

-- // INITIALIZATION // --
framework:Connect(Players.PlayerAdded, watch)
framework:Connect(Players.PlayerRemoving, function(player: Player)
	if Registry.ClosesPlayers then
		Registry.Leave(player)
	end
end)

for _, player in Players:GetPlayers() do
	watch(player)
end

return table.freeze(Scope)
