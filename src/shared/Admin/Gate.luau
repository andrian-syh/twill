--[[
	Gate - works out which rank a command needs, in the same way on both sides.
]]

-- // VARIABLES // --
-- | Types | --
export type Rules = {
	MinimumRank: number,
	Commands: { [string]: number },
	Own: { string },
}

-- // INITIALIZATION // --
return table.freeze({
	--[[
		Returns the rank that a command needs. A rank for one of its other names counts too,
		and the highest one wins.

		@param rules Rules -- The rules, with their commands in small letters
		@param name string -- The command
		@param aliases { string }? -- Its other names
		@return number -- The rank
	]]
	RankFor = function(rules: Rules, name: string, aliases: { string }?): number
		local required: number? = rules.Commands[string.lower(name)]

		for _, alias in aliases or {} do
			const other = rules.Commands[string.lower(alias)]

			if other and (not required or other > required) then
				required = other
			end
		end

		return required or rules.MinimumRank
	end,
})
