--[[
	Envelope (internal to Twill.Store) - what is stored under a key: the data, who holds it, and its mail.

	Games have keys in this format, and in the one of ProfileStore, so both stay
	readable and the first is what is written. What cannot be read is told apart from
	what was never written, so that nobody's data is written over.
]]

-- // VARIABLES // --
-- | Modules | --
const Shared: any = require("../Link")
const Session = require("./Session")

const Compress = Shared.Compress
const Delta = Shared["Replication/Delta"]

-- | Configuration | --
const FORMAT = 1

-- | Types | --
export type Letter = {
	Id: number,
	Body: { [string]: any },
	Nonce: string?,
}

export type Mail = {
	Next: number,
	Queue: { Letter },
}

export type Held = {
	Data: any,
	Meta: Session.Meta,
	Mail: Mail,
	Users: { number },
	Marks: { [string]: any },
}

export type Kind = "new" | "known" | "foreign" | "broken"

-- | State Management | --
const Envelope = {}

-- // FUNCTIONS // --
-- | Private | --
--[[
	Returns a value when it is of a type, and something else otherwise.

	@param value any -- The value
	@param kind string -- The type
	@param default any -- What to return otherwise
	@return any -- One of them
]]
const function orElse(value: any, kind: string, default: any): any
	return if type(value) == kind then value else default
end

--[[
	Reads who holds a key, in either format.

	@param value any -- What is stored
	@return Session.Mark? -- Nothing when nobody does
]]
const function readMark(value: any): Session.Mark?
	if type(value) ~= "table" then
		return nil
	end

	const place = if value.Place ~= nil then value.Place else value[1]
	const job = if value.Job ~= nil then value.Job else value[2]
	const id = if value.Id ~= nil then value.Id else value[3]

	if type(place) ~= "number" or type(job) ~= "string" then
		return nil
	end

	return { Place = place, Job = job, Id = orElse(id, "string", "") }
end

--[[
	Reads the mail of a key, in either format. A letter that is damaged is left out.

	@param value any -- What is stored
	@return Mail -- The mail
]]
const function readMail(value: any): Mail
	const stored = orElse(value, "table", {})
	const count = if stored.Next ~= nil then stored.Next else stored[1]
	const mail: Mail = { Next = 0, Queue = {} }

	if type(count) == "number" and count >= 0 and count % 1 == 0 then
		mail.Next = count
	end

	for _, entry in orElse(if stored.Queue ~= nil then stored.Queue else stored[2], "table", {}) do
		if type(entry) ~= "table" then
			continue
		end

		const id = if entry.Id ~= nil then entry.Id else entry[1]
		const body = if entry.Body ~= nil then entry.Body else entry[2]

		if type(id) == "number" and type(body) == "table" then
			table.insert(mail.Queue, { Id = id, Body = body, Nonce = orElse(entry.Nonce, "string", nil) })
			mail.Next = math.max(mail.Next, id)
		end
	end

	return mail
end

--[[
	Reads the users of a key.

	@param value any -- What is stored
	@return { number } -- Their ids
]]
const function readUsers(value: any): { number }
	const users: { number } = {}

	for _, user in orElse(value, "table", {}) do
		if type(user) == "number" then
			table.insert(users, user)
		end
	end

	return users
end

-- | Public | --
--[[
	Makes what a key holds that was never written.

	@param template { [string]: any } -- The data it starts with
	@param now number -- The time
	@return Held -- The envelope
]]
function Envelope.Blank(template: { [string]: any }, now: number): Held
	return {
		Data = Delta.Copy(template),
		Meta = { Created = now, Loads = 0, Updated = 0, Session = nil, Claim = nil },
		Mail = { Next = 0, Queue = {} },
		Users = {},
		Marks = {},
	}
end

--[[
	Reads everything about a key except its data, which stays as it is stored.

	@param raw any -- What is stored
	@return Held? -- The envelope, or nothing
	@return Kind -- Whether it is new, known, or of somebody else
]]
function Envelope.Peek(raw: any): (Held?, Kind)
	if raw == nil then
		return nil, "new"
	elseif type(raw) ~= "table" then
		return nil, "foreign"
	end

	if type(raw.Format) == "number" and raw.Format <= FORMAT then
		const meta = orElse(raw.Meta, "table", {})

		return {
			Data = raw.Data,
			Meta = {
				Created = orElse(meta.Created, "number", 0),
				Loads = orElse(meta.Loads, "number", 0),
				Updated = orElse(meta.Updated, "number", 0),
				Session = readMark(meta.Session),
				Claim = readMark(meta.Claim),
			},
			Mail = readMail(raw.Mail),
			Users = readUsers(raw.Users),
			Marks = orElse(raw.Marks, "table", {}),
		},
			"known"
	end

	if raw.Format == nil and type(raw.Data) == "table" and type(raw.MetaData) == "table" then
		const meta = raw.MetaData

		return {
			Data = raw.Data,
			Meta = {
				Created = orElse(meta.ProfileCreateTime, "number", 0),
				Loads = orElse(meta.SessionLoadCount, "number", 0),
				Updated = orElse(meta.LastUpdate, "number", 0),
				Session = readMark(meta.ActiveSession),
				Claim = readMark(meta.ForceLoadSession),
			},
			Mail = readMail(raw.GlobalUpdates),
			Users = readUsers(raw.UserIds),
			Marks = orElse(raw.RobloxMetaData, "table", {}),
		},
			"known"
	end

	return nil, "foreign"
end

--[[
	Reads everything about a key, its data included.

	@param raw any -- What is stored
	@return Held? -- The envelope, or nothing
	@return Kind -- Also "broken", for data that cannot be opened
]]
function Envelope.Read(raw: any): (Held?, Kind)
	const held, kind = Envelope.Peek(raw)

	if not held then
		return nil, kind
	end

	if type(held.Data) == "string" then
		held.Data = Compress.Decode(held.Data)
	end

	if type(held.Data) ~= "table" then
		return nil, "broken"
	end

	return held, kind
end

--[[
	Makes what is stored out of an envelope. Data that is packed already stays as it is.

	@param held Held -- The envelope
	@param isPacking boolean -- Whether to pack its data
	@return any -- What to store
]]
function Envelope.Write(held: Held, isPacking: boolean): any
	return {
		Format = FORMAT,
		Data = if isPacking and type(held.Data) == "table" then Compress.Encode(held.Data) else held.Data,
		Meta = held.Meta,
		Mail = held.Mail,
		Users = held.Users,
		Marks = held.Marks,
	}
end

-- // INITIALIZATION // --
return table.freeze(Envelope)
