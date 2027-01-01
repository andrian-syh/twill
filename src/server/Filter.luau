--[[
	Filter (Twill.Filter) - what a player wrote, made fit for others to read.

		const shown = Filter.ForBroadcastAsync(text, player.UserId)

		if not shown then
			return false, "try again"
		end

	- Gives the text that everybody may see, or that one reader may see.
	- Tells whether a text passes unchanged, for a name that has to stay as it is.
	- Gives nothing when Roblox does not answer, and never the text that went in.

	Roblox asks for this wherever one player reads what another one wrote. Filter a text
	when it is sent, and not each time it is shown.
]]

-- // VARIABLES // --
-- | Modules | --
const Platform = require("./Platform")
const Shared: any = require("./Link")

const Log = Shared.Log

-- | State Management | --
const Filter = {}
const logger = Log.new("Twill.Filter")

-- // FUNCTIONS // --
-- | Private | --
--[[
	Refuses anything but text and user ids.

	@param from string -- The function that was called
	@param text any -- The text
	@param ... any -- The user ids
	@error Bad arguments -- Raised when one is wrong
]]
const function expect(from: string, text: any, ...: any)
	if type(text) ~= "string" then
		error(`Filter.{from} expects a text`, 3)
	end

	for index = 1, select("#", ...) do
		const userId = select(index, ...)

		if type(userId) ~= "number" or userId % 1 ~= 0 then
			error(`Filter.{from} expects a user id`, 3)
		end
	end
end

--[[
	Has a text filtered.

	@param text string -- The text
	@param fromUserId number -- Who wrote it
	@param toUserId number? -- Who reads it, or nothing for everybody
	@return string? -- What may be shown, or nothing when Roblox did not say
	@yields
]]
const function filterAsync(text: string, fromUserId: number, toUserId: number?): string?
	if text == "" then
		return ""
	end

	const succeeded, shown: any = pcall(Platform.FilterTextAsync, text, fromUserId, toUserId)

	if succeeded and type(shown) == "string" then
		return shown
	end

	logger:Warn(
		`a text of {fromUserId} could not be filtered: {if succeeded then "no text came back" else tostring(shown)}`
	)

	return nil
end

-- | Public | --
--[[
	Returns what everybody may see of a text.

	@param text string -- The text
	@param fromUserId number -- Who wrote it
	@return string? -- What to show, or nothing when Roblox did not say
	@error Bad arguments -- Raised when an argument cannot be used
	@yields
]]
function Filter.ForBroadcastAsync(text: string, fromUserId: number): string?
	expect("ForBroadcastAsync", text, fromUserId)

	return filterAsync(text, fromUserId)
end

--[[
	Returns what one reader may see of a text.

	@param text string -- The text
	@param fromUserId number -- Who wrote it
	@param toUserId number -- Who reads it
	@return string? -- What to show them, or nothing when Roblox did not say
	@error Bad arguments -- Raised when an argument cannot be used
	@yields
]]
function Filter.ForUserAsync(text: string, fromUserId: number, toUserId: number): string?
	expect("ForUserAsync", text, fromUserId, toUserId)

	return filterAsync(text, fromUserId, toUserId)
end

--[[
	Tells whether everybody may see a text as it is.

	@param text string -- The text
	@param fromUserId number -- Who wrote it
	@return boolean -- Whether nothing was changed, and no when Roblox did not say
	@error Bad arguments -- Raised when an argument cannot be used
	@yields
]]
function Filter.IsCleanAsync(text: string, fromUserId: number): boolean
	expect("IsCleanAsync", text, fromUserId)

	return filterAsync(text, fromUserId) == text
end

-- // INITIALIZATION // --
return table.freeze(Filter)
