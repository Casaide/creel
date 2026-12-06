# AGENTS.md

Instructions for AI coding agents working on Creel, the engine. Humans: see [CONTRIBUTING.md](CONTRIBUTING.md) and the README.

## Commands

```
npm install                            # the creel command's packages (paparam)
node bin/creel.js doctor --fix         # Lobster at LOBSTER_VERSION, built into ~/.creel/lobster if there's none
./check.sh                             # Creel's modules compile with nothing from a game but examples/plain's hooks
                                       # (LOBSTER=<path to lobster> for another)
```

A game on Creel can be run headless through MCP while you work on it: start a match, step, order, query, hash, save, capture,
run its tests ([mcp/README.md](mcp/README.md)).

A game's or mod's rules are written as a rules contract first ([docs/rules-contract.md](docs/rules-contract.md)), then tested
and coded with the `make-rules-mod` skill (`.claude/skills/make-rules-mod/`).

Creel is built with [Lobster](https://github.com/aardappel/lobster); `LOBSTER_VERSION` names the commit it was last tested with.
Games use an installed Creel (`npm install -g github:Casaide/creel`, or `npm link` in a clone), which puts its folders on
Lobster's import path, so a change here reaches a game when its installed copy updates. A game may vendor a pinned Creel
instead (`creel vendor <ref>`), and then the installed `creel` hands that game's commands to the vendored copy.

## Rules

**The line.** Three layers ([docs/architecture.md](docs/architecture.md)). **Core** holds what keeps the sim
deterministic, checkable and sealed, and what any standard engine ships (entities, colliders and queries, a tile map,
pathfinding, cameras, drawing, input, UI, audio, networking, scripting hooks), never named after a game concept.
**Addons** (`addons/`) are optional off-the-shelf systems built only on core's public API (fog of war, the strategy addon,
the isometric look). A rule that names a good, a trade, a building, a number or a priority order belongs to a game or
mod (data, or Lua through hooks), and if no hook can carry it, core gains a general hook instead. The three questions
are in [CONTRIBUTING.md](CONTRIBUTING.md#what-belongs-in-creel).

Read [CONTRIBUTING.md](CONTRIBUTING.md); these are the parts agents most often get wrong.

- **Issue first.** Find or open a GitHub issue (problem, plan, how we'll know it's done) before writing code. Commits name it (`#12`).
- **Conventional Commits** for every commit and PR title: `type(scope): summary`. The `PR title` check fails anything else.
- **Branches** are `type/<issue>-<short-description>`, e.g. `fix/5-voxel-post-description`. Never `claude/...` or other tool defaults.
- **No links to AI chat threads, sessions or projects** in issues, PRs, commits or comments, and no `Claude-Session:` trailers.
  A `Co-Authored-By` line is fine.
- **Labels:** `type: bug`, `type: feature`, `type: chore`, `type: perf`, `type: docs`; `status: needs-triage`, `status: needs-decision`,
  `status: blocked`; plus the repo's `area: ...` labels.
- **`main` is protected.** Everything lands through a PR with green checks. PRs that depend on each other are a stack, each based
  on the one before. Never force-push someone else's branch.
- **Never weaken a test or check to get green.** Fix the cause.
