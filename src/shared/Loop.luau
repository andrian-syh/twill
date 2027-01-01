--[[
	Loop (Twill.Loop) - work that repeats, waits, or is spread out.

	Each function returns a handle whose Destroy ends the work. A bag given last ends it too.

		Loop.Every(1, onTick, Scope.Player(player))
		Loop.After(5, onTimeout, bag)
		Loop.Stagger(pets, 20, updateOnePet)

	- Runs a function every so many seconds, with the time that passed.
	- Runs a function once after a delay.
	- Walks through a list a few items at a time, one group each frame, again and again.
	- Waits until something is true, or the time is up.

	Use Stagger for many small updates. A hundred pets at 20 a frame are all updated within
	five frames, and each frame does a fifth of the work.
]]

-- // VARIABLES // --
-- | Modules | --
const Bag = require("./Bag")

-- | Configuration | --
const DEFAULT_TIMEOUT = 10
const DEFAULT_POLL = 0.1

-- | Types | --
export type Handle = {
	Destroy: (self: Handle) -> (),
}

-- | State Management | --
const Loop = {}

-- // FUNCTIONS // --
-- | Private | --
--[[
	Reports whether a value is a number of seconds, zero included.

	@param value any -- What was given
	@return boolean -- False also for NaN
]]
const function isSeconds(value: any): boolean
	return type(value) == "number" and value >= 0
end

--[[
	Ties work to a bag, and makes the handle that ends it early.

	@param stop () -> () -- What ends the work; it may run more than once
	@param owner Bag.Bag? -- The bag it ends with
	@return Handle -- Ends the work early
	@error Destroyed -- Raised when the bag is gone, before any work has started
]]
const function own(stop: () -> (), owner: Bag.Bag?): Handle
	if owner then
		owner:Add(stop)
	end

	const handle = {}

	function handle.Destroy()
		if not (owner and owner:Remove(stop)) then
			stop()
		end
	end

	return handle :: any
end

--[[
	Runs a step every frame until it is ended, also when a step ends it itself.

	@param step (delta: number, isRunning: () -> boolean) -> () -- What one frame does
	@param owner Bag.Bag? -- The bag it ends with
	@return Handle -- Ends it early
]]
const function everyFrame(step: (delta: number, isRunning: () -> boolean) -> (), owner: Bag.Bag?): Handle
	local connection: RBXScriptConnection? = nil

	const handle = own(function()
		if connection then
			connection:Disconnect()
			connection = nil
		end
	end, owner)

	const function isRunning(): boolean
		return connection ~= nil
	end

	connection = game:GetService("RunService").Heartbeat:Connect(function(delta: number)
		if connection then
			step(delta, isRunning)
		end
	end)

	return handle
end

-- | Public | --
--[[
	Runs a function every so many seconds. A run that was missed is not made up for.

	@param interval number -- Seconds between runs; must be above zero
	@param callback (elapsed: number) -> () -- Receives how long actually passed
	@param owner Bag.Bag? -- The bag it belongs to
	@return Handle -- Stops the repeating early
	@error Bad interval -- Raised when the interval is not a number above zero
]]
function Loop.Every(interval: number, callback: (elapsed: number) -> (), owner: Bag.Bag?): Handle
	assert(isSeconds(interval) and interval > 0 and interval < math.huge, "Loop.Every expects an interval above zero")
	assert(type(callback) == "function", "Loop.Every expects a callback")

	local since = 0

	return everyFrame(function(delta: number)
		since += delta

		if since < interval then
			return
		end

		const elapsed = since
		since = 0

		callback(elapsed)
	end, owner)
end

--[[
	Runs a function once, later, unless its bag closes first.

	@param delay number -- Seconds to wait; zero or more
	@param callback () -> () -- What to run when the wait is over
	@param owner Bag.Bag? -- The bag it belongs to
	@return Handle -- Cancels the wait early
	@error Bad delay -- Raised when the delay is not a number of zero or more
]]
function Loop.After(delay: number, callback: () -> (), owner: Bag.Bag?): Handle
	assert(isSeconds(delay) and delay < math.huge, "Loop.After expects a delay of zero or more")
	assert(type(callback) == "function", "Loop.After expects a callback")

	local waiting: thread? = nil

	const function stop()
		if waiting then
			task.cancel(waiting)
			waiting = nil
		end
	end

	const handle = own(stop, owner)

	waiting = task.delay(delay, function()
		waiting = nil

		if owner then
			owner:Release(stop)
		end

		callback()
	end)

	return handle
end

--[[
	Walks through a list a few items each frame, and begins again at the end. A change to the
	list counts at once.

	@param items { T } -- The array to walk, read live
	@param perFrame number -- How many entries one frame may carry; at least one
	@param step (item: T, index: number) -> () -- Receives one entry and where it sat
	@param owner Bag.Bag? -- The bag it belongs to
	@return Handle -- Stops the walk early
	@error Bad arguments -- Raised when given a non-array, or fewer than one entry per frame
]]
function Loop.Stagger<T>(items: { T }, perFrame: number, step: (item: T, index: number) -> (), owner: Bag.Bag?): Handle
	assert(type(items) == "table", "Loop.Stagger expects an array")
	assert(type(perFrame) == "number" and perFrame >= 1, "Loop.Stagger expects at least one entry per frame")
	assert(type(step) == "function", "Loop.Stagger expects a step function")

	local cursor = 0

	return everyFrame(function(_, isRunning: () -> boolean)
		for _ = 1, math.min(perFrame, #items) do
			const count = #items

			if count == 0 or not isRunning() then
				return
			end

			cursor += 1

			if cursor > count then
				cursor = 1
			end

			step(items[cursor], cursor)
		end
	end, owner)
end

--[[
	Waits until something is true. Use a signal instead where there is one.

	@param predicate () -> boolean -- Asked repeatedly, and once before any waiting
	@param timeout number? -- Seconds to keep asking before giving up, 10 when left out
	@param poll number? -- Seconds between asks, 0.1 when left out
	@return boolean -- True when it came true, false when the time ran out
	@yields
	@error Bad arguments -- Raised on a predicate or number that cannot be used
]]
function Loop.WaitUntil(predicate: () -> boolean, timeout: number?, poll: number?): boolean
	assert(type(predicate) == "function", "Loop.WaitUntil expects a predicate")

	assert(timeout == nil or isSeconds(timeout), "Loop.WaitUntil expects a timeout of zero or more seconds")
	assert(poll == nil or isSeconds(poll), "Loop.WaitUntil expects a poll of zero or more seconds")

	const deadline = os.clock() + (timeout or DEFAULT_TIMEOUT)
	const interval = poll or DEFAULT_POLL

	while not predicate() do
		const left = deadline - os.clock()

		if left <= 0 then
			return false
		end

		task.wait(math.min(interval, left))
	end

	return true
end

-- // INITIALIZATION // --
return table.freeze(Loop)
