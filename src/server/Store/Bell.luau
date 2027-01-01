--[[
	Bell (internal to Twill.Store) - lets a server ask the one that holds a key for it.

	Games of other versions listen to the same topics, so the topic and the two words
	never change. Nothing depends on a ring that is lost: whoever waits for a key looks
	again by itself.
]]

-- // VARIABLES // --
-- | Services | --
const MessagingService = game:GetService("MessagingService")

-- | Modules | --
const Shared: any = require("../Link")

const Log = Shared.Log

-- | Configuration | --
const TOPIC = "TwillStore"

-- | Types | --
export type Word = "release" | "mail"

-- | State Management | --
const Bell = {}

const logger = Log.new("Twill.Store")

-- // FUNCTIONS // --
-- | Public | --
--[[
	Asks the holder of a key for something.

	@param id string -- The session that holds it
	@param word Word -- To give the key up, or to look at its mail
]]
function Bell.Ring(id: string, word: Word)
	if id == "" then
		return
	end

	task.spawn(function()
		const succeeded, problem = pcall(MessagingService.PublishAsync, MessagingService, `{TOPIC}{id}`, word)

		if not succeeded then
			logger:Warn(`the server that holds a key could not be asked: {tostring(problem)}`)
		end
	end)
end

--[[
	Listens to what is asked of a session.

	@param id string -- The session
	@param callback (word: any) -> () -- Receives the word
	@return () -> () -- Ends it, also while it is not listening yet
]]
function Bell.Listen(id: string, callback: (word: any) -> ()): () -> ()
	local connection: any = nil
	local isOver = false

	task.spawn(function()
		const succeeded, result: any = pcall(
			MessagingService.SubscribeAsync,
			MessagingService,
			`{TOPIC}{id}`,
			function(message: any)
				callback(message.Data)
			end
		)

		if not succeeded then
			logger:Warn(`a key cannot be asked for by other servers: {tostring(result)}`)
		elseif isOver then
			result:Disconnect()
		else
			connection = result
		end
	end)

	return function()
		isOver = true

		if connection then
			connection:Disconnect()
			connection = nil
		end
	end
end

-- // INITIALIZATION // --
return table.freeze(Bell)
