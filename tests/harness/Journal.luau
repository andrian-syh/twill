--[[
	Journal - the services that the specs boot, and a record of what happens to them.

	Lifecycle boots once for each server, so every spec that needs it asks here, and
	reads the same record.
]]

-- // VARIABLES // --
-- | Services | --
const ServerScriptService = game:GetService("ServerScriptService")

-- | Modules | --
const Twill = require("@game/ServerScriptService/Twill")

-- | State Management | --
const Journal = {
	Events = {} :: { string },
	Bags = {} :: { [Player]: any },
	Data = {} :: { [Player]: any },
	Waiting = {} :: { [Player]: () -> () },
	Kept = nil :: Player?,
	IsHeld = false,
}

local hasBooted = false

-- // FUNCTIONS // --
-- | Public | --
--[[
	Adds an event to the record.

	@param event string -- What happened
]]
function Journal.Note(event: string)
	table.insert(Journal.Events, event)
end

--[[
	Returns the events about someone or something, in order.

	@param pattern string -- Plain text that the events hold
	@return string -- The events, joined by commas
]]
function Journal.About(pattern: string): string
	const found: { string } = {}

	for _, event in Journal.Events do
		if string.find(event, pattern, 1, true) then
			table.insert(found, event)
		end
	end

	return table.concat(found, ", ")
end

--[[
	Makes a service that writes down every hook.

	@param name string -- Its name
	@param priority number -- Its place in the boot
	@return any -- The service
]]
function Journal.Service(name: string, priority: number): any
	return {
		Priority = priority,
		Init = function()
			Journal.Note(`{name}.Init`)
		end,
		Start = function()
			Journal.Note(`{name}.Start`)
		end,
		OnPlayerReady = function(player: Player, data: any, bag: any)
			Journal.Bags[player] = bag
			Journal.Data[player] = data
			Journal.Note(`{name}.Ready {player.Name}`)
		end,
		OnPlayerRemoving = function(player: Player)
			Journal.Note(
				`{name}.Removing {player.Name} with a bag that is {if Journal.Bags[player]
						and Journal.Bags[player]:IsDestroyed()
					then "closed"
					else "open"}`
			)
		end,
	}
end

--[[
	Boots the services, unless they run already. The gate keeps one player back, when
	the session asked for it.

	@param kept Player? -- Who the gate keeps
]]
function Journal.Boot(kept: Player?)
	if hasBooted then
		return
	end

	hasBooted = true
	Journal.Kept = kept
	Twill.Lifecycle.SetPlayerGate(function(player: Player, release: (data: any) -> ())
		if player == kept then
			Journal.Waiting[player] = function()
				release({ From = "gate" })
			end
			return
		end

		release({ From = "gate" })
		release({ From = "again" })
		error("deliberate, after the player was let in")
	end)
	Twill.Lifecycle.Start(ServerScriptService.TwillTests.Services)
end

-- // INITIALIZATION // --
return Journal
