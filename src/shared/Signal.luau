--[[
	Signal (Twill.Signal) - events of your own, whose listeners cannot stop each other.

	Listeners run in the order they connected. When one raises, that is reported, and the next
	one runs.

		const signal = Signal.new()

		signal:Connect(function(who: Player)
			print(who)
		end)
		signal:Fire(player)

	- Can name its arguments with a type, so that Connect and Fire are checked.
	- Calls a listener every time, or only once.
	- Waits for the next firing, for as long as you say.
	- Stands in for a signal of Roblox, with the same arguments.
	- Counts its listeners, so that a test can find a leak.
	- Refuses to fire inside its own listeners more than 50 levels deep.

	A listener that connects while the signal fires waits for the next firing. One that is
	disconnected while it fires is not called again.
]]

-- // VARIABLES // --
-- | Modules | --
const Log = require("./Log")

-- | Configuration | --
const REENTRY_LIMIT = 50
const MOST_SPARES = 64

-- | Types | --
type function fallback(given: type, default: type): type
	return if given.tag == "unknown" then default else given
end

type function fireSignature(signature: type): type
	if signature.tag ~= "function" then
		error(`Twill.Signal takes a function type for its signature, not a {signature.tag}`)
	end

	const parameters = signature:parameters()

	if parameters.head then
		table.insert(parameters.head, 1, types.any)
	else
		parameters.head = { types.any }
	end

	return types.newfunction(parameters)
end

type function waitSignature(signature: type): type
	if signature.tag ~= "function" then
		error(`Twill.Signal takes a function type for its signature, not a {signature.tag}`)
	end

	return types.newfunction({
		head = { types.any, types.unionof(types.number, types.singleton(nil)) },
	}, signature:parameters())
end

export type Signature = (...any) -> ()

--[[
	@field Connected -- False once the listener was let go
	@field Signal -- The signal it belongs to
]]
export type Connection<Called = Signature> = {
	Connected: boolean,
	Signal: Signal<Called>,
	Disconnect: (self: Connection<Called>) -> (),
	Reconnect: (self: Connection<Called>) -> (),
}

--[[
	@field Wait -- Waits for the next firing
	@field Fire -- Calls every listener
]]
export type Signal<Called = Signature> = {
	Connect: (self: Signal<Called>, callback: Called) -> Connection<Called>,
	Once: (self: Signal<Called>, callback: Called) -> Connection<Called>,
	Wait: waitSignature<Called>,
	Fire: fireSignature<Called>,
	Count: (self: Signal<Called>) -> number,
	IsEmpty: (self: Signal<Called>) -> boolean,
	IsDestroyed: (self: Signal<Called>) -> boolean,
	DisconnectAll: (self: Signal<Called>) -> (),
	Destroy: (self: Signal<Called>) -> (),
}

-- | State Management | --
const Signal = {}

const logger = Log.new("Twill.Signal")

const signal = {}
signal.__index = signal

const connection = {}
connection.__index = connection

local spare: thread? = nil
const spares: { thread } = {}

-- // FUNCTIONS // --
-- | Private | --
--[[
	Dresses up what a listener raised, keeping the traceback from where it broke.

	@param problem any -- Whatever the listener raised
	@return string -- The message the dispatcher will report
]]
const function describe(problem: any): string
	return debug.traceback(tostring(problem), 2)
end

--[[
	Calls every listener still standing, stepping over any one that throws.

	@param state { any } -- Slot one holds the connection to call next
	@param generation number -- Which firing this is; younger listeners sit it out
	@param ... any -- What the signal was fired with
]]
const function cycle(state: { any }, generation: number, ...: any)
	local node: any = state[1]

	while node do
		state[1] = node.Next

		if node.IsLinked and node.Made < generation then
			const ok, problem = xpcall(node.Callback, describe, ...)

			if not ok then
				logger:Error(`a listener failed and was stepped over: {problem}`)
			end
		end

		node = state[1]
	end
end

--[[
	Body of a pooled dispatch thread, handing itself back once its run is done, or
	ending when enough of them wait already.

	@param self thread -- The thread running this body, so it can pool itself
]]
const function pump(self: thread)
	while true do
		cycle(coroutine.yield())

		if not spare then
			spare = self
		elseif #spares < MOST_SPARES then
			table.insert(spares, self)
		else
			return
		end
	end
end

--[[
	Makes a dispatch thread and primes it with itself, ready to be resumed.

	@return thread -- A thread parked at its first yield
]]
const function hire(): thread
	const made = coroutine.create(pump)

	coroutine.resume(made, made)

	return made
end

--[[
	Takes a dispatch thread from the pool, making one when none can be reused.

	@return thread -- A thread parked and safe to resume
]]
const function take(): thread
	local found = spare

	if found then
		spare = nil
	else
		const count = #spares

		if count > 0 then
			found = spares[count]
			spares[count] = nil
		end
	end

	if not found or coroutine.status(found) ~= "suspended" then
		return hire()
	end

	return found
end

--[[
	Puts a listener at the end of a signal's line, newest last. A place in the line
	is never used twice, so that a firing under way can always follow the places
	after it, also when their listeners have left or come back.

	@param owner any -- The signal taking it on
	@param callback (...any) -> () -- What to call when the signal fires
	@param handle any? -- The connection that stands for the listener, if any
	@return any -- The place in the line
]]
const function link(owner: any, callback: (...any) -> (), handle: any?): any
	const tail = owner.Tail
	const node = {
		Callback = callback,
		Handle = handle,
		IsLinked = true,
		Made = owner.Fired,
		Prev = tail,
		Next = nil :: any,
	}

	if tail then
		tail.Next = node
	else
		owner.Head = node
	end

	owner.Tail = node
	owner.Total += 1

	return node
end

--[[
	Marks a place as left, also on the connection that stands for it.

	@param node any -- The place in the line
]]
const function leave(node: any)
	node.IsLinked = false

	if node.Handle then
		node.Handle.Connected = false
	end
end

--[[
	Takes a listener out of its signal's line, leaving its own pointers be.

	@param owner any -- The signal it listens to
	@param node any -- The place in the line
]]
const function unlink(owner: any, node: any)
	if not node.IsLinked then
		return
	end

	leave(node)

	const prev = node.Prev
	const next = node.Next

	if prev then
		prev.Next = next
	else
		owner.Head = next
	end

	if next then
		next.Prev = prev
	else
		owner.Tail = prev
	end

	owner.Total -= 1
end

--[[
	Makes the connection for a callback and puts it at the end of the line.

	@param owner any -- The signal taking it on
	@param callback (...any) -> () -- What to call when the signal fires
	@return any -- The connection standing for that listener
]]
const function join(owner: any, callback: (...any) -> ()): any
	const made: any = setmetatable({
		Callback = callback,
		Connected = true,
		Signal = owner,
	}, connection)

	made.Node = link(owner, callback, made)

	return made
end

--[[
	Stops counting a thread as waiting, whether or not it still is.

	@param owner any -- The signal it was waiting on
	@param waiting thread -- The thread that has stopped waiting
]]
const function forget(owner: any, waiting: thread)
	const waiters = owner.Waiters

	if waiters then
		waiters[waiting] = nil
	end
end

--[[
	Wakes a parked thread, unless something else got to it first.

	@param waiting thread -- The thread parked in Wait
	@param ... any -- What to hand back to it
]]
const function wake(waiting: thread, ...: any)
	if coroutine.status(waiting) ~= "suspended" then
		return
	end

	task.spawn(waiting, ...)
end

--[[
	Wakes everything still parked on a signal, handing each of them nothing, and
	ends each wait for good so its timeout never wakes it a second time.

	@param owner any -- The signal letting its waiters go
]]
const function wakeAll(owner: any)
	const waiters = owner.Waiters

	if not waiters then
		return
	end

	owner.Waiters = nil

	for _, release in waiters :: { [thread]: () -> () } do
		release()
	end
end

-- | Public | --
-- [ Connection ] --
--[[
	Stops calling the listener. Does nothing the second time.
]]
function connection.Disconnect(self: any)
	unlink(self.Signal, self.Node)
end

--[[
	Connects a listener again that was disconnected. It runs after the others.

	@error Destroyed -- Raised when the signal it belongs to has been destroyed
]]
function connection.Reconnect(self: any)
	if self.Connected then
		return
	end

	const owner = self.Signal

	if owner.Dead then
		error("Connection:Reconnect was called on a connection whose signal has been destroyed", 2)
	end

	self.Connected = true
	self.Node = link(owner, self.Callback, self)
end

-- [ Signal ] --
--[[
	Calls a function every time the signal fires, until the connection ends.

	@param callback (...any) -> () -- What to call when the signal fires
	@return Connection -- The connection standing for that listener
	@error Destroyed -- Raised when the signal has been destroyed
	@error Not a function -- Raised when there is nothing callable to connect
]]
function signal.Connect(self: any, callback: (...any) -> ()): any
	if self.Dead then
		error("Signal:Connect was called on a signal that has been destroyed", 2)
	end

	if type(callback) ~= "function" then
		error(`Signal:Connect expects a function to call, got a {typeof(callback)}`, 2)
	end

	return join(self, callback)
end

--[[
	Calls a function on the next firing only.

	@param callback (...any) -> () -- What to call on that one firing
	@return Connection -- The connection, standing only until it fires
	@error Destroyed -- Raised when the signal has been destroyed
	@error Not a function -- Raised when there is nothing callable to connect
]]
function signal.Once(self: any, callback: (...any) -> ()): any
	if self.Dead then
		error("Signal:Once was called on a signal that has been destroyed", 2)
	end

	if type(callback) ~= "function" then
		error(`Signal:Once expects a function to call, got a {typeof(callback)}`, 2)
	end

	local made: any = nil

	made = join(self, function(...)
		made:Disconnect()

		callback(...)
	end)

	return made
end

--[[
	Waits until the signal fires, or until the time is up.

	@param timeout number? -- How long to wait before giving up, or forever when left out
	@return ...any -- What the signal fired with, or nothing when it gave up
	@error Destroyed -- Raised when the signal has been destroyed
	@error Not a time -- Raised when the timeout is not a number of seconds from zero up
	@error Cannot wait -- Raised where the thread cannot wait
	@yields
]]
function signal.Wait(self: any, timeout: number?): ...any
	if self.Dead then
		error("Signal:Wait was called on a signal that has been destroyed", 2)
	end

	if timeout ~= nil and not (type(timeout) == "number" and timeout >= 0) then
		error(`Signal:Wait expects a number of seconds from zero up, got {tostring(timeout)}`, 2)
	end

	if not coroutine.isyieldable() then
		error("Signal:Wait was called where a thread cannot wait, such as inside a metamethod", 2)
	end

	const waiting = coroutine.running()

	local settled = false
	local timer: thread? = nil
	local made: any = nil

	const function release(...: any)
		if settled then
			return
		end

		settled = true

		unlink(self, made)
		forget(self, waiting)

		if timer then
			task.cancel(timer :: thread)
		end

		wake(waiting, ...)
	end

	made = link(self, release)

	if timeout then
		timer = task.delay(timeout, function()
			timer = nil
			release()
		end)
	end

	const waiters = self.Waiters or {}

	self.Waiters = waiters
	waiters[waiting] = release

	return coroutine.yield()
end

--[[
	Calls every listener in the order they connected, with whatever it was given.

	@param ... any -- What to hand each listener
	@error Destroyed -- Raised when the signal has been destroyed
	@error Too deep -- Raised when the signal is fired from inside its own listeners too many levels down
]]
function signal.Fire(self: any, ...: any)
	if self.Dead then
		error("Signal:Fire was called on a signal that has been destroyed", 2)
	end

	const head = self.Head

	if not head then
		return
	end

	if self.Depth >= REENTRY_LIMIT then
		error(
			`Signal:Fire was called from inside its own listeners {REENTRY_LIMIT} levels deep; a listener is firing the signal it listens to`,
			2
		)
	end

	const generation = self.Fired + 1
	self.Fired = generation
	self.Depth += 1

	const state = { head }

	while state[1] do
		const ok, problem = coroutine.resume(take(), state, generation, ...)

		if not ok then
			state[1] = nil

			logger:Error(`a firing was cut short by a fault in the dispatcher: {problem}`)
		end
	end

	self.Depth -= 1
end

--[[
	Returns how many listeners the signal has.

	@return number -- The count of listeners still connected
]]
function signal.Count(self: any): number
	return self.Total
end

--[[
	Tells whether nothing is listening.

	@return boolean -- True when the signal has no listeners left
]]
function signal.IsEmpty(self: any): boolean
	return self.Total == 0
end

--[[
	Answers whether the signal has been destroyed and can no longer be used.

	@return boolean -- True once Destroy has run
]]
function signal.IsDestroyed(self: any): boolean
	return self.Dead == true
end

--[[
	Disconnects every listener, and ends every wait without a value.
]]
function signal.DisconnectAll(self: any)
	local node: any = self.Head

	while node do
		leave(node)
		node = node.Next
	end

	self.Head = nil
	self.Tail = nil
	self.Total = 0

	wakeAll(self)
end

--[[
	Disconnects everything and makes the signal unusable. Does nothing the second time.
]]
function signal.Destroy(self: any)
	if self.Dead then
		return
	end

	self.Dead = true

	const wrapped = self.Wrapped

	if wrapped then
		self.Wrapped = nil

		wrapped:Disconnect()
	end

	self:DisconnectAll()
end

-- [ Module ] --
--[[
	Makes a signal with nothing listening to it yet.

	@return Signal -- A signal of its own, ready to be connected to
]]
function Signal.new<Called>(): Signal<fallback<Called, Signature>>
	return setmetatable({
		Fired = 0,
		Total = 0,
		Depth = 0,
	}, signal) :: any
end

--[[
	Makes a signal that fires whenever an engine signal does, passing on its arguments.

	@param source RBXScriptSignal -- The engine signal to stand in for
	@return Signal -- A signal that fires along with it, until it is destroyed
	@error Not a signal -- Raised when the value is not an engine signal
]]
function Signal.Wrap<Called>(source: RBXScriptSignal): Signal<fallback<Called, Signature>>
	if typeof(source) ~= "RBXScriptSignal" then
		error(`Signal.Wrap expects an engine signal, got a {typeof(source)}`, 2)
	end

	const made: any = Signal.new()

	made.Wrapped = source:Connect(function(...)
		made:Fire(...)
	end)

	return made
end

--[[
	Answers whether a value is one of these signals.

	@param value any -- The value to look at
	@return boolean -- True when it is a signal
]]
function Signal.Is(value: any): boolean
	return type(value) == "table" and getmetatable(value :: any) == signal
end

-- // INITIALIZATION // --
return table.freeze(Signal)
