-- // VARIABLES // --
-- | Services | --
const HttpService = game:GetService("HttpService")
const StudioTestService = game:GetService("StudioTestService")

-- | Configuration | --
const SESSION = "__SESSION__"
const SETTLE_SECONDS = 10

-- // FUNCTIONS // --
-- | Private | --
--[[
	Sets the network conditions of this Studio. Studio saves them, also when it is
	stopped halfway, so every session sets them at both ends.

	@param delay number -- Milliseconds added each way
	@param loss number -- Percent of packets lost each way; Studio allows 0.5 at most
]]
const function useNetwork(delay: number, loss: number)
	const network: any = settings():GetService("NetworkSettings")

	for _, direction in { "Inbound", "Outbound" } do
		network[`{direction}NetworkMinDelayMs`] = delay
		network[`{direction}NetworkLossPercent`] = loss
	end
end

-- // INITIALIZATION // --
const session = HttpService:JSONDecode(SESSION)
task.wait(SETTLE_SECONDS)

useNetwork(session.Delay or 0, session.Loss or 0)
const succeeded, report = pcall(function()
	const plan = { Suite = "Twill", Clients = session.Clients, IsReversed = session.IsReversed == true }

	if session.Clients == 1 then
		return StudioTestService:ExecutePlayModeAsync(plan)
	end

	return StudioTestService:ExecuteMultiplayerTestAsync(session.Clients, plan)
end)
useNetwork(0, 0)

const isReport = succeeded and type(report) == "table"
const fault = if succeeded then "it ended before the tests did" else tostring(report)
const result = if isReport then report else { Passed = 0, Failures = { fault } }

print(`TWILL_RESULT {HttpService:JSONEncode(result)}`)
