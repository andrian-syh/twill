-- // VARIABLES // --
-- | Modules | --
const Journal = require("@game/ServerScriptService/TwillTests/Journal")

-- | State Management | --
const Broken = Journal.Service("Broken", 20)

-- // FUNCTIONS // --
-- | Public | --
--[[
	Fails, to show that the others boot anyway.
]]
function Broken.Init()
	Journal.Note("Broken.Init")
	error("deliberate")
end

-- // INITIALIZATION // --
return Broken
