-- // VARIABLES // --
-- | Services | --
const ReplicatedStorage = game:GetService("ReplicatedStorage")
const ScriptContext = game:GetService("ScriptContext")
const StudioTestService = game:GetService("StudioTestService")

-- | Modules | --
const Cases = require("@game/ReplicatedStorage/TwillTests/Cases")

-- | Configuration | --
const CHANNEL = "TwillTestChannel"
const PATIENCE = 60
const SCHEDULER: Cases.Scheduler = {
	Clock = os.clock,
	Wait = task.wait,
	Spawn = task.spawn,
	Cancel = task.cancel,
}

-- // FUNCTIONS // --
-- | Private | --
--[[
	Runs the client specs and sends the server what came out of them.

	@param channel RemoteEvent -- Where the plan arrives and the report goes
	@param plan any -- The order to run them in
	@yields
]]
const function run(channel: RemoteEvent, plan: any)
	const specs: { [string]: Cases.Spec } = {}
	const faults: { string } = {}

	const connection = ScriptContext.Error:Connect(function(message: string)
		table.insert(faults, `a script failed: {message}`)
	end)

	for _, module in ReplicatedStorage.TwillTests.Client:GetChildren() do
		const succeeded, spec = pcall(require, module :: any)

		if succeeded then
			specs[module.Name] = spec :: any
		else
			table.insert(faults, `{module.Name} did not load: {tostring(spec)}`)
		end
	end

	if next(specs) == nil then
		table.insert(faults, "no spec loaded")
	end

	const report = Cases.Run(SCHEDULER, specs, { IsReversed = plan.IsReversed })
	table.move(faults, 1, #faults, #report.Failures + 1, report.Failures)
	connection:Disconnect()

	channel:FireServer(report)
end

-- // INITIALIZATION // --
const channel = ReplicatedStorage:WaitForChild(CHANNEL, PATIENCE) :: RemoteEvent?

if channel then
	channel.OnClientEvent:Connect(function(plan: any)
		if plan.IsLeaving then
			StudioTestService:LeaveTest()
		else
			run(channel, plan)
		end
	end)
	channel:FireServer("ready")
end
