-- // VARIABLES // --
-- | Services | --
const Players = game:GetService("Players")
const ReplicatedStorage = game:GetService("ReplicatedStorage")
const ScriptContext = game:GetService("ScriptContext")
const StudioTestService = game:GetService("StudioTestService")

-- | Modules | --
const Cases = require("@game/ReplicatedStorage/TwillTests/Cases")

-- | Configuration | --
const SUITE = "Twill"
const DELIBERATE = "TWILL_DELIBERATE"
const ARRIVAL_SECONDS = 120
const CLIENT_SECONDS = 180
const SCHEDULER: Cases.Scheduler = {
	Clock = os.clock,
	Wait = task.wait,
	Spawn = task.spawn,
	Cancel = task.cancel,
}

-- | State Management | --
const total: Cases.Report = { Passed = 0, Failures = {} }

-- // FUNCTIONS // --
-- | Private | --
--[[
	Adds a report to the total, each failure with the side it came from.

	@param side string -- Who ran the cases
	@param report Cases.Report -- What came out of them
]]
const function add(side: string, report: Cases.Report)
	total.Passed += report.Passed

	for _, failure in report.Failures do
		table.insert(total.Failures, `{side}: {failure}`)
	end
end

--[[
	Reports whether signals reach their listeners later, and not at once.

	@return boolean -- True when they are deferred
]]
const function isDeferred(): boolean
	const event = Instance.new("BindableEvent")
	local hasFired = false

	event.Event:Connect(function()
		hasFired = true
	end)
	event:Fire()

	return not hasFired
end

--[[
	Loads the specs of a folder. One that does not load counts as a failure.

	@param folder Instance -- The folder holding the specs
	@return { [string]: Cases.Spec } -- The specs by name
]]
const function load(folder: Instance): { [string]: Cases.Spec }
	const specs: { [string]: Cases.Spec } = {}

	if #folder:GetChildren() == 0 then
		table.insert(total.Failures, `Server: {folder.Name} holds no specs`)
	end

	for _, module in folder:GetChildren() do
		const succeeded, spec = pcall(require, module :: any)

		if succeeded then
			specs[`{folder.Name}/{module.Name}`] = spec :: any
		else
			table.insert(total.Failures, `Server: {module.Name} did not load: {tostring(spec)}`)
		end
	end

	return specs
end

--[[
	Waits until a condition holds.

	@param condition () -> boolean -- What to wait for
	@param seconds number -- How long to wait at most
	@return boolean -- False when the time ran out
	@yields
]]
const function await(condition: () -> boolean, seconds: number): boolean
	const deadline = os.clock() + seconds

	while not condition() and os.clock() < deadline do
		task.wait()
	end

	return condition()
end

--[[
	Runs everything the plan asks for and hands the result to whoever opened the session.
	The specs are loaded before a client starts, so that what they serve is there.

	@param plan any -- What the session was opened with
	@yields
]]
const function run(plan: any)
	const engine = load(script.Parent.Engine)
	const session = load(script.Parent.Session)
	const answers: { [Player]: boolean } = {}
	const channel = Instance.new("RemoteEvent")
	channel.Name = "TwillTestChannel"
	channel.OnServerEvent:Connect(function(player: Player, report: any)
		if report == "ready" then
			channel:FireClient(player, { IsReversed = plan.IsReversed })
			return
		end

		answers[player] = true
		add(player.Name, report)
	end)
	channel.Parent = ReplicatedStorage

	const hasArrived = await(function(): boolean
		return #Players:GetPlayers() >= plan.Clients
	end, ARRIVAL_SECONDS)

	if not hasArrived then
		table.insert(total.Failures, `Server: only {#Players:GetPlayers()} of {plan.Clients} clients arrived`)
	end

	print(`signals are {if isDeferred() then "deferred" else "immediate"}`)

	const options: Cases.Options = { IsReversed = plan.IsReversed, Extras = { Clients = plan.Clients } }
	add("Server", Cases.Run(SCHEDULER, engine, options))
	add("Server", Cases.Run(SCHEDULER, session, options))

	const present = Players:GetPlayers()
	await(function(): boolean
		for _, player in present do
			if not answers[player] then
				return false
			end
		end

		return true
	end, CLIENT_SECONDS)

	for _, player in present do
		if not answers[player] then
			table.insert(total.Failures, `{player.Name}: never reported its cases`)
		end
	end

	if plan.Clients > 1 then
		const extras = {
			IsReversed = plan.IsReversed == true,
			Leave = function(player: Player)
				if plan.IsReversed then
					player:Kick()
				else
					channel:FireClient(player, { IsLeaving = true })
				end
			end,
		}
		add("Server", Cases.Run(SCHEDULER, load(script.Parent.Leaving), { Extras = extras }))
	end

	StudioTestService:EndTest(total)
end

-- // INITIALIZATION // --
const plan: any = StudioTestService:GetTestArgs()

if type(plan) == "table" and plan.Suite == SUITE then
	ScriptContext.Error:Connect(function(message: string, _trace: string, source: Instance?)
		if string.find(message, DELIBERATE, 1, true) then
			return
		end

		table.insert(
			total.Failures,
			`Server: a script failed at {if source then source:GetFullName() else "an unknown place"}: {message}`
		)
	end)

	run(plan)
end
