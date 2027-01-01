-- // VARIABLES // --
-- | Services | --
const Workspace = game:GetService("Workspace")

-- | Modules | --
const Cases = require("@game/ReplicatedStorage/TwillTests/Cases")
const Twill = require("@game/ServerScriptService/Twill")

const Scope = Twill.Scope

-- // FUNCTIONS // --
--[[
	Makes a character without a player.

	@param test Cases.Test -- The case it is for
	@param health number? -- How healthy it is; no humanoid when left out
	@return Model -- The character, in the world
]]
const function newCharacter(test: Cases.Test, health: number?): Model
	const character = Instance.new("Model")

	if health then
		const humanoid = Instance.new("Humanoid")
		humanoid.Health = health
		humanoid.Parent = character
	end

	character.Parent = Workspace
	test.Finally(function()
		character:Destroy()
	end)

	return character
end

-- // INITIALIZATION // --
return {
	["everyone who asks gets the same bag"] = function(test: Cases.Test)
		const character = newCharacter(test, 100)

		test.True(Scope.Framework() == Scope.Framework(), "of the server")
		test.True(Scope.Character(character) == Scope.Character(character), "of a character")
		test.True(Scope.Alive(character) == Scope.Alive(character), "of a life")
		test.True(Scope.Character(character) ~= Scope.Alive(character), "a life is not its character")
	end,

	["a character bag closes with its model, and takes the life with it"] = function(test: Cases.Test)
		const character = newCharacter(test, 100)
		const bag = Scope.Character(character)
		const life = Scope.Alive(character)

		character:Destroy()
		test.Eventually(function()
			return bag:IsDestroyed() and life:IsDestroyed()
		end, "both closed")
	end,

	["a character that never entered the world still closes its bag"] = function(test: Cases.Test)
		const character = Instance.new("Model")
		const bag = Scope.Character(character)

		character:Destroy()
		test.Eventually(function()
			return bag:IsDestroyed()
		end, "it closed")
	end,

	["death closes the life and leaves the character"] = function(test: Cases.Test)
		const character = newCharacter(test, 100)
		const bag = Scope.Character(character)
		const life = Scope.Alive(character)
		const humanoid = character:FindFirstChildOfClass("Humanoid") :: Humanoid

		humanoid.Health = 0
		test.Eventually(function()
			return life:IsDestroyed()
		end, "the life ended")
		test.True(not bag:IsDestroyed(), "the character is still there")
	end,

	["a humanoid that arrives later still ends the life"] = function(test: Cases.Test)
		const character = newCharacter(test)
		const life = Scope.Alive(character)
		const humanoid = Instance.new("Humanoid")

		humanoid.Parent = character
		task.wait()
		humanoid.Health = 0
		test.Eventually(function()
			return life:IsDestroyed()
		end, "the life ended")
	end,

	["a life asked for after death closes at once, however often"] = function(test: Cases.Test)
		const character = newCharacter(test, 0)
		const bag = Scope.Character(character)

		for _ = 1, 5 do
			const life = Scope.Alive(character)
			test.Eventually(function()
				return life:IsDestroyed()
			end, "it closed")
		end

		const held = bag:Count()
		Scope.Alive(character)
		test.Equal(bag:Count(), held, "asking again adds nothing to the character")
	end,

	["anything but a player or a model is refused"] = function(test: Cases.Test)
		for _, wrong in { 5, "x", Workspace.Terrain } :: { any } do
			test.Raises(function()
				Scope.Player(wrong)
			end, "Scope.Player expects a Player")
			test.Raises(function()
				Scope.Character(wrong)
			end, "Scope.Character expects a Model")
			test.Raises(function()
				Scope.Alive(wrong)
			end, "Scope.Alive expects a Model")
		end
	end,

	["closing by hand is not something a game can call"] = function(test: Cases.Test)
		for _, name in { "Close", "CloseAll", "CloseCharacter", "CloseAlive", "OwnPlayerClosing" } do
			test.Equal((Scope :: any)[name], nil, `{name} is internal`)
		end
	end,
}
