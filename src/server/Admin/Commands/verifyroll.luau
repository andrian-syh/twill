-- // VARIABLES // --
-- | Modules | --
const Console = require("../Console")
const SecureRandom = require("../../SecureRandom")

-- // INITIALIZATION // --
return function(context: any, commitment: string, seed: string): string
	if not pcall(SecureRandom.Replay, seed) then
		return Console.Refuse(context, "That is no seed that a round reveals.")
	end

	const isRight = SecureRandom.Verify(commitment, seed)
	Console.Line(
		context,
		if isRight
			then "The seed is the one that was promised, so the draws were fixed before they were made."
			else "The seed is not the one that was promised.",
		if isRight then Console.Done else Console.Refused
	)

	return Console.Finish(context, tostring(isRight))
end
