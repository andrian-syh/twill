--[[
	Log (Twill.Log) - messages with a level and the name of their source.

		const logger = Log.new("Shop")
		logger:Info("ready")

	- Writes at four levels: Debug, Info, Warn, and Error.
	- Shows what is at or above one level, which counts for all loggers.
	- Adds the line of your code to Warn and Error.
	- Hands every Error to one function, when you set one.

	Logger:Error only reports. Raise an error of your own where the code has to stop.
]]

-- // VARIABLES // --
-- | Configuration | --
const RANK = table.freeze({
	Debug = 1,
	Info = 2,
	Warn = 3,
	Error = 4,
} :: { [string]: number })

const DEFAULT_LEVEL = "Info"

const TWILL_SOURCES = table.freeze({
	"^[^.]+%.Twill$",
	"^[^.]+%.Twill%.",
	"%.andrian%-syh_twill",
})

const STACK_DEPTH = 12
const NATIVE_SOURCE = "[C]"

-- | Types | --
export type Level = "Debug" | "Info" | "Warn" | "Error"

--[[
	@field Scope -- The name that stands before its messages
]]
export type Logger = {
	Scope: string,
	Debug: (self: Logger, ...any) -> (),
	Info: (self: Logger, ...any) -> (),
	Warn: (self: Logger, ...any) -> (),
	Error: (self: Logger, ...any) -> (),
}

-- | State Management | --
const Log = {}

const logger = {}
logger.__index = logger

local minimumRank = RANK[DEFAULT_LEVEL]
local currentLevel: Level = DEFAULT_LEVEL
local errorHandler: ((scope: string, ...any) -> ())? = nil
local isHandling = false

-- // FUNCTIONS // --
-- | Private | --
--[[
	Returns where a message was asked for, skipping past the framework itself,
	whether it was placed by hand or installed as a package.

	@return string? -- The caller's location, or nil when only the framework is on the stack
]]
const function callerOf(): string?
	for level = 2, STACK_DEPTH do
		const source, line = debug.info(level, "sl")
		if not source then
			return nil
		end

		if source == NATIVE_SOURCE then
			continue
		end

		local inside = false

		for _, pattern in TWILL_SOURCES do
			if string.find(source, pattern) then
				inside = true
				break
			end
		end

		if not inside then
			return `{source}:{line}`
		end
	end

	return nil
end

--[[
	Writes a message when its severity clears the threshold in force.

	@param rank number -- Severity of the message
	@param prefix string -- Text shown ahead of the message
]]
const function emit(rank: number, prefix: string, ...: any)
	if rank < minimumRank then
		return
	end

	if rank < RANK.Warn then
		print(prefix, ...)
		return
	end

	const caller = callerOf()

	if caller then
		warn(`{prefix} (from {caller})`, ...)
	else
		warn(prefix, ...)
	end
end

-- | Public | --
-- [ Logger ] --
--[[
	Writes a detail that helps only while you look for a problem.

	@param ... any -- Values to report, shown after the scope
]]
function logger.Debug(self: Logger, ...: any)
	emit(RANK.Debug, `[{self.Scope}]`, ...)
end

--[[
	Writes that something normal happened.

	@param ... any -- Values to report, shown after the scope
]]
function logger.Info(self: Logger, ...: any)
	emit(RANK.Info, `[{self.Scope}]`, ...)
end

--[[
	Writes about a problem that the game can go on with, and the line it came from.

	@param ... any -- Values to report, shown after the scope
]]
function logger.Warn(self: Logger, ...: any)
	emit(RANK.Warn, `[{self.Scope}]`, ...)
end

--[[
	Writes about a failure and the line it came from, and tells the error handler. What the
	handler itself reports is only written.

	@param ... any -- Values to report, shown after the scope
]]
function logger.Error(self: Logger, ...: any)
	emit(RANK.Error, `[{self.Scope}]`, ...)

	if errorHandler and not isHandling then
		isHandling = true
		task.spawn(errorHandler, self.Scope, ...)
		isHandling = false
	end
end

-- [ Module ] --
--[[
	Creates a logger whose messages all carry one name.

	@param scope string -- The name, such as that of a system
	@return Logger -- The logger
]]
function Log.new(scope: string): Logger
	assert(type(scope) == "string" and scope ~= "", "Log.new expects a non-empty scope name")

	return setmetatable({ Scope = scope }, logger) :: any
end

--[[
	Hides every message below a level, for all loggers.

	@param level Level -- The lowest level that is still shown
	@error Unknown level -- Raised when the level given is not one of the four
]]
function Log.SetLevel(level: Level)
	const rank = RANK[level]
	assert(rank, `Log.SetLevel got an unknown level '{tostring(level)}'`)

	minimumRank = rank
	currentLevel = level
end

--[[
	Returns the lowest level that is shown.

	@return Level -- The level
]]
function Log.GetLevel(): Level
	return currentLevel
end

--[[
	Sets the function that hears every Error of every logger. A new one replaces it.

	@param handler ((scope: string, ...any) -> ())? -- Receives the reporting scope and the reported values; nil clears it
]]
function Log.SetErrorHandler(handler: ((scope: string, ...any) -> ())?)
	assert(handler == nil or type(handler) == "function", "Log.SetErrorHandler expects a function or nothing")

	errorHandler = handler
end

-- // INITIALIZATION // --
return table.freeze(Log)
