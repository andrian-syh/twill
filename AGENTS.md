# Instructions for coding agents

This file is for coding agents that work on Twill. Read [CONTRIBUTING.md](CONTRIBUTING.md) for the rules of the code, and [docs/testing.md](docs/testing.md) before you write a spec.

## Find the right file

1. Run `lune run map`, and read `.agent/api.md`. It lists every public function on one line.
2. Open only the file you need.

`build/`, `.cache/`, `.agent/`, and `site/src/content/docs/` are made by commands. Never edit or commit them. `Packages` in both halves holds the code of others, listed in [THIRD-PARTY-NOTICES.md](THIRD-PARTY-NOTICES.md). Never edit it without writing the change down there.

## Commands

```bash
lune run check fix
lune run test
lune run test Release
lune run build
lune run docs
```

Finish every change with `lune run check` and `lune run test`. Both end with exit code 1 when something failed.

## Boundaries

- A maintainer approves every change to what a game can call, and every version. Ask for that before writing the code.
- Commit, push, tag, and publish only when the request names it.
- Never put place ids, keys, or code of a private game into this repository.
- `lune run session` opens four Studio windows, and `lune run session Full` five, which take 8 GB of memory or more together while they load. Check the free memory first, and never start it while another playtest runs on the same computer. `lune run session Solo` opens one window.
- Never write `tests/proof.json` by hand.

## Comment blocks

The reference on the site is made from them. A tag stays on one line, and other tags stop `lune run docs`.

```luau
--[[
	What the function promises.

	@param name string -- What it is for
	@return boolean -- What the answer means
	@error Bad name -- Raised for a name that is not valid
	@yields
]]
```

A type has `@field Name -- What it means`, with the value it has when left out. The second line of a file says where it is, such as `(Twill.Store)`, or `(internal to Twill.Store)` when no game may use it.

## Known pitfalls

- `src/server/Link.luau` is replaced in the Wally package, because Wally puts the shared half elsewhere. An `@game` path in another file works in Studio and fails there.
- Lune has no `game` and no `Random`. A module that touches them while it loads cannot have a unit spec, so pass the side, the clock, or the service in.
- Types that a module exports do not pass through the link files of Wally. Types of values do.
- In Git Bash on Windows, an argument that starts with `/` turns into a Windows path.
- Lune does not read `if const` and `while const` yet, although Roblox does. Every tool of `rokit.toml` has to read what goes into `src`.
- `lune run test` hangs when a pipe closes early, as `grep -m1` does. Write the output to a file first.
- `src/shared/Compress` writes and reads the bytes of saved data. Its tags and layouts never change.
- `src/server/Store/Envelope.luau` holds the format of a saved key, and `Session.luau` beside it decides who may write one. Saves of games depend on both, so a change has to read everything that was written before.
- Server code calls services such as `MarketplaceService` through `src/server/Platform.luau`, so that a spec can answer in their place.
- `UpdateAsync` can run its function more than once for one write. Whatever a transform changes outside itself has to survive that.
