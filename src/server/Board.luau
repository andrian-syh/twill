--[[
	Board (Twill.Board) - a leaderboard of the whole game, read from a cache and written in batches.

		const wins = Board.new("Wins", { Size = 10 }, bag)
		wins:Increment(player.UserId, 1)
		wins.OnUpdated:Connect(showTop)

	- Reads the best entries now and then, and answers from what it read last.
	- Makes one write of many changes to an entry, and no more writes than Roblox allows.
	- Keeps a change that was not written, together with those that came after it.
	- Writes what is left when it closes, and when the server does.
	- Stays empty in a Studio that cannot reach storage, and says so once.

	Values are whole numbers. A change shows after it was written and read again. Roblox can
	report a write as failed that landed, and an Increment is then counted twice; use Set
	with a value from saved data where that matters.
]]

-- // VARIABLES // --
-- | Services | --
const RunService = game:GetService("RunService")

-- | Modules | --
const Link = require("./Link")
const Platform = require("./Platform")

const Shared: any = Link
const Bag = Shared.Bag
const Log = Shared.Log
const Loop = Shared.Loop
const Signal = Shared.Signal

-- | Configuration | --
const LONGEST_NAME = 50
const LARGEST = 2 ^ 53
const MOST_ENTRIES = 100
const CLOSING_SECONDS = 25
const TRY_AGAIN = 1
const OPTIONS: { [any]: any } = table.freeze({
	Size = { Default = 10, Least = 1 },
	Refresh = { Default = 60, Least = 10 },
	Flush = { Default = 60, Least = 6 },
}) :: any

-- | Types | --
--[[
	How a board reads and writes.

	@field Size -- How many entries it shows, from 1 to 100; 10 when left out
	@field Ascending -- Whether the lowest value comes first
	@field Refresh -- Seconds between two reads, 10 or more; 60 when left out
	@field Flush -- Seconds between two writes, 6 or more; 60 when left out
]]
export type Options = {
	Size: number?,
	Ascending: boolean?,
	Refresh: number?,
	Flush: number?,
}

--[[
	One place on a board.

	@field Key -- The key as it is stored
	@field UserId -- The user, when the key is a number
	@field Value -- The value
	@field Rank -- The place, from 1
]]
export type Entry = {
	Key: string,
	UserId: number?,
	Value: number,
	Rank: number,
}

--[[
	@field Name -- The name it was opened with
	@field OnUpdated -- Fires after each read, with the entries
]]
export type Board = {
	Name: string,
	OnUpdated: typeof(Link.Signal.new()),
	Set: (self: Board, key: number | string, value: number) -> (),
	Increment: (self: Board, key: number | string, delta: number) -> (),
	Top: (self: Board) -> { Entry },
	FlushAsync: (self: Board) -> (),
	RefreshAsync: (self: Board) -> (),
	Destroy: (self: Board) -> (),
}

type Change = {
	IsWhole: boolean,
	Value: number,
}

-- | State Management | --
const Board = {}
const logger = Log.new("Twill.Board")

const board = {}
board.__index = board

const open: { [any]: boolean } = {}

local isWatching = false

-- // FUNCTIONS // --
-- | Private | --
-- [ Arguments ] --
--[[
	Returns the key of an entry as it is stored.

	@param self any -- The board
	@param key any -- A user id, or a name
	@param from string -- The function that was called
	@return string -- The key
	@error Bad key -- Raised for anything else, and on a board that is closed
]]
const function expectKey(self: any, key: any, from: string): string
	if self.IsDestroyed then
		error(`Board:{from} was called on a board that has been destroyed`, 3)
	elseif type(key) == "number" and key % 1 == 0 and math.abs(key) < LARGEST then
		return string.format("%d", key)
	elseif type(key) == "string" and key ~= "" and #key <= LONGEST_NAME and utf8.len(key) then
		return key
	end

	error(`Board:{from} expects a user id, or a key of 1 to {LONGEST_NAME} characters`, 3)
end

--[[
	Refuses a number that a board cannot hold.

	@param value any -- The number
	@param from string -- The function that was called
	@error Bad number -- Raised when it is not whole, or too large
]]
const function expectWhole(value: any, from: string)
	if type(value) ~= "number" or value % 1 ~= 0 or math.abs(value) >= LARGEST then
		error(`Board:{from} expects a whole number below 2^53`, 3)
	end
end

-- [ Writing ] --
--[[
	Tells whether a Studio without access to storage was turned away. Asking again is useless.

	@param problem string -- What Roblox said
	@return boolean -- Whether it was
]]
const function isRefused(problem: string): boolean
	return RunService:IsStudio() and string.find(problem, "^403") ~= nil
end

--[[
	Lets a board in Studio go on without storage, as in a place that is not published.

	@param self any -- The board
	@param problem any -- What Roblox said
]]
const function goWithout(self: any, problem: any)
	if not self.Backing and self.IsWithout then
		return
	end

	self.Backing = nil
	self.IsWithout = true
	logger:Warn(`'{self.Name}' stays empty, because storage cannot be reached from here: {tostring(problem)}`)
end

--[[
	Puts a change back that was not written, below those that came after it.

	@param self any -- The board
	@param key string -- The entry
	@param change Change -- The change
]]
const function putBack(self: any, key: string, change: Change)
	const later: Change? = self.Pending[key]

	if not later then
		self.Pending[key] = change
	elseif not later.IsWhole then
		later.IsWhole = change.IsWhole
		later.Value += change.Value
	end
end

--[[
	Writes what waits, as far as the allowance goes.

	@param self any -- The board
	@yields
]]
const function writeAsync(self: any)
	if self.Writing then
		self.Writing:Wait()
		return
	elseif not self.Backing then
		return
	end

	const finished = Signal.new()
	self.Writing = finished
	const keys: { string } = {}

	for key in self.Pending do
		table.insert(keys, key)
	end

	local failed = 0
	local problem = ""

	for _, key in keys do
		if Platform.BoardBudget() < 1 then
			break
		end

		const change: Change = self.Pending[key]
		self.Pending[key] = nil
		const succeeded, result = pcall(function()
			if change.IsWhole then
				self.Backing:SetAsync(key, change.Value)
			else
				self.Backing:IncrementAsync(key, change.Value)
			end
		end)

		if not succeeded then
			putBack(self, key, change)
			failed += 1
			problem = tostring(result)
		end
	end

	if failed > 0 then
		logger:Warn(`{failed} change(s) of '{self.Name}' wait for the next try: {problem}`)
	end

	if isRefused(problem) then
		goWithout(self, problem)
	end

	self.Writing = nil
	finished:Fire()
end

--[[
	Writes until nothing is left, or the time is up.

	@param self any -- The board
	@param deadline number -- When it is
	@yields
]]
const function emptyAsync(self: any, deadline: number)
	while self.Backing and (next(self.Pending) ~= nil or self.Writing) do
		if os.clock() >= deadline then
			logger:Error(`'{self.Name}' closes with changes that were not written`)
			break
		end

		writeAsync(self)

		if next(self.Pending) ~= nil then
			task.wait(TRY_AGAIN)
		end
	end

	open[self] = nil
end

-- [ Reading ] --
--[[
	Reads the best entries.

	@param self any -- The board
	@yields
]]
const function readAsync(self: any)
	if self.Reading then
		self.Reading:Wait()
		return
	elseif not self.Backing then
		return
	end

	const backing = self.Backing

	const finished = Signal.new()
	self.Reading = finished
	const succeeded, page: any = pcall(function(): any
		return backing:GetSortedAsync(self.IsAscending, self.Size):GetCurrentPage()
	end)
	self.Reading = nil

	if not succeeded and isRefused(tostring(page)) then
		goWithout(self, page)
	elseif not succeeded then
		logger:Warn(`'{self.Name}' shows what it read last: {tostring(page)}`)
	elseif not self.IsDestroyed then
		const entries: { Entry } = {}

		for rank, row in page do
			entries[rank] = (
				table.freeze({
					Key = row.key,
					UserId = if string.find(row.key, "^%-?%d+$") then tonumber(row.key) else nil,
					Value = row.value,
					Rank = rank,
				}) :: any
			) :: Entry
		end

		self.Entries = table.freeze(entries)
		self.OnUpdated:Fire(self.Entries)
	end

	finished:Fire()
end

--[[
	Writes every board when the server closes.
]]
const function watchClosing()
	if isWatching then
		return
	end

	isWatching = true
	game:BindToClose(function()
		const deadline = os.clock() + CLOSING_SECONDS

		for self in table.clone(open) do
			task.spawn(emptyAsync, self, deadline)
		end

		while next(open) ~= nil and os.clock() < deadline do
			task.wait()
		end
	end)
end

-- | Public | --
-- [ Board ] --
--[[
	Gives an entry a value.

	@param key number | string -- A user id, or a name
	@param value number -- The value
	@error Bad arguments -- Raised when an argument cannot be used, and on a closed board
]]
function board.Set(self: any, key: number | string, value: number)
	const name = expectKey(self, key, "Set")
	expectWhole(value, "Set")
	self.Pending[name] = { IsWhole = true, Value = value }
end

--[[
	Adds to an entry. One that is not there counts as zero.

	@param key number | string -- A user id, or a name
	@param delta number -- What to add
	@error Bad arguments -- Raised when an argument cannot be used, and on a closed board
]]
function board.Increment(self: any, key: number | string, delta: number)
	const name = expectKey(self, key, "Increment")
	expectWhole(delta, "Increment")
	const waiting: Change = self.Pending[name] or { IsWhole = false, Value = 0 }
	expectWhole(waiting.Value + delta, "Increment")
	waiting.Value += delta
	self.Pending[name] = waiting
end

--[[
	Returns the best entries as they were read last, without waiting.

	@return { Entry } -- The entries, the best one first. It cannot be changed
]]
function board.Top(self: any): { Entry }
	return self.Entries
end

--[[
	Writes what waits. A board does this by itself every Flush seconds.

	@yields
]]
function board.FlushAsync(self: any)
	writeAsync(self)
end

--[[
	Reads the best entries. A board does this by itself every Refresh seconds.

	@yields
]]
function board.RefreshAsync(self: any)
	readAsync(self)
end

--[[
	Closes the board. What waits is still written, without waiting for it.
]]
function board.Destroy(self: any)
	if self.IsDestroyed then
		return
	end

	self.IsDestroyed = true
	self.Bag:Destroy()

	if self.Owner then
		self.Owner:Release(self)
	end

	task.spawn(emptyAsync, self, os.clock() + CLOSING_SECONDS)
end

-- [ Module ] --
--[[
	Opens a board. Two of one name show the same entries.

	@param name string -- Its name
	@param options Options? -- How many entries it shows, in which order, and how often it reads and writes
	@param owner Bag? -- Closes the board when it closes
	@return Board -- The board
	@error Bad arguments -- Raised when an argument cannot be used
	@error Unreachable -- Raised in a running game when Roblox does not open the store
]]
function Board.new(name: string, options: Options?, owner: typeof(Link.Bag.new())?): Board
	const given: any = if options == nil then {} else options
	assert(
		type(name) == "string" and name ~= "" and #name <= LONGEST_NAME,
		`Board.new expects a name of 1 to {LONGEST_NAME} characters`
	)
	assert(type(given) == "table", "Board.new expects a table of options, or nothing")
	assert(owner == nil or Bag.Is(owner), "Board.new expects a bag as the owner, or nothing")
	assert(given.Ascending == nil or type(given.Ascending) == "boolean", "Ascending of a board has to be a boolean")
	const chosen: { [string]: number } = {}

	for field in given do
		assert(OPTIONS[field] or field == "Ascending", `Board.new has no option '{tostring(field)}'`)
	end

	for field, rule in OPTIONS do
		const value = if given[field] == nil then rule.Default else given[field]
		assert(
			type(value) == "number" and value >= rule.Least and value < math.huge,
			`{field} of a board has to be a number of {rule.Least} or more`
		)
		chosen[field] = value
	end

	assert(
		chosen.Size % 1 == 0 and chosen.Size <= MOST_ENTRIES,
		`Size of a board has to be a whole number up to {MOST_ENTRIES}`
	)

	const self: any = setmetatable({
		Name = name,
		Size = chosen.Size,
		IsAscending = given.Ascending == true,
		Entries = table.freeze({}),
		Pending = {},
		OnUpdated = Signal.new(),
		Bag = Bag.new(),
		Owner = owner,
		Writing = nil,
		Reading = nil,
		IsDestroyed = false,
	}, board)

	if owner then
		owner:Add(self)
	end

	const isOpen, backing = pcall(Platform.OpenBoard, name)

	if isOpen then
		self.Backing = backing
	elseif RunService:IsStudio() then
		goWithout(self, backing)
	else
		error(backing, 2)
	end

	open[self] = true
	watchClosing()
	Loop.Every(chosen.Refresh, function()
		task.spawn(readAsync, self)
	end, self.Bag)
	Loop.Every(chosen.Flush, function()
		task.spawn(writeAsync, self)
	end, self.Bag)
	task.spawn(readAsync, self)

	return self
end

-- // INITIALIZATION // --
return table.freeze(Board)
