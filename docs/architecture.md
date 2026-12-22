# Architecture: core, addons, games

Creel is a deterministic, lockstep game engine. It has three layers, and [CONTRIBUTING.md](../CONTRIBUTING.md#what-belongs-in-creel)
has the three questions that put a piece of code in one of them.

| Layer | What it holds | Where |
| --- | --- | --- |
| **Core** | The deterministic kernel (entities, ticks, commands, the hash, saves, rng, fixed-point maths, sandboxed Lua, packs), what any standard engine ships (colliders and queries, a tile map, pathfinding, cameras, drawing, input, UI widgets, audio, lockstep networking), and the CLI and MCP | `src/`, `mcp/` |
| **Addons** | Optional, off-the-shelf systems with an opinion about what things are, built only on core's public API | `addons/<name>/` |
| **Games** | Rules, meaning, look, panels | the game's own repo |

## How the four big engines draw the same lines

| Piece | Godot | Unity | Unreal | Bevy | Creel |
| --- | --- | --- | --- | --- | --- |
| Raycasts, shape casts, overlap queries | Core | Core | Core | Third-party | Core |
| Entities and their data | Nodes | GameObjects, components | Actors, components | ECS components | Core: entity rows, columns registered by core, addons and games |
| Tile map | Core | 2D package | Paper2D plugin | Third-party | Core module |
| Pathfinding and avoidance | Core | Official package | Core module | Third-party | Core module |
| Who controls what | Multiplayer authority | Netcode ownership | PlayerController possesses a Pawn | None | Core: seats as sim state |
| Health and damage | None | None | Basic damage; abilities are the GAS plugin | None | Addon (strategy) |
| Projectiles | Ordinary bodies | Ordinary rigidbodies | A movement component | Ordinary entities | Ordinary entities; behaviour in an addon or the game |
| Fog of war | None | None | None (AIPerception is NPC senses) | None | Addon: fog (its sight rules headless, its look a module of its own) |
| Post-processing | Core | URP/HDRP volumes | Core | Core | Core pass; moods are data |
| Lockstep determinism | None | None (Photon Quantum adds it) | None | None | Core |
| Plugins | `addons/` + `plugin.cfg` | UPM packages | `.uplugin` | `Plugin` trait | `addons/<name>/addon.json` |

## The kernel's seams

These are what let addons and games plug in without core knowing what they are:

- **The tick is a schedule** (`src/core/schedule.lobster`): named stages, and systems registered into them in order.
  `lib/world`'s `step()` runs the schedule; the RTS systems register themselves into it.
- **Columns are registered** (`src/core/columns.lobster`): every piece of per-unit, per-building, per-body and
  per-player state by name, with its owner (core, an addon, the game, a pack). The engine's are named there, a game or
  addon adds its own with `column_add`, and a pack's are in by the names it declared. `creel_schema` lists them,
  `creel_entity` gives an entity's and `creel_column` one across the match, so the MCP shows any game's state without
  knowing its words. It's a view: the columns stay plain arrays, saved and hashed as they are.
- **Commands, events and Lua functions are registered** by name, with the owner that declared them: events with
  `event_kind_add` (`lib/state`), Lua functions with `lua_ext_add` (`src/lua/core_api.lobster`).
- **The tick rate is one constant** (`TICK_HZ` in `src/core/state.lobster`, 20): every duration in data and every
  draw between ticks goes through it, so a build can change it. It's fixed per build, since replays count ticks.
- **Reset and save code is generated from the sim's globals** (`src/build/globals.lobster`): a game's generator
  calls `creel_sim_files()` (core/ and lib/), adds its own files, and writes `reset_world`, `stash_world`,
  `unstash_world` and its save record's fields with `reset_source`, `save_fields_source`, `save_args_source` and
  `load_source`. A var whose line says `// not state` is left out. A game that still scans only lib/ misses core's
  state (bodies, seats, attachment, the sim seed) in its saves, so switch generators when bumping the pin.

## The primitives

What every game builds on, in core:

- **Transforms**: an entity's position, rotation and velocity, which scripts set and the engine integrates.
- **Colliders and queries** (`src/core/physics.lobster`): circles and boxes on entities, raycasts (first hit and all
  hits), shape casts and overlap queries, collision events with the contact point and normal.
- **Entity scripting** from Lua: spawn, destroy, move, read and set columns, issue commands.
- **Grids** (`src/core/grid.lobster`): any number of tile grids beside the world's map, a step cost, ground height and
  top a cell; A* paths (8 neighbours, no corner cut, an extra cost a cell to lean a path), lines of cells, and line of
  sight over heights.
- **Maths** (`src/core/maths.lobster`): integer vector length, angle, dot, bearing, closest approach, so scripts never
  hand-roll trig.
- **Random streams**: per script, seeded from the sim seed, the script and the tick.
- **Seats**: which player's input may command which entities, as sim state changed by commands and rules.
- **Input state** (`src/core/input.lobster`): per player, `INPUT_AXES` axes and a button mask as the sim sees them
  this tick, for continuous control (a stick, a held trigger) beside orders, which are for intent. Frame code calls
  `input_set(p, axes, buttons)`; only a change travels, as an input record on the order stream (so lockstep, replays
  and the MCP's `creel_order` with command `"input"` carry it), applying at `order_run_tick()`. Saved and hashed.
- **Rollback** (`src/lib/world.lobster`, `src/net/lockstep.lobster`): for input that mustn't wait on a peer. A game
  says how to snapshot its whole sim (`rollback_set(owner, take, put)`) and a match turns it on (`ls_rollback`). Then
  a player's own input runs on the next tick and goes out at once; the others' is taken to be what they held last
  until theirs comes, and one that comes for a tick already run sends the sim back to that tick's snapshot and forward
  again to now (`rb_rewind`), inside the frame. A snapshot is taken before every tick, for the last `ROLLBACK_MAX`
  ticks. Orders keep lockstep's delay and are never late; what the sim gives itself as it steps (an AI's orders) it
  gives again on the way forward. Hashes go out only for ticks every player's input is in for. None of it is state.
- **Scenes** (`scene_new` in `src/lib/world.lobster`): a fresh map inside the running match, keeping the bodies a game
  names (their ids, columns, seats and attachments) and the run itself (the tick, orders, ids, players). `scene_index`
  counts the changes and an `EV_SCENE` event says so; what a scene is and what carries over are the game's.
- **Live scenes** (`scene_open`, `scene_to`, `scene_carry` in `src/lib/world.lobster`): several scenes on one clock. One is in
  the sim's globals at a time, so code written for one map works in each; the others are held whole, by key. A tick runs
  its orders and the schedule in every one, in key order, then the game's `scenes_after` steps, where bodies go from one
  scene to another. It ends in the scene it began in, so each machine of a network match shows the one its player is in
  while all of them run them all. The hash covers every scene and doesn't depend on which is shown.
  `scenes_rough` lets a scene run roughly: it puts its ticks off and runs many at once, straight from one thing due to
  the next, with the bodies going along their timed legs (`body_leg`) or velocities and touching nothing. A place nobody
  is in goes on for next to nothing, and is somewhere true when somebody comes. One step of n ticks leaves exactly what n
  steps of one would, so machines that step it differently still agree on its hash. Whether it's rough has to come from
  the match's state. `scenes_source` in `src/build/globals.lobster`
  writes the code that holds the scenes, from the sim's globals and the names of the game's that all scenes share.
- **Attachment**: an entity carried by another.
- **Ending a match** from rules, with a result per player.
- **3D cameras and wireframe meshes** (`src/view/wire.lobster`): a camera by yaw, pitch and roll or its own axes,
  meshes of lines whose back edges hide, clipped at the near plane, checkable headless.
- **Rounded boxes, shadows, glows and spaced lettering** (`src/view/ui_shapes.lobster`): a rounded box filled,
  outlined or with a vertical gradient, a drop shadow or glow outside it and a shadow inside it (CSS's `box-shadow`,
  with offset, blur and spread, the blur a true Gaussian), and text with letter spacing and its width. One quad and a
  distance shader per box, in the current transform's units, so a UI drawn scaled from a design space stays exact.
  `examples/plain/src/demo_shapes.lobster` draws the same key, lamp and screen as `examples/plain/shapes.html` does in CSS.
- **Input actions** (`src/game/actions.lobster`): named actions bound to keys, mouse and pad buttons and stick
  directions, rebindable and saved as JSON; code asks about the action, never the key.

## Where today's code is going

| Today | Goes to |
| --- | --- |
| `lib/world` (the tick, `world_new` for an empty world, the hooks an addon fills: commands, the state hash, scratch), `lib/state`'s kernel columns, `lib/tokens`, `lib/fixed`, `gen/rng`, events, `testkit/invariants`, `testkit/pack_tests` | Core |
| `lib/spatial`, `lib/map`, `lib/flow` | Core (spatial index, tile map, navigation) |
| `lib/movement`, `lib/steering`, `lib/orders` (formations, marching blocks, steering, separation, solid bodies) | Addon: strategy (moved, #273). The kit installs `move` and `separate` before core's `bodies`, adds the `solid` invariant (`invariant_add`) and says who's inside a building (`inside_set`) |
| `lib/combat`, `lib/economy`, `lib/carry`, `lib/recipes`, `lib/tech`, the bot (`bot`, `eco_bot`, `expand`, `scout`, `land`, `ai_cfg`), formations, the commands (`lib/commands`), match setup (`gen/start`, `gen/setup`, the scenario loader `lib/scenario`), the Lua API over units and buildings (`lua/api`), `testkit/kit`, `net/room`; and `lib/heal`, `heroes`, `abilities`, `siege`, `walls`, `walls_ai`, `bridges`, `trails`, `trade`, `animals` | Addon: strategy (moved to `addons/strategy`; its systems, commands, state hash, Lua API and per-unit scratch register through core's hooks from `rts_kit`). Nothing in core reaches into it: `tools/boundary.js` counts 0 crossings |
| `lib/state`'s kit-only globals: combat's and the economy's rules, unit and building types' kit fields, heroes, trade, garrisons, walls and bridges, animals, trails, the kit's event kinds | Addon: strategy (moved to `addons/strategy/lib/kit_state.lobster`, #268). Its own per-unit and per-building columns (cooldown, target, carry, walls' and turrets' ...) are there too (#272): the kit adds them with `unit_columns_add` and `building_columns_add`, so a game on core alone has core's columns only, and keeps its own layout (`kit_unit_layout`) for scenario files, the hash and new units, so these are as before. With its movement (#273), the columns that reads (foe, task, stance, perch ...) and the types', blocks' and scratch globals moved too: core's units are an id, owner and kind, where they are, where they're going and how fast. Fog's rules and the type fields sight reads stay in core for the visibility addon, which reads the kit's `perch` by name (`unit_column`) |
| `lib/fog` | Addon: fog (moved: `addons/fog`, `import visibility`) |
| `game/fog_look` | Addon: fog (moved: `addons/fog/game`, a module of its own so a headless program has no drawing) |
| `game/ground`, `relief`, `levels`, `doodads`, `world_draw`, `world_view`, `voxel_units`, `match_loop`, `perf`, `controls`, `order_marks` | Addon: iso (moved to `addons/iso`). The voxel mesher, `.vox` reader and model kit (`view/voxel*`, `view/vox`, `model/*`) stay in core: any renderer can use them |
| `src/audio` | Addon: audio-synth (moved: `addons/audio-synth`) |
| `sidecar/`, `net/swarm` | Addon: net-p2p (`net/swarm` moved to `addons/net-p2p`; `sidecar/` follows when the games that pack it do) |
| `gen/datalib`'s race builder | Age of Anything |
| `lua/parse`, `lua/lua`, `lua/hooks` (the hook points, and the registry an addon's whole Lua API joins), `lua/core_api`, `process{}` | Core |
| `src/net` (lockstep, LAN, rooms) | Core |
| `game/hud_kit`, `ui`, windows, `game/audio`, cameras, input | Core |

`examples/bare` is the proof that core stands alone: no addon, an empty world with bodies, a window, its tests and its
MCP, all in `check.sh`.

Each move keeps Age of Anything's and Smyana's replays' hashes, or says in its pull request why they changed.

## Later

A web UI or native app that follows an agent's MCP session live: the match as it steps, the calls the agent makes and
the events they cause, so a person can watch the work as it happens.
