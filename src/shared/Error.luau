--[[
	Error (Twill.Error) - hears every error that nobody caught.

		const errors = Error.Install(logger, { Webhook = url })
		bag:Add(errors)

	- Writes each error to a logger, and its trace one level lower.
	- Posts reports to a webhook, one every five seconds at most.
	- Stops when the handle that it returns is destroyed.

	Only a server posts. Whoever knows the address of a webhook can post to it, so keep it out
	of code that clients can read. After 20 errors in a second, the others stand only in the
	output of Roblox.
]]

-- // VARIABLES // --
-- | Services | --
const HttpService = game:GetService("HttpService")
const RunService = game:GetService("RunService")
const ScriptContext = game:GetService("ScriptContext")

-- | Modules | --
const Limit = require("./Limit")
const Log = require("./Log")

-- | Configuration | --
const ERRORS_PER_SECOND = 20
const SECONDS_PER_REPORT = 5
const REPORT_LENGTH = 1900
const NOWHERE = "an unknown script"
const REFUSING_HOSTS = table.freeze({ "discord.com/api/webhooks", "discordapp.com/api/webhooks" })

-- | Types | --
--[[
	Where reports go besides the logger.

	@field Webhook -- An address that takes a POST. Discord refuses requests from Roblox, so its own addresses do not work
]]
export type Options = {
	Webhook: string?,
}

export type Handle = {
	Destroy: (self: Handle) -> (),
}

-- | State Management | --
const Error = {}

-- // FUNCTIONS // --
-- | Private | --
--[[
	Posts a report, cut between characters when it is too long.

	@param webhook string -- Where to post to
	@param content string -- The report
	@error Not posted -- Raised when the report cannot be encoded, or nobody takes it
	@yields
]]
const function post(webhook: string, content: string)
	const cut = utf8.offset(content, REPORT_LENGTH + 1)
	const shown = if cut then string.sub(content, 1, cut - 1) else content

	HttpService:PostAsync(webhook, HttpService:JSONEncode({ content = shown }), Enum.HttpContentType.ApplicationJson)
end

--[[
	Reports whether a webhook belongs to a host that turns game servers away.

	@param webhook string -- The address
	@return boolean -- True when posts to it will not arrive
]]
const function isRefusing(webhook: string): boolean
	for _, host in REFUSING_HOSTS do
		if string.find(webhook, host, 1, true) then
			return true
		end
	end

	return false
end

-- | Public | --
--[[
	Starts writing every error nobody caught to a logger.

	@param logger Logger -- Where to write
	@param options Options? -- A webhook to post reports to
	@return Handle -- Stops it
	@error Bad arguments -- Raised on something that is no logger, or a webhook that is no address
]]
function Error.Install(logger: Log.Logger, options: Options?): Handle
	const webhook = if options then options.Webhook else nil

	assert(type(logger) == "table" and type(logger.Error) == "function", "Error.Install expects a logger")
	assert(
		webhook == nil or (type(webhook) == "string" and string.match(webhook, "^https?://") ~= nil),
		"Error.Install expects Webhook to be an address that starts with https://"
	)

	const errors = Limit.new(ERRORS_PER_SECOND)
	const reports = Limit.new(1 / SECONDS_PER_REPORT, 1)

	if webhook and isRefusing(webhook) then
		logger:Warn(
			"Discord refuses requests from Roblox game servers, so reports posted straight to it arrive only from Studio; post through a proxy that forwards them"
		)
	end

	const connection = ScriptContext.Error:Connect(function(message: string, trace: string, source: Instance?)
		if not errors:Take() then
			return
		end

		const where = if source then source:GetFullName() else NOWHERE
		logger:Error(`{where}: {message}`)
		logger:Debug(trace)

		if not webhook or not RunService:IsServer() or not reports:Take() then
			return
		end

		const hasPosted, problem = pcall(post, webhook, `[{where}] {message}\n{trace}`)

		if not hasPosted then
			logger:Warn(`could not post an error report: {tostring(problem)}`)
		end
	end)

	const handle = {}

	function handle.Destroy()
		connection:Disconnect()
	end

	return handle :: any
end

-- // INITIALIZATION // --
return table.freeze(Error)
