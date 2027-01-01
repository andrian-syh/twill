-- // VARIABLES // --
-- | Modules | --
const Bag = require("../../src/shared/Bag")
const Cases = require("../harness/Cases")
const Log = require("../../src/shared/Log")
const Signal = require("../../src/shared/Signal")

-- | Configuration | --
const MANY = 20000

-- // INITIALIZATION // --
return {
	["a bag closes the newest first, and refuses more once destroyed"] = function(test: Cases.Test)
		const bag = Bag.new()
		const order: { string } = {}

		for _, name in { "first", "second", "third" } do
			bag:Add(function()
				table.insert(order, name)
			end)
		end

		test.Equal(bag:Count(), 3, "it counts what it holds")
		bag:Destroy()
		bag:Destroy()
		test.Equal(order, { "third", "second", "first" }, "each closed once, newest first")
		test.True(bag:IsDestroyed() and bag:IsEmpty(), "it says so")
		test.Raises(function()
			bag:Add(function() end)
		end, "destroyed")
	end,

	["a cleanup that raises is reported, and the rest still close"] = function(test: Cases.Test)
		const bag = Bag.new()
		local closed = 0
		local reports = 0

		Log.SetErrorHandler(function()
			reports += 1
		end)
		test.Finally(function()
			Log.SetErrorHandler(nil)
		end)

		for index = 1, 3 do
			bag:Add(function()
				assert(index ~= 2, "deliberate")
				closed += 1
			end)
		end
		bag:Clean()

		test.Equal(closed, 2, "the others closed")
		test.Equal(reports, 1, "the failure was reported")
		test.True(bag:IsEmpty() and not bag:IsDestroyed(), "the bag is empty and usable")

		bag:Add(function()
			closed += 1
		end)
		bag:Clean()
		test.Equal(closed, 3, "it still cleans afterwards")
	end,

	["what a cleanup adds is closed in the same pass"] = function(test: Cases.Test)
		const bag = Bag.new()
		local isClosed = false

		bag:Add(function()
			bag:Add(function()
				isClosed = true
			end)
		end)
		bag:Destroy()

		test.True(isClosed and bag:IsEmpty(), "nothing was left behind")
	end,

	["destroying a bag from its own cleanup settles"] = function(test: Cases.Test)
		const bag = Bag.new()

		bag:Add(function()
			bag:Destroy()
		end)
		bag:Clean()

		test.True(bag:IsDestroyed() and bag:IsEmpty(), "it ends destroyed")
	end,

	["a name holds one entry, and closes the one it replaces"] = function(test: Cases.Test)
		const bag = Bag.new()
		const closed: { string } = {}

		for _, name in { "old", "new" } do
			bag:Add(function()
				table.insert(closed, name)
			end, true, "slot")
		end

		test.Equal(closed, { "old" }, "the older one closed")
		test.Equal(bag:Count(), 1, "one entry is held")
		test.True(bag:Get("slot"), "it can be read back")
		bag:Destroy()
		test.Equal(closed, { "old", "new" }, "the newer one closed with the bag")
		test.Equal(bag:Get("slot"), nil, "the name is forgotten")
	end,

	["naming an entry after a held object leaves that object alone"] = function(test: Cases.Test)
		const bag = Bag.new()
		local isClosed = false
		const owner = {
			Destroy = function()
				isClosed = true
			end,
		}

		bag:Add(owner)
		bag:Add(function() end, true, owner)

		test.True(not isClosed, "the object used as a name stays open")
		test.Equal(bag:Count(), 2, "both are held")
	end,

	["removing closes one entry, and releasing hands it back open"] = function(test: Cases.Test)
		const bag = Bag.new()
		local closed = 0
		const entry = function()
			closed += 1
		end

		bag:Add(entry, true, "slot")
		test.True(bag:Remove(entry), "it was held")
		test.Equal(closed, 1, "removing closed it")
		test.Equal(bag:Get("slot"), nil, "its name went with it")

		bag:Add(entry, true, "slot")
		test.True(bag:Release("slot"), "it was held by name")
		test.Equal(closed, 1, "releasing left it open")
		test.Equal(bag:Remove(entry), false, "what is not held answers false")
	end,

	["a bag finds how a table closes, or calls the method it is given"] = function(test: Cases.Test)
		const bag = Bag.new()
		const calls: { string } = {}

		for _, method in { "Destroy", "Disconnect", "destroy", "disconnect", "cancel" } do
			bag:Add({
				[method] = function()
					table.insert(calls, method)
				end,
			}, if method == "cancel" then method else nil)
		end
		bag:Destroy()

		test.Equal(calls, { "cancel", "disconnect", "destroy", "Disconnect", "Destroy" }, "each closed its own way")
	end,

	["a bag refuses what it could never close, and names the line that asked"] = function(test: Cases.Test)
		const bag: any = Bag.new()

		const refused: { [string]: { any } } = {
			["cannot close a table"] = { {} },
			["no 'nope' method"] = { {}, "nope" },
			["something to hold"] = {},
			["cannot hold the bag"] = { bag },
			["takes true as the method for a function"] = { function() end, "Destroy" },
			["only for a function or thread"] = { { Destroy = function() end }, true },
		}

		for reason, arguments in refused do
			test.Raises(function()
				bag:Add(table.unpack(arguments))
			end, reason)
		end

		const _, problem = pcall(function()
			bag:Add({})
		end)
		test.True(
			string.find(tostring(problem), "unit/Bag", 1, true) or string.find(tostring(problem), "unit\\Bag", 1, true),
			"the error points here"
		)
		test.True(bag:IsEmpty(), "nothing refused is held")
	end,

	["a connection made through a bag ends with it"] = function(test: Cases.Test)
		const bag = Bag.new()
		const signal = Signal.new()
		local calls = 0

		bag:Connect(signal, function()
			calls += 1
		end)
		signal:Fire()
		bag:Destroy()
		signal:Fire()

		test.Equal(calls, 1, "it stopped with the bag")
		test.True(signal:IsEmpty(), "the signal holds nothing")
		test.Raises(function()
			Bag.new():Connect({} :: any, function() end)
		end, "Bag:Connect expects a signal")
	end,

	["a destroyed bag connects nothing and starts nothing"] = function(test: Cases.Test)
		const bag: any = Bag.new()
		const signal = Signal.new()
		local hasRun = false

		const function run()
			hasRun = true
		end

		bag:Destroy()

		for method, arguments in
			{ Connect = { signal, run }, Once = { signal, run }, Task = { run }, Delay = { 0, run }, Extend = {} } :: { [string]: { any } }
		do
			test.Raises(function()
				bag[method](bag, table.unpack(arguments))
			end, `Bag:{method} was called on a bag that has been destroyed`)
		end

		task.wait(0.05)
		test.True(signal:IsEmpty(), "no connection leaked")
		test.True(not hasRun, "no thread ran")
	end,

	["a one-shot listener leaves the bag when it fires"] = function(test: Cases.Test)
		const bag = Bag.new()
		const signal = Signal.new()
		local calls = 0

		const function count()
			calls += 1
		end

		bag:Once(signal, count)
		test.Equal(bag:Count(), 1, "it is held until then")
		signal:Fire()
		signal:Fire()
		test.Equal(calls, 1, "it ran once")
		test.True(bag:IsEmpty(), "it let itself out")

		bag:Once(signal, count)
		bag:Destroy()
		signal:Fire()
		test.Equal(calls, 1, "one closed before firing never runs")
	end,

	["a signal that fires while it is connected leaves nothing in the bag"] = function(test: Cases.Test)
		const bag = Bag.new()
		local hasDisconnected = false
		const eager = {
			Once = function(_self: any, callback: () -> ())
				callback()

				return {
					Disconnect = function()
						hasDisconnected = true
					end,
				}
			end,
		}

		bag:Once(eager :: any, function() end)
		test.True(bag:IsEmpty(), "no dead entry stays")
		test.True(hasDisconnected, "the connection was let go")
	end,

	["threads are cancelled with the bag"] = function(test: Cases.Test)
		const bag = Bag.new()
		local hasRun = false
		const running = bag:Task(function()
			task.wait(0.05)
			hasRun = true
		end)
		const pending = bag:Delay(0.05, function()
			hasRun = true
		end)

		bag:Destroy()
		task.wait(0.1)
		test.Equal(coroutine.status(running), "dead", "the running one ended")
		test.Equal(coroutine.status(pending), "dead", "the waiting one ended")
		test.True(not hasRun, "neither went on")
	end,

	["a thread can close the bag that holds it"] = function(test: Cases.Test)
		const bag = Bag.new()
		local hasClosed = false
		local reports = 0

		Log.SetErrorHandler(function()
			reports += 1
		end)
		test.Finally(function()
			Log.SetErrorHandler(nil)
		end)

		bag:Add(function()
			hasClosed = true
		end)
		bag:Task(function()
			task.wait()
			bag:Destroy()
		end)

		test.Eventually(function()
			return bag:IsDestroyed()
		end, "the bag closed")
		test.True(hasClosed, "the rest closed too")
		test.Equal(reports, 0, "nothing was reported as a failure")
	end,

	["a bag inside a bag closes with it"] = function(test: Cases.Test)
		const outer = Bag.new()
		const inner = outer:Extend()

		test.True(Bag.Is(inner) and not Bag.Is({}) and not Bag.Is(nil), "it is a bag of its own")
		outer:Destroy()
		test.True(inner:IsDestroyed(), "it closed")
	end,

	["closing takes time in line with what is held"] = function(test: Cases.Test)
		const function measure(entries: number): number
			const bag = Bag.new()

			for _ = 1, entries do
				bag:Add(function() end)
			end

			const start = os.clock()
			bag:Destroy()

			return os.clock() - start
		end

		measure(MANY)
		const few = math.min(measure(MANY), measure(MANY), measure(MANY))
		const many = math.min(measure(MANY * 4), measure(MANY * 4), measure(MANY * 4))

		test.True(many < few * 12, `four times the entries took {many / few} times as long`)
	end,

	["a cleanup that waits holds up nothing behind it"] = function(test: Cases.Test)
		const bag = Bag.new()
		const order: { string } = {}

		bag:Add(function()
			table.insert(order, "oldest")
		end)
		bag:Add(function()
			task.wait(0.03)
			table.insert(order, "slow")
		end)
		bag:Destroy()

		test.Equal(order, { "oldest" }, "the rest closed at once")
		test.True(bag:IsDestroyed(), "the bag is done")
		test.Eventually(function()
			return #order == 2
		end, "the slow one finished")
	end,

	["a cleanup that waits never closes what the bag took in later"] = function(test: Cases.Test)
		const bag = Bag.new()
		local isClosed = false

		bag:Add(function()
			task.wait(0.02)
		end)
		bag:Clean()
		bag:Add(function()
			isClosed = true
		end)
		task.wait(0.05)
		test.True(not isClosed and bag:Count() == 1, "the new entry stays open")
	end,

	["a thread that fires a signal can be ended by a listener of it"] = function(test: Cases.Test)
		const bag = Bag.new()
		const signal = Signal.new()
		local reports = 0
		local hasGoneOn = false

		Log.SetErrorHandler(function()
			reports += 1
		end)
		test.Finally(function()
			Log.SetErrorHandler(nil)
		end)

		signal:Connect(function()
			bag:Destroy()
		end)
		bag:Task(function()
			task.wait()
			signal:Fire()
			task.wait()
			hasGoneOn = true
		end)

		test.Eventually(function()
			return bag:IsDestroyed()
		end, "the bag closed")
		task.wait(0.03)
		test.Equal(reports, 0, "nothing was reported as a failure")
		test.True(not hasGoneOn, "the thread ended")
	end,

	["a bag that closes while it takes something in leaves nothing running"] = function(test: Cases.Test)
		const bag = Bag.new()
		local hasGoneOn = false
		const thread = bag:Task(function()
			bag:Destroy()
			task.wait()
			hasGoneOn = true
		end)

		test.Equal(type(thread), "thread", "the thread is still handed back")
		task.wait(0.03)
		test.True(not hasGoneOn, "it was ended")

		const other = Bag.new()
		local isLetGo = false
		const eager: any = {
			Connect = function()
				other:Destroy()

				return {
					Disconnect = function()
						isLetGo = true
					end,
				}
			end,
		}

		other:Connect(eager, function() end)
		test.True(isLetGo, "a connection made too late was let go")
	end,

	["finished threads and closed bags do not pile up"] = function(test: Cases.Test)
		const bag = Bag.new()
		local isClosed = false

		bag:Add(function()
			isClosed = true
		end)

		for _ = 1, 2000 do
			bag:Task(function() end)
			bag:Extend():Destroy()
		end

		test.True(bag:Count() < 200, `{bag:Count()} entries are held after 4000 that ended`)
		test.True(not isClosed, "what is still open stays")
		bag:Destroy()
		test.True(isClosed, "and closes with the bag")
	end,
}
