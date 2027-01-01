-- // VARIABLES // --
-- | State Management | --
const Prompt = {}

-- // FUNCTIONS // --
-- | Public | --
--[[
	Calls a function that has to answer at once. One that waits is stopped.

	@param callback (...any) -> ...any -- The function
	@param ... any -- What it receives
	@return boolean -- Whether it answered
	@return ...any -- What it returned, or what it raised, or "yielded"
]]
function Prompt.Call(callback: (...any) -> ...any, ...: any): (boolean, ...any)
	const thread = coroutine.create(callback)
	const results = table.pack(coroutine.resume(thread, ...))

	if coroutine.status(thread) ~= "dead" then
		pcall(task.cancel, thread)
		return false, "yielded"
	end

	return table.unpack(results :: any, 1, results.n)
end

--[[
	Returns what an error says, without the place that assert and error put before it. A
	game compares it with a fixed reason such as "not enough".

	@param problem any -- What was raised
	@return string -- Its text
]]
function Prompt.Say(problem: any): string
	const text = tostring(problem)

	return string.match(text, "^%w[%w_ ]*%.[^:\n]*:%d+: (.*)$") or text
end

-- // INITIALIZATION // --
return table.freeze(Prompt)
