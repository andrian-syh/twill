-- // VARIABLES // --
-- | Services | --
const ReplicatedStorage = game:GetService("ReplicatedStorage")
const Workspace = game:GetService("Workspace")

-- | Modules | --
const Cases = require("@game/ReplicatedStorage/TwillTests/Cases")
const Codec = require("@game/ReplicatedStorage/Twill/Net/Codec")
const Message = require("@game/ReplicatedStorage/Twill/Net/Message")
const Twill = require("@game/ServerScriptService/Twill")

const Net = Twill.Net
const Types = Net.Types

-- // FUNCTIONS // --
--[[
	Sends one value through a message.

	@param token any -- Its type
	@param value any -- The value
	@return any -- What a server reads
	@return number -- How many bytes it took
]]
const function carry(token: any, value: any): (any, number)
	const codecs = { Codec.Compile(token) }
	const body = Message.Body(true)
	Codec.Write(codecs, body, value)
	const bytes = body.At
	const outbox = Message.Outbox()
	Message.Append(outbox, 2, body)
	const payload, refs = Message.Take(outbox)
	const reader: any = Message.Open(payload, refs, true)
	Message.Next(reader)

	return Codec.Read(codecs, reader)[1], bytes
end

--[[
	Does nothing, as a handler.
]]
const function idle() end

-- // INITIALIZATION // --
return {
	["Roblox values arrive as they were, in as few bytes as promised"] = function(test: Cases.Test)
		const turned = CFrame.new(1, 2, 3) * CFrame.Angles(0.5, 1, -2)
		const skewed = CFrame.new(1, 2, 3, 2, 0, 0, 0, 1, 0.5, 0, 0, -1)
		const exact: { { any } } = {
			{ Types.Vector2F32, Vector2.new(1.5, -2), 8 },
			{ Types.Vector2F16, Vector2.new(1.5, -2), 4 },
			{ Types.Vector3F32, Vector3.new(1.5, -2, 3), 12 },
			{ Types.Vector3F16, Vector3.new(1.5, -2, 3), 6 },
			{ Types.Vector3Fixed(10), Vector3.new(1.5, -20, 300), 6 },
			{ Types.Vector3Fixed(0.01), Vector3.new(1e6, 0, -1e6), 6 },
			{ Types.CFrame, turned, 48 },
			{ Types.CFrame, skewed, 48 },
			{ Types.Color3, Color3.fromRGB(1, 128, 255), 3 },
			{ Types.Color3F32, Color3.new(0.3, 0.7, 0.25), 12 },
			{ Types.BrickColor, BrickColor.new("Bright red"), 2 },
			{ Types.UDim, UDim.new(0.5, -20) },
			{ Types.UDim2, UDim2.new(0.5, 2, -0.25, 400) },
			{ Types.Rect, Rect.new(1, 2, 3, 4), 16 },
			{ Types.NumberRange, NumberRange.new(1, 9), 8 },
			{ Types.NumberSequence, NumberSequence.new(0, 5) },
			{ Types.ColorSequence, ColorSequence.new(Color3.new(1, 0, 0), Color3.new(0, 0.5, 1)) },
			{
				Types.TweenInfo,
				TweenInfo.new(0.75, Enum.EasingStyle.Back, Enum.EasingDirection.InOut, -1, true, 0.125),
			},
			{ Types.DateTime, DateTime.fromUnixTimestampMillis(1750000000123), 8 },
			{ Types.Enum(Enum.Material), Enum.Material.Neon },
			{ Types.Union(Types.String, Types.Color3, Types.Color3F32), Color3.new(0.123, 0, 0) },
			{ Types.Union(Types.Enum(Enum.Material), Types.Enum(Enum.KeyCode)), Enum.KeyCode.A },
			{ Types.Array(Types.Vector3F32), { Vector3.one, Vector3.zero } },
		}

		for _, case in exact do
			const back, bytes = carry(case[1], case[2])
			test.Equal(back, case[2], case[1].Kind)
			test.Equal(typeof(back), typeof(case[2]), `{case[1].Kind} keeps its type`)

			if case[3] then
				test.Equal(bytes, case[3], `the bytes of {case[1].Kind}`)
			end

			if case[1].Kind ~= "Union" then
				test.True(typeof((carry(Types.Any, case[2]))) == typeof(case[2]), `Any carries a {typeof(case[2])}`)
			end
		end

		const region = Region3.new(Vector3.new(1, 2, 3), Vector3.new(4, 6, 8))
		const backRegion = carry(Types.Region3, region)
		test.True(backRegion.Size == region.Size and backRegion.CFrame == region.CFrame, "a region")
	end,

	["a turned CFrame fits in four bytes, and a bent one is refused"] = function(test: Cases.Test)
		const random = Random.new(7)

		for index = 1, 300 do
			const value = CFrame.new(random:NextUnitVector() * 100)
				* CFrame.fromAxisAngle(random:NextUnitVector(), random:NextNumber(-math.pi, math.pi))
			const back, bytes = carry(Types.CFrameRot, value)
			test.Equal(bytes, 16, "sixteen bytes")
			test.True(back.Position:FuzzyEq(value.Position, 1e-4), `position {index}`)
			const _, angle = value:ToObjectSpace(back):ToAxisAngle()
			test.True(math.abs(angle) < 0.005, `turn {index} is off by {angle}`)
		end

		for _, value in { CFrame.identity, CFrame.Angles(0, math.pi, 0), CFrame.Angles(math.pi, 0, 0) } do
			const back, bytes = carry(Types.CFrameRotF16, value)
			test.Equal(bytes, 10, "ten bytes")
			test.True(back:FuzzyEq(value, 1e-2), "a half turn")
		end

		const bent = {
			CFrame.new(0, 0, 0, 2, 0, 0, 0, 2, 0, 0, 0, 2),
			CFrame.new(0, 0, 0, -1, 0, 0, 0, 1, 0, 0, 0, 1),
			CFrame.new(0, 0, 0, 1, 0.5, 0, 0, 1, 0, 0, 0, 1),
			CFrame.new(0, 0, 0, 0 / 0, 0, 0, 0, 1, 0, 0, 0, 1),
		}

		for index, value in bent do
			test.Raises(function()
				carry(Types.CFrameRot, value)
			end, "scales, skews, or mirrors")
			test.True(not pcall(carry, Types.CFrameRotF16, value), `number {index}`)
		end
	end,

	["a value of another type, or a broken one, is refused"] = function(test: Cases.Test)
		const nan = 0 / 0

		for _, name in
			{
				"Vector2F16",
				"Vector2F32",
				"Vector3F16",
				"Vector3F32",
				"CFrame",
				"CFrameRot",
				"CFrameRotF16",
				"Color3",
				"Color3F32",
				"BrickColor",
				"UDim",
				"UDim2",
				"Rect",
				"Region3",
				"NumberRange",
				"TweenInfo",
				"DateTime",
				"NumberSequence",
				"ColorSequence",
			}
		do
			for _, wrong in { 5, "text", {}, Enum.Material.Neon } :: { any } do
				test.Raises(function()
					carry((Types :: any)[name], wrong)
				end, "expected a")
			end
		end

		const broken: { { any } } = {
			{ Types.Vector3F32, Vector3.new(1, -math.huge, 3) },
			{ Types.Vector2F16, Vector2.new(nan, 0) },
			{ Types.CFrame, CFrame.new(nan, 0, 0) },
			{ Types.NumberRange, NumberRange.new(0, math.huge) },
			{ Types.UDim, UDim.new(nan, 0) },
			{ Types.Any, { At = Vector3.new(nan, 0, 0) } },
			{ Types.Vector3Fixed(1), Vector3.new(1e6, 0, 0) },
			{ Types.Vector3Fixed(1), Vector3.new(nan, 0, 0) },
			{ Types.Enum(Enum.Material), Enum.KeyCode.A },
		}

		for index, case in broken do
			test.True(not pcall(carry, case[1], case[2]), `value {index}`)
		end
	end,

	["instances travel beside the message, and the class is checked"] = function(test: Cases.Test)
		const part = Instance.new("Part")
		const folder = Instance.new("Folder")
		test.Equal(carry(Types.Instance, part), part, "any instance")
		test.Equal(carry(Types.Instance("BasePart"), part), part, "of its class")
		const back = carry(Types.Any, { Who = part, List = { folder, part }, [folder] = 1 })
		test.True(
			back.Who == part and back.List[1] == folder and back.List[2] == part and back[folder] == 1,
			"inside Any"
		)
		test.Raises(function()
			carry(Types.Instance("BasePart"), folder)
		end, "expected an instance of BasePart")

		const codecs = { Codec.Compile(Types.Instance), Codec.Compile(Types.Instance("Folder")) }
		const body = Message.Body(true)
		Codec.Write(codecs, body, part, folder)
		const outbox = Message.Outbox()
		Message.Append(outbox, 2, body)
		Message.Append(outbox, 2, body)
		const payload = Message.Take(outbox)
		const reader: any = Message.Open(payload, { part, nil, folder, part } :: any, true)
		Message.Next(reader)
		const first = Codec.Read(codecs, reader)
		test.True(first[1] == part and first[2] == nil, "one that does not exist here is nothing")
		Message.Next(reader)
		test.Raises(function()
			Codec.Read(codecs, reader)
		end, "and not a Folder")
		test.Equal((Message.Open(payload, { Name = part } :: any, true)), nil, "hidden instances are no message")
	end,

	["a remote is declared once, and in one way"] = function(test: Cases.Test)
		const echo = Net.Declare("EngineEcho", { Types.String, Types.Struct({ B = Types.Boolean, A = Types.String }) })
		const again = Net.Declare("EngineEcho", { Types.String, Types.Struct({ A = Types.String, B = Types.Boolean }) })
		test.True(again == echo and Net.Get("EngineEcho") == echo, "the same way gives the same remote")

		for _, declare in
			{
				function()
					Net.Declare("EngineEcho", { Types.String(5) })
				end,
				function()
					Net.Declare("EngineEcho")
				end,
				function()
					Net.DeclareUnreliable(
						"EngineEcho",
						{ Types.String, Types.Struct({ A = Types.String, B = Types.Boolean }) }
					)
				end,
			}
		do
			test.Raises(declare, "'EngineEcho' is declared as")
		end

		test.True(string.match(Net.List().EngineEcho, "^#%d+ %(String"), "it is listed with its number")
		test.Raises(function()
			Net.Get("EngineNothing")
		end, "no remote named 'EngineNothing'")

		for _, name in { "", string.rep("a", 201), 5, "\255" } :: { any } do
			test.Raises(function()
				Net.Declare(name)
			end, "expects a name")
		end

		test.Raises(function()
			Net.Declare("EngineGap", { Types.String, nil, Types.String } :: any)
		end, "without gaps")
		test.Raises(function()
			Net.Declare("EngineWrong", { "String" } :: any)
		end, "type 1 of 'EngineWrong'")
		test.Raises(function()
			Net.Declare("EnginePlayer", { Types.Array(Types.Optional(Types.Player)) })
		end, "argument 1 of 'EnginePlayer' cannot be a Player")
		test.True(not pcall(Net.Get, "EnginePlayer"), "a refused one is not there")
	end,

	["a handler and its options are checked when it is set"] = function(test: Cases.Test)
		const call = Net.Declare("EngineCall", { Types.String })
		const ask = Net.Declare("EngineAsk", { Types.String }, { Types.Boolean })
		const wrong: { { any } } = {
			{ {}, idle, nil, "expects a remote" },
			{ call, "handler", nil, "a function to handle" },
			{ call, idle, 5, "a table of options" },
			{ call, idle, { Rates = 5 }, "no option 'Rates'" },
			{ call, idle, { Rate = 0 }, "Rate of" },
			{ call, idle, { Rate = 0 / 0 }, "Rate of" },
			{ call, idle, { Rate = "5" }, "Rate of" },
			{ call, idle, { MinimumRank = "5" }, "MinimumRank of" },
			{ call, idle, { MinimumRank = 0 / 0 }, "MinimumRank of" },
			{ call, idle, { MinimumRank = math.huge }, "MinimumRank of" },
			{ call, idle, { Validate = true }, "Validate of" },
			{ call, idle, { Schema = { [2] = "string" } }, "a rule for argument 2" },
			{ call, idle, { Reject = idle }, "Reject would never be heard" },
			{ ask, idle, nil, "needs a Reject" },
		}

		for _, case in wrong do
			test.Raises(function()
				Net.Handle(case[1], case[2], case[3])
			end, case[4])
		end

		test.True(not Net.IsHandled(call), "none of them serves it")
		Net.Handle(call, idle)
		test.True(Net.IsHandled(call), "now it is served")
		test.Raises(function()
			Net.Handle(call, idle)
		end, "has a handler already")
		test.Raises(function()
			Net.IsHandled({} :: any)
		end, "expects a remote")
	end,

	["the server cannot use what is for a client"] = function(test: Cases.Test)
		const call = Net.Declare("EngineSide", { Types.String }, { Types.String })

		for name, use in
			{
				Fire = function()
					call:Fire("x")
				end,
				AskAsync = function()
					call:AskAsync("x")
				end,
				Connect = function()
					call:Connect(idle)
				end,
				Once = function()
					call:Once(idle)
				end,
				Wait = function()
					call:Wait()
				end,
			} :: { [string]: () -> () }
		do
			test.Raises(use, `Remote:{name} is for a client only`)
		end
	end,

	["a call that cannot be sent says so"] = function(test: Cases.Test)
		const call = Net.Declare("EngineSend", { Types.NumberU8 })
		const loose = Net.DeclareUnreliable("EngineLoose", { Types.String })
		test.True(call:FireClient({}, 1), "nobody is everybody of nobody")
		test.True(not call:FireClient({}, 300), "a value that does not fit")
		test.True(not call:FireClient(Workspace :: any, 1), "somebody who is no player")
		test.True(not loose:FireClient({}, string.rep("a", 900)), "too long for an unreliable one")
		test.Raises(function()
			call:FireClient(5 :: any, 1)
		end, "expects a player")
		const refused = Net.GetStats().Remotes
		test.Equal(refused.EngineSend.Refused, { Unwritable = 1 }, "counted")
		test.Equal(refused.EngineLoose.Refused, { Oversize = 1 }, "each with its reason")
		refused.EngineSend.Refused.Unwritable = 99
		test.Equal(Net.GetStats().Remotes.EngineSend.Refused.Unwritable, 1, "the counts are a copy")
	end,

	["the server is ready at once"] = function(test: Cases.Test)
		const bag = Twill.Bag.new()
		local calls = 0
		const connection = Net.OnReady(function()
			calls += 1
		end, bag)
		test.Equal(calls, 1, "a callback runs")
		test.True(not connection.Connected and Net.IsReady() and Net.WaitForReady(0), "nobody waits")
		bag:Destroy()
		test.Raises(function()
			Net.OnReady(5 :: any)
		end, "expects a callback")
		test.Raises(function()
			Net.OnReady(idle, {} :: any)
		end, "expects a bag")
		test.True(ReplicatedStorage:FindFirstChild("Twill"), "the shared half is there")
	end,
}
