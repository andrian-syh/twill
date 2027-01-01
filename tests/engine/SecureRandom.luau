-- // VARIABLES // --
-- | Modules | --
const Cases = require("@game/ReplicatedStorage/TwillTests/Cases")
const Digest = require("@game/ServerScriptService/Twill/Digest")
const Twill = require("@game/ServerScriptService/Twill")

const SecureRandom = Twill.SecureRandom

-- | Configuration | --
const SEED = "000102030405060708090a0b0c0d0e0f101112131415161718191a1b1c1d1e1f"

-- // INITIALIZATION // --
return {
	["hashes and signatures are those of the standards"] = function(test: Cases.Test)
		const key = "0123456789abcdef0123456789abcdef-secret"
		test.Equal(Digest.Hash(""), "e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855", "SHA-256")
		test.Equal(
			Digest.Sign(key, "hello"),
			"5c64c57ec238ee3451a939716fdda02bf1b13bb042528d72a4c3a02ab2f0a84f",
			"HMAC"
		)
		test.Equal(
			Digest.Sign(string.rep(key, 3), "hello"),
			"cdd2e50b858dc0f5cdb89c26619b9bdbe490dc33dd3d5ac426d7c5783801b7f5",
			"HMAC with a key longer than a block"
		)
		test.Equal(Digest.ToHex("\0\n\255"), "000aff", "every byte is written")
	end,

	["a round draws the same again, and keeps its promise"] = function(test: Cases.Test)
		const known = SecureRandom.Replay(SEED)
		test.Equal(known.Commitment, "630dcd2966c4336691125448bbb25b4ff412a49c732db2c8abc1b8581bd710dd", "its promise")
		const drawn: { number } = {}

		for index = 1, 20 do
			drawn[index] = known:Int(1, 100)
		end

		test.Equal(
			drawn,
			{ 3, 58, 48, 70, 97, 68, 69, 97, 21, 8, 37, 63, 17, 4, 56, 88, 23, 46, 80, 20 },
			"the numbers of this seed"
		)
		test.Equal(known:NextNumber(), 0.13525599981862746, "and the fraction")

		const round = SecureRandom.Commit()
		const first = { round:Int(-5, 5), round:Pick({ "a", "b", "c" }), round:NextNumber() } :: { any }
		const seed = round:Reveal()
		const again = SecureRandom.Replay(seed)
		test.Equal({ again:Int(-5, 5), again:Pick({ "a", "b", "c" }), again:NextNumber() } :: { any }, first, "again")
		test.Equal(again.Commitment, round.Commitment, "with one promise")
		test.True(SecureRandom.Verify(round.Commitment, seed), "the seed fits it")
		test.True(not SecureRandom.Verify(round.Commitment, SEED), "another one does not")
		test.True(SecureRandom.Commit().Commitment ~= round.Commitment, "each round has its own")

		for _, wrong in { "", "zz", string.rep("g", 64), string.sub(seed, 1, 62), 5 } :: { any } do
			test.True(not SecureRandom.Verify(round.Commitment, wrong), `'{wrong}' is no seed`)
			test.Raises(function()
				SecureRandom.Replay(wrong)
			end, "SecureRandom.Replay expects")
		end

		const function drawFrom(source: any): { any }
			const pool: any = Twill.Chance.new(source)

			for place, name in { "common", "rare", "epic" } do
				pool:AddItem(name, 10 - place)
			end

			return { pool:Next(), pool:Next(), pool:Next() }
		end

		test.Equal(drawFrom(SecureRandom.Replay(SEED)), drawFrom(SecureRandom.Replay(SEED)), "a round fits Chance")
	end,

	["every value comes, and none outside"] = function(test: Cases.Test)
		const counts: { [any]: number } = {}

		for _ = 1, 6000 do
			const drawn = SecureRandom.Int(-1, 4)
			counts[drawn] = (counts[drawn] or 0) + 1
		end

		for value = -1, 4 do
			test.True((counts[value] or 0) > 800 and counts[value] < 1200, `{value} came {counts[value]} times`)
		end

		test.Equal(counts[-2] or counts[5], nil, "nothing else")
		test.Equal(SecureRandom.Int(7, 7), 7, "one choice")
		const wide = SecureRandom.Int(0, 2 ^ 32 - 1)
		test.True(wide >= 0 and wide < 2 ^ 32 and wide % 1 == 0, "the widest span")

		local low = 0

		for _ = 1, 3000 do
			low += if SecureRandom.Int(1, 3 * 2 ^ 30) <= 2 ^ 30 then 1 else 0
		end

		test.True(low > 850 and low < 1150, `a third of a wide span came {low} times of 3000`)

		for _ = 1, 100 do
			const fraction = SecureRandom.Number()
			test.True(fraction >= 0 and fraction < 1, "a fraction")
			const ranged = SecureRandom.Number(-3, -2)
			test.True(ranged >= -3 and ranged <= -2, "one in a range")
		end

		test.Equal(buffer.len(SecureRandom.Bytes(33)), 33, "bytes")
		test.Equal(buffer.len(SecureRandom.Bytes(0)), 0, "no bytes")
		const id = SecureRandom.Id(40)
		test.True(#id == 40 and not string.find(id, "%W"), "text")
		test.True(SecureRandom.Id(40) ~= id, "another text")
	end,

	["a list is shuffled in place, and loses nothing"] = function(test: Cases.Test)
		const list = table.create(52, 0)

		for index in list do
			list[index] = index
		end

		const same = SecureRandom.Shuffle(list)
		test.True(same == list, "it is the same list")
		const inOrder = table.clone(list)
		table.sort(inOrder)
		local moved = 0

		for index, value in inOrder do
			test.Equal(value, index, "each is there once")
			moved += if list[index] ~= index then 1 else 0
		end

		test.True(moved > 30, `{moved} of them moved`)
		test.Equal(SecureRandom.Shuffle({}), {}, "an empty list")
		test.Equal(SecureRandom.Pick({ 5 }), 5, "one item")
	end,

	["wrong arguments are refused by name"] = function(test: Cases.Test)
		const all: any = SecureRandom
		const round: any = SecureRandom.Commit()
		const gap: any = { 1, nil, 3 }
		const mixed: any = { 1 }
		mixed.Name = 1

		for _, bounds in
			{ { 1.5, 2 }, { 1, "2" }, { 0 / 0, 1 }, { 1, math.huge }, { 1 }, { 2, 1 }, { 0, 2 ^ 32 } } :: { any }
		do
			test.Raises(function()
				all.Int(bounds[1], bounds[2])
			end, "SecureRandom.Int")
			test.Raises(function()
				round:Int(bounds[1], bounds[2])
			end, "Round:Int")
		end

		for _, bounds in { { 2, 1 }, { 0 / 0 }, { 0, math.huge }, { "1" }, { -1.7e308, 1.7e308 } } :: { any } do
			test.Raises(function()
				all.Number(bounds[1], bounds[2])
			end, "SecureRandom.Number expects")
		end

		for _, list in { gap, { Name = 1 }, mixed, 5 } :: { any } do
			for _, name in { "Pick", "Shuffle" } do
				test.Raises(function()
					all[name](list)
				end, `SecureRandom.{name} expects a list`)
			end
		end

		test.Raises(function()
			all.Pick({})
		end, "something in it")
		test.Raises(function()
			round:Pick({})
		end, "something in it")

		for _, count in { -1, 1.5, "1", 0 / 0 } :: { any } do
			test.Raises(function()
				all.Bytes(count)
			end, "SecureRandom.Bytes expects")
			test.Raises(function()
				all.Id(count)
			end, "SecureRandom.Id expects")
		end
	end,
}
