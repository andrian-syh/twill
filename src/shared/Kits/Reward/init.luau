--[[
	Reward (Twill.Kits.Reward on a client) - shows how the rewards of this player stand.

		Reward.Observe("Daily", function(status)
			button.Visible = status ~= nil and status.Claimable
		end, bag)

	The server sends them when Replicate of Data names Reward.Field. A status changes with
	the clock too, so ask again at NextAt.
]]

-- // VARIABLES // --
-- | Services | --
const Workspace = game:GetService("Workspace")

-- | Modules | --
const Bag = require("../Bag")
const Calendar = require("@self/Calendar")
const Fields = require("./Fields")
const Replication = require("../Replication")

-- | Configuration | --
const RULES = Fields.RewardRules
const PATH = `{Fields.Key}.{Fields.Reward}.Tracks`

-- | Types | --
export type Status = Calendar.Status

-- | State Management | --
const Reward = {}

--[[
	The field of player data that holds the streaks.
]]
Reward.Field = Fields.Reward

-- // FUNCTIONS // --
-- | Public | --
--[[
	Tells how a track stands.

	@param track string -- The track
	@return Status? -- What a claim would give, or nothing before the server has told
]]
function Reward.Status(track: string): Status?
	const rules: any = Replication.Get(RULES)
	const rule = if rules then rules.Tracks[track] else nil

	if not rule or Replication.Get(Fields.Key) == nil then
		return nil
	end

	const state: any = Replication.Get(`{PATH}.{track}`)

	return Calendar.Status(rule, state, Workspace:GetServerTimeNow(), rules.ResetHour)
end

--[[
	Runs a callback with how a track stands now, when it is known, and after each claim.

	@param track string -- The track
	@param callback (status: Status?) -> () -- Receives what Status returns
	@param owner Bag? -- Stops it when it closes
	@return Connection -- Stops it as well
]]
function Reward.Observe(track: string, callback: (status: Status?) -> (), owner: Bag.Bag?): Replication.Connection
	assert(type(callback) == "function", "Reward.Observe expects a callback")

	return Replication.Observe(`{PATH}.{track}`, function()
		callback(Reward.Status(track))
	end, owner)
end

--[[
	Returns when the next day begins.

	@return number? -- The time, to compare with Workspace:GetServerTimeNow(), or nothing before the server has told
]]
function Reward.NextReset(): number?
	const rules: any = Replication.Get(RULES)

	return if rules
		then Calendar.Start(Calendar.Today(Workspace:GetServerTimeNow(), rules.ResetHour) + 1, rules.ResetHour)
		else nil
end

-- // INITIALIZATION // --
return table.freeze(Reward)
