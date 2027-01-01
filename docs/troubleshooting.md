# Troubleshooting

Twill writes to the output with the name of the module in front, such as `[Twill.Data]`. Find the message below. `Log.SetLevel("Debug")` shows more, such as the place of an error inside a transaction.

## Nothing starts

### The shared half is … but the server half is …

The two modules come from different releases. Install both again from one release.

### … was called before Configure

A module is used before it is set up. Call `Configure` in `Init`, and use the module from `Start` on.

### … was called already

Two scripts configure the same module. Keep one `Configure` for each.

### … is still in Init, and every service waits for it

The `Init` of this service waits for something. Move that work to `Start`.

### … is a folder; pass it to Start as well

`Lifecycle.Start` boots only what is directly inside a folder. Give it a list of folders, such as `Lifecycle.Start({ Services, Services.Combat })`.

### The player gate was set after players came in

Call `SetPlayerGate` before `Lifecycle.Start`, or in an `Init`. Later it does not hold the players who are here already.

## Data is not saved

### Storage cannot be reached from this Studio

The place is not published, or Studio may not use DataStores. Publish it, and turn on [Studio access to API services](https://create.roblox.com/docs/cloud-services/data-stores#enable-studio-access). Until then everything is kept in memory and forgotten when the test stops.

### … was not saved, and stays as it was stored before

`Validate` refused the data, or it holds something that a DataStore does not take. The reason follows the message. `Serialize.Encode` makes Roblox values fit.

### The data of … could not be loaded, so they are turned away

Storage did not answer, a migration failed, or another server still holds the data. The message before this one says which. The save itself was not touched.

### … was opened on another server

The player joined another server, which took their data over. The first server normally saves before it lets go, and needs no help.

### Nothing handles the product …

A receipt came for a product without a handler. Call `Monetization.HandleProduct` in `Init`. Roblox delivers the receipt again.

## A remote does nothing

### … is declared here and not on the server

Only the client requires the module that declares the remote. Require it on the server too, before players join.

### A call of … could not be written

An argument does not fit its type. Compare the call with `Net.Declare`.

### … argument 1: value is not one of the allowed values

The `Schema` of the remote refused what a client sent. That is right when a cheater sent it. Otherwise correct the client or the rule.

### The outcome is Refused

A check failed, or the handler raised an error. The output of the server says which. `twill net` in the [console](live-game.md#bring-up-a-console) counts the refused calls by reason.

## Something is missing on the client

### Replication.Get returns nil

The state has not arrived yet, or `Replicate` of `Data` does not name the field. Use `Observe`, or wait with `WaitFor`.

### … needs AllowServer to move on the server

A tween moves an instance on the server. Play it on the client instead.

### The leaderboard stays empty

A board writes once a minute, so the first entries take that long. It stays empty in a place without access to storage.

### F2 opens no console

The client has to call `Admin.StartAsync`, and the server `Admin.Configure`. A player below `MinimumRank` can open the console, and every command is refused.
