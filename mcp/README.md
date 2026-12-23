# Creel's MCP server

An agent working on a game built on Creel can run that game headless while it works: start a match, step it, give
orders, read every unit and building, check the hash, save and load, take a picture and run the game's tests. It's the
same sim that the game and its tests run, so what the agent sees is what the game does ([#196](https://github.com/Casaide/creel/issues/196)).

There are two halves:

- **`src/mcp/serve.lobster`** is the sim side. The game writes a small Lobster program that imports its sim, defines four
  hooks and calls `mcp_serve()`. It then answers one JSON request a line on stdin, and every reply starts with `@mcp `.
  It knows only what every game on Creel has: ticks, orders, units, buildings, players, cells and the hash.
- **`mcp/creel-mcp.js`** speaks MCP (JSON-RPC over stdio) to the agent and drives the sim side. It's plain Node 18 or
  newer, with no packages.

## A game's side

```lobster
import <the game's sim modules>
import mcp.serve

def mcp_start(args:JV) -> string:      // a fresh match from the agent's args: "" or why not
def mcp_step():                        // one tick, the game's way (its bots, then the sim's step)
def mcp_save(path:string) -> string:   // "" or why not
def mcp_load(path:string) -> string:

mcp_serve()
```

`examples/plain/src/mcp_server.lobster` is the smallest one. Then the game adds a `creel-mcp.json`:

```json
{
  "name": "my-game",
  "cwd": "src",
  "server": "mcp_server.lobster",
  "start_help": "args: {\"map\": ..., \"seed\": ...}",
  "tests": { "sim": ["{lobster}", "test_sim.lobster"] },
  "capture": ["{lobster}", "game.lobster", "mods:{start.mods}", "loadsave:{save}", "shot:{png}", "at:3"],
  "timeout_s": 600
}
```

It also adds an `.mcp.json`, so that Claude Code in the game's folder offers the server:

```json
{ "mcpServers": { "my-game": { "command": "creel-mcp", "args": ["creel-mcp.json"] } } }
```

`lobster` may name a Lobster of the game's own; without it, the MCP uses the one the `creel` command finds (Creel's own,
which `creel doctor --fix` builds: see [`docs/settings.md`](../docs/settings.md#lobster-and-the-creel-command)). `LOBSTER` in the environment overrides both, and `CREEL_SCRATCH` the scratch folder (the tests give each run a fresh one). Commands can use `{lobster}`, `{save}`, `{png}`, `{tick}` and `{scratch}`, and a capture command `{replay}` too. They can
also use `{start.<key>}`, which is that arg of the last `creel_start`, with a list joined by commas. An argument whose key
is missing is left out.

## Tools

| Tool | What it does |
| --- | --- |
| `creel_start` | Starts a fresh match. The args are the game's own; `start_help` says what they are. |
| `creel_step` | Runs the sim for this many ticks (20 a second, up to an hour per call), then gives the state. It stops on the tick the match gets a winner (`over: true`); a match already over steps on. With `invariants`, it checks every tick and stops on the first that breaks. |
| `creel_events` | What happened since the start: goods picked up, dropped, gathered, made, used, lost; built, trained, deaths; packs' own. Filtered by kind, unit, building, resource, tick. `creel_step`'s `until` stops on one. A pack's own events show as `pack:<code>`, and a filter takes that name or `100 + code`. |
| `creel_invariants` | Checks the invariants now: the engine's and the packs' own (`src/testkit/invariants.lobster`). |
| `creel_pack_tests` | Runs a pack's own tests (`data/tests/*.lua`, [docs/lua.md](../docs/lua.md#a-packs-own-tests)), each in a fresh match from the start args, with every invariant checked each tick. It gives a line a test, `ok` or `FAIL` and why. |
| `creel_state` | Gives the tick, the hash, whether a match is running, and whether it's over: `winner` (the winning team, -1 while it runs), `defeated` (per player, the tick it was defeated, 0 while it plays) and `over`. |
| `creel_names` | Gives unit types, building types, resources and order names by index, plus the tile size and the map size. |
| `creel_units`, `creel_buildings` | Give the state of units or buildings, filtered by ids, owner, kind or a rectangle. A unit on a pack's own task has its `task_name`, as the panel says it. |
| `creel_players`, `creel_cell` | Give each player's population and stock, or one cell's navigation area, building and the addons' cell columns (the strategy addon's resource and amount). |
| `creel_order` | Gives a player's order. Like any player's order, it runs at the start of the turn after next. |
| `creel_save`, `creel_load` | Save or load a match by name. |
| `creel_capture` | Takes a picture of the match as it is now. Only offered when the game sets `capture`. With `{save}` in the command, the game's window loads a save of the match; with `{replay}`, it rebuilds the match from its start and orders (below), so a game with no saves yet has pictures too. |
| `creel_window` | Opens the game's real window to play with keys, mouse and a pad ([below](#playing-the-real-window)): on a virtual display of its own where the machine has Xvfb, else on the screen. `close: true` ends it. |
| `creel_input` | Plays the open window: keys, typed text, mouse moves, clicks and the wheel, a gamepad's buttons and sticks, waits in frames, and pictures of the frames it asks for. |
| `creel_run_tests` | Runs one of the suites the game names under `tests`. |
| `creel_schema` | What this build has, in the engine's words: its systems in tick order and who added each (core, an addon, the game), the event kinds, the Lua functions with their owner and whether they change the sim, the commands, the query masks, the tick rate, the tile, the map size and the game's addons. |
| `creel_query` | Asks the colliders as any engine's physics does: a ray or a swept circle (every hit, nearest first, with the point and the surface normal), or what overlaps a circle or a box. |
| `creel_entity` | Any entity by id, unit, building or body: what, where, whose, who commands it, what it rides, and its own fields. |
| `creel_column` | One column of state by name across the match (every unit's `hp`, a pack's `meal`), as id and value pairs. `creel_schema` lists the columns and who owns each. |
| `creel_bodies` | Bodies (shots, probes, anything a script spawns), filtered like units. |
| `creel_eval` | Runs Lua against the sim as it is, read-only, and gives what it returns: an agent's question ("what does a ray from here hit?"), never a move. It works before a match too, for the maths. |
| `creel_viewer` | Opens the viewer: a page on this machine that plays the match as the agent runs it, with a timeline back to the start. A client that shows MCP Apps shows it inline. With `save`, it writes the viewer as one HTML file with the match so far in it instead, for a person who can't reach this machine. |
| `creel_notes`, `creel_note_reply` | The notes the person left on the viewer (the tick, the spot, what they picked, a picture of what they saw), and an answer that shows under the note. |
| `creel_rewind` | Goes back to a tick: the match starts again from the same args and every order is given again at its tick, so it's the match exactly as it was there. |
| `creel_clip` | A contact sheet of frames recorded as the match ran, top-down, for a look at what happened. |
| `creel_vox` | A voxel model (a MagicaVoxel `.vox` in the game's folder) as four pictures, iso, front, side and top, with its size and objects; without a file, the `.vox` files there. Opens the models page in a client that shows MCP Apps. |
| `creel_models` | Shows the person 3D meshes to look at and compare: a models board (below), checked, drawn as a picture for the agent and shown in the models page, where the person turns them, picks one a group and leaves notes. `save` writes it as one page for a phone. |
| `creel_restart` | Starts a fresh sim process, after a code or data change. |

## Playing the real window

`creel_window` and `creel_input` play the game as a player meets it: the title screen, setup, the pause menu, the HUD,
pad navigation. They use Lobster's input feed: the window runs with `LOBSTER_INPUT_FEED` naming a file in the scratch
folder, reads the lines appended to it once a frame, and plays them through SDL as events from real devices (keys, mouse)
and a virtual SDL gamepad, so `gl.button`, `gl.mouse_pos`, `gl.controller_axis` and Creel's input actions see them as
they see a person's. The machine's own mouse and keyboard are never touched, even when the window is on its screen. The
game needs no code for it.

The window's command is the config's `window` (`{lobster}`, `{scratch}` as in the other commands), else the game's `main`
with its `app.args`; `creel_window`'s `args` are added as `key:value`. Where the machine has `xvfb-run` (Linux, the cloud)
it runs on a virtual display the size asked for; on a Mac or a Deck in desktop mode it opens on the screen. Opening waits
for the window's first frames, as long as the config's `timeout_s`, since a game may bake its art first.

```json
{ "steps": [ { "click": [640, 420] }, { "frames": 30 }, { "shot": "setup" },
             { "pad": "on" }, { "pad": "dpdown" }, { "pad": "a" }, { "axis": 0, "value": 1 }, { "frames": 5 },
             { "axis": 0, "value": 0 }, { "key": "escape" }, { "text": "romans" }, { "shot": "after" } ] }
```

A step is one of `key` (an SDL key name: `a`, `space`, `return`, `escape`, `left shift`, `f1`), `text`, `move` and
`click` (`[x, y]` in the picture's pixels, `button` 1, 2 or 3), `wheel` (notches, up positive), `pad` (`on` or `off`, or a
button: `a b x y start back guide dpup dpdown dpleft dpright leftshoulder rightshoulder leftstick rightstick`), `axis` (0
to 3 the sticks' x and y, -1 to 1, down and right positive; 4 and 5 the triggers, 0 to 1), `frames` (a wait) and `shot` (a
picture of the next frame, given back in order). A key, click or pad button is a press, down and up two frames apart;
`"down": true` or `false` holds it or lets it go. A step the window can't do (a key it has no name for) comes back as an
error with the frame it was reached in. The feed's own lines are in Lobster's `sdlsystem.cpp`.

## Watching and steering

The agent works headless; the person looks in when they like. The sim side records a frame every 5 ticks (every
entity's id, owner and place), and `creel_viewer` serves a page that plays them: pan, zoom, scrub back to the start,
follow the newest tick. Clicking pauses there and picks a unit, building or spot; a note sent from there carries the
tick, the place, what was picked and a picture of the view. `creel_notes` hands it to the agent, `creel_rewind` takes the
match back to that exact tick (the sim is deterministic, so replaying the start and the orders is the same match), and
`creel_note_reply` answers on the page.

The same page is an MCP App (`ui://creel/viewer`, linked from `creel_viewer`): a client that shows them embeds it, talks
to it through the client instead of over HTTP, and the person's note can also go into the chat so the agent picks it up
at once. Clients that don't show apps get the address of the local page.

A person who can't reach the machine (on a phone, or watching a cloud session) gets a saved page instead:
`creel_viewer` with `save: "<name>"` writes `<name>.html` in the scratch folder, the viewer with every recorded frame and the
notes so far taken in, with no server behind it. It plays from the start; publish it or send it as a file. Its notes box is
hidden, since nothing would hear it: the person answers wherever the page was shared. `creel replay run.json --html
page.html` does the same for a scripted run.

### Pictures by replay

A capture command with `{replay}` gets a JSON file instead of a save: `{"args": <the last creel_start's>, "orders":
[{"tick": t, "order": <creel_order's fields>}, ...], "tick": <now>}`. The game's window imports `mcp.serve` (without calling
`mcp_serve`), defines the same four hooks, and calls `mcp_replay(path)`, which starts the match, gives each order at its tick
and steps to the tick, so the picture is of the agent's match. It needs a match from `creel_start` (not a `creel_load`).
`examples/bare` does this, and `creel new` sets it up: the match in `src/game_match.lobster`, its hooks in
`src/mcp_server.lobster` and `src/main.lobster`, and `"capture": ["{lobster}", "main.lobster", "--", "shot:{png}",
"replay:{replay}"]`.

### From the command line

`creel call` runs the MCP's tools without an MCP client, for an agent whose session didn't start in the game's folder (so
didn't read its `.mcp.json`), or a person at a shell. The tools run in turn on one sim; `creel_` can be left off; each takes
its arguments as JSON after its name; pictures are saved as files (`--out <dir>`). `creel call list` names the tools.

```
creel call start '{"args":{}}' step '{"ticks":1200}' bodies capture viewer '{"save":"first"}' --out shots
```

Models get the same loop. `creel_vox` draws a `.vox` for the agent; the models page (`ui://creel/vox`, or `/vox` on the
viewer's address) turns it in 3D (drag, zoom, iso, front, side and top), and a click picks a voxel. A note from there
carries the model's file, the voxel in the file's own units and a picture, and comes back through `creel_notes` like the
others. A big model is shown coarser (2x2x2, then 4x4x4) so the page stays quick. Models are looked for in the game's
folder, or in the folder `"models"` names in the config, and nothing outside it is read.

Both pages wear Creel's look (`brand.css`, from the website: ink on chalk, or chalk on the deep sea in dark) and follow
the client's light or dark when it says, unless the game gives its own look (below). Each game keeps its notes and saves in
its own scratch folder.

### Models boards

When the person should see models side by side (design options to pick from, before and after, one model from every
side) the agent sends a **models board**: strict JSON that the models page renders, never a page of its own (#280). An
agent adds data; the page, the picture and the saved file all draw it the same way (`mcp/mesh3.js`). A board lives in
the game's folder as `<name>.models.json`, or is sent inline to `creel_models` (kept as `scratch:<name>`). A game writes
one from its own code with `src/view/model_board.lobster`, so the board shows the meshes the game really draws.

```json
{
  "creel": "models/1",
  "title": "Blocks",
  "text": "Pick one.",
  "materials": { "trim": { "fill": "warn", "edge": "text", "shade": [0.8, 1], "bias": 0.01 } },
  "meshes": { "cube": { "verts": [[-1, -1, -1], ...], "faces": [[0, 3, 2, 1], ...], "materials": ["base", "trim", ...] } },
  "groups": [
    { "id": "blocks", "title": "Blocks", "pick": true, "items": [
      { "id": "cube", "name": "Cube", "mesh": "cube" },
      { "id": "wedge", "name": "Wedge", "badge": "new", "mesh": { "verts": [...], "faces": [...],
        "pins": [{ "name": "NOSE", "at": [0, -1, 1.4], "out": [0, 0, 1] }] } } ] }
  ]
}
```

- **Axes** are Creel's 3D view's: x right, y up, z forward. Yaw 0 looks at a model's front (from +z), so its +x shows on
  the left, as facing it.
- **A mesh** is `verts` (`[x, y, z]`), `faces` (loops of 3 or more vertex indexes), and optionally a material name per
  face (`base` when left out), each face's outward `normal` (else its loop's by the right-hand rule: a loop going +x then
  +y faces +z) and `pins` (a labelled point; with `out`, its label shows only from that side). Items can share a mesh by
  its id in `meshes`.
- **Materials** say how faces look: `fill` and `edge` (`"#rrggbb"`, a theme colour's name, or `null` for none), `shade`
  (the darkest and brightest the light makes the fill), `bias` (drawn this much nearer, for a decal on a face), `width`
  (the edge's) and `cull` (back faces hidden; true unless said). The board's, then the group's, then the item's own win.
  `base` is a chalk solid with ink edges in light, a vector look in dark.
- **Groups** are rows to compare, `pick: true` when the person picks one; `tone` (`accent`, `warn`, `good`, `muted`)
  colours the heading. `scale` is `group` (each group at one scale, so sizes compare: the default) or `item`.
- **`views`** replace the preset ones (three quarter, front, back, side, top, below) with `{ id, name, yaw, pitch }` in
  degrees; `light` is the direction light comes from; `picks` names items picked already; `theme` is as a game's.

Anything else is an error: `creel_models` answers a wrong board with every problem by its path
(`board.groups[0].items[1].mesh.faces[3]: should be 3 or more vertex indexes, 0..11`). A right one comes back as a
picture (a row a group, from one view, or with `every` each item from every view) and, in a client that shows MCP Apps,
on the models page: each item turning in its cell (together or alone), the views, pins' labels, an item expanded, full
screen. A pick per group goes to the agent with **Send picks**, and a note on the item clicked carries its id
(`group/item`) and the angle it was seen from; both come back through `creel_notes`. A board saved with `save` is one
HTML file that works with no server: picks are copied out as a line instead.

### A game's look

A game's config can give every Creel page its own look with `"theme"`: colours (`bg`, `panel`, `accent`, `on_accent`,
`text`, `muted`, `line`, `grid`, `warn`, `good`, each `"#rrggbb"`), `font_head` and `font_mono`, the Google Fonts
families to load (`fonts`), `mode` (`dark` or `light`, whatever the client says) and `caps` (headings in capitals). The
viewer, the models page, and their saved pages wear it; a board's own `theme` goes over it.

```json
"theme": { "bg": "#050706", "panel": "#0b0f0e", "accent": "#ffb547", "text": "#cfeede", "muted": "#5d8a78",
           "line": "#1f2b27", "warn": "#f0643d", "mode": "dark", "font_head": "Barlow Condensed",
           "fonts": ["Barlow Condensed:wght@500;600"], "caps": true }
```

## The runner

`mcp/creel-run.js` drives the same sim side from a script instead of an agent, for scripts and CI (#195). It needs no
window or GPU, and prints one JSON document:

```
creel-run creel-mcp.json run.json [out.json] [--html page.html]
```

```json
{ "start": { "mods": ["steading"] }, "hash_every": 30, "invariants": true,
  "steps": [ { "step": 1200 }, { "order": { "player": 0, "command": "move", "ids": [3], "a": 5000, "b": 4000 } },
             { "step": 600, "until": { "kinds": ["built"] } }, { "buildings": { "owner": 0 } }, { "events": { "kinds": ["drop"] } },
             { "save": "noon" } ] }
```

- **`start`** is the game's start args, as `creel_start` takes them. With **`load`** too, the run resumes that save instead:
  it starts a match from the args first, then loads the save into it.
- Each step does one thing:
  - **`step`** runs that many ticks. With `until`, it stops on the first event like it, as `creel_step` does.
  - **`order`**, **`units`**, **`buildings`**, **`players`**, **`cell`**, **`events`**, **`invariants`**, **`state`** and **`names`** take the same fields as their tools.
  - **`save`** and **`load`** take a name.
- **`hash_every`** (default 30) puts `[tick, hash]` in `hashes` every that many ticks.
- **`invariants`** (default true) checks every invariant on every tick.
- **`stuck_limit`** (ticks) breaks `stuck` when a walker is held up longer; left out, the rules' own
  (`"invariants": {"stuck_limit": <ticks>}` in the pack's rules file), else not checked. `creel_step` takes it too.

The run stops at the first step that fails, the first invariant that breaks, or an `until` that never came. The JSON
holds `ok`, `start`, each step's result, `hashes` and the last `tick` and `hash`; when a run stops, it also holds
`error` and `failed_step`. The exit code is 0 only when every step held. A run is deterministic: the same script gives
the same JSON on any machine, so two machines' outputs can be diffed.

## What it can't do

It's locked the way the sim is. An agent can only act through a player's orders, so it can't write the sim's state. It
can only run the commands the game's config names. Saves and pictures go in one scratch folder, by name only. A request with a field of the wrong type is answered with an error, and the sim goes on. Calls run
one at a time and in order, so the same calls from the same start give the same hashes.

## Talking to it without an MCP client

`creel-mcp.js` reads one JSON-RPC message a line on stdin and answers one a line on stdout: `initialize`, then
`tools/list` and `tools/call` with `{"name": ..., "arguments": ...}`. A shell script can drive it by writing those lines;
`mcp/test/test.js` does it from Node. For a scripted run, the runner (above) is simpler.

`mcp/test/test.js` drives the server as an agent would. `check.sh` runs it when there's a Node.
