--[[
	Bag (Twill.Bag) - holds what has to be cleaned up, and cleans all of it up.

	A bag closes its contents in the opposite order they went in. When one of them fails, it
	is reported, and the others are still closed.

		const bag = Bag.new()

		bag:Connect(part.Touched, onTouched)
		bag:Add(model)
		bag:Destroy()

	- Takes instances, connections, functions, threads, and objects with Destroy or Disconnect.
	- Connects a signal and holds the connection in one call.
	- Runs a thread, now or later, and cancels it when it closes.
	- Closes what a name held before when something new takes the name.
	- Lets one thing go early, closed or not.
	- Closes by itself when an instance goes, after AttachTo.

	What a cleanup adds to the bag while it closes is closed too. Closing a bag twice does
	nothing the second time.
]]

-- // VARIABLES // --
-- | Modules | --
const Log = require("./Log")

-- | Configuration | --
const CONNECTION = table.freeze({ "connection" })
const INSTANCE = table.freeze({ "instance" })
const CALLABLE = table.freeze({ "callable" })
const THREAD = table.freeze({ "thread" })

const ATTACHED = table.freeze({ "attached" })

const CLOSERS = table.freeze({ "Destroy", "Disconnect", "destroy", "disconnect" })

const FIRST_SWEEP = 64

-- | Types | --
export type Connection = {
	Disconnect: (self: any) -> (),
	[any]: any,
}

export type Bag = {
	Add: <T>(self: Bag, object: T, method: (string | boolean)?, key: any?) -> T,
	Connect: (self: Bag, signal: any, callback: (...any) -> ()) -> Connection,
	Once: (self: Bag, signal: any, callback: (...any) -> ()) -> Connection,
	Task: (self: Bag, callback: (...any) -> (), ...any) -> thread,
	Delay: (self: Bag, seconds: number, callback: (...any) -> (), ...any) -> thread,
	Bind: (self: Bag, name: string, priority: number, callback: (delta: number) -> ()) -> (),
	Clone: <T>(self: Bag, instance: T & Instance) -> T,
	Extend: (self: Bag) -> Bag,
	Get: (self: Bag, key: any) -> any,
	Remove: (self: Bag, what: any) -> boolean,
	Release: (self: Bag, what: any) -> boolean,
	Count: (self: Bag) -> number,
	IsEmpty: (self: Bag) -> boolean,
	IsDestroyed: (self: Bag) -> boolean,
	AttachTo: (self: Bag, instance: Instance) -> Connection?,
	Detach: (self: Bag) -> (),
	Clean: (self: Bag) -> (),
	Destroy: (self: Bag) -> (),
}

-- | State Management | --
const Bag = {}

const logger = Log.new("Twill.Bag")

const bag = {}
bag.__index = bag

-- // FUNCTIONS // --
-- | Private | --
--[[
	Closes one held object the way it was recorded as closing. A thread that is at
	work right now, or waits for the one it resumed, ends as soon as it stops.

	@param object any -- The object being let go of
	@param kind any -- The marker or method name recorded when it was taken in
]]
local function close(object: any, kind: any)
	if kind == CONNECTION then
		object:Disconnect()
	elseif kind == INSTANCE then
		object:Destroy()
	elseif kind == CALLABLE then
		object()
	elseif kind == THREAD then
		const status = coroutine.status(object)

		if status == "suspended" then
			task.cancel(object)
		elseif status ~= "dead" then
			task.defer(close, object, kind)
		end
	else
		object[kind](object)
	end
end

--[[
	Reports whether an object has a method, also when asking for one it lacks raises.

	@param object any -- The object
	@param name string -- The method
	@return boolean -- True when it can be called
]]
const function hasMethod(object: any, name: string): boolean
	const hasRead, method = pcall(function(): any
		return object[name]
	end)

	return hasRead and type(method) == "function"
end

--[[
	Decides how an object will be closed, refusing anything with no way to close.

	@param object any -- The object being taken in
	@param method (string | boolean)? -- The named way to close it, or true for a function or thread
	@return any -- A marker for the common kinds, or the method name to call
	@error No closer -- Raised for an object without a function that closes it, when method names none
]]
const function closerFor(object: any, method: (string | boolean)?): any
	const class = typeof(object)
	const callable = class == "function" or class == "thread"

	if method == true then
		if not callable then
			error(`Bag:Add takes true as the method only for a function or thread, not a {class}`, 3)
		end

		return if class == "thread" then THREAD else CALLABLE
	end

	if method ~= nil and method ~= false then
		if type(method) ~= "string" then
			error(`Bag:Add takes a method name, or true for a function or thread, not a {typeof(method)}`, 3)
		end

		if callable then
			error(`Bag:Add takes true as the method for a {class}, not the name '{method}'`, 3)
		end

		if not hasMethod(object, method) then
			error(`Bag:Add was given a {class} with no '{method}' method to close it`, 3)
		end

		return method
	end

	if class == "function" then
		return CALLABLE
	elseif class == "thread" then
		return THREAD
	elseif class == "RBXScriptConnection" then
		return CONNECTION
	elseif class == "Instance" then
		return INSTANCE
	end

	if class == "table" then
		for _, name in CLOSERS do
			if hasMethod(object, name) then
				return name
			end
		end
	end

	error(`Bag:Add cannot close a {class}; name the method that closes it`, 3)
end

--[[
	Closes entries, newest first, until none is left or the pass is over. A cleanup
	that waits takes only this thread with it.

	@param self any -- The bag being emptied
	@param pass any -- Which emptying this belongs to
]]
const function closeEntries(self: any, pass: any)
	const held = self.Held

	while self.Size > 0 and self.Pass == pass do
		const size = self.Size
		const object = held[size - 1]
		const kind = held[size]

		held[size] = nil
		held[size - 1] = nil
		self.Size = size - 2

		const ok, problem = pcall(close, object, kind)

		if not ok then
			logger:Error(`a cleanup failed and was stepped over: {problem}`)
		end
	end
end

--[[
	Closes everything held, running to the end however the cleanups fare.

	@param self any -- The bag being emptied
	@param dying boolean -- Whether the bag should be unusable once it is empty
]]
const function drain(self: any, dying: boolean)
	if dying then
		self.Dying = true
	end

	if self.Pass then
		return
	end

	const pass = {}
	self.Pass = pass

	while self.Size > 0 do
		task.spawn(closeEntries, self, pass)
	end

	table.clear(self.Keys)
	self.Pass = nil
	self.Fleeting = 0
	self.SweepAt = FIRST_SWEEP

	if self.Dying then
		self.Dying = false
		self.Dead = true
	end
end

--[[
	Lets go of threads that have ended and bags that are destroyed, so that a bag
	that lives long does not grow with everything it ever held.

	@param self any -- The bag being swept
]]
const function sweep(self: any)
	const held = self.Held
	const keys = self.Keys
	local kept = 0
	local fleeting = 0

	for index = 1, self.Size, 2 do
		const object = held[index]
		const kind = held[index + 1]
		const isThread = kind == THREAD
		const isBag = type(object) == "table" and getmetatable(object) == bag
		const isOver = if isThread then coroutine.status(object) == "dead" else isBag and object.Dead

		if not isOver then
			fleeting += if isThread or isBag then 1 else 0
			held[kept + 1] = object
			held[kept + 2] = kind
			kept += 2
			continue
		end

		for key, value in keys do
			if value == object then
				keys[key] = nil
			end
		end
	end

	for index = kept + 1, self.Size do
		held[index] = nil
	end

	self.Size = kept
	self.Fleeting = fleeting
	self.SweepAt = math.max(FIRST_SWEEP, fleeting * 2, kept // 2)
end

--[[
	Lets one entry out of the bag, by its key or by the object itself.

	@param self any -- The bag holding it
	@param what any -- The key it was named with, or the object itself
	@param closes boolean -- Whether it should be closed on the way out
	@return boolean -- False when the bag was not holding it
]]
const function release(self: any, what: any, closes: boolean): boolean
	const named = self.Keys[what]
	const object = if named ~= nil then named else what
	const held = self.Held
	const keys = self.Keys

	keys[what] = nil

	if named == nil then
		for key, value in keys do
			if value == object then
				keys[key] = nil
			end
		end
	end

	for index = self.Size - 1, 1, -2 do
		if held[index] ~= object then
			continue
		end

		const kind = held[index + 1]

		table.remove(held, index + 1)
		table.remove(held, index)
		self.Size -= 2

		if not closes then
			return true
		end

		const ok, problem = pcall(close, object, kind)

		if not ok then
			logger:Error(`a cleanup failed and was stepped over: {problem}`)
		end

		return true
	end

	return false
end

--[[
	Refuses a bag that is gone, before anything is made that it could not hold.

	@param self any -- The bag being used
	@param method string -- The method the caller used, for the message
	@error Destroyed -- Raised when the bag has already been destroyed
]]
const function expectOpen(self: any, method: string)
	if self.Dead then
		error(`Bag:{method} was called on a bag that has been destroyed`, 3)
	end
end

--[[
	Refuses anything that is not a signal offering the method about to be called.

	@param signal any -- The value offered as a signal
	@param method string -- The method the caller is about to reach for
	@param from string -- The method doing the asking, for the message
	@error Not a signal -- Raised when the value cannot be connected to
]]
const function expectSignal(signal: any, method: string, from: string)
	const class = typeof(signal)

	if class == "RBXScriptSignal" then
		return
	end

	if class == "table" and typeof(signal[method]) == "function" then
		return
	end

	error(`{from} expects a signal carrying {method}, got a {class}`, 3)
end

--[[
	Holds what was just made, or closes it when the bag was destroyed meanwhile.

	@param self any -- The bag that asked for it
	@param object any -- What was made
	@return any -- The very same object
]]
const function keep(self: any, object: any): any
	if self.Dead then
		close(object, closerFor(object))
	else
		self:Add(object)
	end

	return object
end

-- | Public | --
-- [ Bag ] --
--[[
	Holds an object until the bag closes, and hands it straight back.

	@param object any -- The thing to hold; an instance, connection, function, thread or object
	@param method (string | boolean)? -- What closes it, or true for a function or thread; worked out when left out
	@param key any? -- A name for it, closing whatever held that name before
	@return any -- The very object that was passed in
	@error Destroyed -- Raised when the bag has already been destroyed
	@error No closer -- Raised for an object without a function that closes it, when method names none
]]
function bag.Add<T>(self: any, object: T, method: (string | boolean)?, key: any?): T
	expectOpen(self, "Add")

	if object == nil then
		error("Bag:Add expects something to hold", 2)
	end

	if object == self then
		error("Bag:Add cannot hold the bag it was called on", 2)
	end

	const kind = closerFor(object, method)

	if kind == THREAD or getmetatable(object :: any) == bag then
		self.Fleeting += 1

		if self.Fleeting >= self.SweepAt and not self.Pass then
			sweep(self)
		end
	end

	if key ~= nil then
		if self.Keys[key] ~= nil then
			release(self, key, true)
		end

		self.Keys[key] = object
	end

	const size = self.Size

	self.Held[size + 1] = object
	self.Held[size + 2] = kind
	self.Size = size + 2

	return object :: any
end

--[[
	Connects a signal and holds the connection, so the bag is what disconnects it.

	@param signal any -- An RBXScriptSignal, or any object carrying Connect
	@param callback (...any) -> () -- What to run when it fires
	@return any -- The connection, held already
	@error Not a signal -- Raised when the value cannot be connected to
]]
function bag.Connect(self: any, signal: any, callback: (...any) -> ()): any
	expectOpen(self, "Connect")
	expectSignal(signal, "Connect", "Bag:Connect")

	return keep(self, signal:Connect(callback))
end

--[[
	Connects a signal for one firing, and forgets the connection after it.

	@param signal any -- An RBXScriptSignal, or any object carrying Once
	@param callback (...any) -> () -- What to run on that one firing
	@return any -- The connection, held until it fires or the bag closes
	@error Not a signal -- Raised when the value cannot be connected to
]]
function bag.Once(self: any, signal: any, callback: (...any) -> ()): any
	expectOpen(self, "Once")
	expectSignal(signal, "Once", "Bag:Once")

	local connection: any = nil
	local spent = false

	const slot = self:Add(function()
		spent = true

		if connection then
			connection:Disconnect()
		end
	end)

	connection = signal:Once(function(...)
		if spent then
			return
		end

		spent = true
		release(self, slot, false)

		callback(...)
	end)

	if spent then
		connection:Disconnect()
	end

	return connection
end

--[[
	Runs a callback on its own thread, cancelled if it is still going when the bag closes.

	@param callback (...any) -> () -- What to run
	@param ... any -- What to run it with
	@return thread -- The thread, held already
]]
function bag.Task(self: any, callback: (...any) -> (), ...: any): thread
	expectOpen(self, "Task")

	return keep(self, task.spawn(callback, ...))
end

--[[
	Runs a callback later, cancelled outright if the bag closes before it comes due.

	@param seconds number -- How long to wait first
	@param callback (...any) -> () -- What to run then
	@param ... any -- What to run it with
	@return thread -- The waiting thread, held already
]]
function bag.Delay(self: any, seconds: number, callback: (...any) -> (), ...: any): thread
	expectOpen(self, "Delay")

	return self:Add(task.delay(seconds, callback, ...))
end

--[[
	Binds a callback to render step, unbound by name when the bag closes.

	@param name string -- The name to bind under, and to unbind by
	@param priority number -- Where in the step it runs
	@param callback (delta: number) -> () -- What to run each frame
	@error Server -- Raised when called anywhere but a client
	@client
]]
function bag.Bind(self: any, name: string, priority: number, callback: (delta: number) -> ())
	const RunService = game:GetService("RunService")
	expectOpen(self, "Bind")

	if not RunService:IsClient() then
		error("Bag:Bind only means anything on a client", 2)
	end

	RunService:BindToRenderStep(name, priority, callback)

	self:Add(function()
		RunService:UnbindFromRenderStep(name)
	end)
end

--[[
	Clones an instance and holds the copy, leaving the original alone.

	@param instance Instance -- What to copy
	@return Instance -- The copy, held already
]]
function bag.Clone<T>(self: any, instance: T & Instance): T
	expectOpen(self, "Clone")

	return self:Add(instance:Clone())
end

--[[
	Makes a bag inside this one, which closes with it.

	@return Bag -- A bag of its own, held already
]]
function bag.Extend(self: any): Bag
	expectOpen(self, "Extend")

	return self:Add(Bag.new())
end

--[[
	Returns what is held under a name, without letting it out.

	@param key any -- The name it was held under
	@return any -- What is held there, or nil when nothing is
]]
function bag.Get(self: any, key: any): any
	return self.Keys[key]
end

--[[
	Closes one thing now, and leaves the others alone.

	@param what any -- The name it was held under, or the object itself
	@return boolean -- False when the bag was not holding it
]]
function bag.Remove(self: any, what: any): boolean
	return release(self, what, true)
end

--[[
	Lets one thing go without closing it. It is yours to clean up from then on.

	@param what any -- The name it was held under, or the object itself
	@return boolean -- False when the bag was not holding it
]]
function bag.Release(self: any, what: any): boolean
	return release(self, what, false)
end

--[[
	Returns how many things the bag is holding.

	@return number -- The count of entries still to be closed
]]
function bag.Count(self: any): number
	return self.Size // 2
end

--[[
	Answers whether the bag is holding nothing at all.

	@return boolean -- True when there is nothing left to close
]]
function bag.IsEmpty(self: any): boolean
	return self.Size == 0
end

--[[
	Answers whether the bag has been destroyed and can no longer be added to.

	@return boolean -- True once Destroy has finished
]]
function bag.IsDestroyed(self: any): boolean
	return self.Dead
end

--[[
	Closes the bag when an instance goes. Use it when the instance is the owner.

	@param instance Instance -- The instance whose going should close the bag
	@return any -- The connection watching it, or nil when the bag closed at once
	@error Not an instance -- Raised when the value is not an instance
]]
function bag.AttachTo(self: any, instance: Instance): any
	if typeof(instance) ~= "Instance" then
		error(`Bag:AttachTo expects an instance, got a {typeof(instance)}`, 2)
	end

	expectOpen(self, "AttachTo")

	self:Detach()

	if not instance:IsDescendantOf(game) then
		self:Destroy()

		return nil
	end

	return self:Add(
		instance.Destroying:Connect(function()
			self:Destroy()
		end),
		nil,
		ATTACHED
	)
end

--[[
	Stops watching whatever instance the bag was attached to, leaving the bag open.
]]
function bag.Detach(self: any)
	release(self, ATTACHED, true)
end

--[[
	Closes everything held, newest first, and leaves the bag ready to be used again.
	It stays attached to the instance it was attached to.
]]
function bag.Clean(self: any)
	const watching = self.Keys[ATTACHED]
	release(self, ATTACHED, false)
	drain(self, false)

	if not watching then
		return
	end

	if self.Dead then
		watching:Disconnect()
	else
		self:Add(watching, nil, ATTACHED)
	end
end

--[[
	Closes everything held and makes the bag unusable. Does nothing the second time.
]]
function bag.Destroy(self: any)
	if self.Dead then
		return
	end

	drain(self, true)
end

-- [ Module ] --
--[[
	Makes an empty bag, owned by whoever asked for it.

	@return Bag -- A bag holding nothing yet
]]
function Bag.new(): Bag
	return setmetatable({
		Held = {},
		Size = 0,
		Keys = {},
		Fleeting = 0,
		SweepAt = FIRST_SWEEP,
		Dying = false,
		Dead = false,
	}, bag) :: any
end

--[[
	Answers whether a value is one of these bags.

	@param value any -- The value to look at
	@return boolean -- True when it is a bag
]]
function Bag.Is(value: any): boolean
	return type(value) == "table" and getmetatable(value :: any) == bag
end

-- // INITIALIZATION // --
return table.freeze(Bag)
