# Addons

Off-the-shelf systems a game can take or leave, built only on core's public API (#264). Each is a folder here with an
`addon.json`:

| Field | What it is |
| --- | --- |
| `name` | The folder's name. |
| `version` | Its own version, for a game's lock file. |
| `summary` | One sentence: what a game gets. |
| `requires` | `core` and the addons it builds on. |
| `modules` | The Lobster modules it owns. |
| `systems` | The schedule systems it registers (`core/schedule`), by name. |
| `files` | Anything else it owns (a sidecar, assets). |
| `import_from` | Where its modules live: the folder the `creel` command puts on Lobster's import path (default `addons/<name>/src`). |
| `status` | `moved` when its modules live under its folder; `mapped` while they still sit in `src/` on their way here. |
| `entry` | The module that installs it (`core/schedule`'s `addon_install`), imported after `lib.world`. |

A game uses an addon by naming it in its `creel.json` (`creel add <addon>`): every Lobster run the `creel` command and the
MCP make then has its folder on the import path, and the game imports its modules by name (`import audio.synth`). An addon with systems has an entry module: importing
it calls `addon_install`, and the default schedule runs each installer once core's systems are in, so the addon puts
its systems where it wants them and adds its steps to the match's start (`start_add`). The strategy addon has two
hooks of its own for a game's rules: `setup_add` (its steps at a match's setup, such as a game mode's start) and
`match_rule_add` (its own defeat and win rules, checked with the match's).

An addon keeps its own state in its own modules (the strategy addon's `lib/kit_state`) and tells core what core must do
with it: `building_remove_add` (its per-building lists go when a building does), `world_new_add` (its per-cell arrays
sized with a new map, such as the strategy addon's resources in `lib/kit_map`), `cell_memory_add` (what else a player
remembers of a cell under the fog: the strategy addon remembers what was left), `saved_pad_add` (what a save from an
older build lacks), `column_add` and `list_field_add` (its per-player, per-building or per-cell values and lists by
name, for the MCP and for other addons, such as fog reading a building owner's age, or `creel_cell` showing a cell's
resource), and `invariant_add` (its own checks, or more for one of core's: the strategy addon adds its lists to core's
"columns" and its jobs to "ids").

## The line, checked

`tools/boundary.js` (run by `check.sh`) knows every module's layer: core unless an addon claims it, or
`leaving.json` names it as on its way to the game that owns it. Core may lean only on core; an addon on core, itself
and what it requires. It checks by name, since Lobster modules see each other through the program's import order
rather than their own imports. What crosses the line today is in `tools/boundary-known.txt`: a new crossing fails the
check, and so does a listed one that no longer crosses, so the list only shrinks as modules move.

## Today

| Addon | What | Status |
| --- | --- | --- |
| `fog` | Fog of war: who sees which cells (`import visibility`, headless), and how the fog looks (`import game.fog_look`) | moved: `import visibility` installs it |
| `strategy` | Real-time strategy: combat, gathering, carrying, recipes, research, win rules, the bot, the controls | moved: `import strategy` installs it |
| `iso` | The isometric look: ground, relief, doodads, voxel units | moved |
| `audio-synth` | Sound made from numbers, rendered offline | moved |
| `net-p2p` | Matches over a peer-to-peer swarm | moved (its `sidecar/` still at Creel's root) |

The names say what kind of module each is, as an engine names them (#293). A game's `creel.json` that still says an
old one (`rts-kit`, `iso-world`, `visibility`, `fog-look`, `synth`, `transport-swarm`) gets the new one, and
`creel check` says what it's called now. The fog addon is one with two modules so a headless program (an agent's
match, a replay, a server) imports the sight rules and no drawing, and a game can draw fog its own way.
