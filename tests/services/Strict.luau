-- // INITIALIZATION // --
return setmetatable({}, {
	__index = function(_, name: any)
		error(`there is no {tostring(name)}, which is deliberate`)
	end,
})
