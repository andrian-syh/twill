--[[
	Actor - names whoever runs a command.
]]

-- // INITIALIZATION // --
return table.freeze({
	--[[
		Returns who runs a command, for the log and for the console.

		@param context any -- The command
		@return string -- Their name and id, or that it is the server
	]]
	NameOf = function(context: any): string
		return if context.Executor then `{context.Executor.Name} ({context.Executor.UserId})` else "the server"
	end,
})
