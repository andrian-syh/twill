--[[
	Packets (internal to Twill.Replication) - the remotes that state travels on.
]]

-- // VARIABLES // --
-- | Modules | --
const Net = require("../Net")

const Types = Net.Types

-- // INITIALIZATION // --
return table.freeze({
	Whole = 0,
	Change = 1,
	Gone = 2,

	Ready = Net.Declare("TwillReplicationReady"),
	State = Net.Declare("TwillReplicationState", { Types.String, Types.NumberU8, Types.Any, Types.Any }),
})
