--[[
	Remotes - the remotes that the specs of Net call, declared for both sides.
]]

-- // VARIABLES // --
-- | Services | --
const RunService = game:GetService("RunService")

-- | Modules | --
const Twill = require("@game/ReplicatedStorage/Twill")

const Net = Twill.Net
const Types = Net.Types

-- // INITIALIZATION // --
return {
	Record = Net.Declare("TestRecord", { Types.String }),
	Double = Net.Declare("TestDouble", { Types.NumberI32 }, { Types.NumberI32 }),
	Refusing = Net.Declare("TestRefusing", { Types.NumberU8 }, { Types.String }),
	Failing = Net.Declare("TestFailing", {}, { Types.String }),
	Broken = Net.Declare("TestBroken", {}, { Types.NumberU8 }),
	Slow = Net.Declare("TestSlow", { Types.NumberU8 }, { Types.Boolean }),
	Rare = Net.Declare("TestRare", {}, { Types.Boolean }),
	Ranked = Net.Declare("TestRanked", {}, { Types.String }),
	SetRank = Net.Declare("TestSetRank", { Types.NumberF64 }),
	Unserved = Net.Declare("TestUnserved", {}, { Types.Boolean }),
	Echo = Net.Declare("TestEcho", { Types.Any }, { Types.Any }),
	Name = Net.Declare("TestName", { Types.Instance("BasePart") }, { Types.Optional(Types.String) }),
	Loose = Net.DeclareUnreliable("TestLoose", { Types.String }),
	Push = Net.Declare("TestPush", { Types.String, Types.NumberU32 }),
	Point = Net.Declare("TestPoint", { Types.Optional(Types.Instance) }),
	PushLoose = Net.DeclareUnreliable("TestPushLoose", { Types.NumberU32 }),
	Start = Net.Declare("TestStart", { Types.String }),
	DeclareLate = function(): any
		return Net.Declare("TestLate", { Types.Any })
	end,

	Differs = Net.Declare("TestDiffers", { if RunService:IsServer() then Types.String else Types.NumberU8 }),
}
