--[[
	Link (ServerScriptService.Twill.Link) - the one place where the server half
	reaches the shared half.

	Every other server module requires this one. The build puts another Link into
	the Wally package, where the shared half has another path.
]]

-- // INITIALIZATION // --
return require("@game/ReplicatedStorage/Twill")
