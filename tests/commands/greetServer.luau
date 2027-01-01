-- // INITIALIZATION // --
return function(context: any, name: string): string
	return `hello {name}, from {if context.Executor then context.Executor.Name else "the server"}`
end
