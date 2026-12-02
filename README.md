<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="docs/logo/creel-mark-dark.svg">
    <img src="docs/logo/creel-mark.svg" alt="" width="96">
  </picture>
</p>

<h1 align="center">Creel</h1>

A deterministic, lockstep game engine, written in [Lobster](https://github.com/aardappel/lobster), with an RTS kit
among its addons. It was built for Age of Anything and split out of it so other games can stand on it: Smyana, a
survival game, runs on it too. Core holds what any engine has plus what keeps the sim deterministic; addons hold
off-the-shelf systems a game can take or leave; the rest is each game's ([docs/architecture.md](docs/architecture.md)).

It's early. The engine runs a full game today, but it has only ever had one game on it, so expect rough edges and
changes without notice.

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
- **Sound** (`src/game/audio.lobster`, and the `synth` addon in `addons/synth`): the in-game player, and an offline synth.

## Docs

- [`docs/settings.md`](docs/settings.md): the settings a game can change (the camera's angle, the ground, cliffs), kept
  up to date as they are added.
- [`docs/atmosphere.md`](docs/atmosphere.md): the atmosphere pass in full: every mood knob and its range, mood blending,
  glows, and the shade buffer's shaders, channels and draw order.
- [`docs/architecture.md`](docs/architecture.md): core, addons and games, and where each part of the code is going.
- [`docs/roadmap.md`](docs/roadmap.md): what is still to move into the engine.

## Using it

A game keeps Creel beside its own code, usually as a git submodule, and starts each program with:

```
import from "../creel/src"
```

That adds Creel's folder to Lobster's search path, so `import lib.world` and the rest find it. The game brings its
data, its main program, and the functions Creel calls into: the sim's hooks. `examples/bare` is a game on core alone
(an empty world, bodies, a window on them, its MCP); `examples/plain` is one with the RTS kit, its hooks
(`src/hooks/active.lobster`) and the view's (`hooks/view.lobster`). The examples' versions do nothing.

Creel needs the `master` branch of [this Lobster fork](https://github.com/Drache93/lobster), which is upstream Lobster
plus a few changes that are being offered upstream. `LOBSTER_VERSION` has the commit it was last tested with.

```
./check.sh    # Creel's modules compile with nothing from a game but the example's hooks
```

### The creel command

`bin/creel.js` (plain Node 18 or newer; `npm link` here puts `creel` on the PATH) is one command over a game:

```
creel new my-game         # a game on core alone that compiles and passes its first test: creel.json, the MCP wired
                          # up, hooks, a window on its bodies (--template rts: with the RTS kit, fog and the iso look)
creel check               # compile the game's programs, then run its tests
creel test [suite]        # the game's test suites (creel.json "tests")
creel run                 # the game (creel.json "main"); a crash leaves .creel/crash-<time>.log with its stack trace
creel mcp                 # the game's MCP over stdio (.mcp.json starts this)
creel replay run.json     # drive the headless sim from a script (--html page.html: the run as a page that plays it)
creel call start '{"args":{}}' step '{"ticks":600}' bodies   # the MCP's tools from the command line, on one sim
creel update              # Creel's newest main, for a game that follows it instead of pinning a commit
creel addons, creel add <addon>   # the off-the-shelf systems (addons/), and taking one
creel pack mods/my-mod    # a mod as a zip, its pack.json checked, with a content hash
creel keygen; creel pack mods/my-mod --sign keys/packs.key; creel verify dist/packs/my_mod-0.1.0.zip
creel build               # the game compiled to a pak beside Lobster and what it ships (creel.json "ship")
creel build --target windows --zip   # for another OS: the same pak beside that OS's Lobster (creel.json "lobster_for")
creel build --target android         # Lobster's Android project with the game in it (pak and C++); the APK with ANDROID_HOME
creel doctor              # what's found where
```

A game's `creel.json` holds all of it, its MCP settings under `"mcp"` (the same keys as a `creel-mcp.json`).

To keep Creel inside the game's repository and follow its main rather than a pinned commit, add it first and make the
game around it; `creel new` uses a `creel/` it finds there:

```
git init my-game && cd my-game
git submodule add -b main https://github.com/Casaide/creel.git creel
node creel/bin/creel.js new .
node creel/bin/creel.js update      # later: Creel's newest main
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
