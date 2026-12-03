# Contributing

## Issues first

Every change starts with a GitHub issue: the problem, the plan, and how we'll know it's done. Commits and pull requests name it.

## Commits and pull request titles

[Conventional Commits](https://www.conventionalcommits.org/en/v1.0.0/): `type(scope): summary`, lower case, no full stop.
Add `!` after the type or scope for a breaking change.

Types: `feat`, `fix`, `perf`, `refactor`, `docs`, `test`, `build`, `ci`, `chore`, `style`, `revert`.

```
fix(devlog): fit the voxel creatures summary in 160 characters
ci: install libopengl0 for the Deck build
feat(units)!: one weapon mount list per unit
```

The `PR title` check fails a pull request whose title doesn't follow this.

## Branches

`type/<issue>-<short-description>`, the same types as above: `fix/5-voxel-post-description`, `chore/64-contributing-rules`.

## What belongs in Creel

Creel is a deterministic, lockstep game engine: testable, sealed and safe for an AI to build on. It has three layers,
and every change lands in exactly one of them. Ask these questions in order; the first yes decides.

1. **Does it keep the sim deterministic, checkable or sealed?** Then it's **core**, always on, and no addon, game or
   pack can turn it off. Examples: the state hash, saves, Lua's step budgets, the per-tick invariants, fixed-point
   maths, seeded random streams.
2. **Would Godot, Unity, Unreal or Bevy ship it, in core or as an official module?** Then it's **core**, named the way
   those engines name it. Examples: entities and their columns, spawning and moving them, colliders with raycasts,
   shape casts and overlap queries, a tile map, pathfinding, cameras, sprite, mesh and line drawing, input, UI widgets,
   audio, networking, scripting hooks.
3. **Is it a whole system many games would take off the shelf, but with an opinion about what things are?** Then it's
   a **first-party addon** in `addons/`, built only on core's public API, so a game can leave it out, replace it or
   fork it, and a mod can extend it through its hooks. Examples: fog of war (`fog`: its sight rules headless, its look a
   module of its own), real-time strategy (`strategy`: orders, combat, an economy of carriers and requests, tech,
   bots), the isometric voxel look (`iso`).

Everything else is the game's, in its own code, its data or its Lua. A rule that names a good, a trade, a building, a
number or an order of priorities is never core.

Two naming checks for core: nothing is named after a game concept ("line of sight between ships", "clutter", "orbits",
"fog"), and nothing is space-, land- or era-specific. Line of sight is a raycast; a moon is an entity with a collider.
An addon may use its domain's words ("gather", "train"): it is an opinion, and it's optional.

When a game or an addon needs something no hook gives, core gets a general hook and the rule stays where it was.
Issues and pull requests here are worded as what the engine gains, not as one game's feature.
[docs/architecture.md](docs/architecture.md) has the layers in full and where each part of today's code is going.

## Pull requests

- `main` is protected: changes land through a pull request, with its checks green.
- Pull requests that depend on each other are a stack, each based on the one before it.
- No links to AI chat threads, sessions or projects in issues, pull requests, commits or comments, and no `Claude-Session:` trailers.
  A `Co-Authored-By` line and a plain "Generated with Claude Code" line are fine.
