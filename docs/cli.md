# The creel command

`creel` is one command for a game on Creel: make it, check it, lint it, run it, let an agent play it, pack its mods and
build it to hand out. It's `bin/creel.js`, plain Node 18 or newer with one package
([paparam](https://github.com/holepunchto/paparam)).

```
npm install -g github:Casaide/creel     # or, in a clone you work on: npm install && npm link
```

That's all there is to install. npm can't install Lobster, so the first command that needs it builds Creel's own: see
[Lobster](#lobster) below. `creel --help` lists the commands and `creel <command> --help` explains one.

<p align="center"><img src="cli/help.svg" alt="creel --help, a mistyped command, and one command's help" width="100%"></p>

**Contents:** [new](#creel-new) · [check](#creel-check) · [test](#creel-test) · [lint](#creel-lint) · [run](#creel-run) ·
[lobster](#creel-lobster) · [mcp](#creel-mcp) · [call](#creel-call) · [replay](#creel-replay) · [doctor](#creel-doctor) ·
[update](#creel-update) · [vendor](#creel-vendor) · [addons](#creel-addons) · [add](#creel-add) · [pack](#creel-pack) ·
[keygen](#creel-keygen) · [verify](#creel-verify) · [build](#creel-build) · [creel.json](#creeljson) ·
[Lobster](#lobster) · [the environment](#the-environment) · [output and exit codes](#output-and-exit-codes)

## Start

### creel new

```
creel new [dir] [--name <name>] [--template bare|rts]
```

Makes a game in `dir` that compiles and passes its first test. `dir` must be new, empty, or hold only git's files (so
`git init my-game && creel new my-game` works). With no `dir` on a terminal, it asks for the folder and the template.

| | |
|---|---|
| `--template bare` | The default: core alone, for any game. An empty world with bodies, a window on them (`src/main.lobster`), the match (`src/game_match.lobster`). |
| `--template rts` (`-t`) | With the strategy addon, fog and the isometric look (`creel.json` `"addons"`). |
| `--name` | The game's name, lower-case letters, digits and `-`. Default: the folder's. |

It writes `creel.json`, `.mcp.json` (so Claude Code, or any agent, gets the game headless), `rules-contract.md`, a
README, and `src/`: `sim_modules.lobster`, `mcp_server.lobster`, `test_game.lobster` and `hooks/`. If there's no
Lobster yet, it builds one before it ends, then says what to do next.

<p align="center"><img src="cli/start.svg" alt="creel new skiff, then creel check" width="100%"></p>

## Every day

### creel check

```
creel check [--json]
```

Compiles each program in `creel.json` `"check"` (`lobster --compile-only`, with Creel on the import path), then runs
every test suite in `"tests"`. The programs compile side by side (one a core, up to 8), and a live line on stderr says
what's under way (`compiling 7/18 · main.lobster`, `testing 1/3 · game`) with the time so far, so a long check never
looks hung; when stderr isn't a terminal, a line as each starts instead. Also says if an addon `creel.json` names isn't in this Creel, or goes by an old name. Run
it from anywhere inside the game. Exit 0 when everything compiles and passes, 1 otherwise.

`--json`: `{ ok, programs: [{ program, ok, errors }], tests: [{ suite, ok, code, said }], addons: { missing, renamed } }`.

### creel test

```
creel test [suite ...] [--json]
```

Runs the game's test suites (`creel.json` `"tests"`), all of them by default. Each suite is a command; `{lobster}` in
it is Lobster with Creel on the import path. A suite passes when it exits 0 and its last line has no `N failed` with N
above 0. A failing suite shows its last 30 lines. Suites run one at a time, with the same live line as check. `--json`: `{ ok, tests: [...] }` as for check.

### creel lint

```
creel lint [--fix] [--json]
```

Every file of the game's programs in `lobsterfmt`'s layout (Lobster's
[style guide](https://github.com/Drache93/lobster/blob/master/docs/source/style_guide.md)), and no compiler warnings in
the game's own files. Creel's files and Lobster's modules are read but never formatted or counted. The programs are
`creel.json` `"lint"`, else `"check"`, else `"main"`; the files are everything they import from the game's folder.

`--fix` writes the layout. Warnings are still the game's to fix (a global never assigned again is a `let`; an unused
variable goes). Exit 0 when clean, 1 otherwise. `--json`: `{ ok, fixed, unformatted: [file], formatter_errors,
warnings: [{ file, at, warning }] }`.

`lobsterfmt` comes with Creel's own Lobster. With a Lobster of your own, it's the one beside it (`cmake --build
dev/build --target lobsterfmt`), or `LOBSTERFMT`.

<p align="center"><img src="cli/lint.svg" alt="creel lint finding a line out of layout and a warning, then --fix" width="100%"></p>

### creel run

```
creel run [args ...]
```

Runs the game (`creel.json` `"main"`) in its folder, with Creel on the import path and stack traces on
(`"stack_traces": false` turns them off). Arguments go to the game, after Lobster's `--`. If it exits with an error, the
end of its output is kept in `.creel/crash-<time>.log` beside `creel.json` (git ignores `.creel/`), and creel says
where. Exits with the game's code.

### creel lobster

```
creel lobster <program> [args ...]
```

Any Lobster program of the game's, in its folder (`creel.json` `"cwd"`), with Creel and the game's addons on the import
path: a sheet, an audit, a screenshot tool. Everything after `creel lobster` goes to Lobster as it is
(`creel lobster --compile-only tool.lobster`).

## Agents

### creel mcp

```
creel mcp
```

Serves the game's MCP over stdio: what `.mcp.json` starts, so an agent can start a match headless, step, order, query,
hash, save, capture and run the tests ([mcp/README.md](../mcp/README.md)). It never builds Lobster, since the agent's
client waits on it: if there's none, it says to run `creel doctor --fix` and exits 2.

### creel call

```
creel call <tool> ['<args as JSON>'] [<tool> ...] [--out <dir>]
```

The MCP's tools from the command line, for a person, a script or an agent without the MCP attached. One sim for the
whole list, so a start, steps and queries follow on from each other. A tool's `creel_` may be left off; its arguments
follow it as JSON, in single quotes so the shell leaves them be. Text comes out a line per result; pictures are saved
in `--out` (here by default). `creel call list` names the tools. Exit 1 if any tool failed.

```
creel call start '{"args":{}}' step '{"ticks":600}' bodies clip --out shots
```

### creel replay

```
creel replay <script.json> [out.json] [--html <page.html>]
```

Drives the headless sim from a script of tool calls ([mcp/creel-run.js](../mcp/creel-run.js)), writing the results to
`out.json`, and with `--html` the run as a page that plays it back.

## Setup

### creel doctor

```
creel doctor [--fix] [--json]
```

What's found where: Creel (its folder and commit, whether a newer one is out), Node, Lobster (Creel's own, or yours
from `LOBSTER`, and whether it's the one Creel needs), `lobsterfmt`, what building Lobster needs (git, CMake, a C++
compiler, on Linux the X11 and OpenGL headers) when it needs building, and the game here (its Creel, tests and addons).
It ends with what's wrong, in words, and the one step that sorts it out: almost always `creel doctor --fix`, which says
what it will do. Exit 0 when ready, 1 otherwise.

`--fix` sets up what Creel can by itself: it builds Creel's own Lobster (and `lobsterfmt`) at `LOBSTER_VERSION`, takes
an old `"lobster"` out of `creel.json`, and fetches a vendored Creel that's missing. A missing build tool, it names with
the command that installs it.

`--json`: `{ ok, creel, node, lobster: { path, from, found, own, version: { commit, want, status }, lobsterfmt }, tools,
game, problems, fix }`.

<p align="center"><img src="cli/setup.svg" alt="creel doctor on a machine with no Lobster, then creel doctor --fix" width="100%"></p>

### creel update

```
creel update
```

The newest Creel. Installed by npm, it's installed again by npm (`npm install -g github:Casaide/creel`, into the same
place). A vendored copy is fetched again from its ref; a game's Creel submodule moves to its remote branch; a clone of
Creel (`npm link`) is pulled. Git only ever runs in a clone that is Creel's own, never in a folder Creel merely sits in
(nvm keeps npm's global folder inside its own git clone). It says what it moved from and to, and when the new Creel needs
another Lobster, the next command builds it.

### creel vendor

```
creel vendor [ref] [--from <repo>] [--to <dir>] [--remove]
```

Keeps Creel at a branch, tag or commit inside the game, as plain files (`vendor/creel` by default; commit them with the
game), named in `creel.json`:

```json
"creel": "vendor/creel",
"creel_vendored": { "from": "https://github.com/Casaide/creel.git", "ref": "v0.2.0", "commit": "<sha>" }
```

From then on the installed `creel` hands every command in that game to the vendored copy's own, so the command, the
MCP and the modules always match. `creel update` fetches that ref again; `creel vendor main` moves to another ref;
`--from` takes it from another repo or a local clone; `--remove` deletes the copy and goes back to the installed Creel.

## Addons and packs

### creel addons

```
creel addons [--json]
```

The addons in this Creel (`addons/`), each with its version, what it is, what it requires, and whether the game uses it.

### creel add

```
creel add <addon>
```

Puts an addon, and every addon it requires, into `creel.json` `"addons"`, which puts its folder on Lobster's import
path in every creel command and the MCP. Says which module to import where the addon needs one.

### creel pack

```
creel pack [dir] [--sign <key>]
```

A mod or content pack as a zip: `pack.json` checked (`"id"`: lower-case letters, digits and `_`; `"version"`: like
0.1.0; `"name"`; `"data"`, a folder that's there), the game's own check run if `creel.json` has `"pack_check"`
(`{pack}` in it is the pack's folder), then `dist/packs/<id>-<version>.zip` with a content hash. The same files always
make the same zip. `--sign` signs it with a key from `creel keygen`: a `.sig` beside the zip.

### creel keygen

```
creel keygen [name]
```

An ed25519 key for signing packs: `keys/<name>.key` (keep it; `keys/.gitignore` keeps it out of git) and
`keys/<name>.pub` (share it). `name` is `packs` by default. It never writes over a key.

### creel verify

```
creel verify <zip> [--key <pub>]
```

Checks a pack's signature: that the zip is unchanged since it was signed, and with `--key`, that this key signed it.
Exit 0 when it holds, 1 when it doesn't.

<p align="center"><img src="cli/packs.svg" alt="creel addons and add, then a signed pack" width="100%"></p>

## Shipping

### creel build

```
creel build [program] [--target linux|macos|windows|android|web] [--cpu <arch>] [--quick] [--zip]
```

A runnable build in `dist/<name>-<os>`: the program (`creel.json` `"main"` by default) compiled to a pak, beside
Lobster, with the folders `"ship"` lists and a launcher (`run.sh` or `run.bat`) that passes `"app"` `"args"` and then its
own arguments to the game, compiled with stack traces as `creel run` is, so a crash names its file, line and calls. The build keeps the game's layout: the program sits in the `"cwd"` folder, and a `"ship"`
entry beside it (`"../data"`) lands beside it too, where the game reads it. `--zip` makes one file to hand out (with
`ditto` on macOS, else `zip` where it's installed).

- **macOS:** the build is an app, `<title>.app`, from `"app": { "title", "id", "icon", "version" }` (a `.png` icon
  becomes the app's icon when the build runs on a Mac; a `.icns` goes as it is). The app runs the game from
  `~/Library/Application Support/<id>`, where every folder the build has is a link back into the app, so what the game
  writes (saves, caches, settings) stays there and a download opened where it is still runs. Its output goes to
  `last_run.log` there. The app isn't signed: the first time, a player opens it, then goes to System Settings, Privacy
  and Security, and presses Open Anyway.

- **Another OS:** the pak is the same for every OS, so `--target windows` needs only that OS's Lobster, named in
  `"lobster_for": { "windows": "<path>/lobster.exe" }` (its DLLs go too).
- **Android:** `--target android` makes Lobster's Android project with the game in it, as a pak and as C++ (Android
  runs no JIT), from `"android": { "id", "label", "sdk", "ndk", "version" }`. With `ANDROID_HOME` set, Gradle builds a
  debug APK into `dist/`; without, the project is ready for Android Studio. It needs Lobster's source:
  `"lobster_src"`, or the folder above Lobster's `bin/`.
- **The browser:** `--target web` makes a folder for any web host: a page, the game as WebAssembly and its files. It needs
  [Emscripten](https://emscripten.org/docs/getting_started/downloads.html) (`EMSDK`, `~/emsdk` or on the `PATH`), make,
  and Lobster's source as Android does; with ffmpeg, `.wav` sounds go as Ogg Vorbis. The first build compiles Lobster
  too. `--quick` compiles in about half the time and plays a little slower, for trying a change.
  [Building for the browser](settings.md#building-for-the-browser) has the page's settings.
- **Online play:** a game with the `net-p2p` addon gets its sidecar beside it, with the native parts for that OS and
  `--cpu`.

<p align="center"><img src="cli/build.svg" alt="creel build, then running the build" width="100%"></p>

## creel.json

Found from the current folder up, so any command works anywhere in the game.

| Key | What it is |
|---|---|
| `"name"` | The game's name. |
| `"cwd"` | The folder its programs run in, from `creel.json`'s (`"src"` for a new game). |
| `"main"` | The program `creel run` and `creel build` take by default. |
| `"check"` | The programs `creel check` compiles. |
| `"lint"` | The programs `creel lint` reads (default: `"check"`, else `"main"`). |
| `"tests"` | Test suites by name, each a command; `{lobster}` is Lobster with Creel on the import path. |
| `"addons"` | The addons it uses, `{ name: version }` (`creel add` writes it). |
| `"lobster"` | No longer used: ignored, and `creel doctor --fix` takes it out (see below). |
| `"stack_traces"` | `false`: `creel run` and `creel build` without them. |
| `"ship"` | Files and folders a build takes along, from `"cwd"`: inside it, or beside it in the game (`"../data"`). |
| `"app"` | For `creel build`: `"args"` (every start passes these first), and for macOS `"title"`, `"id"`, `"icon"`, `"version"`. |
| `"lobster_for"` | Each other OS's Lobster, for `creel build --target`. |
| `"lobster_src"`, `"android"` | For `creel build --target android`. |
| `"web"` | For `creel build --target web` ([its keys](settings.md#building-for-the-browser)). |
| `"pack_check"` | A command `creel pack` runs on a pack first; `{pack}` is its folder. |
| `"mcp"` | The MCP's settings ([mcp/README.md](../mcp/README.md)): `server`, `start_help`, `capture`, `timeout_s`, ... |
| `"creel"`, `"creel_vendored"` | A Creel of its own (`creel vendor` writes them). |

## Lobster

npm installs the `creel` command but not Lobster, which is C++ built with CMake. So the first command that needs it
(`new`, `check`, `test`, `lint`, `run`, `lobster`, `build`, `call`, `replay`) builds Creel's own: the
[fork](https://github.com/Drache93/lobster) at `LOBSTER_VERSION`, cloned and compiled with `lobsterfmt` into
`~/.creel/lobster`, a few minutes once, with a live line and the whole log in `~/.creel/logs` (its path printed first, to `tail -f`). When `LOBSTER_VERSION`
moves, the next command builds that one. Building needs git, CMake and a C++ compiler (on Linux, the X11 and OpenGL
headers too). On Windows, Lobster is built from its Visual Studio project and named with `LOBSTER`.

Nobody manages Lobster by hand: every command uses Creel's own and keeps it at `LOBSTER_VERSION`. The one way to use a
Lobster of your own (a clone you're working on) is `LOBSTER` in the environment; keeping that one at the right commit is
then yours, and doctor and every command say plainly when it's older than, or not, the one Creel needs. `unset LOBSTER`
goes back to Creel's own. Another Lobster on the machine or the `PATH`, and a `creel.json` `"lobster"`, are not looked at.

## The environment

| Variable | What it does |
|---|---|
| `LOBSTER` | A Lobster of your own, used instead of Creel's (keeping it at `LOBSTER_VERSION` is then yours). |
| `LOBSTERFMT` | The `lobsterfmt` for `creel lint` (default: beside Lobster). |
| `CREEL_HOME` | Where Creel keeps its own Lobster, the build logs and the update check (default `~/.creel`). |
| `CREEL_NO_SETUP` | Never build Lobster: a command that needs it stops and says so. For CI that brings its own. |
| `CREEL_NO_UPDATE_CHECK` | No "a newer Creel is on main" line. Otherwise a background check runs once a day. |
| `CREEL_SCRATCH` | The MCP's scratch folder (notes, saves, pictures). |
| `NO_COLOR`, `FORCE_COLOR` | Colour off, or on (`FORCE_COLOR=0`: off). |

All of them, with the settings a game sets in code, are in [settings.md](settings.md).

## Output and exit codes

What a person sees is in Creel's blue on a terminal, with marks that read without colour too: ✔ fine, ✘ wrong,
! worth knowing, • information, → a command to run next. Piped or redirected, it's the same text with no colour, and
`--json` (check, test, lint, doctor, addons) gives a program the same results. Errors go to stderr, each with what to
do next; progress (setup's, and the live line of check, test and lint) goes to stderr too, so a program's own output
stays clean, and `--json` has none.

| Exit | Means |
|---|---|
| 0 | Done, and all good. |
| 1 | It ran, and something failed: a test, a compile, lint, a signature, doctor's findings. |
| 2 | It couldn't run: a mistyped command or flag, no game here, a missing argument, Lobster that couldn't be set up. |

Other codes are the game's own, from `creel run` and `creel lobster`.

The pictures here are real runs, recorded by [`tools/demo.js`](../tools/demo.js).
