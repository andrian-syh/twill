-- // VARIABLES // --
-- | Modules | --
const Console = require("../Console")
const Data = require("../../Data")
const Net = require("../../Net")
const Replication = require("../../Replication")
const Shared: any = require("../../Link")

const Format = Shared.Format
const Lifecycle = Shared.Lifecycle

-- | Configuration | --
const ORDER = { "version", "services", "net", "traffic", "data", "replication" }
const MOST_REMOTES = 5

-- // FUNCTIONS // --
--[[
	Writes traffic in one line.

	@param traffic any -- What went through
	@param seconds number -- In which time
	@return string -- The line
]]
const function describe(traffic: any, seconds: number): string
	const rate = string.format("%.1f", traffic.Bytes * 8 / 1000 / seconds)

	return `{Format.Comma(traffic.Messages)} messages, {Format.Comma(traffic.Calls)} calls, {rate} kbit/s`
end

const topics: { [string]: (context: any) -> () } = {
	version = function(context: any)
		Console.Field(context, "twill", Shared.Version)
	end,

	services = function(context: any)
		const order = Lifecycle.GetBootOrder()
		const failure = Lifecycle.GetFailure()
		Console.Value(context, order)

		if #order == 0 then
			Console.Line(context, "  Nothing has started, so nothing called Lifecycle.Start.", Console.Caution)
		end

		if failure then
			Console.Line(context, `  {failure}`, Console.Refused)
		end
	end,

	net = function(context: any)
		const remotes: { [string]: string } = {}

		for name, signature in Net.List() do
			remotes[name] = `{if Net.IsHandled(Net.Get(name)) then "" else "no handler "}{signature}`
		end

		Console.Value(context, remotes)
	end,

	traffic = function(context: any)
		const stats: any = Net.GetStats()
		const seconds = math.max(stats.Seconds, 1)
		const names: { string } = {}
		const refused: { string } = {}

		for name in stats.Remotes do
			table.insert(names, name)
		end

		for reason, count in stats.Refused do
			table.insert(refused, `{reason} {count}`)
		end

		table.sort(refused)
		table.sort(names, function(first: string, second: string): boolean
			const left, right = stats.Remotes[first], stats.Remotes[second]
			return left.Sent.Bytes + left.Received.Bytes > right.Sent.Bytes + right.Received.Bytes
		end)
		Console.Field(context, "sent", describe(stats.Sent, seconds))
		Console.Field(context, "received", describe(stats.Received, seconds))
		Console.Field(context, "refused", if #refused == 0 then "nothing" else table.concat(refused, ", "))

		for index = 1, math.min(#names, MOST_REMOTES) do
			const entry = stats.Remotes[names[index]]
			Console.Field(
				context,
				names[index],
				`{Format.Comma(entry.Sent.Bytes)} bytes out, {Format.Comma(entry.Received.Bytes)} in`
			)
		end
	end,

	data = function(context: any)
		const branches = Data.ListBranches()
		Console.Field(
			context,
			"data",
			if pcall(Data.Versions, 1, nil) then "in use" else "not in use, because nothing called Data.Configure"
		)
		Console.Field(context, "branches", if #branches == 0 then "none" else table.concat(branches, ", "))
	end,

	replication = function(context: any)
		Console.Field(context, "messages", Format.Comma(Replication.GetStats().Messages))
	end,
}

-- // INITIALIZATION // --
return function(context: any, topic: string): string
	for _, name in if topic == "all" then ORDER else { topic } do
		Console.Line(context, `  {name}`, Console.Done)
		topics[name](context)
	end

	return Console.Finish(context, `Twill {Shared.Version}`)
end
