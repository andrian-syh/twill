-- // VARIABLES // --
-- | Modules | --
const Cases = require("@game/ReplicatedStorage/TwillTests/Cases")
const Platform: any = require("@game/ServerScriptService/Twill/Platform")
const Twill = require("@game/ServerScriptService/Twill")

const Board = Twill.Board

-- // FUNCTIONS // --
--[[
	Opens a board whose store is kept here.

	@param test Cases.Test -- The case
	@param options any? -- Its options
	@param owner any? -- Its bag
	@return any -- The board
	@return any -- The store: Kept, Writes in order, Fail for how many calls, and Budget
]]
const function newBoard(test: Cases.Test, options: any?, owner: any?): (any, any)
	const state: any = { Kept = {}, Writes = {}, Fail = 0, Budget = math.huge, Reads = 0 }
	const backing: any = {}

	const function trip()
		task.wait()

		if state.Fail > 0 then
			state.Fail -= 1
			error(state.Problem or "deliberate", 0)
		end
	end

	function backing.SetAsync(_, key: string, value: number)
		trip()
		state.Kept[key] = value
		table.insert(state.Writes, key)
	end

	function backing.IncrementAsync(_, key: string, delta: number)
		trip()
		state.Kept[key] = (state.Kept[key] or 0) + delta
		table.insert(state.Writes, key)
	end

	function backing.GetSortedAsync(_, isAscending: boolean, size: number): any
		state.Reads += 1
		trip()
		const page: { any } = {}

		for key, value in state.Kept do
			table.insert(page, { key = key, value = value })
		end

		table.sort(page, function(first: any, second: any): boolean
			return if isAscending then first.value < second.value else first.value > second.value
		end)

		return {
			GetCurrentPage = function(): any
				return table.move(page, 1, math.min(size, #page), 1, {})
			end,
		}
	end

	const open, budget = Platform.OpenBoard, Platform.BoardBudget
	Platform.OpenBoard = function(): any
		return backing
	end
	Platform.BoardBudget = function(): number
		state.Budget -= 1
		return state.Budget + 1
	end
	const board: any = Board.new("Wins", options, owner)
	Platform.OpenBoard = open
	test.Finally(function()
		state.Fail = 0
		state.Budget = math.huge
		board:Destroy()
		Platform.BoardBudget = budget
	end)

	return board, state
end

-- // INITIALIZATION // --
return {
	["many changes to an entry make one write"] = function(test: Cases.Test)
		const board, state = newBoard(test)

		for _ = 1, 5 do
			board:Increment(123, 2)
		end

		board:Set("guild", 7)
		board:Increment("guild", 1)
		board:Increment(-5, -3)
		test.Equal(state.Writes, {}, "nothing is written yet")
		board:FlushAsync()
		test.Equal(state.Kept, { ["123"] = 10, guild = 8, ["-5"] = -3 }, "what is stored")
		test.Equal(#state.Writes, 3, "one write for each")
		board:FlushAsync()
		test.Equal(#state.Writes, 3, "and no more")
	end,

	["the best entries are read, and kept"] = function(test: Cases.Test)
		const board, state = newBoard(test, { Size = 2 })
		state.Kept = { ["12"] = 5, ["0x10"] = 9, low = 1 }
		local told: any = nil
		board.OnUpdated:Connect(function(entries: any)
			told = entries
		end)
		board:RefreshAsync()
		board:RefreshAsync()
		const best =
			{ { Key = "0x10", Value = 9, Rank = 1 }, { Key = "12", UserId = 12, Value = 5, Rank = 2 } } :: { any }
		test.Equal(board:Top(), best, "in order, no more than asked for, and only a number is a user")
		test.Eventually(function()
			return told == board:Top()
		end, "it is told")
		test.Raises(function()
			board:Top()[1].Value = 0
		end, "readonly")
		state.Fail = 1
		board:RefreshAsync()
		test.Equal(board:Top(), best, "a read that fails changes nothing")

		const lowest, other = newBoard(test, { Size = 1, Ascending = true })
		other.Kept = { a = 5, b = 2 }
		lowest:RefreshAsync()
		lowest:RefreshAsync()
		test.Equal(lowest:Top()[1].Key, "b", "or the lowest first")
	end,

	["who asks while it reads or writes waits for that"] = function(test: Cases.Test)
		const board, state = newBoard(test)
		board:RefreshAsync()
		state.Reads = 0
		board:Set("a", 1)
		local finished = 0

		for _ = 1, 3 do
			task.spawn(function()
				board:RefreshAsync()
				board:FlushAsync()
				finished += 1
			end)
		end

		test.Eventually(function()
			return finished == 3
		end, "all of them end")
		test.True(state.Reads == 1 and #state.Writes == 1, "after one read and one write")
	end,

	["a change that was not written is kept, below what came after it"] = function(test: Cases.Test)
		const cases: { { any } } = {
			{ { "Increment", 5 }, { "Increment", 2 }, 107 },
			{ { "Set", 5 }, { "Increment", 2 }, 7 },
			{ { "Increment", 5 }, { "Set", 2 }, 2 },
			{ { "Set", 5 }, { "Set", 2 }, 2 },
		}

		for index, case in cases do
			const board, state = newBoard(test)
			board:RefreshAsync()
			state.Kept.a = 100
			board[case[1][1]](board, "a", case[1][2])
			state.Fail = 1
			task.spawn(board.FlushAsync, board)
			board[case[2][1]](board, "a", case[2][2])
			test.Eventually(function()
				return state.Fail == 0
			end, "the write fails")
			board:FlushAsync()
			board:FlushAsync()
			test.Equal(state.Kept.a, case[3], `case {index}`)
		end
	end,

	["it writes no more than Roblox allows"] = function(test: Cases.Test)
		const board, state = newBoard(test)
		board:RefreshAsync()

		for index = 1, 5 do
			board:Set(index, index)
		end

		state.Budget = 2
		board:FlushAsync()
		test.Equal(#state.Writes, 2, "the rest waits")
		state.Budget = math.huge
		board:FlushAsync()
		test.Equal(#state.Writes, 5, "and comes later")
	end,

	["what is left is written when it closes"] = function(test: Cases.Test)
		const bag = Twill.Bag.new()
		const board, state = newBoard(test, nil, bag)
		board:Increment("a", 1)
		state.Fail = 1
		bag:Destroy()
		test.Eventually(function()
			return state.Kept.a == 1
		end, "also after a failure", 15)
		test.Raises(function()
			board:Set("a", 5)
		end, "destroyed")
		board:Destroy()

		const other = newBoard(test, nil, Twill.Bag.new())
		const owner = other.Owner
		other:Destroy()
		test.True(owner:IsEmpty(), "its bag forgets it")
	end,

	["a Studio without storage gets an empty board, and closes at once"] = function(test: Cases.Test)
		const open = Platform.OpenBoard
		Platform.OpenBoard = function()
			error("You must publish this place", 0)
		end
		test.Finally(function()
			Platform.OpenBoard = open
		end)
		const unpublished: any = Board.new("Wins")
		Platform.OpenBoard = open
		unpublished:Increment("a", 1)
		unpublished:FlushAsync()
		unpublished:RefreshAsync()
		test.Equal(unpublished:Top(), {}, "nothing is there")
		unpublished:Destroy()

		const board, state = newBoard(test)
		board:RefreshAsync()
		state.Problem = "403: Cannot write to DataStore from studio"
		state.Fail = math.huge
		board:Increment("a", 1)
		board:FlushAsync()
		state.Fail = 0
		board:FlushAsync()
		test.Equal(state.Kept, {}, "it does not try again")

		const idle, other = newBoard(test)
		idle:RefreshAsync()
		other.Problem = state.Problem
		other.Fail = 1
		other.Reads = 0
		idle:RefreshAsync()
		idle:RefreshAsync()
		test.Equal(other.Reads, 1, "nor after a read")
	end,

	["wrong arguments are refused by name"] = function(test: Cases.Test)
		const all: any = Board
		const board = newBoard(test)

		for _, name in { "", 5, string.rep("a", 51) } :: { any } do
			test.Raises(function()
				all.new(name)
			end, "Board.new expects a name")
		end

		for field, values in
			{ Size = { 0, 101, 1.5, "5", 0 / 0 }, Refresh = { 9, "60", math.huge }, Flush = { 5, 0 / 0 } } :: any
		do
			for _, value in values do
				test.Raises(function()
					all.new("a", { [field] = value })
				end, `{field} of a board`)
			end
		end

		test.Raises(function()
			all.new("a", { Ascending = 1 })
		end, "Ascending of a board")
		test.Raises(function()
			all.new("a", { Sizes = 1 })
		end, "no option 'Sizes'")
		test.Raises(function()
			all.new("a", {}, {})
		end, "expects a bag")

		for _, name in { "Set", "Increment" } do
			for _, key in { "", 1.5, 0 / 0, 1e20, string.rep("a", 51), {} } :: { any } do
				test.Raises(function()
					board[name](board, key, 1)
				end, `Board:{name} expects a user id`)
			end

			for _, value in { 1.5, "1", 0 / 0, 2 ^ 53 } :: { any } do
				test.Raises(function()
					board[name](board, "a", value)
				end, `Board:{name} expects a whole number`)
			end
		end

		board:Set("a", 2 ^ 53 - 1)
		test.Raises(function()
			board:Increment("a", 1)
		end, "Board:Increment expects a whole number")
	end,
}
