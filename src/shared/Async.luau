--[[
	Async (Twill.Async) - calls that wait, with a deadline, side by side, or tried again.

	Every function here waits on the calling thread, and returns plain values.

		const isDone, body = Async.Timeout(10, HttpService.GetAsync, HttpService, url)
		const isFetched, answer = Async.Retry(HttpService.GetAsync, { Attempts = 3 }, HttpService, url)

	- Gives a call a deadline, and stops it when the time is up.
	- Runs several calls at once, and waits for all of them or for the deadline.
	- Tries a call again that failed, and waits a little longer each time.
	- Stops trying when the bag that owns the work closes.

	A call that a deadline stops ends wherever it is. Never put a save or a reward into
	Timeout or All, because half of it may be done. Retry stops no call that is running.
]]

-- // VARIABLES // --
-- | Modules | --
const Bag = require("./Bag")

-- | Configuration | --
const TIMED_OUT = "timed out"
const CANCELLED = "cancelled"

const ALL_TIMEOUT = 30

const RETRY_ATTEMPTS = 3
const RETRY_DELAY = 1
const RETRY_GROWTH = 2
const RETRY_CEILING = 30
const RETRY_OPTIONS = table.freeze({
	Attempts = true,
	Delay = true,
	Growth = true,
	Ceiling = true,
	ShouldRetry = true,
	Owner = true,
} :: { [any]: boolean })

-- | Types | --
--[[
	How Retry tries again.

	@field Attempts -- How many tries there are, 3 when left out
	@field Delay -- Seconds before the second try, 1 when left out
	@field Growth -- How much longer each wait is than the one before, 2 when left out
	@field Ceiling -- The longest wait in seconds, 30 when left out
	@field ShouldRetry -- Says from the error whether another try is worth it. Every error is when left out
	@field Owner -- A bag that ends the trying when it closes
]]
export type RetryOptions = {
	Attempts: number?,
	Delay: number?,
	Growth: number?,
	Ceiling: number?,
	ShouldRetry: ((message: string) -> boolean)?,
	Owner: Bag.Bag?,
}

export type Outcome = { n: number, [number]: any }

-- | State Management | --
const Async = {}

--[[
	What Async.Timeout and Async.All give as the reason when the time was up.
]]
Async.TimedOut = TIMED_OUT

--[[
	What Async.Retry gives as the reason when the bag that owns it has closed.
]]
Async.Cancelled = CANCELLED

-- // FUNCTIONS // --
-- | Private | --
--[[
	Refuses a number of seconds no clock could wait out.

	@param seconds any -- The value offered as a duration
	@param from string -- The function doing the asking, for the message
	@error Bad duration -- Raised when it is not a number of zero or more
]]
const function expectSeconds(seconds: any, from: string)
	if type(seconds) ~= "number" or not math.isfinite(seconds) or seconds < 0 then
		error(`{from} expects a number of seconds of zero or more`, 3)
	end
end

--[[
	Stops a thread that is parked, leaving alone one that is running or already over.

	@param thread thread? -- The thread to stop, if there is one
]]
const function stop(thread: thread?)
	if thread and coroutine.status(thread) == "suspended" then
		task.cancel(thread)
	end
end

--[[
	Wakes a thread parked waiting for an answer, unless it has already gone.

	@param thread thread -- The thread to wake
]]
const function wake(thread: thread)
	if coroutine.status(thread) == "suspended" then
		task.spawn(thread)
	end
end

--[[
	Checks the options for a retry, filling in what was left out.

	@param options RetryOptions? -- What was asked for
	@return RetryOptions -- Every field set
	@error Bad options -- Raised when a field is of the wrong kind or out of range
]]
const function retrySettings(options: RetryOptions?): RetryOptions
	const given: any = options or {}

	assert(type(given) == "table", "Async.Retry expects an options table or nothing")

	for name in given do
		assert(RETRY_OPTIONS[name], `Async.Retry has no option '{tostring(name)}'`)
	end

	const attempts = given.Attempts or RETRY_ATTEMPTS
	const delay = given.Delay or RETRY_DELAY
	const growth = given.Growth or RETRY_GROWTH
	const ceiling = given.Ceiling or RETRY_CEILING

	assert(
		type(attempts) == "number" and attempts >= 1 and attempts % 1 == 0,
		"Async.Retry expects Attempts to be a whole number of at least one"
	)
	assert(
		type(delay) == "number" and delay >= 0 and delay < math.huge,
		"Async.Retry expects Delay to be a number of seconds of zero or more"
	)
	assert(
		type(growth) == "number" and growth >= 1 and growth < math.huge,
		"Async.Retry expects Growth to be a number of at least one"
	)
	assert(
		type(ceiling) == "number" and ceiling >= delay and ceiling < math.huge,
		"Async.Retry expects Ceiling to be no less than Delay"
	)
	assert(
		given.ShouldRetry == nil or type(given.ShouldRetry) == "function",
		"Async.Retry expects ShouldRetry to be a function or nothing"
	)
	assert(given.Owner == nil or Bag.Is(given.Owner), "Async.Retry expects Owner to be a bag or nothing")

	return {
		Attempts = attempts,
		Delay = delay,
		Growth = growth,
		Ceiling = ceiling,
		ShouldRetry = given.ShouldRetry,
		Owner = given.Owner,
	}
end

--[[
	Asks whether a failure is worth another try, taking a check that raises as a no.

	@param shouldRetry ((message: string) -> boolean)? -- The caller's own judgement, if any
	@param message string -- What the failed try said
	@return boolean -- True when it is worth trying again
]]
const function worthRetrying(shouldRetry: ((message: string) -> boolean)?, message: string): boolean
	if not shouldRetry then
		return true
	end

	const ran, verdict = pcall(shouldRetry, message)

	return ran and verdict == true
end

-- | Public | --
--[[
	Runs a call and waits for it, up to a deadline. A call that is still running then is stopped.

	@param seconds number -- The longest to wait
	@param callback (...any) -> ...any -- What to run
	@param ... any -- What to run it with
	@return boolean -- True when it finished in time without raising
	@return ...any -- What it returned, or why it did not: the error, or Async.TimedOut
	@yields
	@error Bad arguments -- Raised on a duration or callback that cannot be used
]]
function Async.Timeout(seconds: number, callback: (...any) -> ...any, ...: any): (boolean, ...any)
	expectSeconds(seconds, "Async.Timeout")
	assert(type(callback) == "function", "Async.Timeout expects a function to run")

	const caller = coroutine.running()

	local result: Outcome? = nil
	local waiting = false
	local worker: thread? = nil

	const function settle(...: any)
		if result then
			return
		end

		result = table.pack(...)

		if waiting then
			wake(caller)
		end
	end

	worker = task.spawn(function(...: any)
		settle(pcall(callback, ...))
	end, ...)

	if not result then
		const timer = task.delay(seconds, function()
			settle(false, TIMED_OUT)
			stop(worker)
		end)

		waiting = true
		coroutine.yield()
		waiting = false

		stop(timer)
	end

	const settled = result :: Outcome

	return table.unpack(settled, 1, settled.n)
end

--[[
	Runs several calls at once and waits until all have ended, or until a deadline. Those that
	are still running then are stopped.

	@param callbacks { () -> ...any } -- The calls to run, each taking no arguments
	@param seconds number? -- The longest to wait for all of them, 30 when left out
	@return boolean -- True when every call finished in time without raising
	@return { Outcome } -- Per call, in order, what pcall would have answered, or false and Async.TimedOut
	@yields
	@error Bad arguments -- Raised on a list or duration that cannot be used
]]
function Async.All(callbacks: { () -> ...any }, seconds: number?): (boolean, { Outcome })
	assert(type(callbacks) == "table", "Async.All expects a list of functions")

	const deadline = seconds or ALL_TIMEOUT
	expectSeconds(deadline, "Async.All")

	const count = #callbacks
	const outcomes: { Outcome } = table.create(count) :: any

	for index = 1, count do
		assert(type(callbacks[index]) == "function", `Async.All expects a function at position {index}`)
	end

	if count == 0 then
		return true, outcomes
	end

	const caller = coroutine.running()
	const workers: { thread } = table.create(count) :: any

	local remaining = count
	local waiting = false

	for index = 1, count do
		workers[index] = task.spawn(function()
			const outcome = table.pack(pcall(callbacks[index]))

			if outcomes[index] then
				return
			end

			outcomes[index] = outcome
			remaining -= 1

			if remaining == 0 and waiting then
				wake(caller)
			end
		end)
	end

	if remaining > 0 then
		const timer = task.delay(deadline, function()
			for index = 1, count do
				if not outcomes[index] then
					outcomes[index] = table.pack(false, TIMED_OUT)
					stop(workers[index])
				end
			end

			remaining = 0
			wake(caller)
		end)

		waiting = true
		coroutine.yield()
		waiting = false

		stop(timer)
	end

	for _, outcome in outcomes do
		if not outcome[1] then
			return false, outcomes
		end
	end

	return true, outcomes
end

--[[
	Runs a call, and runs it again when it raises. Each wait is longer than the one before, and a
	little random, so that many servers do not all try again at the same moment.

	@param callback (...any) -> ...any -- What to run
	@param options RetryOptions? -- How many tries, how long between them, which failures to retry, and a bag whose closing stops it
	@param ... any -- What to run it with
	@return boolean -- True when a try went through
	@return ...any -- What that try returned, or the last error, or Async.Cancelled
	@yields
	@error Bad arguments -- Raised on a callback or options that cannot be used
]]
function Async.Retry(callback: (...any) -> ...any, options: RetryOptions?, ...: any): (boolean, ...any)
	assert(type(callback) == "function", "Async.Retry expects a function to run")

	const settings = retrySettings(options)
	const owner = settings.Owner

	local pause = settings.Delay :: number
	local lastError = ""

	for attempt = 1, settings.Attempts :: number do
		if owner and owner:IsDestroyed() then
			return false, CANCELLED
		end

		const outcome = table.pack(pcall(callback, ...))

		if outcome[1] then
			return table.unpack(outcome, 1, outcome.n)
		end

		lastError = tostring(outcome[2])

		if attempt == settings.Attempts or not worthRetrying(settings.ShouldRetry, lastError) then
			break
		end

		task.wait(pause * (0.5 + math.random() * 0.5))
		pause = math.min(pause * (settings.Growth :: number), settings.Ceiling :: number)
	end

	return false, lastError
end

-- // INITIALIZATION // --
return table.freeze(Async)
