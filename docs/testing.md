# Testing

A green run has to mean something. Each layer below proves what the one before it cannot.

## Layers

| Layer | Folder | Runs in | Proves |
| :--- | :--- | :--- | :--- |
| Static | | `lune run check` | Format, lint, types, and the borders between the halves |
| Unit | `tests/unit` | `lune run test` | Logic that needs no engine |
| Engine | `tests/engine` | `lune run session` | Code that needs the engine and no player |
| Session | `tests/session` | `lune run session` | What crosses the network, on a server and on each client |
| Leaving | `tests/leaving` | `lune run session Standard` | What happens when a client leaves. It runs last, because that client does not come back |

Continuous integration runs the first two. Studio needs a login and a window, so a contributor runs the others.

## Levels of a session

| Level | Plays | Use it for |
| :--- | :--- | :--- |
| `Standard` | A server and two clients | Every change to `src` |
| `Full` | `Standard`, then three clients on a poor network and with deferred signals, with every case in the opposite order | A release, and a change to saved data, purchases, permissions, or trades |
| `Solo` | One client, in one window | A computer without the memory for more. It proves nothing about other players |

```bash
lune run session
lune run session Full
lune run session Solo
```

The command builds a test place and opens it in a Studio of its own, so the place you have open stays as it is. Leave the new windows alone until they close. `Solo` opens one window. `Standard` opens four at once, and `Full` five. A session opens its windows only when those of the one before are closed. Close the Studio you work in first. The windows need the most while they load, and a computer with 16 GB of memory then moves some of it to the disk, so open nothing else meanwhile.

Only `Full` plays a third client, so run it when a change concerns a player who only watches, such as an outsider to a trade.

A session sets the simulated delay and packet loss of Studio, and leaves both at 0. After a session that was stopped halfway, run `lune run session Solo` to put them back.

A `Full` run without a failure writes `tests/proof.json` with a hash of `src` and `tests`. A release needs a proof whose hash matches.

Set `TWILL_STUDIO` to the path of the executable when the command does not find Studio.

## Write a spec

A spec returns its cases, each named after the promise it checks:

```luau
return {
	["another release is refused with both versions"] = function(test: Cases.Test)
		const problem = Release.Mismatch("0.0.1") or ""

		test.True(string.find(problem, "0.0.1", 1, true), "the message names the server version")
	end,
}
```

| Check | Passes when |
| :--- | :--- |
| `test.True(value, promise)` | The value is neither `nil` nor `false` |
| `test.Equal(actual, expected, promise)` | Both hold the same, also inside tables |
| `test.Raises(callback, fragment)` | The callback raises an error that contains the fragment |
| `test.Eventually(condition, promise, seconds?)` | The condition holds within the time, 5 seconds when left out. It asks at least 20 times, because a frame can take seconds on a full computer |
| `test.Finally(cleanup)` | Not a check. Runs when the case ends, also after a failure |

A server spec also reads `test.Clients`, the number of clients the session asked for. A spec in `tests/leaving` has `test.Leave(player)`, which makes that client leave. It kicks them in the second session, because the server hears of a client that leaves over the poor network only much later.

`Lifecycle` boots once for each server, so a spec that needs it calls `Boot` of `tests/harness/Journal.luau`. The services it boots are in `tests/services`.

A test place has no DataStores, so `Data` and `Store` keep everything in memory. `src/server/Store/Mock.luau` holds it, and a spec plants the faults of storage there: `Mock.Fail` lets the next calls fail, before or after they wrote, `Mock.Rerun` runs a write twice, and `Mock.Steady` ends both. `Data` is configured once for each server, in `tests/session/server/Data.luau`.

Calls to other services of Roblox go through `src/server/Platform.luau`. A spec replaces the function it needs, and puts the old one back with `test.Finally`.

A case about two players begins with a look at `test.Clients`, and does less when there is one. `Solo` then says nothing about it.

## Rules for a case

- Write it from what the module promises, and not from what the code does today.
- Watch it fail first. Break the code it covers, run it, and put the code back.
- Let it pass in any order, and with any number of clients from two up.
- Cover the refusals: too little, too much, unknown, the wrong type, twice, and too fast.
- Fix a case that fails at random. Running it again hides the cause.

A case fails when it checks nothing, when it takes longer than 30 seconds, and when any of its checks failed, also inside a callback that swallowed the error. An error that nobody caught fails the whole run. A spec that needs one puts `TWILL_DELIBERATE` into the message.
