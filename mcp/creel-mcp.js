#!/usr/bin/env node
// Creel's MCP server (#196): lets an agent run a game on Creel headless while it works on it. It speaks MCP (JSON-RPC
// over stdio) to the agent and drives one headless sim, the game's own Lobster program built on src/mcp/serve.lobster,
// one request at a time. No dependencies: plain Node 18 or newer.
//
//   node creel-mcp.js <path to the game's creel-mcp.json>
//
// The config says how to run the game's sim side, and which test suites and capture command the agent may run. The agent
// can't run anything else: saves and pictures go in one scratch folder, by name only. See README.md.

'use strict'
const fs = require('fs')
const os = require('os')
const path = require('path')
const { spawn } = require('child_process')
const { addonNames, lobsterImports } = require('../bin/imports.js')
const { Viewer, Notes, frames, mapOf, viewerHtml, savedViewerHtml, voxHtml, savedBoardHtml, modelsRoot } = require('./viewer.js')
const vox = require('./vox.js')
const models = require('./models.js')
const raster = require('./raster.js')
const { GameWindow, feedLines } = require('./window.js')

const PREFIX = '@mcp '
const LINE_MAX = 900 // get_line reads at most 999 characters a line, so longer requests go in pieces
const NAME_RE = /^[A-Za-z0-9_-]{1,64}$/

function home (p) { return p.startsWith('~/') ? path.join(os.homedir(), p.slice(2)) : p }

function loadConfig (file) {
  let cfg = JSON.parse(fs.readFileSync(file, 'utf8'))
  const declared = cfg.addons !== undefined  // (a config that names its addons, even none: a game made by creel new)
  if (cfg.mcp) {  // (a game's creel.json: its "mcp" part, over the rest)
    cfg = Object.assign({}, cfg, cfg.mcp)
    delete cfg.mcp
  }
  cfg.addons = addonNames(cfg.addons)  // (by their names now, an old one too: #293)
  cfg.addons_declared = declared
  const root = path.dirname(path.resolve(file))
  cfg.root = root
  cfg.lobster = require('../bin/lobster.js').findLobster().path  // (Creel's own, or $LOBSTER)
  cfg.imports = lobsterImports(cfg.addons)  // (Creel's folders on Lobster's import path: #289)
  cfg.cwd = path.resolve(root, cfg.cwd || '.')
  cfg.scratch = path.resolve(root, home(process.env.CREEL_SCRATCH || cfg.scratch || path.join(os.tmpdir(), 'creel-mcp', String(cfg.name || path.basename(root)).replace(/[^A-Za-z0-9_-]/g, '_'))))  // (each game its own: notes, saves)
  cfg.tests = cfg.tests || {}
  cfg.timeout_s = cfg.timeout_s || 600
  if (!cfg.server) throw new Error(file + ': no "server" (the game\'s Lobster program built on src/mcp/serve.lobster)')
  if (cfg.theme !== undefined) {  // (the game's look for every page: #280)
    const errors = require('./models.js').checkGameTheme(cfg.theme)
    if (errors.length) throw new Error(file + ': ' + errors.join('; '))
  }
  fs.mkdirSync(cfg.scratch, { recursive: true })
  return cfg
}

// {lobster}, {save}, {png}, {scratch} in a configured command, and {start.<key>}: that arg of the last creel_start (a list
// joined by commas). An argument whose {start.<key>} is missing or empty is left out ("mods:{start.mods}" with no mods).
// {lobster} as an argument of its own is Lobster and then Creel's import path (vars.imports).
function fill (args, vars, start) {
  const out = []
  for (const a of args) {
    if (a === '{lobster}' && vars.imports) { out.push(vars.lobster, ...vars.imports); continue }
    let empty = false
    const v = a.replace(/\{([\w.]+)\}/g, (m, k) => {
      if (k.startsWith('start.')) {
        const x = (start || {})[k.slice(6)]
        const s = x === undefined || x === null ? '' : Array.isArray(x) ? x.join(',') : String(x)
        if (!s) empty = true
        return s
      }
      return k in vars ? vars[k] : m
    })
    if (!empty) out.push(v)
  }
  return out
}

// ---------------------------------------------------------------- the sim side: one Lobster process

class Sim {
  constructor (cfg, log) {
    this.cfg = cfg
    this.log = log
    this.proc = null
    this.waiting = new Map()
    this.nextId = 1
    this.ready = null
    this.startArgs = {}  // the last creel_start's args, for {start.<key>} in the capture command
    this.tick = 0        // the match's tick as the last reply gave it
    this.orders = []     // every order since the start, with the tick it was given at (creel_rewind plays them again)
    this.rewindable = false  // (a load breaks the chain from the start)
  }

  start () {
    if (this.proc) return this.ready
    const proc = spawn(this.cfg.lobster, (this.cfg.imports || []).concat([this.cfg.server]), { cwd: this.cfg.cwd, stdio: ['pipe', 'pipe', 'pipe'] })
    this.proc = proc
    let buf = ''
    let readyOk, readyFail
    this.ready = new Promise((resolve, reject) => { readyOk = resolve; readyFail = reject })
    const early = []
    proc.stdout.on('data', d => {
      buf += d.toString()
      let n
      while ((n = buf.indexOf('\n')) >= 0) {
        const line = buf.slice(0, n).replace(/\r$/, '')
        buf = buf.slice(n + 1)
        if (!line.startsWith(PREFIX)) { if (quiet(line)) { early.push(line); this.log(line) } continue }
        if (line[PREFIX.length] === '+') { this.piece = (this.piece || '') + line.slice(PREFIX.length + 1); continue }  // (a long reply, in pieces)
        const msg = JSON.parse((this.piece || '') + line.slice(PREFIX.length))
        this.piece = ''
        if (msg.ready) { readyOk(); continue }
        const w = this.waiting.get(msg.id)
        if (w) { this.waiting.delete(msg.id); w(msg) }
      }
    })
    let errBuf = ''
    proc.stderr.on('data', d => {  // (by whole lines, so the compiler's noise goes whole)
      errBuf += d.toString()
      const k = errBuf.lastIndexOf('\n')
      if (k < 0) return
      const t = quiet(errBuf.slice(0, k + 1))
      errBuf = errBuf.slice(k + 1)
      if (t) { early.push(t); this.log(t) }
    })
    proc.on('exit', code => {
      const why = 'the sim stopped (exit ' + code + '): ' + early.slice(-20).join('\n')
      readyFail(new Error(why))
      for (const w of this.waiting.values()) w({ ok: false, error: why })
      this.waiting.clear()
      if (this.proc === proc) this.proc = null
    })
    proc.on('error', e => readyFail(e))
    return this.ready
  }

  async request (cmd, fields) {
    await this.start()
    const id = this.nextId++
    const text = JSON.stringify(Object.assign({}, fields, { id, cmd }))
    const reply = new Promise(resolve => this.waiting.set(id, resolve))
    const lines = []
    for (let i = 0; i < text.length; i += LINE_MAX) lines.push(text.slice(i, i + LINE_MAX))
    const out = lines.map((l, i) => (i < lines.length - 1 ? '+' : '') + l).join('\n') + '\n'
    this.proc.stdin.write(out)
    return reply
  }

  stop () {
    if (!this.proc) return
    try { this.proc.stdin.end() } catch (e) {}
    const p = this.proc
    setTimeout(() => { try { p.kill() } catch (e) {} }, 2000)
    this.proc = null
  }
}

// ---------------------------------------------------------------- the tools

const VIEWER_URI = 'ui://creel/viewer'
const VOX_URI = 'ui://creel/vox'
const APP_CSP = { resourceDomains: ['https://fonts.googleapis.com', 'https://fonts.gstatic.com'] }
const ids = { type: 'array', items: { type: 'integer' } }
const filters = {
  ids,
  owner: ids,
  kind: ids,
  rect: { type: 'array', items: { type: 'integer' }, minItems: 4, maxItems: 4, description: 'x0, y0, x1, y1 in sim units (a tile is "tile" units, see creel_names)' },
  limit: { type: 'integer', description: 'at most this many (200 by default); "total" says how many matched' }
}

const RTS_TOOLS = ['creel_buildings', 'creel_players', 'creel_cell']
const strategy = (cfg) => !cfg.addons_declared || cfg.addons.includes('strategy')

function tools (cfg) {
  const t = [
    { name: 'creel_start', description: 'Start a fresh match in the headless sim: {"args": {...the game\'s own...}}. ' + (cfg.start_help || 'The args are the game\'s own.'), inputSchema: { type: 'object', properties: { args: { type: 'object' } } } },
    { name: 'creel_state', description: 'The tick, the state hash, whether a match is running, and whether it is over: winner (the winning team, -1 while it runs), defeated (per player, the tick it was defeated, 0 while it plays), over.', inputSchema: { type: 'object', properties: {} } },
    { name: 'creel_step', description: 'Run the sim for this many ticks (20 a second), then give the state (tick, hash, winner, defeated, over). It stops early on the tick the match gets a winner (over: true); a match already over steps on. With until, it stops early on the first matching event. With invariants, every tick is checked (see creel_invariants) and the run stops on the tick one breaks: broken says which, and where.', inputSchema: { type: 'object', properties: { ticks: { type: 'integer', minimum: 1, maximum: 72000 }, invariants: { type: 'boolean' }, until: { type: 'object', description: 'stop after the tick an event like this happens: kinds, a, b, c as in creel_events; the result\'s event is it, or null' }, stuck_limit: { type: 'integer', minimum: 0, description: 'ticks a walker may be held up before "stuck" breaks (0: not checked; left out, the rules\' invariants.stuck_limit)' } }, required: ['ticks'] } },
    { name: 'creel_events', description: 'What happened since the match started (the newest 20,000 kept): goods picked up, dropped, gathered, made, used and lost; built, trained, hits, deaths; packs\' own (pack:<code>). a is the unit, b the building (or cell), c the resource, n how many. Filter by kinds (names from creel_names or codes), a, b, c, since (a tick).', inputSchema: { type: 'object', properties: { kinds: { type: 'array', items: { type: ['string', 'integer'] } }, a: { type: 'integer' }, b: { type: 'integer' }, c: { type: 'integer' }, since: { type: 'integer' }, limit: { type: 'integer' } } } },
    { name: 'creel_invariants', description: 'Check the invariants now: the engine\'s (columns, ids, on_map, carry, stock, holds, jobs, solid, stuck) and the packs\' own (a Lua invariants() hook). broken is "" while all hold.', inputSchema: { type: 'object', properties: {} } },
    { name: 'creel_pack_tests', description: 'Run a pack\'s own tests (its data/tests/*.lua: docs/lua.md), each in a fresh match from args (as creel_start\'s), with every invariant checked each tick. tests is a line a test, "ok <name>" or "FAIL <name>: why"; failed counts them. The last test\'s match is left running.', inputSchema: { type: 'object', properties: { pack: { type: 'string' }, args: { type: 'object' } }, required: ['pack'] } },
    { name: 'creel_names', description: 'Unit types, building types, resources and order names by index, the tile size and the map size. Kinds and resources elsewhere are these indexes.', inputSchema: { type: 'object', properties: {} } },
    { name: 'creel_units', description: 'Units with their state (position, task, target, carry, hp, ...), filtered.', inputSchema: { type: 'object', properties: filters } },
    { name: 'creel_buildings', description: 'Buildings and sites with their state (cell, done, progress, what they hold, want and have coming), filtered.', inputSchema: { type: 'object', properties: filters } },
    { name: 'creel_players', description: 'Each player\'s population and stock.', inputSchema: { type: 'object', properties: {} } },
    { name: 'creel_cell', description: 'One map cell: its navigation area, the building on it, and the addons\' cell columns (the strategy addon\'s resource and amount).', inputSchema: { type: 'object', properties: { cx: { type: 'integer' }, cy: { type: 'integer' } }, required: ['cx', 'cy'] } },
    { name: 'creel_order', description: 'Give a player\'s order, as a player would. It runs when every order runs (runs_at). a, b, c, d are the order\'s own values (a point in sim units, a building type, a target id, ...). command "input" sets what the player holds instead (input state: ids its axes, a its buttons), as their stick and keys would.', inputSchema: { type: 'object', properties: { player: { type: 'integer' }, command: { type: ['string', 'integer'], description: 'an order name from creel_names, or a code' }, ids, a: { type: 'integer' }, b: { type: 'integer' }, c: { type: 'integer' }, d: { type: 'integer' }, queue: { type: 'integer' } }, required: ['player', 'command'] } },
    { name: 'creel_save', description: 'Save the match under a name (letters, digits, - and _), in the server\'s scratch folder.', inputSchema: { type: 'object', properties: { name: { type: 'string' } }, required: ['name'] } },
    { name: 'creel_load', description: 'Load a match saved with creel_save.', inputSchema: { type: 'object', properties: { name: { type: 'string' } }, required: ['name'] } },
    { name: 'creel_schema', description: 'What this build has, in the engine\'s words: its systems in the order a tick runs them and who added each (core, an addon, the game), the event kinds, the Lua functions and who added each (and whether it changes the sim), the commands, the query masks, the tick rate, the tile and the map size.', inputSchema: { type: 'object', properties: {} } },
    { name: 'creel_query', description: 'Ask the colliders, as any engine\'s physics answers: shape "ray" (x0, y0 to x1, y1: every hit, nearest first, with where and the surface normal in 1/65536ths), "cast" (the same, a circle of radius r swept along), "circle" (x, y, r: the ids it overlaps) or "box" (x0, y0, x1, y1). Sim units (creel_schema\'s tile a tile). mask: what to look at (creel_schema\'s masks, summed or listed; all by default); skip: an id to leave out.', inputSchema: { type: 'object', properties: { shape: { type: 'string', enum: ['ray', 'cast', 'circle', 'box'] }, x0: { type: 'integer' }, y0: { type: 'integer' }, x1: { type: 'integer' }, y1: { type: 'integer' }, x: { type: 'integer' }, y: { type: 'integer' }, r: { type: 'integer' }, mask: { type: 'array', items: { type: 'integer' } }, skip: { type: 'integer' } }, required: ['shape'] } },
    { name: 'creel_entity', description: 'Any entity by id, whatever it is (a unit, a building or a body): what, where, whose, who commands it (controller, -1: its owner), what it rides (attached_to, 0: nothing), and its own fields.', inputSchema: { type: 'object', properties: { id: { type: 'integer' } }, required: ['id'] } },
    { name: 'creel_column', description: 'One column of state across the match, by name: every unit\'s (or building\'s, body\'s, player\'s, cell\'s) value, as [id, value] pairs. creel_schema lists the columns, with who owns each (core, an addon, the game, a pack).', inputSchema: { type: 'object', properties: { name: { type: 'string' }, per: { type: 'string', enum: ['unit', 'building', 'body', 'player', 'cell'] }, ids, limit: { type: 'integer' } }, required: ['name'] } },
    { name: 'creel_bodies', description: 'Bodies (entities that fly: shots, probes, anything a script spawns) with position, velocity, radius, life and mask, filtered.', inputSchema: { type: 'object', properties: filters } },
    { name: 'creel_eval', description: 'Run Lua against the sim as it is now, read-only (the Lua API\'s and core\'s functions; any that would change the sim fail), and give what it returns. A bare expression is returned as is: "raycast(0, 0, 9000, 0)", "#overlap_circle(5000, 5000, 2000)". For questions, not moves: orders go through creel_order.', inputSchema: { type: 'object', properties: { code: { type: 'string' } }, required: ['code'] } },
    { name: 'creel_viewer', description: 'Open the viewer: a page on this machine that plays the match as the agent runs it (pan, zoom, a timeline back to the start), where the person can pause, click a unit or a spot and leave a note. Gives its address to share with the person; a client that shows MCP Apps shows it inline. With save, it instead writes the viewer as one HTML file with the match so far recorded in it (no server needed), for a person who can\'t reach this machine: publish or send the file.', inputSchema: { type: 'object', properties: { save: { type: 'string', description: 'a name (letters, digits, - and _): the page is written to the scratch folder as <name>.html and its path given' } } }, _meta: { ui: { resourceUri: VIEWER_URI } } },
    { name: 'creel_notes', description: 'The notes the person left on the viewer: what they said, the tick, the spot (x, y in sim units), what they picked (an entity id) and a picture of what they saw. New ones by default (they\'re then marked read); all with all. To see the moment, creel_rewind to its tick.', inputSchema: { type: 'object', properties: { all: { type: 'boolean' } } } },
    { name: 'creel_note_reply', description: 'Answer a note: the person sees the reply under it on the viewer. done marks it handled.', inputSchema: { type: 'object', properties: { id: { type: 'integer' }, text: { type: 'string' }, done: { type: 'boolean' } }, required: ['id'] } },
    { name: 'creel_rewind', description: 'Go back to a tick: the match starts again from the same args and every order is given again at its tick, so it\'s exactly the match as it was there (the sim is deterministic). Orders after that tick are dropped. Not after a creel_load.', inputSchema: { type: 'object', properties: { tick: { type: 'integer', minimum: 0 } }, required: ['tick'] } },
    { name: 'creel_clip', description: 'A picture of the match over time: frames recorded as it ran, from tick from to tick to, top-down side by side (terrain, buildings as boxes, units as dots in their owner\'s colour). For a quick look at what happened without the game\'s own drawing.', inputSchema: { type: 'object', properties: { from: { type: 'integer' }, to: { type: 'integer' }, count: { type: 'integer', minimum: 1, maximum: 12 } } } },
    { name: 'creel_vox', description: 'A voxel model (a MagicaVoxel .vox in the game\'s folder) as pictures: iso, front, side and top, side by side, with its size, voxel count and objects. turn: quarter turns about the up axis first. Without a file, the .vox files there. A client that shows MCP Apps also shows the model in 3D, where the person can turn it, click a voxel and leave a note (it reaches creel_notes with the file and the voxel). The viewer\'s address has it too, at /vox.', inputSchema: { type: 'object', properties: { file: { type: 'string', description: 'a path from the game\'s folder, as creel_vox lists them' }, turn: { type: 'integer', minimum: 0, maximum: 3 }, size: { type: 'integer', minimum: 120, maximum: 512 } } }, _meta: { ui: { resourceUri: VOX_URI } } },
    { name: 'creel_models', description: 'Show the person 3D models to look at and compare: a board (strict JSON, "creel": "models/1") of groups of items, each item a face mesh (verts [[x,y,z]], faces as vertex loops, a material per face, optional normals and labelled pins; x right, y up, z forward), with materials (fill, edge, shade, bias), views, picks and a theme. Give file (a .models.json in the game\'s folder) or board (inline; kept as scratch:<name>). A board that isn\'t right comes back as every problem by its JSON path. A good one comes back as a picture (a row a group, from view or the first view; every: each item in every view) and, in a client that shows MCP Apps, the models page shows it: drag to turn, views, labels, full screen, a pick per group and notes, which reach creel_notes. save writes the board as one HTML page for a person who can\'t reach this machine. With nothing, the boards and .vox files there are listed. See mcp/README.md for the spec.', inputSchema: { type: 'object', properties: { file: { type: 'string', description: 'a .models.json path from the game\'s folder, or scratch:<name>' }, board: { type: 'object', description: 'a board inline: {"creel": "models/1", "title", "groups": [{"id", "title", "pick", "items": [{"id", "name", "mesh": {"verts", "faces", "materials"?, "normals"?, "pins"?}}]}], "materials"?, "meshes"?, "views"?, "theme"?, "light"?, "scale"?, "picks"?}' }, name: { type: 'string', description: 'the name an inline board is kept under (letters, digits, - and _)' }, view: { type: 'string', description: 'which view the picture is from (a view\'s id)' }, every: { type: 'boolean' }, size: { type: 'integer', minimum: 100, maximum: 400 }, save: { type: 'string', description: 'a name: the board is written to the scratch folder as <name>.html, one file with no server' } } }, _meta: { ui: { resourceUri: VOX_URI } } },
    { name: 'creel_models_data', description: 'A board, checked (for the models app).', inputSchema: { type: 'object', properties: { file: { type: 'string' } }, required: ['file'] }, _meta: { ui: { visibility: ['app'] } } },
    { name: 'creel_vox_list', description: 'The game\'s .vox files and boards (for the models app).', inputSchema: { type: 'object', properties: {} }, _meta: { ui: { visibility: ['app'] } } },
    { name: 'creel_vox_data', description: 'A model\'s visible voxels (for the vox app).', inputSchema: { type: 'object', properties: { file: { type: 'string' } }, required: ['file'] }, _meta: { ui: { visibility: ['app'] } } },
    { name: 'creel_map', description: 'The viewer\'s map (for the viewer app).', inputSchema: { type: 'object', properties: {} }, _meta: { ui: { visibility: ['app'] } } },
    { name: 'creel_frames', description: 'The viewer\'s recorded frames from a tick (for the viewer app).', inputSchema: { type: 'object', properties: { since: { type: 'integer' } } }, _meta: { ui: { visibility: ['app'] } } },
    { name: 'creel_note', description: 'Leave a note on the match (for the viewer app).', inputSchema: { type: 'object', properties: { tick: { type: 'integer' }, x: { type: 'integer' }, y: { type: 'integer' }, entity: { type: 'integer' }, what: { type: 'string' }, text: { type: 'string' }, image: { type: 'string' } }, required: ['text'] }, _meta: { ui: { visibility: ['app'] } } },
    { name: 'creel_note_list', description: 'Every note and its reply (for the viewer app).', inputSchema: { type: 'object', properties: {} }, _meta: { ui: { visibility: ['app'] } } },
    { name: 'creel_restart', description: 'Stop the sim process; the next call starts a fresh one (after a code or data change).', inputSchema: { type: 'object', properties: {} } }
  ]
  t.push({ name: 'creel_window', description: 'Open the game\'s real window to play it with keys, mouse and a gamepad (creel_input), as a player would: menus, the HUD, pad navigation. On a machine with Xvfb it runs on a virtual display of its own; otherwise it opens on the screen, but never moves the machine\'s own mouse or takes its keyboard. Waits for its first frames (a game that bakes art first takes a while). close: true ends it. ' + (cfg.window_help || ''), inputSchema: { type: 'object', properties: { args: { type: 'object', description: 'the game\'s own options, as key: value (key:value on its command line)' }, size: { type: 'array', items: { type: 'integer', minimum: 320, maximum: 3840 }, minItems: 2, maxItems: 2, description: 'the virtual display, [w, h] (default [1280, 800])' }, close: { type: 'boolean' } } } })
  t.push({ name: 'creel_input', description: 'Play the open window: steps done in order, a frame apart where needed, with the pictures the shot steps took. A step is one of {"key": "escape"} (a press; "down": true or false to hold or let go), {"text": "hello"}, {"move": [x, y]}, {"click": [x, y], "button": 1 (2 middle, 3 right)}, {"wheel": 1}, {"pad": "on"} (plug in a gamepad first), {"pad": "a"} (b x y start back guide dpup dpdown dpleft dpright leftshoulder rightshoulder leftstick rightstick; down as for keys), {"axis": 0, "value": -1 to 1} (0 leftx, 1 lefty, 2 rightx, 3 righty, 4 and 5 the triggers, 0 to 1), {"frames": 30} (wait), {"shot": "name"} (a picture of the next frame). Spots are pixels of the picture. Keys by SDL name: a, space, return, escape, tab, backspace, up, left shift, f1.', inputSchema: { type: 'object', properties: { steps: { type: 'array', items: { type: 'object' } }, timeout_s: { type: 'integer', minimum: 1, maximum: 600 } }, required: ['steps'] } })
  if (cfg.capture) t.push({ name: 'creel_capture', description: 'A picture of the match as it is now, drawn by the game. ' + (cfg.capture_help || ''), inputSchema: { type: 'object', properties: { args: { type: 'object', description: 'the capture\'s own options' } } } })
  const suites = Object.keys(cfg.tests)
  if (suites.length) t.push({ name: 'creel_run_tests', description: 'Run one of the game\'s test suites and give its result and the end of its output. Suites: ' + suites.join(', ') + '.', inputSchema: { type: 'object', properties: { suite: { type: 'string', enum: suites } }, required: ['suite'] } })
  // The strategy addon's own views (buildings, a player's stock, a cell's road and resource) only for a game that takes it, or
  // one whose config doesn't say which addons it takes (#268).
  return t.filter((x) => strategy(cfg) || !RTS_TOOLS.includes(x.name))
}

// Lobster's advice to declare a global that's never reassigned with let: hundreds of lines on every compile, about globals
// games may reassign (a save's load does), so it's left out of what the agent and its log see (#266).
const quiet = (s) => String(s).replace(/^[^\n]*: warning: use `let` to declare `[^`\n]*`\r?(\n|$)/gm, '')

function run (args, cwd, timeoutS) {
  return new Promise(resolve => {
    const p = spawn(args[0], args.slice(1), { cwd, stdio: ['ignore', 'pipe', 'pipe'] })
    let out = ''
    p.stdout.on('data', d => { out += d })
    p.stderr.on('data', d => { out += d })
    const timer = setTimeout(() => { p.kill(); out += '\n(stopped after ' + timeoutS + ' s)' }, timeoutS * 1000)
    p.on('error', e => { clearTimeout(timer); resolve({ code: -1, out: String(e) }) })
    p.on('exit', code => { clearTimeout(timer); resolve({ code, out: quiet(out) }) })
  })
}

// The boards an agent sent inline, as scratch:<name>.
function keptBoards (cfg) {
  try { return fs.readdirSync(path.join(cfg.scratch, 'boards')).filter((f) => f.endsWith(models.EXT)).sort().map((f) => 'scratch:' + f.slice(0, -models.EXT.length)) } catch (e) { return [] }
}

function text (v, isError) { return { content: [{ type: 'text', text: typeof v === 'string' ? v : JSON.stringify(v) }], isError: !!isError } }

async function call (cfg, sim, name, a) {
  a = a || {}
  if (RTS_TOOLS.includes(name) && !strategy(cfg)) return text('no tool "' + name + '": it\'s the strategy addon\'s, and this game doesn\'t take it', true)
  const simCall = async (cmd, fields) => {
    const r = await sim.request(cmd, fields)
    if (r.ok && r.result && typeof r.result.tick === 'number') sim.tick = r.result.tick
    return r.ok ? text(r.result) : text(r.error, true)
  }
  const notes = () => { if (!sim.notes) sim.notes = new Notes(cfg.scratch); return sim.notes }
  const savePath = n => {
    if (!NAME_RE.test(n || '')) throw new Error('a save name is letters, digits, - and _ only')
    return path.join(cfg.scratch, n + '.save')
  }
  switch (name) {
    case 'creel_start': {
      const r = await simCall('start', { args: a.args || {} })
      if (!r.isError) { sim.startArgs = a.args || {}; sim.orders = []; sim.rewindable = true; sim.tick = 0 }
      return r
    }
    case 'creel_pack_tests': {
      const r = await simCall('pack_tests', { pack: a.pack, args: a.args || {} })
      if (!r.isError) { sim.startArgs = a.args || {}; sim.rewindable = false }
      return r
    }
    case 'creel_state': return simCall('state', {})
    case 'creel_step': {
      const q = { ticks: a.ticks, invariants: !!a.invariants }
      if (a.stuck_limit !== undefined) q.stuck_limit = a.stuck_limit  // (else the rules' invariants.stuck_limit)
      if (a.until) q.until = a.until
      return simCall('step', q)
    }
    case 'creel_events': return simCall('events', a)
    case 'creel_invariants': return simCall('invariants', {})
    case 'creel_names': return simCall('names', {})
    case 'creel_units': return simCall('units', a)
    case 'creel_buildings': return simCall('buildings', a)
    case 'creel_players': return simCall('players', {})
    case 'creel_cell': return simCall('cell', a)
    case 'creel_schema': {
      const r = await sim.request('schema', {})
      if (!r.ok) return text(r.error, true)
      r.result.addons = cfg.addons || []
      return text(r.result)
    }
    case 'creel_query': return simCall('query', a)
    case 'creel_entity': return simCall('entity', { entity: a.id })
    case 'creel_bodies': return simCall('bodies', a)
    case 'creel_column': return simCall('column', a)
    case 'creel_eval': return simCall('eval', { code: String(a.code || '') })
    case 'creel_order': {
      const at = sim.tick
      const r = await simCall('order', a)
      if (!r.isError) sim.tick = at  // (an order's reply gives the tick it runs at, not now)
      if (!r.isError) sim.orders.push({ tick: at, q: a })
      return r
    }
    case 'creel_save': return simCall('save', { path: savePath(a.name) })
    case 'creel_load': {
      const r = await simCall('load', { path: savePath(a.name) })
      if (!r.isError) sim.rewindable = false
      return r
    }
    case 'creel_rewind': {
      if (!sim.rewindable) return text('no match to rewind: creel_rewind works from a creel_start, not after a creel_load or pack tests', true)
      const target = Math.max(0, Math.floor(Number(a.tick) || 0))
      const keep = sim.orders.filter((o) => o.tick < target)
      let r = await sim.request('start', { args: sim.startArgs })
      if (!r.ok) return text('the match didn\'t start again: ' + r.error, true)
      let now = 0
      const stepTo = async (t) => {
        while (now < t) {
          const n = Math.min(72000, t - now)
          const s = await sim.request('step', { ticks: n, invariants: false })
          if (!s.ok) throw new Error(s.error)
          now = s.result.tick
        }
      }
      for (const o of keep) {
        await stepTo(o.tick)
        const g = await sim.request('order', o.q)
        if (!g.ok) return text('an order didn\'t give again at tick ' + o.tick + ': ' + g.error, true)
      }
      await stepTo(target)
      sim.orders = keep
      sim.tick = now
      r = await sim.request('state', {})
      return text(Object.assign({ orders_replayed: keep.length }, r.ok ? r.result : {}))
    }
    case 'creel_viewer': {
      if (a.save !== undefined) {
        if (!NAME_RE.test(String(a.save))) return text('a page name is letters, digits, - and _ only', true)
        const m = await mapOf(sim, cfg)
        if (m.waiting) return text('no match to save: creel_start one first', true)
        const f = await frames(sim, 0)
        const file = path.join(cfg.scratch, a.save + '.html')
        fs.writeFileSync(file, savedViewerHtml({ map: m, frames: f.frames, notes: notes().all, theme: cfg.theme }))
        return text({ file, frames: f.frames.length, ticks: [f.frames.length ? parseInt(f.frames[0].slice(1)) : 0, sim.tick], bytes: fs.statSync(file).size })
      }
      if (!sim.viewer) sim.viewer = new Viewer(cfg, sim, notes(), () => {})
      const url = await sim.viewer.start()
      return text({ url, models: url + 'vox', how: 'Open it in a browser on this machine. Click the map to pause and pick; write a note; it reaches creel_notes. The models page turns the game\'s .vox models in 3D, with notes on a voxel.' })
    }
    case 'creel_notes': {
      const list = notes().all.filter((n) => a.all || n.status === 'open')
      const content = [{ type: 'text', text: JSON.stringify({ notes: list.map(({ image, ...n }) => n), open_left: 0 }) }]
      for (const n of list.slice(-6)) {
        if (n.image && fs.existsSync(n.image)) {
          content.push({ type: 'text', text: 'Note #' + n.id + ', tick ' + n.tick + ', what the person saw:' })
          content.push({ type: 'image', data: fs.readFileSync(n.image).toString('base64'), mimeType: 'image/png' })
        }
      }
      for (const n of list) if (n.status === 'open') notes().reply(n.id, undefined, false)
      return { content }
    }
    case 'creel_note_reply': return text(notes().reply(Math.floor(Number(a.id)), a.text, !!a.done))
    case 'creel_note': return text({ id: notes().add(a).id })
    case 'creel_note_list': return text({ notes: notes().public() })
    case 'creel_vox': {
      const root = modelsRoot(cfg)
      if (!a.file) {
        const files = vox.listVox(root, 2000)
        return { content: [{ type: 'text', text: JSON.stringify({ files, folder: root }) }], structuredContent: { files } }
      }
      const m = vox.readVox(root, a.file)
      const size = Math.min(512, Math.max(120, Math.floor(Number(a.size) || 300)))
      const info = { file: a.file, size: m.size, min: m.min, voxels: m.voxels.length / 4, models: m.models.length, objects: m.objects.map((o) => o.name + ' (' + o.count + ')'), views: 'iso, front, side, top, left to right' }
      if (sim.viewer && sim.viewer.url) info.page = sim.viewer.url + 'vox?file=' + encodeURIComponent(a.file)
      return { content: [{ type: 'text', text: JSON.stringify(info) }, { type: 'image', data: vox.voxSheet(m, size, Math.floor(Number(a.turn) || 0)).toString('base64'), mimeType: 'image/png' }], structuredContent: { file: a.file } }
    }
    case 'creel_vox_list': return text({ files: vox.listVox(modelsRoot(cfg), 2000), boards: models.listBoards(modelsRoot(cfg), 500).concat(keptBoards(cfg)) })
    case 'creel_models_data': {
      const b = models.readBoard(modelsRoot(cfg), cfg.scratch, a.file)
      const errors = models.checkBoard(b)
      return errors.length ? text({ errors }, true) : text({ file: a.file, board: b })
    }
    case 'creel_models': {
      const root = modelsRoot(cfg)
      let ref = a.file
      let b
      if (a.board !== undefined) {
        const nm = a.name === undefined ? 'board' : String(a.name)
        if (!NAME_RE.test(nm)) return text('a board\'s name is letters, digits, - and _ only', true)
        b = a.board
        const errors = models.checkBoard(b)
        if (errors.length) return text({ errors, spec: 'mcp/README.md#models-boards' }, true)
        ref = models.keepBoard(cfg.scratch, nm, b)
      } else if (ref) {
        b = models.readBoard(root, cfg.scratch, ref)
        const errors = models.checkBoard(b)
        if (errors.length) return text({ file: ref, errors, spec: 'mcp/README.md#models-boards' }, true)
      } else {
        const boards = models.listBoards(root, 500).concat(keptBoards(cfg))
        return { content: [{ type: 'text', text: JSON.stringify({ boards, vox: vox.listVox(root, 2000), folder: root }) }], structuredContent: { boards } }
      }
      const board = models.resolveBoard(b, cfg.theme)
      const info = Object.assign({ file: ref }, models.summary(board))
      if (a.save !== undefined) {
        if (!NAME_RE.test(String(a.save))) return text('a page name is letters, digits, - and _ only', true)
        const file = path.join(cfg.scratch, a.save + '.html')
        fs.writeFileSync(file, savedBoardHtml(cfg, ref, b, notes().public().filter((n) => n.model === ref)))
        info.saved = { file, bytes: fs.statSync(file).size }
      }
      if (sim.viewer && sim.viewer.url) info.page = sim.viewer.url + 'vox?board=' + encodeURIComponent(ref)
      const sheet = models.boardSheet(board, { view: a.view, every: !!a.every, size: a.size })
      info.picture = (a.every ? 'a row an item, a column a view (' + board.views.map((v) => v.id).join(', ') + ')' : 'a row a group, its items left to right') + ', each ' + sheet.size + ' px'
      return { content: [{ type: 'text', text: JSON.stringify(info) }, { type: 'image', data: sheet.png.toString('base64'), mimeType: 'image/png' }], structuredContent: { board: ref } }
    }
    case 'creel_vox_data': return text(vox.voxData(vox.readVox(modelsRoot(cfg), a.file)))
    case 'creel_map': return text(await mapOf(sim, cfg))
    case 'creel_frames': return text(await frames(sim, a.since))
    case 'creel_clip': {
      const m = await mapOf(sim, cfg)
      if (m.waiting) return text('no match yet: start one first', true)
      const from = Math.max(0, Math.floor(Number(a.from) || 0))
      const got = await frames(sim, from)
      let fs_ = (got.frames || []).map((f) => raster.parseFrame(f))
      if (a.to !== undefined) fs_ = fs_.filter((f) => f.tick <= Number(a.to))
      if (!fs_.length) return text('no frames recorded from tick ' + from, true)
      const count = Math.min(12, Math.max(1, Math.floor(Number(a.count) || 6)))
      const picks = []
      for (let k = 0; k < count; k++) picks.push(fs_[Math.round(k * (fs_.length - 1) / Math.max(1, count - 1))])
      const uniq = picks.filter((f, k) => picks.indexOf(f) === k)
      const cols = Math.min(3, uniq.length)
      const png = raster.contactSheet(m, uniq, 320, cols)
      return { content: [{ type: 'text', text: 'Ticks ' + uniq.map((f) => f.tick).join(', ') + ', left to right, top to bottom.' }, { type: 'image', data: png.toString('base64'), mimeType: 'image/png' }] }
    }
    case 'creel_restart': sim.stop(); return text('stopped; the next call starts a fresh sim')
    case 'creel_window': {
      if (!sim.window) sim.window = new GameWindow(cfg, () => {})
      if (a.close) return text(sim.window.close() ? 'closed' : 'no window was open')
      const extra = Object.entries(a.args || {}).map(([k, v]) => String(k) + ':' + String(v)).filter(s => /^[\w.,:|-]+$/.test(s))
      const size = Array.isArray(a.size) && a.size.length === 2 ? a.size.map((v) => Math.max(320, Math.min(3840, Math.round(+v) || 0))) : [1280, 800]
      const err = await sim.window.open(extra, size, cfg.timeout_s)
      if (err) return text(err, true)
      return text('open' + (sim.window.virtual ? ' on a virtual ' + size.join('x') + ' display' : ' on the screen') + '; creel_input to play it')
    }
    case 'creel_input': {
      if (!sim.window) return text('no window: creel_window first', true)
      const f = feedLines(a.steps, cfg.scratch)
      if (f.error) return text(f.error, true)
      for (const s of f.shots) { try { fs.unlinkSync(s) } catch (e) {} }
      const r = await sim.window.send(f.lines, a.timeout_s || 120)
      if (r.error) return text(r.error, true)
      const content = [{ type: 'text', text: JSON.stringify({ frame: r.frame, errors: r.said.length ? r.said : undefined }) }]
      for (const s of f.shots) {
        if (fs.existsSync(s)) content.push({ type: 'image', data: fs.readFileSync(s).toString('base64'), mimeType: 'image/png' })
        else content.push({ type: 'text', text: 'no picture for ' + path.basename(s) })
      }
      return { content, isError: r.said.length > 0 }
    }
    case 'creel_capture': {
      if (!cfg.capture) break
      const save = path.join(cfg.scratch, '_capture.save')
      const replay = path.join(cfg.scratch, '_capture.replay.json')
      const png = path.join(cfg.scratch, '_capture.png')
      try { fs.unlinkSync(png) } catch (e) {}
      if (cfg.capture.some((c) => c.includes('{replay}'))) {  // (the match as its start and orders, for a game with no saves: #266)
        if (!sim.proc) return text('no match: creel_start one first', true)
        if (!sim.rewindable) return text('a capture by replay needs a match from creel_start, not a creel_load or pack tests', true)
        fs.writeFileSync(replay, JSON.stringify({ args: sim.startArgs, orders: sim.orders.map((o) => ({ tick: o.tick, order: o.q })), tick: sim.tick }))
      }
      if (cfg.capture.some((c) => c.includes('{save}'))) {
        const r = await sim.request('save', { path: save })
        if (!r.ok) return text(r.error, true)
      }
      const extra = Object.entries(a.args || {}).map(([k, v]) => String(k) + ':' + String(v)).filter(s => /^[\w.,:-]+$/.test(s))
      const res = await run(fill(cfg.capture, { lobster: cfg.lobster, imports: cfg.imports, save, replay, png, tick: String(sim.tick), scratch: cfg.scratch }, sim.startArgs).concat(extra), cfg.cwd, cfg.timeout_s)
      if (!fs.existsSync(png)) return text('no picture (exit ' + res.code + '): ' + res.out.slice(-2000), true)
      return { content: [{ type: 'image', data: fs.readFileSync(png).toString('base64'), mimeType: 'image/png' }] }
    }
    case 'creel_run_tests': {
      const suite = cfg.tests[a.suite]
      if (!suite) return text('no suite "' + a.suite + '"', true)
      const res = await run(fill(suite, { lobster: cfg.lobster, imports: cfg.imports, scratch: cfg.scratch }), cfg.cwd, cfg.timeout_s)
      return text({ suite: a.suite, exit: res.code, passed: res.code === 0, tail: res.out.split('\n').filter(l => !/warning/.test(l)).slice(-40).join('\n') }, res.code !== 0)
    }
  }
  return text('no tool "' + name + '"', true)
}

// ---------------------------------------------------------------- MCP over stdio

function main () {
  const file = process.argv[2] || 'creel-mcp.json'
  const cfg = loadConfig(file)
  const log = s => process.stderr.write(String(s).replace(/\n?$/, '\n'))
  const sim = new Sim(cfg, log)
  const send = m => process.stdout.write(JSON.stringify(m) + '\n')
  let buf = ''
  let queue = Promise.resolve()
  process.stdin.on('data', d => {
    buf += d.toString()
    let n
    while ((n = buf.indexOf('\n')) >= 0) {
      const line = buf.slice(0, n).trim()
      buf = buf.slice(n + 1)
      if (!line) continue
      let msg
      try { msg = JSON.parse(line) } catch (e) { send({ jsonrpc: '2.0', id: null, error: { code: -32700, message: 'parse error' } }); continue }
      // One at a time, in order: the sim is one process and its state moves on with each call.
      queue = queue.then(() => handle(msg)).catch(e => log(e.stack || e))
    }
  })
  for (const sig of ['SIGTERM', 'SIGINT', 'SIGHUP']) process.on(sig, () => process.exit(0))  // (so an open window ends with it)
  process.stdin.on('end', () => { queue.then(() => { sim.stop(); if (sim.viewer) sim.viewer.stop(); if (sim.window) sim.window.close(); process.exit(0) }) })

  async function handle (msg) {
    const reply = result => { if (msg.id !== undefined) send({ jsonrpc: '2.0', id: msg.id, result }) }
    const fail = (code, message) => { if (msg.id !== undefined) send({ jsonrpc: '2.0', id: msg.id, error: { code, message } }) }
    switch (msg.method) {
      case 'initialize':
        return reply({
          protocolVersion: (msg.params && msg.params.protocolVersion) || '2025-06-18',
          capabilities: { tools: {}, resources: {} },
          serverInfo: { name: 'creel' + (cfg.name ? '-' + cfg.name : ''), version: '0.1.0' },
          instructions: cfg.instructions || 'A headless match of a game on Creel. creel_start, then creel_step and the queries; creel_names maps kinds and resources to names.'
        })
      case 'ping': return reply({})
      case 'tools/list': return reply({ tools: tools(cfg) })
      case 'resources/list': return reply({ resources: [
        { uri: VIEWER_URI, name: 'Creel viewer', description: 'The match as the agent runs it, with notes for the agent', mimeType: 'text/html;profile=mcp-app' },
        { uri: VOX_URI, name: 'Creel models', description: 'The game\'s voxel models and models boards in 3D, to turn and compare, with picks and notes for the agent', mimeType: 'text/html;profile=mcp-app' }
      ] })
      case 'resources/read': {
        const uri = msg.params && msg.params.uri
        const page = { [VIEWER_URI]: viewerHtml, [VOX_URI]: voxHtml }[uri]
        if (!page) return fail(-32002, 'no resource ' + uri)
        return reply({ contents: [{ uri, mimeType: 'text/html;profile=mcp-app', text: page('app', cfg), _meta: { ui: { prefersBorder: true, csp: APP_CSP } } }] })
      }
      case 'tools/call': {
        const p = msg.params || {}
        try { return reply(await call(cfg, sim, p.name, p.arguments)) } catch (e) { return reply(text(String(e.message || e), true)) }
      }
      default:
        if (msg.id === undefined) return // a notification
        return fail(-32601, 'no method ' + msg.method)
    }
  }
}

if (require.main === module) main()
module.exports = { loadConfig, tools, fill, quiet, Sim }
