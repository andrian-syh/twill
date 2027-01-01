-- // VARIABLES // --
-- | Services | --
const EncodingService = game:GetService("EncodingService")
const HttpService = game:GetService("HttpService")
const Workspace = game:GetService("Workspace")

-- | Modules | --
const Cases = require("@game/ReplicatedStorage/TwillTests/Cases")
const Twill = require("@game/ServerScriptService/Twill")

const Compress = Twill.Compress

-- | Configuration | --
const EXACT: { any } = {
	Vector3.new(1.5, -2.5, 3.5),
	Vector2.new(4, 5),
	Vector3int16.new(-3, 4, 5),
	Vector2int16.new(-3, 4),
	UDim.new(0.5, -20),
	UDim2.new(0.5, -20, 0.25, 40),
	NumberRange.new(1, 9),
	BrickColor.new("Really red"),
	Enum.KeyCode.F2,
	Enum.NormalId.Top,
	Rect.new(1, 2, 3, 4),
	Ray.new(Vector3.new(1, 2, 3), Vector3.new(4, 5, 6)),
	Color3.fromRGB(10, 20, 30),
	DateTime.fromUnixTimestamp(1700000000),
	Font.new("rbxasset://fonts/families/Roboto.json", Enum.FontWeight.Bold, Enum.FontStyle.Italic),
	TweenInfo.new(2, Enum.EasingStyle.Quad, Enum.EasingDirection.In, 3, true, 0.5),
	NumberSequence.new({ NumberSequenceKeypoint.new(0, 1), NumberSequenceKeypoint.new(1, 0.5) }),
	ColorSequence.new(Color3.fromRGB(1, 2, 3), Color3.fromRGB(4, 5, 6)),
	Axes.new(Enum.Axis.X, Enum.Axis.Z),
	Faces.new(Enum.NormalId.Top, Enum.NormalId.Back),
	Workspace,
}

-- // FUNCTIONS // --
--[[
	Makes a large table that repeats itself.

	@return { any } -- The table
]]
const function newLarge(): { any }
	const large: { any } = {}

	for index = 1, 2000 do
		large[index] = { Id = index, Name = `entity_{index % 97}`, X = index, Y = index * 2 }
	end

	return large
end

--[[
	Packs bytes the way Compress frames them.

	@param flag number -- How the bytes are packed
	@param bytes string -- The bytes
	@param length number? -- The length to claim; the real one when left out
	@return string -- The text
]]
const function frame(flag: number, bytes: string, length: number?): string
	const body = string.char(flag) .. bytes
	const head = buffer.create(4)
	buffer.writeu32(head, 0, length or #body)

	return `~{buffer.tostring(EncodingService:Base64Encode(buffer.fromstring(buffer.tostring(head) .. body)))}`
end

-- // INITIALIZATION // --
return {
	["Roblox values come back, next to plain ones"] = function(test: Cases.Test)
		for _, value in EXACT do
			const back = Compress.Decode(Compress.Encode({ Value = value, Coins = 5 }))
			test.Equal(back.Coins, 5, `the rest beside a {typeof(value)}`)
			test.Equal(tostring(back.Value), tostring(value), `a {typeof(value)}`)
			test.Equal(typeof(back.Value), typeof(value), "of the same type")
		end

		const placed = CFrame.new(10, 20, 30) * CFrame.Angles(0.3, 1.2, -0.7)
		const back = Compress.Decode(Compress.Encode(placed))
		test.True(back:FuzzyEq(placed, 1e-3), "a CFrame within single precision")
		test.True(
			Compress.Decode(Compress.Encode(CFrame.identity)):FuzzyEq(CFrame.identity, 1e-6),
			"also without a turn"
		)
		test.Equal(
			Compress.Decode(Compress.Encode(Color3.new(0.5, 0.5, 0.5))),
			Color3.fromRGB(128, 128, 128),
			"rounded"
		)
	end,

	["the text is never longer than the JSON of the value"] = function(test: Cases.Test)
		const large = newLarge()
		const shapes: { any } =
			{ true, 0, -5, 3.5, "", "x", {}, { 1 }, { A = 1 }, { Coins = 12500, Bag = { "sword" } }, large }

		for index, shape in shapes do
			const text = Compress.Encode(shape)
			test.True(#text <= #HttpService:JSONEncode(shape), `shape {index} is no longer`)
			test.Equal(Compress.Decode(text), shape, `shape {index} comes back`)
		end

		test.True(#Compress.Encode(large) < #HttpService:JSONEncode(large) / 2, "a large one is far shorter")
		test.Equal(Compress.Decode(Compress.Encode(nil)), nil, "nothing")
	end,

	["the text survives storage"] = function(test: Cases.Test)
		const text = Compress.Encode({ Where = Vector3.new(1, 2, 3) })
		test.True(utf8.len(text), "it is text")
		test.Equal(HttpService:JSONDecode(HttpService:JSONEncode({ text }))[1], text, "it goes through JSON untouched")
	end,

	["stored text of every format is read"] = function(test: Cases.Test)
		test.Equal(Compress.Decode("~CwAAAAEHBgVDb2luc0UI"), { Coins = 5 }, "a packed table")
	end,

	["text packed by the engine is read"] = function(test: Cases.Test)
		const plain = buffer.fromstring(string.char(33, 2, 65, 66))
		const packed = EncodingService:CompressBuffer(plain, Enum.CompressionAlgorithm.Zstd, 3)
		test.Equal(Compress.Decode(frame(4, buffer.tostring(packed))), { 1, 2 }, "a list")

		const huge = 17 * 1024 * 1024
		const text = string.char(
			6,
			huge % 128 + 128,
			huge // 128 % 128 + 128,
			huge // 128 ^ 2 % 128 + 128,
			huge // 128 ^ 3
		) .. string.rep("a", huge)
		const bomb = EncodingService:CompressBuffer(buffer.fromstring(text), Enum.CompressionAlgorithm.Zstd, 3)
		test.Equal(Compress.Decode(frame(4, buffer.tostring(bomb))), nil, "one that grows too large is not")
		test.Equal(Compress.Decode(frame(4, "no such stream")), nil, "nor one that is no stream")
	end,

	["damaged text reads as nothing"] = function(test: Cases.Test)
		const text = Compress.Encode({ Coins = 250, Where = Vector3.new(1, 2, 3) })

		for length = 0, #text - 1 do
			test.Equal(Compress.Decode(string.sub(text, 1, length)), nil, `cut at {length}`)
		end

		const damaged: { any } = {
			42,
			"abc",
			"!!!!",
			"~",
			"~====",
			"~AA==AAAA",
			"~A",
			`{text}AAAA`,
			`{text} `,
			frame(1, string.char(65), 9),
			frame(9, string.char(65)),
			frame(1, ""),
		}

		for index, value in damaged do
			test.Equal(Compress.Decode(value), nil, `text {index}`)
		end

		test.Equal(Compress.Decode(nil :: any), nil, "nothing at all")
	end,
}
