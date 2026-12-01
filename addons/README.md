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
| `import_from` | Where its modules live, for a game's `import from "<creel>/<import_from>"` (default `addons/<name>/src`). |
| `status` | `moved` when its modules live under its folder; `mapped` while they still sit in `src/` on their way here. |

A game uses an addon by importing from its folder (`import from "../creel/addons/synth"`, then `import audio.synth`) and
naming it in its `creel.json`.

## The line, checked

`tools/boundary.js` (run by `check.sh`) knows every module's layer: core unless an addon claims it, or
`leaving.json` names it as on its way to the game that owns it. Core may lean only on core; an addon on core, itself
and what it requires. It checks by name, since Lobster modules see each other through the program's import order
rather than their own imports. What crosses the line today is in `tools/boundary-known.txt`: a new crossing fails the
check, and so does a listed one that no longer crosses, so the list only shrinks as modules move.

## Today

| Addon | What | Status |
| --- | --- | --- |
| `visibility` | Fog of war's sim side: who sees which cells | mapped |
| `fog-look` | How the fog looks | mapped |
| `rts-kit` | Combat, gathering, carrying, recipes, research, win rules, the bot, RTS controls | mapped |
| `iso-world` | The isometric look: ground, relief, doodads, voxel units | mapped |
| `synth` | Sound made from numbers, rendered offline | moved |
| `transport-swarm` | Matches over a peer-to-peer swarm | mapped |
