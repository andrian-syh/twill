-- // VARIABLES // --
-- | Services | --
const HttpService = game:GetService("HttpService")

-- | Modules | --
const Cases = require("@game/ReplicatedStorage/TwillTests/Cases")
const Twill = require("@game/ServerScriptService/Twill")

const Serialize = Twill.Serialize

-- | Configuration | --
const VALUES: { any } = {
	Vector3.new(1.5, -2, 1e6),
	Vector2.new(0.1, 7),
	CFrame.new(4, 5, 6) * CFrame.Angles(0.1, 0.2, 0.3),
	Color3.new(0.1, 0.2, 0.3),
	UDim.new(0.5, -3),
	UDim2.new(0.5, 1, 0.25, -2),
	BrickColor.new("Bright red"),
	NumberRange.new(-1, 2.5),
	Enum.KeyCode.F2,
}

-- // INITIALIZATION // --
return {
	["every Roblox value comes back from storage exactly"] = function(test: Cases.Test)
		for _, value in VALUES do
			const kind = typeof(value)
			const encoded = Serialize.Encode({ Nested = { value } })
			test.Equal(Serialize.FindUnstorable(encoded), nil, `{kind} can be stored`)
			test.Equal(Serialize.FindUnstorable({ value }), "1", `a raw {kind} cannot`)

			const stored = HttpService:JSONDecode(HttpService:JSONEncode(encoded))
			test.Equal(Serialize.Decode(stored).Nested[1], value, `{kind} is the same`)
		end
	end,

	["stored values of every type are read"] = function(test: Cases.Test)
		test.Equal(Serialize.Decode({ __twillType = "Vector3", V = { 1, 2, 3 } }), Vector3.new(1, 2, 3), "a position")
		test.Equal(Serialize.Decode({ __twillType = "EnumItem", V = { "KeyCode", "F2" } }), Enum.KeyCode.F2, "a key")
		test.Equal(
			Serialize.Encode(Vector3.new(1, 2, 3)),
			{ __twillType = "Vector3", V = { 1, 2, 3 } },
			"and written the same"
		)
	end,

	["a damaged value reads as nothing, and never stops the rest from loading"] = function(test: Cases.Test)
		const damaged: { any } = {
			{ __twillType = "EnumItem", V = { "KeyCode", "NoSuchKey" } },
			{ __twillType = "EnumItem", V = { "NoSuchEnum", "F2" } },
			{ __twillType = "EnumItem", V = {} },
			{ __twillType = "NumberRange", V = { 5, 1 } },
			{ __twillType = "Vector3", V = { "x", {}, 3 } },
			{ __twillType = "CFrame", V = { 1, 2 } },
			{ __twillType = "Vector3", V = { 1, 2 } },
			{ __twillType = "Vector3", V = { 1, 2, 3, 4 } },
			{ __twillType = "Vector3" },
		}

		for index, value in damaged do
			const decoded = Serialize.Decode({ Bad = value, Coins = 5 })
			test.Equal(decoded.Bad, nil, `{index} reads as nothing`)
			test.Equal(decoded.Coins, 5, "the rest is there")
		end
	end,
}
