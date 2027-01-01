--[[
	Messages (Twill.Admin.Messages) - what the console says when it refuses, the same on both sides.
]]

-- // INITIALIZATION // --
return table.freeze({
	Key = "TwillAdmin",

	NotConfigured = "The console is closed, because Admin is not configured.",
	NotReady = "The console is not ready yet.",
	NotAllowedHere = "You are not allowed to use the console.",
	NotAllowedCommand = "You are not allowed to run that.",
	TooFast = "Too many commands at once. Wait a moment.",
	NotText = "That is no command.",
	TooLong = "That is too long for a command.",
})
