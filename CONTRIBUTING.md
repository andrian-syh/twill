# Contributing

Pull requests from people and from coding agents are welcome. Everyone who takes part follows the [Code of conduct](CODE_OF_CONDUCT.md).

## Before you start

- Report a bug with the [bug report form](https://github.com/andrian-syh/twill/issues/new/choose), and a vulnerability [in private](SECURITY.md).
- Open a proposal before you add or change anything a game can call. The maintainers decide on every public name.
- A small fix needs no issue.

## Set up

You need [Rokit](https://github.com/rojo-rbx/rokit#installation), which installs the other tools in the versions of `rokit.toml`, and [Node.js 24](https://nodejs.org) for one of the checks and for the site.

```bash
git clone https://github.com/andrian-syh/twill.git
cd twill
rokit install
lune run check
lune run test
```

Both commands end without a `FAILED` line on a fresh clone.

## Commands

| Command | What it does | Needs Studio |
| :--- | :--- | :--- |
| `lune run check` | Checks format, lint, types, the Roblox Optimum rules, and the rules of this repository | No |
| `lune run check fix` | Formats the files, then checks | No |
| `lune run test` | Runs the unit specs in both orders. Add a name to run one spec | No |
| `lune run build` | Builds the model, the starter place, and the Wally packages in `build/` | No |
| `lune run session` | Plays the specs with a server and two clients | Yes |
| `lune run docs` | Writes the pages of the site: the guides from `docs`, the start from `README.md`, and the reference from `src` | No |
| `lune run map` | Writes `.agent/api.md`, a short list of the public functions | No |
| `lune run release` | Rehearses a release: checks the version, the changelog, and the proof, then builds | No |
| `lune run publish` | Publishes the two Wally packages in `build/wally`. For maintainers only | No |

[Testing](docs/testing.md) says which level a change needs.

## Where things go

| Folder | Holds |
| :--- | :--- |
| `src/shared` | The half every client can read |
| `src/server` | The half that stays on the server |
| `tests` | The case runner, the specs, and what plays them in Studio |
| `lune` | The commands above |
| `docs` | The guides for games, and how to test |
| `site` | The documentation site, built with [Starlight](https://starlight.astro.build) |
| `packages` | The manifests of the two Wally packages |

## Work with Studio

The files on disk are the source, and Studio shows a copy. Run `rojo serve`, connect the Rojo plugin in an empty place, and edit the files.

If you edited in Studio, save the place as a file, bring the change back with `rojo syncback --input <file>`, and read `git diff` before you commit.

## Write code

- Lay a file out in three sections, `VARIABLES`, `FUNCTIONS`, and `INITIALIZATION`, as the files in `src` do. Leave out an empty one.
- Describe a function in a block above it: what it promises, its parameters, and what it returns. Write no comments inside a function.
- Keep the halves apart. Only `src/server/Link.luau` reaches the shared half, and shared code never names a server container.
- Requiring a module does nothing to the game. A module starts its work when it is configured or first used. Only `Net` and `Replication` connect the two sides as soon as they load.
- Keep logic that needs no engine free of `game` while it loads, so that a unit spec can run it.
- Refuse bad input with a reason. Never drop a part of it and report success.

## Write documentation

Each fact has one home, and the site is made from all of them:

- A block above a function is its entry in the reference, and `@field` lines above a type explain its fields. `lune run check` fails when a public function has no block, or a field no words.
- The comment at the top of a file is the introduction of its module.
- A guide in `docs` covers one task across modules. List it in `README.md`, which also gives the groups of modules.

See the site with `npm install` in `site`, and then:

```bash
lune run docs
npm run dev --prefix site
```

## Send a pull request

1. Branch from `main`.
2. Add a spec that fails without your change.
3. Run `lune run check`, `lune run test`, and the session level that [Testing](docs/testing.md) asks for.
4. Write commits as [Conventional Commits](https://www.conventionalcommits.org/en/v1.0.0/), with a subject of 50 characters or fewer.
5. Describe what changes for a user at the top of [CHANGELOG.md](CHANGELOG.md), and correct the guides in `docs` that show it. Run each example you change.
6. Fill in the pull request form, and say how you tested the change.

### Review

A pull request is merged when `check`, `test and build`, and `site` are green, a maintainer approved it, and every conversation is resolved. It becomes one commit with the title of the pull request, so write the title as a Conventional Commit too. A new push needs a new approval.

## Versions and releases

The maintainers choose each version. It stands in `src/shared/Release.luau`, `src/server/init.luau`, both files in `packages`, and the install steps of `README.md`, and `lune run check` fails when they differ.

A maintainer releases a version in three steps:

1. Give the entry in `CHANGELOG.md` its date, and run `lune run session Full` on the final sources. It writes `tests/proof.json`, and a release with a proof of other sources is refused.
2. Push a tag such as `v1.0.0`. The workflow `release.yml` checks and builds the release, and writes a draft.
3. Approve the run. The workflow then publishes both packages to Wally and the release on GitHub.

A published version is final. Its tag never moves, Wally keeps its packages, and a correction gets a version of its own.
