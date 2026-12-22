<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="docs/logo/creel-mark-dark.svg">
    <img src="docs/logo/creel-mark.svg" alt="" width="96">
  </picture>
</p>

<h1 align="center">Creel</h1>

<p align="center"><b>A deterministic game engine in Lobster, and one command to make, check, play and ship a game on it.</b></p>

<p align="center">
  <a href="#get-started">Get started</a> ·
  <a href="docs/cli.md">The creel command</a> ·
  <a href="docs/architecture.md">Architecture</a> ·
  <a href="docs/settings.md">Settings</a>
</p>

A deterministic, lockstep game engine, written in [Lobster](https://github.com/aardappel/lobster), with a strategy addon
among its addons. It was built for Age of Anything and split out of it so other games can stand on it: Smyana, a
survival game, runs on it too. Core holds what any engine has plus what keeps the sim deterministic; addons hold
off-the-shelf systems a game can take or leave; the rest is each game's ([docs/architecture.md](docs/architecture.md)).

It's early. The engine runs a full game today, but it has only ever had one game on it, so expect rough edges and
changes without notice.

## Get started

```
npm install -g github:Casaide/creel     # or, in a clone you work on: npm install && npm link
creel new my-game && cd my-game
creel check
```

That's all. npm can't install Lobster (it's C++), so the first command that needs it builds Creel's own and keeps it at
the version Creel needs: nothing to manage. `creel doctor` says what's found where, and `creel doctor --fix` sorts out
anything missing.

<p align="center"><img src="docs/cli/start.svg" alt="creel new, then creel check: a new game compiles and passes its first test" width="100%"></p>

## The creel command

One command over a game, in Creel's colours, that always says what to do next. Every command is in
**[docs/cli.md](docs/cli.md)** in full: arguments, flags, what it writes, and its exit codes.

| | Command | What it does |
|---|---|---|
| **Start** | [`creel new`](docs/cli.md#creel-new) | A game on core alone that compiles and passes its first test (`--template rts`: with the strategy addon) |
| **Every day** | [`creel check`](docs/cli.md#creel-check) | Compile the game's programs, then run its tests |
| | [`creel test`](docs/cli.md#creel-test) | The game's test suites |
| | [`creel lint`](docs/cli.md#creel-lint) | Lobster's style guide (`lobsterfmt`) and no compiler warnings; `--fix` writes the layout |
| | [`creel run`](docs/cli.md#creel-run) | The game; a crash leaves its stack trace in `.creel/` |
| | [`creel lobster`](docs/cli.md#creel-lobster) | Any other program of the game's, with Creel on the import path |
| **Agents** | [`creel mcp`](docs/cli.md#creel-mcp) | The game's MCP over stdio: an agent plays it headless |
| | [`creel call`](docs/cli.md#creel-call) | The MCP's tools from the command line, on one sim |
| | [`creel replay`](docs/cli.md#creel-replay) | Drive the headless sim from a script (`--html`: a page that plays it back) |
| **Setup** | [`creel doctor`](docs/cli.md#creel-doctor) | What's found where, in plain words; `--fix` sets it up |
| | [`creel update`](docs/cli.md#creel-update) | The newest Creel |
| | [`creel vendor`](docs/cli.md#creel-vendor) | Keep Creel at a branch, tag or commit inside the game |
| **Addons and packs** | [`creel addons`](docs/cli.md#creel-addons), [`creel add`](docs/cli.md#creel-add) | The off-the-shelf systems, and taking one |
| | [`creel pack`](docs/cli.md#creel-pack) | A mod as a zip, checked, hashed and optionally signed |
| | [`creel keygen`](docs/cli.md#creel-keygen), [`creel verify`](docs/cli.md#creel-verify) | A signing key, and checking a signed pack |
| **Shipping** | [`creel build`](docs/cli.md#creel-build) | The game as a pak and a launcher, for this OS, Windows, Android or the browser |

`creel --help` lists them and `creel <command> --help` explains one. A mistyped command gets a "did you mean", and
`--json` on check, test, lint, doctor and addons is for agents and CI.

<table>
<tr><td width="50%"><img src="docs/cli/setup.svg" alt="creel doctor on a new machine, then creel doctor --fix building Lobster"><br><b>Setup</b>: doctor, then <code>--fix</code></td>
<td width="50%"><img src="docs/cli/lint.svg" alt="creel lint finding an unformatted file and a warning, then --fix"><br><b>Lint</b>: the style guide and no warnings</td></tr>
<tr><td><img src="docs/cli/help.svg" alt="creel --help, a mistyped command, and a command's help"><br><b>Help</b>: every error says what's next</td>
<td><img src="docs/cli/packs.svg" alt="creel addons, creel add, creel pack, keygen and verify"><br><b>Addons and packs</b></td></tr>
<tr><td><img src="docs/cli/build.svg" alt="creel build, and the launcher running the game"><br><b>Shipping</b>: a pak and a launcher</td>
<td></td></tr>
</table>

## What's in it

- **The sim** (`src/lib`): integers only, a fixed 20 Hz tick, driven only by commands, so it plays the same on every
  machine. Movement and flow fields, formations, fog, combat, economy, tech, sieges, walls, garrisons, trade, animals.
- **Bots** (`src/lib`): a reference AI that plays through the same commands a player does.
- **Packs** (`src/gen`): a game and its mods are folders of data in one format, merged in load order. Match setup from
  a plain table of unit types.
- **Voxel art** (`src/view`): units, buildings and props built from data or from `.vox` files, baked to sprites in
  8 facings.
- **Drawing** (`src/view`, `src/game`): the world (units, buildings, walls and gates, ruins, props), the ground, fog,
  effects, a sprite batcher, a widget layer, and the atmosphere pass (colour grade, haze, vignette, bloom, glow from
  fires, with moods per map).
- **Playing** (`src/game`): the camera, selection and orders, control groups, placing buildings and walls, the
  minimap.
- **Network** (`src/net`): lockstep over TCP, and finding games on the local network.
- **Sound** (`src/game/audio.lobster`, and the `audio-synth` addon in `addons/audio-synth`): the in-game player, and an offline synth.

## Docs

- [`docs/cli.md`](docs/cli.md): the `creel` command, every command in full.
- [`docs/settings.md`](docs/settings.md): the settings a game can change (the camera's angle, the ground, cliffs), kept
  up to date as they are added.
- [`docs/atmosphere.md`](docs/atmosphere.md): the atmosphere pass in full: every mood knob and its range, mood blending,
  glows, and the shade buffer's shaders, channels and draw order.
- [`docs/architecture.md`](docs/architecture.md): core, addons and games, and where each part of the code is going.
- [`docs/roadmap.md`](docs/roadmap.md): what is still to move into the engine.

## How a game stands on it

Every Lobster run the `creel` command and the MCP make puts Creel's `src` and the game's addons on Lobster's import
path, so `import lib.world`, `import audio.synth` and the rest find them with no `import from` in the game's sources.
The game brings its data, its main program, and the functions Creel calls into: the sim's hooks. `examples/bare` is a
game on core alone (an empty world, bodies, a window on them, its MCP); `examples/plain` is one with the strategy addon,
its hooks (`src/hooks/active.lobster`) and the view's (`hooks/view.lobster`).

A game uses the installed Creel unless it chooses otherwise: `creel vendor <ref>` keeps Creel at a branch, tag or commit
inside the game as plain files, and the installed `creel` then hands that game's commands to it, so the command, the MCP
and the modules always match ([docs/cli.md](docs/cli.md#creel-vendor)).

Creel is built on [this Lobster fork](https://github.com/Drache93/lobster): upstream Lobster plus a few changes being
offered upstream, merged with upstream daily. `LOBSTER_VERSION` names the commit Creel is tested with, and the one it
builds for you.

```
./check.sh    # in a clone: Creel's modules compile with nothing from a game but the example's hooks, and its tests pass
```

## Coming soon

- Writing a `.vox` back out (the MCP's `creel_vox` and its models page show them, with notes on a voxel).
- Lobster builds for each OS fetched for you instead of named in `"lobster_for"`, and a signed release APK.
- Pad and touch play as engine modules. The camera, world drawing, selection, orders, minimap, the kit a HUD is drawn
  with and the steps of a match's frame are here, and `examples/plain/src/loop.lobster` is a plain frame loop to start
  from. A game's own loop, menus and panels (top bar, command panel, tech tree) stay in the game.
- A small test pack, so the engine's tests run here without a game.
- Docs: a tutorial, and a reference for the data files and hooks.

`docs/roadmap.md` has the longer list, including what's left of the lighting and atmosphere work.

## Licence

Apache 2.0. See `LICENSE` and `NOTICE`.

The code was written by Claude (Anthropic's AI), directed by Dominic.
