--[[
	Leaderstats (Twill.Leaderstats) - fills the player list of Roblox from replicated state.

		Leaderstats.Bind({
			{ Name = "Coins", Key = "Data", Path = "Stats.Coins" },
			{ Name = "Wave", Key = "Wave" },
		})

	- Shows a replicated key, or one field of it, and follows it.
	- Shows a big number shortened, because the list cannot hold one.
	- Takes a stat away when its value goes away.

	The list sorts numbers only, so text and big numbers are not sorted.
]]

-- // VARIABLES // --
-- | Services | --
const Players = game:GetService("Players")

-- | Modules | --
const Replication = require("./Replication")
const Shared: any = require("./Link")

const BigNumber = Shared.BigNumber
const Schema = Shared.Schema
const Watch = Shared.Watch

-- | Configuration | --
const FOLDER = "leaderstats"
const LARGEST_WHOLE = 2 ^ 63
const FIELDS: { [any]: boolean } = table.freeze({ Name = true, Key = true, Path = true, Places = true }) :: any
const RULE = {
	"array",
	{
		"object",
		{
			Name = { "string", 1 },
			Key = { "string", 1 },
			Path = { "optional", { "string", 1 } },
			Places = { "optional", { "integer", 0 } },
		},
	},
}

-- | Types | --
--[[
	One column of the list.

	@field Name -- Its heading
	@field Key -- The replicated key it shows
	@field Path -- The field in that key; the whole value when left out
	@field Places -- How many decimal places a big number keeps
]]
export type Entry = {
	Name: string,
	Key: string,
	Path: string?,
	Places: number?,
}

-- | State Management | --
const Leaderstats = {}

const entries: { Entry } = {}
const followed: { [string]: boolean } = {}

local isWatching = false

-- // FUNCTIONS // --
-- | Private | --
--[[
	Decides what holds a value in the list.

	@param value any -- The value
	@param places number? -- How many decimals a shortened number keeps
	@return string? -- The class that holds it, or nothing when the list cannot show it
	@return any -- What to put into it
]]
const function holderOf(value: any, places: number?): (string?, any)
	if BigNumber.Is(value) then
		return "StringValue", BigNumber.Format(value, places)
	elseif type(value) == "number" then
		return if value % 1 == 0 and math.abs(value) < LARGEST_WHOLE then "IntValue" else "NumberValue", value
	elseif type(value) == "string" then
		return "StringValue", value
	elseif type(value) == "boolean" then
		return "BoolValue", value
	end

	return nil, nil
end

--[[
	Shows one stat of a player as it is now.

	@param player Player -- The player
	@param entry Entry -- The stat
]]
const function show(player: Player, entry: Entry)
	if player.Parent ~= Players then
		return
	end

	const value = Replication.GetFor(player, if entry.Path then `{entry.Key}.{entry.Path}` else entry.Key)
	const class, shown = holderOf(value, entry.Places)
	local folder: any = player:FindFirstChild(FOLDER)
	local held: any = if folder then folder:FindFirstChild(entry.Name) else nil

	if held and not (class and held:IsA(class)) and not (class == "IntValue" and held:IsA("NumberValue")) then
		held:Destroy()
		held = nil
	end

	if not class then
		return
	end

	if not folder then
		folder = Instance.new("Folder")
		folder.Name = FOLDER
		folder.Parent = player
	end

	if not held then
		held = Instance.new(class :: any)
		held.Name = entry.Name
		held.Value = shown
		held.Parent = folder
	end

	held.Value = shown
end

--[[
	Shows the stats of a player.

	@param player Player -- The player
	@param key string? -- Only those of this key
]]
const function showAll(player: Player, key: string?)
	for _, entry in entries do
		if key == nil or entry.Key == key then
			show(player, entry)
		end
	end
end

--[[
	Follows a key, once for all stats that read it.

	@param key string -- The key
]]
const function follow(key: string)
	if followed[key] then
		return
	end

	followed[key] = true
	Replication.OnChanged(key):Connect(function(_, owner: Player?)
		for _, player in if owner then { owner } else Players:GetPlayers() do
			showAll(player, key)
		end
	end)
end

-- | Public | --
--[[
	Adds stats to the list, for everybody who is here and who comes.

	@param newEntries { Entry } -- The stats: a name, the key they read, and the field in it
	@error Bad entries -- Raised for a list that cannot be used, and a name that is taken. None of it is added then
]]
function Leaderstats.Bind(newEntries: { Entry })
	const isValid, problem = Schema.Check(newEntries, RULE)
	assert(isValid, `Leaderstats.Bind expects a list of stats: {problem}`)
	const names: { [string]: boolean } = {}

	for _, entry in entries do
		names[entry.Name] = true
	end

	for _, entry in newEntries do
		for field in entry :: any do
			assert(FIELDS[field], `a stat has no field '{tostring(field)}'`)
		end

		assert(not names[entry.Name], `the stat '{entry.Name}' is bound already`)
		assert(
			not string.find(entry.Key, ".", 1, true),
			`the key of '{entry.Name}' has a dot; its field goes into Path`
		)
		assert(
			not entry.Path or not string.find(`.{entry.Path}.`, "..", 1, true),
			`the path of '{entry.Name}' has an empty step`
		)
		names[entry.Name] = true
	end

	for _, entry in newEntries do
		table.insert(entries, table.clone(entry))
		follow(entry.Key)
	end

	if not isWatching then
		isWatching = true
		Watch.Players(function(player: Player)
			showAll(player)
		end)
	else
		for _, player in Players:GetPlayers() do
			showAll(player)
		end
	end
end

--[[
	Shows every stat of a player as it is now. They follow their keys without it.

	@param player Player -- The player
	@error Bad player -- Raised when it is no player
]]
function Leaderstats.Refresh(player: Player)
	assert(typeof(player) == "Instance" and player:IsA("Player"), "Leaderstats.Refresh expects a player")
	showAll(player)
end

-- // INITIALIZATION // --
return table.freeze(Leaderstats)
