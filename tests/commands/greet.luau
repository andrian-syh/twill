-- // INITIALIZATION // --
return {
	Name = "greet",
	Aliases = { "hello" },
	Description = "Greets somebody.",
	Group = "Tests",
	Args = {
		{ Type = "string", Name = "name", Description = "Who." },
	},
}
