--[[
	Arguments (Twill.Admin.Arguments) - lets the first argument of a command decide which others follow.

		const following = Arguments.Following({
			give = { AMOUNT, REASON },
			clear = {},
		})

		Args = { ACTION, following(1), following(2) }
]]

-- // VARIABLES // --
-- | Types | --
export type Shapes = { [string]: { any } }

-- | State Management | --
const Arguments = {}

-- // FUNCTIONS // --
-- | Public | --
--[[
	Builds the arguments that come after the first one.

	@param shapes Shapes -- For each value of the first argument, the arguments it takes, in order
	@return (place: number) -> (context: any) -> any -- Gives the argument at a place, for the Args of a command
	@error Bad shapes -- Raised when it is no table
]]
function Arguments.Following(shapes: Shapes): (place: number) -> (context: any) -> any
	assert(type(shapes) == "table", "Arguments.Following expects a table of shapes")

	return function(place: number): (context: any) -> any
		return function(context: any): any
			const first = context:GetArgument(1)
			const isGiven = first and first.RawValue ~= nil and first.RawValue ~= ""
			const shape = if isGiven then shapes[first:GetValue()] else nil

			return if shape then shape[place] else nil
		end
	end
end

-- // INITIALIZATION // --
return table.freeze(Arguments)
