-- // VARIABLES // --
-- | Modules | --
const Cases = require("@game/ReplicatedStorage/TwillTests/Cases")
const Envelope: any = require("@game/ServerScriptService/Twill/Store/Envelope")
const Keep = require("@game/ServerScriptService/Twill/Store/Keep")
const Mock = require("@game/ServerScriptService/Twill/Store/Mock")
const Queue = require("@game/ServerScriptService/Twill/Store/Queue")
const Twill = require("@game/ServerScriptService/Twill")

const Store = Twill.Store

-- | Configuration | --
const PATIENT = 12
const BRISK = {
	FirstRepeat = 0.1,
	LoadRepeat = 0.1,
	StealAfter = 0.4,
	StartTimeout = 1.5,
	Attempts = 2,
}

-- | State Management | --
local names = 0

-- // FUNCTIONS // --
--[[
	Opens a store in memory with a name nobody else uses, and ends every fault with the case.

	@param test Cases.Test -- The case
	@param options any? -- Its options, on top of the quick ones
	@param template any? -- What a new key holds
	@return any -- The store
]]
const function newStore(test: Cases.Test, options: any?, template: any?): any
	const config: any = table.clone(BRISK)

	for name, value in options or {} do
		config[name] = value
	end

	names += 1
	const store = Store.new(`TwillSpec{names}`, template or { Coins = 0 }, config).Mock
	test.Finally(function()
		Mock.Steady()
		store:CloseAsync(5)
	end)

	return store
end

--[[
	Reads what is stored under a key.

	@param store any -- The store
	@param key string -- The key
	@return any -- The envelope as it is stored
	@yields
]]
const function stored(store: any, key: string): any
	return (Mock.new(store.Name):GetAsync(key))
end

--[[
	Changes what is stored under a key, as another server does.

	@param store any -- The store
	@param key string -- The key
	@param change (envelope: any) -> any -- Returns what to store
	@yields
]]
const function meddle(store: any, key: string, change: (envelope: any) -> any)
	Mock.new(store.Name):UpdateAsync(key, change)
end

--[[
	Hands a key to a server that does not exist.

	@param store any -- The store
	@param key string -- The key
	@yields
]]
const function giveAway(store: any, key: string)
	meddle(store, key, function(envelope: any): any
		envelope.Meta.Session = { Place = 99, Job = "another", Id = "x" }
		envelope.Meta.Loads += 1
		envelope.Meta.Updated = os.time()
		return envelope
	end)
end

-- // INITIALIZATION // --
return {
	["a key is taken, saved, given up, and taken again"] = function(test: Cases.Test)
		const store = newStore(test)
		const keep = store:StartSessionAsync("a")
		test.True(keep:IsActive() and keep.Fresh and keep.Data.Coins == 0, "a new key starts as the template")
		const said: { string } = {}
		keep.OnSave:Connect(function()
			table.insert(said, "save")
		end)
		keep.OnLastSave:Connect(function(reason: string)
			table.insert(said, reason)
		end)
		keep.OnAfterSave:Connect(function(saved: any)
			table.insert(said, `saved {saved.Coins}`)
		end)
		keep.OnSessionEnd:Connect(function()
			table.insert(said, "end")
		end)
		keep.Data.Coins = 5
		test.True(keep:SaveAsync(), "it saves")
		test.Equal(stored(store, "a").Data, { Coins = 5 }, "what is in Data")
		test.True(keep.LastSaved.Coins == 5 and keep.LastSaved ~= keep.Data and keep.Size > 0, "it remembers that")
		keep.Data.Coins = 6
		test.True(keep:EndSessionAsync(), "the last save")
		test.True(not keep:IsActive() and stored(store, "a").Meta.Session == nil, "nobody holds it")
		test.Equal(said, { "save", "saved 5", "save", "Manual", "saved 6", "end" }, "in this order")
		test.True(not keep:SaveAsync() and not keep:EndSessionAsync(), "afterwards nothing is written")
		const again = store:StartSessionAsync("a")
		test.True(not again.Fresh and again.Data.Coins == 6 and again.Loads == 2, "the next session goes on")
	end,

	["it writes and reads the format that games have stored"] = function(test: Cases.Test)
		const store = newStore(test)
		const keep = store:StartSessionAsync("b")
		keep:AddUserId(7)
		keep:AddUserId(7)
		keep:AddUserId(8)
		keep:RemoveUserId(8)
		keep.Marks.Note = "hi"
		keep:SaveAsync()
		const raw = stored(store, "b")
		test.Equal(raw.Format, 1, "the format")
		test.Equal(raw.Users, { 7 }, "users once each")
		test.Equal(raw.Marks, { Note = "hi" }, "marks")
		test.Equal(raw.Mail, { Next = 0, Queue = {} }, "mail")
		test.True(raw.Meta.Session.Place == game.PlaceId and raw.Meta.Session.Job == game.JobId, "its holder")
		test.True(
			raw.Meta.Loads == 1 and raw.Meta.Created > 0 and raw.Meta.Updated > 0 and raw.Meta.Claim == nil,
			"its count"
		)

		meddle(store, "old", function(): any
			return {
				Data = { Coins = 42 },
				MetaData = {
					ProfileCreateTime = 111,
					SessionLoadCount = 7,
					LastUpdate = 222,
					ActiveSession = { 1234, "job-abc", "guid-1" },
					ForceLoadSession = { 99, "job-xyz" },
					MetaTags = {},
				},
				GlobalUpdates = { 3, { { 1, { Kind = "gift" } }, { 3, { Kind = "edit" } } } },
				UserIds = { 5, "bad", 7 },
				RobloxMetaData = { Note = "hi" },
			}
		end)
		const view = store:GetAsync("old")
		test.True(view.Data.Coins == 42 and view.Created == 111 and view.Loads == 7, "a key of ProfileStore is read")
		test.Equal(view.Holder, { Place = 1234, Job = "job-abc", Id = "guid-1" }, "with its holder")
		test.Equal(view.Users, { 5, 7 }, "and its users")
		const old = store:StartSessionAsync("old")
		test.True(old and old.Data.Coins == 42, "and taken, because its holder is long gone")
		const bodies: { string } = {}
		old:MessageHandler(function(body: any, done: () -> ())
			table.insert(bodies, body.Kind)
			done()
		end)
		old:SaveAsync()
		test.Equal(bodies, { "gift", "edit" }, "its mail is delivered")
		test.Equal(stored(store, "old").Mail, { Next = 3, Queue = {} }, "and its count goes on")
	end,

	["an envelope that is damaged or newer is told apart from a new one"] = function(test: Cases.Test)
		const cases: { { any } } = {
			{ nil, "new" },
			{ "junk", "foreign" },
			{ 5, "foreign" },
			{ { Coins = 5 }, "foreign" },
			{ { Format = 2, Data = {} }, "foreign" },
			{ { Format = 1, Data = "\1\2 no stream" }, "broken" },
			{ { Format = 1 }, "broken" },
			{ { Data = "text", MetaData = {} }, "foreign" },
			{ { Format = 1, Data = {} }, "known" },
			{ { Data = {}, MetaData = {} }, "known" },
		}

		for index, case in cases do
			const held, kind = Envelope.Read(case[1])
			test.Equal(kind, case[2], `value {index}`)
			test.Equal(held ~= nil, kind == "known", `value {index} is read only when it is known`)
		end

		const bent = Envelope.Read({
			Format = 1,
			Data = {},
			Meta = "no",
			Mail = { Next = 0 / 0, Queue = { 5, { Id = "x" }, { Id = 4, Body = {} } } },
			Users = 5,
			Marks = "no",
		})
		test.Equal(bent.Mail, { Next = 4, Queue = { { Id = 4, Body = {} } } }, "damaged letters are left out")
		test.True(bent.Meta.Loads == 0 and #bent.Users == 0 and next(bent.Marks) == nil, "damaged facts are empty")
		const packed = Envelope.Write(Envelope.Blank({ Coins = 9 }, 1), true)
		test.Equal(type(packed.Data), "string", "data can be packed")
		test.Equal(Envelope.Write(Envelope.Peek(packed), true).Data, packed.Data, "and is not packed twice")
		test.Equal(Envelope.Read(packed).Data, { Coins = 9 }, "and opened again")
	end,

	["a key it cannot read is left alone, and reported once"] = function(test: Cases.Test)
		const store = newStore(test)
		const said: { string } = {}
		const connection = Store.OnOverwrite:Connect(function(name: string, key: string)
			table.insert(said, `{name == store.Name} {key}`)
		end)

		for key, value in
			{ newer = { Format = 2, Data = { Coins = 4 } }, junk = { Coins = 5 }, cut = { Format = 1, Data = "~x" } } :: any
		do
			meddle(store, key, function(): any
				return value
			end)
			const started = os.clock()
			test.Equal(store:StartSessionAsync(key), nil, `{key} is not taken`)
			test.True(os.clock() - started < 1, "and not tried again")
			test.Equal(stored(store, key), value, `{key} is as it was`)
			test.Equal(store:GetAsync(key), nil, "nor read")
		end

		connection:Disconnect()
		table.sort(said)
		test.Equal(said, { "true cut", "true junk", "true newer" }, "each is reported")
		test.True(not store:MessageAsync("junk", { A = 1 }), "it takes no mail")
	end,

	["a key of another server is asked for, waited for, and taken in the end"] = function(test: Cases.Test)
		const store = newStore(test)
		store:StartSessionAsync("c"):EndSessionAsync()
		giveAway(store, "c")
		const started = os.clock()
		local waiting: any = nil
		task.spawn(function()
			waiting = store:StartSessionAsync("c")
		end)
		test.Eventually(function()
			return stored(store, "c").Meta.Claim
		end, "it leaves a claim")
		test.True(waiting == nil and stored(store, "c").Meta.Session.Job == "another", "the holder stays")
		test.Eventually(function()
			return waiting
		end, "it takes the key after a while", PATIENT)
		test.True(os.clock() - started >= 0.4, "not before")
	end,

	["a key that another server waits for is saved, and then given up"] = function(test: Cases.Test)
		const store = newStore(test)
		const keep = store:StartSessionAsync("asked")
		const reasons: { string } = {}
		keep.OnLastSave:Connect(function(reason: string)
			table.insert(reasons, reason)
			keep.Data.Last = true
		end)
		keep.Data.Coins = 3
		test.True(keep:SaveAsync() and keep:IsActive(), "nobody waits yet")
		store.Backing():UpdateAsync("asked", function(raw: any): any
			raw.Meta.Claim = { Place = 9, Job = "another", Id = "x" }
			return raw
		end)
		test.True(keep:SaveAsync(), "the next save lands")
		test.Eventually(function()
			return not keep:IsActive()
		end, "and the session ends by itself")
		const raw = stored(store, "asked")
		test.True(raw.Meta.Session == nil and raw.Data.Coins == 3 and raw.Data.Last, "with everything saved")
		test.Equal(reasons, { "External" }, "for the other server")
	end,

	["who stops waiting takes the claim back"] = function(test: Cases.Test)
		const store = newStore(test, { StealAfter = 60 })
		store:StartSessionAsync("left"):EndSessionAsync()
		giveAway(store, "left")
		local isOver = false
		const function wait(): any
			return store:StartSessionAsync("left", {
				Cancel = function(): boolean
					return isOver
				end,
			})
		end
		task.spawn(wait)
		test.Eventually(function()
			return stored(store, "left").Meta.Claim
		end, "it asks")
		isOver = true
		test.Eventually(function()
			return stored(store, "left").Meta.Claim == nil
		end, "cancelled")
		isOver = false
		test.Equal(wait(), nil, "or out of time")
		test.Eventually(function()
			return stored(store, "left").Meta.Claim == nil
		end, "it asks no more")
		test.Equal(stored(store, "left").Meta.Session.Job, "another", "the holder keeps the key")

		task.spawn(wait)
		test.Eventually(function()
			return stored(store, "left").Meta.Claim
		end, "it asks again")
		const later = { Place = 7, Job = "third", Id = "y" }
		meddle(store, "left", function(envelope: any): any
			envelope.Meta.Claim = later
			return envelope
		end)
		isOver = true
		task.wait(1)
		test.Equal(stored(store, "left").Meta.Claim, later, "the claim of somebody else stays")
	end,

	["a Validate that waits refuses the save"] = function(test: Cases.Test)
		const store = newStore(test, {
			Validate = function(): boolean
				task.wait()
				return true
			end,
		})
		const isValid, reason = store:Check({})
		test.True(not isValid and string.find(tostring(reason), "yielded", 1, true), "and says why")
	end,

	["a wait ends when it is cancelled, or takes too long"] = function(test: Cases.Test)
		const store = newStore(test, { StealAfter = 60 })
		store:StartSessionAsync("d"):EndSessionAsync()
		giveAway(store, "d")
		test.Equal(store:StartSessionAsync("d"), nil, "it gives up")
		local asked = 0
		const cancelled = store:StartSessionAsync("d", {
			Cancel = function(): boolean
				asked += 1
				return asked > 2
			end,
		})
		test.True(cancelled == nil and asked == 3, "Cancel is asked before each try")
		test.True(store:StartSessionAsync("d", { Steal = true }), "Steal takes it at once")
	end,

	["a claim that storage failed to take is made again"] = function(test: Cases.Test)
		const store = newStore(test, { Attempts = 1 })
		store:StartSessionAsync("claim"):EndSessionAsync()
		giveAway(store, "claim")
		Mock.Fail(1)
		test.True(store:StartSessionAsync("claim"), "or it would wait for nothing")
	end,

	["a session that lost its key writes nothing any more"] = function(test: Cases.Test)
		const store = newStore(test)
		const keep = store:StartSessionAsync("e")
		local ends = 0
		keep.OnSessionEnd:Connect(function()
			ends += 1
		end)
		giveAway(store, "e")
		keep.Data.Coins = 99
		test.True(not keep:SaveAsync(), "it is told")
		test.True(not keep:IsActive() and ends == 1, "and it ends")
		test.Equal(stored(store, "e").Data.Coins, 0, "nothing was written")
		test.Equal(stored(store, "e").Meta.Session.Job, "another", "the other one still holds it")
	end,

	["taking a key again on this server goes on with what was not saved"] = function(test: Cases.Test)
		const store = newStore(test)
		const first = store:StartSessionAsync("f")
		first.Data.Coins = 7
		first:AddUserId(5)
		const second = store:StartSessionAsync("f")
		test.True(not first:IsActive() and second:IsActive(), "the older one ends")
		test.Equal(second.Data, { Coins = 7 }, "nothing is lost")
		test.True(second.Data ~= first.Data, "and nothing is shared")
		first.Data.Coins = 1
		test.True(not first:SaveAsync(), "the older one writes nothing")
		test.Eventually(function()
			return stored(store, "f").Data.Coins == 7
		end, "it is saved soon, without asking", PATIENT)
		test.Equal(stored(store, "f").Users, { 5 }, "with its users")
	end,

	["a store and its stand-in do not share keys"] = function(test: Cases.Test)
		const real: any = Store.new("TwillSpecTwins", { Coins = 0 }, table.clone(BRISK) :: any)
		const keep = real.Mock:StartSessionAsync("same")
		Keep.Displace(real, "same")
		test.Equal(Keep.Find(real, "same"), nil, "the real one holds nothing")
		test.True(keep:IsActive(), "the stand-in goes on")
		real.Mock:CloseAsync(5)
	end,

	["everyone who asks before the data is read shares one write"] = function(test: Cases.Test)
		const store = newStore(test)
		const keep = store:StartSessionAsync("g")
		local writes = 0
		keep.OnAfterSave:Connect(function()
			writes += 1
		end)
		const answers: { boolean } = {}
		keep.Data.Coins = 3

		for _ = 1, 10 do
			task.spawn(function()
				table.insert(answers, (keep:SaveAsync()))
			end)
		end

		test.Eventually(function()
			return #answers == 10
		end, "all of them hear")
		test.Equal(answers, table.create(10, true), "that it worked")
		test.Equal(writes, 1, "after one write")
		keep.OnAfterSave:Once(function()
			keep.Data.Coins = 4
			task.spawn(function()
				table.insert(answers, (keep:SaveAsync()))
			end)
		end)
		keep:SaveAsync()
		test.Eventually(function()
			return #answers == 11 and stored(store, "g").Data.Coins == 4
		end, "a change after that costs another one")
	end,

	["a last save happens once, and a save beside it does no harm"] = function(test: Cases.Test)
		const store = newStore(test)
		const keep = store:StartSessionAsync("h")
		keep.Data.Coins = 8
		const answers: { any } = {}
		local ends = 0
		keep.OnSessionEnd:Connect(function()
			ends += 1
		end)
		task.spawn(function()
			table.insert(answers, { "last", keep:EndSessionAsync() })
		end)
		task.spawn(function()
			table.insert(answers, { "second", keep:EndSessionAsync() })
		end)
		task.spawn(function()
			table.insert(answers, { "save", keep:SaveAsync() })
		end)
		test.Eventually(function()
			return #answers == 3
		end, "each of them is answered")

		for _, answer in answers do
			test.Equal(answer[2], answer[1] == "last", answer[1])
		end

		test.Equal(ends, 1, "it ends once")
		test.Equal(stored(store, "h").Data.Coins, 8, "with its data")
	end,

	["data that cannot be stored is refused, and the key stays held"] = function(test: Cases.Test)
		const store = newStore(test, {
			Validate = function(data: any): (boolean, string?)
				assert(data.Coins ~= 13, "deliberate")
				return data.Coins < 100, "too rich"
			end,
		})
		local troubles = 0
		const connection = Store.OnTrouble:Connect(function()
			troubles += 1
		end)
		const keep = store:StartSessionAsync("i")
		const loop: any = {}
		loop.Self = loop

		for _, bad in
			{
				{ Coins = 0 / 0 },
				{ Coins = 1, Text = "\255" },
				{ Coins = 1, Part = workspace },
				{ Coins = 100 },
				{ Coins = 13 },
				{ Coins = 1, Loop = loop },
			} :: { any }
		do
			keep.Data = bad
			test.True(not keep:SaveAsync() and keep:IsActive(), "it is not saved, and the key stays")
		end

		keep.Data = "no table" :: any
		test.True(not keep:SaveAsync(), "nor something that is no table")
		connection:Disconnect()
		test.Equal(troubles, 0, "storage was never asked")
		test.Equal(stored(store, "i").Data, { Coins = 0 }, "what was there stays")
		keep.Data = { Coins = 200 }
		test.True(not keep:EndSessionAsync(), "a last save is refused too")
		test.True(not keep:IsActive() and stored(store, "i").Meta.Session == nil, "but the key is free")
		test.Equal(stored(store, "i").Data, { Coins = 0 }, "with what was there")
		test.Equal(store:StartSessionAsync("i").Data, { Coins = 0 }, "which the next session starts from")
		test.Equal({ store:Check({ Coins = 100 }) }, { false, "Validate refused it: too rich" }, "Check says why")
		test.Equal(store:Check({ Coins = 1 }), true, "or that it is fine")
	end,

	["what is remembered as saved is what was written"] = function(test: Cases.Test)
		local target: any = nil
		const store = newStore(test, {
			Validate = function(): boolean
				if target then
					target.Data.Coins = 999
				end
				return true
			end,
		})
		const keep = store:StartSessionAsync("j")
		keep.Data.Coins = 10
		target = keep
		test.True(keep:SaveAsync(), "it saves while the data changes")
		target = nil
		test.Equal(
			{ keep.LastSaved.Coins, stored(store, "j").Data.Coins, keep.Data.Coins },
			{ 10, 10, 999 },
			"each is right"
		)
	end,

	["storage that fails, or lies about it, loses and doubles nothing"] = function(test: Cases.Test)
		const store = newStore(test)
		Mock.Fail(1, true)
		const keep = store:StartSessionAsync("k")
		test.True(keep and keep.Fresh, "a key whose taking was reported as failed is taken, and still new")
		keep.Data.Coins = 5
		Mock.Fail(1, true)
		test.True(keep:SaveAsync() and stored(store, "k").Data.Coins == 5, "a save that landed and failed")
		Mock.Fail(1)
		keep.Data.Coins = 6
		test.True(keep:SaveAsync() and stored(store, "k").Data.Coins == 6, "a save that failed before")
		Mock.Rerun(1)
		keep.Data.Coins = 7
		test.True(keep:SaveAsync() and stored(store, "k").Data.Coins == 7, "a transform that ran twice")
		keep.Data.Coins = 8
		Mock.Fail(1, true)
		test.True(keep:EndSessionAsync(), "a last save that landed and failed")
		test.True(stored(store, "k").Data.Coins == 8 and stored(store, "k").Meta.Session == nil, "is made again")
	end,

	["a last save that failed is made again until it lands"] = function(test: Cases.Test)
		const store = newStore(test, { Attempts = 1 })
		const keep = store:StartSessionAsync("l")
		keep.Data.Coins = 41
		Mock.Fail(1)
		test.True(not keep:EndSessionAsync() and keep:IsActive(), "it says so, and holds the key")
		test.Eventually(function()
			return not keep:IsActive()
		end, "then it lands", PATIENT)
		test.Equal(stored(store, "l").Data.Coins, 41, "with the data")

		const parting = store:StartSessionAsync("l")
		parting.Data.Coins = 77
		Mock.Fail(1)
		parting:EndSessionAsync()
		Mock.Fail(1, true)
		const back = store:StartSessionAsync("l")
		test.Equal(back.Data.Coins, 77, "who comes back finds what was not saved yet")
	end,

	["data that was refused at the end does not come back with the next session"] = function(test: Cases.Test)
		const store = newStore(test, {
			Attempts = 1,
			LoadRepeat = 0.5,
			FirstRepeat = 0.5,
			Validate = function(data: any): boolean
				return data.Coins < 100
			end,
		})
		const keep = store:StartSessionAsync("refused")
		keep.Data.Coins = 500
		local back: any = nil
		Mock.Fail(1)
		task.spawn(function()
			back = store:StartSessionAsync("refused")
		end)
		task.wait(0.1)
		test.True(not keep:EndSessionAsync() and not keep:IsActive(), "the key is given up without it")
		test.Eventually(function()
			return back
		end, "the one who waited takes it", PATIENT)
		test.Equal(back.Data.Coins, 0, "with what was stored")
	end,

	["a store closes, and says which keys it could not give up"] = function(test: Cases.Test)
		const store = newStore(test, { Attempts = 1 })
		const other = newStore(test)
		const safe = other:StartSessionAsync("m")
		const keep = store:StartSessionAsync("m")
		keep.Data.Coins = 5
		Mock.Fail(1)
		test.Equal(store:CloseAsync(PATIENT), 0, "it waits through a failure")
		test.True(not keep:IsActive() and stored(store, "m").Data.Coins == 5, "and saves")
		test.True(safe:IsActive(), "another store goes on")
		const stuck = store:StartSessionAsync("m")
		Mock.Fail(1000)
		test.True(store:CloseAsync(0.3) == 1 and stuck:IsActive(), "one it could not give up")
		Mock.Steady()
		test.Equal(store:CloseAsync(PATIENT), 0, "until storage works again")
		test.Equal(store:CloseAsync(), 0, "nothing is left")
		test.True(store:StartSessionAsync("m"), "and it takes new keys")

		for _, wrong in { 0, -1, 0 / 0, math.huge, "5" } :: { any } do
			test.Raises(function()
				store:CloseAsync(wrong)
			end, "seconds above zero")
		end
	end,

	["a key is saved by itself"] = function(test: Cases.Test)
		const store = newStore(test, { AutoSave = 0.3 })
		const keep = store:StartSessionAsync("n")
		keep.Data.Coins = 3
		test.Eventually(function()
			return stored(store, "n").Data.Coins == 3
		end, "without asking", PATIENT)
		keep.Data.Coins = 4
		test.Eventually(function()
			return stored(store, "n").Data.Coins == 4
		end, "again and again", PATIENT)
	end,

	["a letter reaches whoever holds the key, once"] = function(test: Cases.Test)
		const store = newStore(test)
		test.True(not store:MessageAsync("o", { Kind = "early" }), "a key that holds nothing takes none")
		const keep = store:StartSessionAsync("o")
		const heard: { string } = {}
		local finish: any = nil
		keep:MessageHandler(function(body: any, done: () -> ())
			table.insert(heard, body.Kind)

			if body.Kind == "slow" then
				finish = done
				coroutine.yield()
			elseif body.Kind == "bad" then
				error("deliberate")
			else
				done()
			end
		end)
		Mock.Fail(1, true)
		test.True(store:MessageAsync("o", { Kind = "gift" }), "a letter is left, also when storage says it failed")
		keep:SaveAsync()
		test.Equal(heard, { "gift" }, "it arrives once")
		keep:SaveAsync()
		test.Equal(#stored(store, "o").Mail.Queue, 0, "and is gone once it is done")
		store:MessageAsync("o", { Kind = "slow" })
		keep:SaveAsync()
		keep:SaveAsync()
		test.Equal(heard, { "gift", "slow" }, "one that is being handled does not come again")
		finish()
		keep:SaveAsync()
		keep:SaveAsync()
		test.Equal(#stored(store, "o").Mail.Queue, 0, "until it is done")
		store:MessageAsync("o", { Kind = "bad" })
		keep:SaveAsync()
		keep:SaveAsync()
		test.True(#heard == 4 and heard[4] == "bad", "one whose handler failed comes again")
	end,

	["a letter that was done is not handled again by the next session here"] = function(test: Cases.Test)
		const store = newStore(test)
		const first = store:StartSessionAsync("p")
		store:MessageAsync("p", { Amount = 10 })
		first:MessageHandler(function(body: any, done: () -> ())
			first.Data.Coins += body.Amount
			done()
		end)
		first:SaveAsync()
		test.Equal(first.Data.Coins, 10, "it counts once")
		const second = store:StartSessionAsync("p")
		second:MessageHandler(function(body: any, done: () -> ())
			second.Data.Coins += body.Amount
			done()
		end)
		second:SaveAsync()
		test.Equal(stored(store, "p").Data.Coins, 10, "also after the key was taken again before it was saved")
	end,

	["only so many letters wait, and the oldest go first"] = function(test: Cases.Test)
		const store = newStore(test, { MaxMail = 3 })
		store:StartSessionAsync("q"):EndSessionAsync()

		for index = 1, 5 do
			store:MessageAsync("q", { Index = index })
		end

		const mail = stored(store, "q").Mail
		test.True(mail.Next == 5 and #mail.Queue == 3 and mail.Queue[1].Body.Index == 3, "the last three")

		for _, wrong in { { Bad = 0 / 0 }, { Bad = workspace }, "text" } :: { any } do
			test.Raises(function()
				store:MessageAsync("q", wrong)
			end, "Store:MessageAsync")
		end
	end,

	["a key can be read, and written back, without being held"] = function(test: Cases.Test)
		const store = newStore(test)
		test.Equal(store:GetAsync("r"), nil, "nothing is there")
		const keep = store:StartSessionAsync("r")
		keep:SaveAsync()
		const view = store:GetAsync("r")
		test.True(not view:IsActive() and view.Holder ~= nil, "it is only read")

		for _, name in { "SaveAsync", "EndSessionAsync" } do
			test.Raises(function()
				view[name](view)
			end, `Keep:{name} is for a key that is held`)
		end

		test.Raises(function()
			keep:SetAsync()
		end, "Keep:SetAsync is for a key that was only read")
		view.Data.Coins = 50
		test.True(view:SetAsync() and stored(store, "r").Data.Coins == 50, "it is written back")
		test.True(not keep:SaveAsync() and stored(store, "r").Data.Coins == 50, "and the session on it ended")
		view.Data.Coins = 0 / 0
		test.True(not view:SetAsync(), "not with something that cannot be stored")
		meddle(store, "r", function(): any
			return { Someone = "else" }
		end)
		view.Data.Coins = 1
		test.True(not view:SetAsync(), "nor over something of somebody else")
		test.Equal(stored(store, "r"), { Someone = "else" }, "which stays")
	end,

	["a key that was removed stays removed"] = function(test: Cases.Test)
		const store = newStore(test)
		const keep = store:StartSessionAsync("s")
		test.True(store:RemoveAsync("s"), "it is gone")
		test.True(not keep:IsActive() and not keep:SaveAsync(), "the session on it ends")
		test.Equal(stored(store, "s"), nil, "and does not write it back")
		test.True(store:RemoveAsync("never"), "one that never was is gone too")
		Mock.Fail(5)
		test.True(not store:RemoveAsync("s"), "a failure is told")
	end,

	["the template fills in what is missing, and shares nothing"] = function(test: Cases.Test)
		const template = { Coins = 0, Stats = { Wins = 0, Best = { 1 } } }
		const store = newStore(test, nil, template)
		const keep = store:StartSessionAsync("t")
		keep.Data = { Coins = 5, Stats = { Wins = 3 } }
		keep:Reconcile()
		test.Equal(keep.Data, { Coins = 5, Stats = { Wins = 3, Best = { 1 } } }, "what is there stays")
		keep.Data.Stats.Best[1] = 99
		test.Equal(template.Stats.Best[1], 1, "the template does not change")
	end,

	["a key close to its limit is saved, and one beyond it is not"] = function(test: Cases.Test)
		const store = newStore(test, { Attempts = 1 })
		const keep = store:StartSessionAsync("u")
		keep.Data.Blob = string.rep("x", 3100000)
		test.True(keep:SaveAsync() and keep.Size > 3000000, "it is only heavy")
		keep.Data.Blob = string.rep("x", 4300000)
		test.True(not keep:SaveAsync() and keep:IsActive(), "it is too long")
		test.Equal(#stored(store, "u").Data.Blob, 3100000, "what was there stays")
		keep.Data.Blob = nil

		const packing = newStore(test, { Compress = true })
		const packed = packing:StartSessionAsync("u")
		packed.Data.Blob = string.rep("x", 100000)
		test.True(packed:SaveAsync() and packed.Size < 10000, "packed it is small")
		test.True(packing:MessageAsync("u", { A = 1 }) and packed:EndSessionAsync(), "mail works beside it")
		test.Equal(#packing:StartSessionAsync("u").Data.Blob, 100000, "and it opens again")
	end,

	["calls wait for each other on one key only, also when who asked is stopped"] = function(test: Cases.Test)
		const order: { string } = {}
		const function run(key: string, name: string, seconds: number)
			Queue.RunAsync({
				Store = "TwillSpecQueue",
				Key = key,
				IsMock = true,
				Kind = Enum.DataStoreRequestType.GetAsync,
				Attempts = 1,
				Work = function(): any
					task.wait(seconds)
					table.insert(order, name)

					return nil
				end,
			})
		end
		const stopped = task.spawn(run, "a", "first", 0.3)
		task.spawn(run, "a", "second", 0)
		task.spawn(run, "b", "other", 0)
		task.cancel(stopped)
		test.Eventually(function()
			return #order == 3
		end, "all of them end")
		test.Equal(order, { "other", "first", "second" }, "in their turn")
	end,

	["older versions come one by one, whatever storage does"] = function(test: Cases.Test)
		const real: any = Store.new("TwillSpecVersions", {}, { Attempts = 1 })
		const pages = {
			{ { Version = "3" }, { Version = "bad" } },
			{},
			{ { Version = "lost" }, { Version = "1" } },
		}
		const backing: any = {}
		local asked: any = nil

		function backing.ListVersionsAsync(_: any, ...: any): any
			asked = { ... }
			const walk: any = { At = 1, IsFinished = false }

			function walk.GetCurrentPage(): any
				return table.clone(pages[walk.At])
			end

			function walk.AdvanceToNextPageAsync()
				walk.At += 1
				walk.IsFinished = walk.At == #pages
			end

			return walk
		end

		const versions: { [string]: any } = {
			["3"] = { Format = 1, Data = { Version = "3" } },
			["1"] = { Format = 1, Data = { Version = "1" } },
			bad = "junk",
		}

		function backing.GetVersionAsync(_: any, _key: string, version: string): any
			const found = versions[version]
			assert(found, "deliberate")

			return found
		end

		real.Backing = function(): any
			return backing
		end
		real.IsMock = true
		const walk = real:VersionQuery("v", nil, DateTime.fromUnixTimestampMillis(5))
		walk.IsOver = false
		test.Equal(walk:NextAsync().Data.Version, "3", "the newest")
		test.Equal(walk:NextAsync().Data.Version, "1", "past what cannot be read")
		test.Equal(walk:NextAsync(), nil, "and then nothing")
		test.Equal(walk:NextAsync(), nil, "however often")
		test.Equal(asked, { "v", Enum.SortDirection.Descending, 5 }, "it asked for the right ones")
		test.Equal(newStore(test):VersionQuery("v"):NextAsync(), nil, "the stand-in has none")
	end,

	["nothing is lost or doubled over many random turns"] = function(test: Cases.Test)
		const store = newStore(test, { Attempts = 1, StartTimeout = 20 })
		const random = Random.new(20261230)
		local truth = 0
		local sent = 0
		local keep: any = nil

		const function handle(session: any)
			session:MessageHandler(function(_: any, done: () -> ())
				session.Data.Mail = (session.Data.Mail or 0) + 1
				done()
			end)
		end

		for turn = 1, 120 do
			const roll = random:NextInteger(1, 10)

			if roll <= 3 then
				Mock.Fail(1, random:NextInteger(1, 2) == 1)
			elseif roll == 4 then
				Mock.Rerun(1)
			end

			if not keep or not keep:IsActive() then
				keep = store:StartSessionAsync("w")
				test.True(keep, `turn {turn} takes the key`)
				test.Equal(keep.Data.Coins, truth, `turn {turn} finds what was there`)
				handle(keep)
				continue
			end

			const act = random:NextInteger(1, 6)

			if act <= 2 then
				truth += random:NextInteger(1, 9)
				keep.Data.Coins = truth
			elseif act == 3 then
				keep:SaveAsync()
			elseif act == 4 then
				sent += if store:MessageAsync("w", { Turn = turn }) then 1 else 0
			elseif act == 5 then
				const leaver = keep
				leaver:EndSessionAsync()
				test.Eventually(function()
					return not leaver:IsActive()
				end, `turn {turn} gives the key up`, PATIENT)
			else
				task.spawn(keep.EndSessionAsync, keep)
				keep = nil
			end
		end

		Mock.Steady()
		keep = store:StartSessionAsync("w")
		handle(keep)
		keep:SaveAsync()
		keep:EndSessionAsync()
		const last = stored(store, "w").Data
		test.Equal(last.Coins, truth, "the last value")
		test.True((last.Mail or 0) >= sent, "every letter that was left arrived")
	end,

	["options and keys that cannot be used are refused by name"] = function(test: Cases.Test)
		const wrong: { { any } } = {
			{ "", nil, nil, "expects a name" },
			{ string.rep("a", 51), nil, nil, "expects a name" },
			{ "A", 5, nil, "as the template" },
			{ "A", { Bad = workspace }, nil, "template of 'A'" },
			{ "A", nil, 5, "a table of options" },
			{ "A", nil, { AutoSaves = 5 }, "no option 'AutoSaves'" },
			{ "A", nil, { AutoSave = 0 }, "AutoSave of a store" },
			{ "A", nil, { AutoSave = 0 / 0 }, "AutoSave of a store" },
			{ "A", nil, { AutoSave = "5" }, "AutoSave of a store" },
			{ "A", nil, { AutoSave = 700 }, "AssumeDead" },
			{ "A", nil, { Attempts = 1.5 }, "whole numbers" },
			{ "A", nil, { Compress = 1 }, "Compress of a store" },
			{ "A", nil, { Validate = 5 }, "Validate of a store" },
		}

		for _, case in wrong do
			test.Raises(function()
				Store.new(case[1], case[2], case[3])
			end, case[4])
		end

		const store: any = Store.new("TwillSpecKeys").Mock

		for _, name in { "StartSessionAsync", "GetAsync", "MessageAsync", "RemoveAsync", "VersionQuery" } do
			for _, key in { "", string.rep("a", 51), 5, "\255" } :: { any } do
				test.Raises(function()
					store[name](store, key, {})
				end, `Store:{name} expects a key`)
			end
		end

		test.Raises(function()
			store:StartSessionAsync("a", { Cancel = 5 })
		end, "Cancel")
	end,

	["a place without storage says so, and does not hang"] = function(test: Cases.Test)
		const reach = Store.WaitForReach()
		test.True(reach == "NoAccess" or reach == "Access" or reach == "NoInternet", `it is {reach}`)
		test.Equal(Store.Reach(), reach, "from then on at once")
		test.True(not Store.IsClosing(), "the server is not closing")
	end,

	["storage that fails again and again is reported as strained"] = function(test: Cases.Test)
		const said: { boolean } = {}
		const connection = Store.OnStrained:Connect(function(isStrained: boolean)
			table.insert(said, isStrained)
		end)
		const store = newStore(test, { Attempts = 1 })
		const wasStrained = Store.IsStrained()
		Mock.Fail(6)

		for _ = 1, 6 do
			store:GetAsync("x")
		end

		test.True(Store.IsStrained(), "after five failures")
		test.Equal(#said, if wasStrained then 0 else 1, "said once")
		connection:Disconnect()
	end,
}
