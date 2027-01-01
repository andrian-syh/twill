-- // VARIABLES // --
-- | Modules | --
const Cases = require("../harness/Cases")
const Codec = require("../../src/shared/Net/Codec")
const Message = require("../../src/shared/Net/Message")
const Types = require("../../src/shared/Net/Types")

-- | Configuration | --
const NAN = 0 / 0

-- // FUNCTIONS // --
--[[
	Sends values through a message and reads them back.

	@param tokens { any } -- Their types
	@param isUpstream boolean -- Whether a client sends them
	@param ... any -- The values
	@return { any } -- What arrives
	@return number -- How many bytes the values took
]]
const function carry(tokens: { any }, isUpstream: boolean, ...: any): ({ any }, number)
	const codecs = {}

	for index, token in tokens do
		codecs[index] = Codec.Compile(token)
	end

	const body = Message.Body(isUpstream)
	const succeeded, problem = pcall(Codec.Write, codecs, body, ...)

	if not succeeded then
		error(Message.Explain(body, problem), 0)
	end

	const bytes = body.At
	const outbox = Message.Outbox()
	Message.Append(outbox, 7, body)
	Message.Free(body)
	const reader: any = Message.Open(Message.Take(outbox), nil, isUpstream)
	assert(Message.Next(reader) == 7, "the number of the remote arrives")

	return Codec.Read(codecs, reader), bytes
end

--[[
	Checks that a value arrives as it was, from either side.

	@param test Cases.Test -- The case
	@param token any -- Its type
	@param value any -- The value
	@param promise string -- What it is
]]
const function survives(test: Cases.Test, token: any, value: any, promise: string)
	for _, isUpstream in { true, false } do
		const back = carry({ token }, isUpstream, value)
		test.Equal(back[1], value, promise)
	end
end

--[[
	Checks that a value never leaves.

	@param test Cases.Test -- The case
	@param token any -- Its type
	@param value any -- The value
	@param fragment string -- What the refusal says
]]
const function isRefused(test: Cases.Test, token: any, value: any, fragment: string)
	test.Raises(function()
		carry({ token }, false, value)
	end, fragment)
end

--[[
	Reads a value as another type than it was written, as a cheater makes a server do.

	@param written any -- The type it is written as
	@param read any -- The type it is read as
	@param value any -- The value
	@return any -- What a server reads
]]
const function misread(written: any, read: any, value: any): any
	const body = Message.Body(false)
	Codec.Compile(written).Write(body, value)
	const outbox = Message.Outbox()
	Message.Append(outbox, 2, body)
	Message.Free(body)
	const reader: any = Message.Open(Message.Take(outbox), nil, true)
	Message.Next(reader)

	return Codec.Compile(read).Read(reader)
end

--[[
	Makes a message out of bytes.

	@param bytes string -- The bytes
	@return any -- What reads it
]]
const function readerOf(bytes: string): any
	return Message.Open(buffer.fromstring(bytes), nil, true)
end

--[[
	Makes a type of everything at once, to be damaged.

	@return { any } -- The types
	@return { any } -- Values of them
]]
const function everything(): ({ any }, { any })
	return {
		Types.Array(Types.Struct({ Id = Types.NumberVarU, Name = Types.String(20), On = Types.Boolean })),
		Types.Map(Types.String, Types.Array(Types.NumberU8)),
		Types.Union(Types.String, Types.NumberF64),
		Types.Array(Types.Boolean),
		Types.Any,
		Types.Optional(Types.Buffer),
	}, {
		{ { Id = 5, Name = "one", On = true }, { Id = 900, Name = "two", On = false } },
		{ a = { 1, 2, 3 }, b = {} },
		2.5,
		{ true, false, true, true, false, true, false, true, true },
		{ Coins = 5, List = { 1, "two", { true } }, [3] = -4.5 },
		nil,
	}
end

-- // INITIALIZATION // --
return {
	["numbers arrive at both ends of their range, and no further"] = function(test: Cases.Test)
		const ranges: { { any } } = {
			{ Types.NumberU8, 0, 255 },
			{ Types.NumberU16, 0, 65535 },
			{ Types.NumberU32, 0, 4294967295 },
			{ Types.NumberI8, -128, 127 },
			{ Types.NumberI16, -32768, 32767 },
			{ Types.NumberI32, -2147483648, 2147483647 },
			{ Types.NumberVarU, 0, 34359738367 },
			{ Types.NumberVarI, -17179869184, 17179869183 },
		}

		for _, range in ranges do
			const token, least, most = range[1], range[2], range[3]
			survives(test, token, least, `{token.Kind} at its least`)
			survives(test, token, most, `{token.Kind} at its most`)

			for _, wrong in { least - 1, most + 1, 0.5, NAN, math.huge, -math.huge, "1", false } :: { any } do
				isRefused(test, token, wrong, `argument 1: expected a whole number from {least} to {most}`)
			end
		end
	end,

	["fractions keep the precision of their type"] = function(test: Cases.Test)
		for _, value in { 0, 1.5, -0.25, 1e-300, 1e300, 123456.789 } do
			survives(test, Types.NumberF64, value, `a double, {value}`)
		end

		for _, value in { 0, 1.5, -0.25, 2 ^ -140, 2 ^ 127 } do
			survives(test, Types.NumberF32, value, `a single, {value}`)
		end

		for _, value in { 0, 1, -1, 1.5, 65504, -65504, 2 ^ -14, 2 ^ -24, 1023 * 2 ^ -24, 0.333251953125, 2048 } do
			survives(test, Types.NumberF16, value, `a half, {value}`)
		end

		for exponent = -10, 14 do
			for step = 0, 20 do
				const value = 2 ^ exponent * (1 + step / 20)
				const back = carry({ Types.NumberF16 }, true, value)[1]
				test.True(math.abs(back - value) <= value / 2048, `{value} as a half is {back}`)
			end
		end

		test.Equal(1 / carry({ Types.NumberF16 }, true, -0)[1], -math.huge, "a zero keeps its sign")
		isRefused(test, Types.NumberF16, 65536, "half precision")
		isRefused(test, Types.NumberF32, 1e300, "single precision")
	end,

	["a server takes no broken number or text from a client, unless it is told to"] = function(test: Cases.Test)
		for _, token in { Types.NumberF16, Types.NumberF32, Types.NumberF64, Types.Any } do
			for _, value in { NAN, math.huge, -math.huge } do
				test.Raises(function()
					carry({ token }, true, value)
				end, "not finite")
				const back = carry({ token }, false, value)[1]
				test.True(back == value or (back ~= back and value ~= value), "a client hears it")
				const taken = carry({ Types.Unchecked(token) }, true, value)[1]
				test.True(taken == value or (taken ~= taken and value ~= value), "Unchecked lets it through")
			end
		end

		for _, token in { Types.String, Types.Any, Types.Array(Types.String), Types.Optional(Types.String) } do
			const value: any = if token.Kind == "Array" then { "fine", "\255" } else "\255"
			test.Raises(function()
				carry({ token }, true, value)
			end, "UTF-8")
			test.Equal(carry({ Types.Unchecked(token) }, true, value)[1], value, "Unchecked lets text through")
		end

		test.Raises(function()
			carry({ Types.Unchecked(Types.String), Types.String }, true, "\255", "\255")
		end, "UTF-8")
		test.Equal(
			buffer.tostring(carry({ Types.Buffer }, true, buffer.fromstring("\255\0"))[1]),
			"\255\0",
			"a buffer is only bytes"
		)
	end,

	["text and lists have limits on both ways"] = function(test: Cases.Test)
		survives(test, Types.String, "", "no text")
		survives(test, Types.String(5), "h\u{E9}llo" and "12345", "text at its limit")
		isRefused(test, Types.String(5), "123456", "at most 5 bytes, got 6")
		survives(test, Types.Array(Types.NumberU8, 2), { 1, 2 }, "a list at its limit")
		isRefused(test, Types.Array(Types.NumberU8, 2), { 1, 2, 3 }, "at most 2 items, got 3")
		isRefused(test, Types.Array(Types.Boolean, 2), { true, true, true }, "at most 2 items, got 3")
		survives(test, Types.Map(Types.String, Types.NumberU8, 2), { a = 1, b = 2 }, "a map at its limit")
		isRefused(test, Types.Map(Types.String, Types.NumberU8, 1), { a = 1, b = 2 }, "at most 1 pairs, got 2")

		const cases: { { any } } = {
			{ Types.Array(Types.NumberU8), Types.Array(Types.NumberU8, 2), { 1, 2, 3 }, "more than 2 items" },
			{ Types.String, Types.String(2), "abc", "longer than 2 bytes" },
			{
				Types.Map(Types.String, Types.NumberU8),
				Types.Map(Types.String, Types.NumberU8, 1),
				{ a = 1, b = 2 },
				"more than 1 pairs",
			},
			{ Types.NumberVarU, Types.Array(Types.NumberU32), 8000, "claims more than it holds" },
			{ Types.NumberVarU, Types.Array(Types.Boolean), 8000, "claims more than it holds" },
			{ Types.NumberVarU, Types.Map(Types.String, Types.String), 4000, "claims more than it holds" },
		}

		for _, case in cases do
			test.Raises(function()
				misread(case[1], case[2], case[3])
			end, case[4])
		end
	end,

	["a list with a gap or a name is refused, and not cut short"] = function(test: Cases.Test)
		const gapped: any = { 1, nil, 3 }
		const named: any = { 1, 2 }
		named.Name = "x"
		const both: any = { 1, nil, 3 }
		both.Name = "x"

		for _, token in { Types.Array(Types.NumberU8), Types.Array(Types.Boolean) } do
			for _, wrong in { gapped, named, both, 5, "text" } :: { any } do
				isRefused(test, token, wrong, "a list without gaps or names")
			end
		end

		survives(test, Types.Any, both, "Any carries it as it is")
	end,

	["tables of every shape arrive"] = function(test: Cases.Test)
		for count = 0, 17 do
			const flags: { boolean } = {}

			for index = 1, count do
				flags[index] = index % 3 == 0
			end

			survives(test, Types.Array(Types.Boolean), flags, `{count} booleans`)
		end

		const thousand = table.create(1000, true)
		test.True(
			select(2, carry({ Types.Array(Types.Boolean) }, true, thousand)) <= 127,
			"eight booleans share a byte"
		)
		survives(test, Types.Struct({ B = Types.String, A = Types.NumberU8 }), { A = 1, B = "x" }, "a struct")
		survives(test, Types.Map(Types.NumberU8, Types.Array(Types.String)), { [5] = { "a" }, [200] = {} }, "a map")
		survives(test, Types.Array(Types.Array(Types.NumberVarI)), { { -1, 2 }, {} }, "lists in a list")
		survives(test, Types.Optional(Types.Struct({ A = Types.Optional(Types.NumberU8) })), { A = nil }, "a table")
		test.Equal(carry({ Types.Optional(Types.String), Types.Nil }, true, nil, nil)[1], nil, "nothing")
		isRefused(
			test,
			Types.Struct({ Coins = Types.NumberU8 }),
			{},
			"argument 1: field 'Coins': expected a whole number"
		)
		isRefused(test, Types.Struct({ Coins = Types.NumberU8 }), 5, "expected a table")
	end,

	["more values than were declared are refused"] = function(test: Cases.Test)
		test.Raises(function()
			carry({ Types.NumberU8 }, true, 1, 2)
		end, "it takes 1 value(s), and was given 2")
		test.Raises(function()
			carry({ Types.NumberU8, Types.String }, true, 1)
		end, "argument 2: expected text, got nothing")
	end,

	["a union tells its members apart, or cannot be declared"] = function(test: Cases.Test)
		const mixed = Types.Union(Types.String, Types.NumberU8, Types.NumberF64, Types.Array(Types.String), Types.Nil)

		for _, value in { "text", 7, 1.5, { "a" } } :: { any } do
			survives(test, mixed, value, `a {type(value)}`)
		end

		test.Equal(carry({ mixed }, true, nil)[1], nil, "nothing")
		survives(test, Types.Union(Types.NumberF64, Types.NumberU8), 1.5, "the widest member wins, wherever it stands")
		isRefused(test, mixed, true, "expected one of String")
		const choice = Types.Union(Types.Static({ "all", 5 }), Types.String, Types.Struct({ Id = Types.NumberU8 }))
		survives(test, choice, "all", "a value of the closed set")
		survives(test, choice, "other", "any other text")
		survives(test, choice, { Id = 1 }, "a table")
		isRefused(test, choice, 6, "expected one of Static")
		survives(test, Types.Union(Types.Optional(Types.NumberU8), Types.String), "x", "an optional as a member")

		const refused: { { any } } = {
			{ Types.NumberU8, Types.NumberF32 },
			{ Types.String, Types.String(5) },
			{ Types.Array(Types.String), Types.Map(Types.String, Types.String) },
			{ Types.Struct({ A = Types.NumberU8 }), Types.Array(Types.String) },
			{ Types.Optional(Types.String), Types.Nil },
			{ Types.String, Types.Any },
		}

		for index, members in refused do
			test.True(not pcall(Codec.Compile, Types.Union(members[1], members[2])), `pair {index} is refused`)
		end
	end,

	["a value outside a closed set is refused on both ways"] = function(test: Cases.Test)
		const short = Codec.Compile(Types.Static({ "a", "b" }))
		const long = Codec.Compile(Types.Static({ "a", "b", "c" }))
		survives(test, Types.Static({ "a", false, 2 }), false, "false is a value")
		isRefused(test, Types.Static({ "a" }), "b", "'b' is not one of the values")
		isRefused(test, Types.Static({ "a" }), nil, "'nil' is not one of the values")

		const body = Message.Body(true)
		long.Write(body, "c")
		const reader: any = readerOf(buffer.readstring(body.Data, 0, body.At))
		reader.Size = 1
		test.Raises(function()
			short.Read(reader)
		end, "never declared")
	end,

	["Any carries what it can, and says where it cannot"] = function(test: Cases.Test)
		const values: { any } = {
			"",
			"text",
			0,
			-1,
			1.5,
			34359738367,
			34359738368,
			-1e300,
			true,
			false,
			{},
			{ 1, 2, 3 },
			{ Name = "x", Deep = { { { 1 } } } },
			{ [1] = "a", [5] = "b", [0.5] = "c", [true] = "d" },
		}

		for index, value in values do
			survives(test, Types.Any, value, `value {index}`)
		end

		const loop: any = { Inner = {} }
		loop.Inner.Back = loop
		isRefused(test, Types.Any, loop, ".Inner.Back contains itself")
		isRefused(test, Types.Any, { List = { 1, print } }, ".List[2] is a function, which cannot travel")
		isRefused(test, Types.Any, print, "the value is a function")
		isRefused(test, Types.Any, { [{}] = 1 }, "a table as its key")
		const shared = { 1 }
		survives(test, Types.Any, { shared, shared }, "one table twice")

		test.Equal(1 / carry({ Types.Any }, true, -0)[1], -math.huge, "a zero keeps its sign")

		const skipping = Types.Any({ OnUnencodable = "skip" })
		const back = carry({ skipping }, true, { Keep = 1, Drop = print, [{}] = 5 })[1]
		test.Equal(back, { Keep = 1 }, "it leaves out what cannot travel")
		test.Equal(carry({ skipping }, true, print)[1], nil, "also at the top")
	end,

	["what a client sends as Any has tighter limits"] = function(test: Cases.Test)
		local deep: any = {}

		for _ = 1, 20 do
			deep = { deep }
		end

		const long = table.create(5000, 1)
		const text = string.rep("a", 70000)
		const many: { any } = {}

		for index = 1, 50 do
			many[index] = table.create(100, 1)
		end

		for _, value in { deep, long, text, many } :: { any } do
			test.True(not pcall(carry, { Types.Any }, true, value), "a client cannot")
			test.True(pcall(carry, { Types.Any }, false, value), "the server can")
			test.True(not pcall(misread, Types.Any, Types.Any, value), "nor when it writes them anyway")
		end
	end,

	["a type that does not exist is refused, and not left out"] = function(test: Cases.Test)
		test.Raises(function()
			return { Types.NumberU8, (Types :: any).Vector3 }
		end, "Net.Types has no 'Vector3'")
	end,

	["a declaration that can never work is refused"] = function(test: Cases.Test)
		const wrong: { [string]: () -> any } = {
			["Types.String expects its maximum"] = function(): any
				return Types.String(0)
			end,
			["Types.Array expects its maximum"] = function(): any
				return Types.Array(Types.String, 1.5)
			end,
			["Types.Map expects its maximum"] = function(): any
				return Types.Map(Types.String, Types.String, math.huge)
			end,
			["Types.Array expects a type"] = function(): any
				return Types.Array("String")
			end,
			["Types.Struct expects a table"] = function(): any
				return Types.Struct({})
			end,
			["Types.Struct expects its fields"] = function(): any
				return Types.Struct({ Types.String } :: any)
			end,
			["cannot hold another optional"] = function(): any
				return Types.Optional(Types.Optional(Types.String))
			end,
			["two types or more"] = function(): any
				return Types.Union(Types.String)
			end,
			["'red' twice"] = function(): any
				return Types.Static({ "red", "red" })
			end,
			["Types.Static expects a list"] = function(): any
				return Types.Static({})
			end,
			["Types.Vector3Fixed expects"] = function(): any
				return Types.Vector3Fixed(0)
			end,
			["OnUnencodable"] = function(): any
				return Types.Any({ OnUnencodable = "drop" })
			end,
			["an array of nothing"] = function(): any
				return Codec.Compile(Types.Array(Types.Struct({ A = Types.Nil })))
			end,
			["expected a type from Net.Types"] = function(): any
				return Codec.Compile("String")
			end,
		}

		for fragment, declare in wrong do
			test.Raises(declare :: any, fragment)
		end
	end,

	["calls share a message, and one that is damaged costs only itself"] = function(test: Cases.Test)
		const codecs = { Codec.Compile(Types.String) }
		const outbox = Message.Outbox()

		for index, text in { "one", "\255", "three" } do
			const body = Message.Body(true)
			Codec.Write(codecs, body, text)
			Message.Append(outbox, index, body)
			Message.Free(body)
		end

		test.Equal(outbox.Calls, 3, "three calls wait")
		const reader: any = Message.Open(Message.Take(outbox), nil, true)
		test.Equal(outbox.Calls, 0, "none waits after")
		const read: { any } = {}

		while true do
			const id = Message.Next(reader)

			if not id then
				break
			end

			const succeeded, values = pcall(Codec.Read, codecs, reader)
			table.insert(read, if succeeded then values[1] else "damaged")
		end

		test.Equal(read, { "one", "damaged", "three" }, "the others arrive")
	end,

	["Unchecked ends with its call, also when that call is damaged"] = function(test: Cases.Test)
		const open = { Codec.Compile(Types.Unchecked(Types.String(2))) }
		const strict = { Codec.Compile(Types.String) }
		const outbox = Message.Outbox()

		for index = 1, 2 do
			const body = Message.Body(true)
			Codec.Write(strict, body, "\255\255\255")
			Message.Append(outbox, index, body)
			Message.Free(body)
		end

		const reader: any = Message.Open(Message.Take(outbox), nil, true)
		Message.Next(reader)
		test.Raises(function()
			Codec.Read(open, reader)
		end, "longer than 2 bytes")
		Message.Next(reader)
		test.Raises(function()
			Codec.Read(strict, reader)
		end, "UTF-8")
	end,

	["what is no message is told apart"] = function(test: Cases.Test)
		for _, wrong in { 5, "text", {}, false } :: { any } do
			test.Equal((Message.Open(wrong, nil, true)), nil, `a {type(wrong)} is none`)
		end

		const empty = buffer.create(0)
		test.Equal((Message.Open(empty, 5, true)), nil, "instances have to be a list")
		test.Equal((Message.Open(empty, { "text" }, true)), nil, "of instances")
		test.Equal((Message.Open(empty, { Name = "x" }, true)), nil, "without names")
		test.Equal(Message.Next(readerOf("")), nil, "an empty message has no call")
	end,

	["a damaged message never hangs, never fills the memory, and never reads past its call"] = function(
		test: Cases.Test
	)
		const tokens, values = everything()
		const codecs = {}

		for index, token in tokens do
			codecs[index] = Codec.Compile(token)
		end

		const outbox = Message.Outbox()
		const body = Message.Body(true)
		Codec.Write(codecs, body, table.unpack(values, 1, 6))
		Message.Append(outbox, 3, body)
		const whole = buffer.tostring((Message.Take(outbox)))
		const honest: any = readerOf(whole)
		Message.Next(honest)
		test.Equal(Codec.Read(codecs, honest), values, "the whole one is read")
		local read = 0
		const started = os.clock()

		for at = 1, #whole do
			for _, byte in { 0, 1, 2, 127, 128, 255 } do
				for _, text in
					{
						string.sub(whole, 1, at - 1) .. string.char(byte) .. string.sub(whole, at + 1),
						string.sub(whole, 1, at) .. string.rep(string.char(byte), 5),
					}
				do
					const reader: any = readerOf(text)
					const isCall, id = pcall(Message.Next, reader)

					if isCall and id then
						pcall(Codec.Read, codecs, reader)
						test.True(reader.At <= reader.Size, "it stays inside")
					end

					read += 1
				end
			end
		end

		test.Equal(read, #whole * 12, "every one was read or refused")
		test.True(os.clock() - started < 20, "none of them took long")
	end,
}
