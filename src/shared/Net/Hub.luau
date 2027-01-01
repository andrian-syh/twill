--[[
	Hub (internal to Twill.Net) - what the two sides of Net have in common.

	The server puts the two remotes that everything travels on into this module, and
	each side puts in how it sends. The server half does that when it is loaded, which
	LoadServer sees to.
]]

-- // VARIABLES // --
-- | Modules | --
const Codec = require("./Codec")

-- | Types | --
export type Side = {
	Declared: (remote: any) -> (),
	Send: (remote: any, target: any, ...any) -> boolean,
	AskAsync: (remote: any, ...any) -> (string, ...any),
}

type Hub = {
	Home: ModuleScript,
	Remotes: { [string]: any },
	ById: { [number]: any },
	Side: Side?,
	LoadServer: (() -> any)?,
	IsReady: boolean,

	Reliable: string,
	Unreliable: string,
	AnswerId: number,
	NumberId: number,
	FirstId: number,
	MostCalls: number,
	MostUpstream: number,
	MostDownstream: number,
	MostUnreliable: number,
	Answered: number,
	Refused: number,
	Empty: number,
	Numbering: { Codec.Codec },
	Answer: { Codec.Codec },
}

-- // INITIALIZATION // --
const Types = require("./Types")
const Hub: Hub = {
	Home = script :: any,
	Remotes = {},
	ById = {},
	Side = nil,
	LoadServer = nil,
	IsReady = false,

	Reliable = "Reliable",
	Unreliable = "Unreliable",
	AnswerId = 0,
	NumberId = 1,
	FirstId = 2,
	MostCalls = 200,
	MostUpstream = 16 * 1024,
	MostDownstream = 60 * 1024,
	MostUnreliable = 880,
	Answered = 0,
	Refused = 1,
	Empty = 2,
	Numbering = {
		Codec.Compile(Types.String),
		Codec.Compile(Types.NumberU16),
		Codec.Compile(Types.NumberU32),
	},
	Answer = {
		Codec.Compile(Types.NumberU16),
		Codec.Compile(Types.NumberU16),
		Codec.Compile(Types.NumberU8),
	},
}

return Hub
