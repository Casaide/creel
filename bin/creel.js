#!/usr/bin/env node
// creel: one command for a game on Creel (#264). Node 18 or newer; paparam parses its command line.
//
// `creel --help` lists the commands and `creel <command> --help` explains one; the definitions are at the bottom of this
// file, beside what each runs. What a person sees goes through ui.js (Creel's blue, marks that read without colour, next
// steps); --json gives the same results to a program instead.
//
// Creel is installed once (npm install -g github:Casaide/creel, or npm link in a clone) and games use that copy. A game
// that keeps its own (creel vendor) names it in creel.json's "creel", and the installed creel hands every command to
// that copy's, so the command, the MCP and the modules always match (#289). Each Lobster run gets --import for Creel's
// src and the game's addons, so a game's sources need no import from "../creel/..." lines.
//
// npm can't install Lobster, so the first command that needs it builds Creel's own: the fork at LOBSTER_VERSION, into
// ~/.creel/lobster (lobster.js), and keeps it at LOBSTER_VERSION from then on. Nobody manages Lobster by hand: LOBSTER
// in the environment is the one way to use another. `creel doctor` says what's found where; `--fix` sets it up.
//
// The game's creel.json (found from the current folder up):
//   { "name": "my-game", "cwd": "src",
//     "main": "game.lobster", "check": ["game.lobster", "mcp_server.lobster"], "lint": ["game.lobster"],
//     "tests": { "sim": ["{lobster}", "test_sim.lobster"] },
//     "addons": { "synth": "0.1.0" },
//     "ship": ["data", "../assets"], "app": { "title": "My Game", "id": "com.example.game", "args": ["menu"] }, "lobster_for": { "windows": "~/lobster-win/lobster.exe" }, "pack_check": ["{lobster}", "check_pack.lobster", "{pack}"],
//     "mcp": { "server": "mcp_server.lobster", "start_help": "...", "capture": [...] } }
// An old "lobster" key is ignored (doctor --fix takes it out). "creel": "vendor/creel" with
// "creel_vendored": { "from", "ref", "commit" } is a vendored Creel (creel vendor writes both).
'use strict'
const fs = require('fs')
const os = require('os')
const path = require('path')
const { spawnSync, spawn } = require('child_process')

const { CREEL, RENAMED, addonNames, lobsterImports, withImports } = require('./imports.js')
const L = require('./lobster.js')
const { create, progress, closest } = require('./ui.js')
const REPO = 'https://github.com/Casaide/creel.git'
const VERSION = JSON.parse(fs.readFileSync(path.join(CREEL, 'package.json'), 'utf8')).version
const home = (p) => (p && p.startsWith('~/') ? path.join(os.homedir(), p.slice(2)) : p)

const u = create(process.stdout)  // (what a command prints)
const ue = create(process.stderr)  // (errors, and setup's progress, which mustn't mix into a program's output)
const say = (s = '') => process.stdout.write(s + '\n')

// A problem the person can act on: the bail handler prints it with its next steps, and creel exits 2.
class Stop extends Error {
  constructor (message, next = []) { super(message); this.next = next }
}
// next: [command, why] pairs (or plain strings of advice).
const die = (message, ...next) => { throw new Stop(message, next) }

function findProject (from) {
  let dir = path.resolve(from)
  for (;;) {
    const f = path.join(dir, 'creel.json')
    if (fs.existsSync(f)) return f
    const up = path.dirname(dir)
    if (up === dir) return null
    dir = up
  }
}

function loadProject (need = true) {
  const file = findProject(process.cwd())
  if (!file) {
    if (need) die('no creel.json here or in a folder above, so there\'s no game to work on', ['creel new <dir>', 'makes one'], ['cd <your game>', 'if it\'s somewhere else'])
    return null
  }
  let p
  try { p = JSON.parse(fs.readFileSync(file, 'utf8')) } catch (e) { die(`${u.path(file)} isn't JSON: ${e.message}`) }
  p.file = file
  p.root = path.dirname(file)
  p.found = L.findLobster(p.lobster)
  p.lobster = p.found.path
  p.cwdAbs = path.resolve(p.root, p.cwd || '.')
  p.tests = p.tests || {}
  p.addons = p.addons || {}
  p.renamed = Object.keys(p.addons).filter((n) => RENAMED[n])  // (old names it still says: #293)
  for (const n of p.renamed) { const v = p.addons[n]; delete p.addons[n]; p.addons[RENAMED[n]] = p.addons[RENAMED[n]] || v }
  p.imports = lobsterImports(p.addons)
  return p
}

// The Creel a game names in creel.json ("creel": a vendored copy, or an old submodule), as a folder; null: the installed one.
const gameCreel = (p) => (p && p.creel ? path.resolve(p.root, p.creel) : null)

function addons () {
  const out = {}
  const dir = path.join(CREEL, 'addons')
  for (const n of fs.readdirSync(dir)) {
    const f = path.join(dir, n, 'addon.json')
    if (fs.existsSync(f)) out[n] = JSON.parse(fs.readFileSync(f, 'utf8'))
  }
  return out
}

const fill = (args, p) => withImports(args, p.lobster, p.imports)

function run (args, cwd) {
  const r = spawnSync(args[0], args.slice(1), { cwd, encoding: 'utf8', maxBuffer: 1 << 28 })
  if (r.error) return { code: 127, out: String(r.error.message) }
  return { code: r.status === null ? 1 : r.status, out: (r.stdout || '') + (r.stderr || '') }
}

// The same, without holding up the event loop (so a live line keeps moving while it runs).
function runAsync (args, cwd) {
  return new Promise((resolve) => {
    let out = ''
    const child = spawn(args[0], args.slice(1), { cwd, stdio: ['ignore', 'pipe', 'pipe'] })
    child.stdout.on('data', (b) => { out += b })
    child.stderr.on('data', (b) => { out += b })
    child.on('error', (e) => resolve({ code: 127, out: out + e.message }))
    child.on('close', (code) => resolve({ code: code === null ? 1 : code, out }))
  })
}

// Work on each of items, at most at a time at once, with a live line on stderr saying what's under way ("compiling
// 3/18 · main.lobster"), so a long check never looks hung; not on a terminal, a line as each starts. Results in items' order. quiet (--json): no line.
async function each (items, { doing, name, at = 1, quiet }, work) {
  const live = quiet || !items.length ? null : progress(ue)
  const results = new Array(items.length)
  const busy = new Set()
  let next = 0
  let done = 0
  const tty = ue.stream.isTTY
  const show = () => live && tty && live.update(`${doing} ${done}/${items.length} ${ue.dim('·')} ${[...busy].join(', ')}`)
  const worker = async () => {
    while (next < items.length) {
      const k = next++
      busy.add(name(items[k]))
      if (live && !tty) live.update(ue.dim(`${doing} ${name(items[k])} (${k + 1}/${items.length})`))  // (a log: a line as each starts)
      show()
      results[k] = await work(items[k])
      busy.delete(name(items[k]))
      done++
      if (busy.size) show()
    }
  }
  await Promise.all(Array.from({ length: Math.max(1, Math.min(at, items.length)) }, worker))
  if (live) live.stop()
  return results
}
// Compiles at once: one a core, but not so many that a big game's compiles crowd out memory.
const COMPILES = Math.max(1, Math.min(os.cpus().length, 8))

const tail = (out, n) => out.split('\n').filter((l) => l.trim() && !/warning/.test(l)).slice(-n).join('\n')
const plural = (n, word, many = word + 's') => `${n} ${n === 1 ? word : many}`

// ---- Lobster: found, or set up the first time a command needs it

// Builds Creel's own Lobster, with a live line on stderr; throws a Stop that says what to do if it can't.
async function setUp (reason) {
  const want = L.want().slice(0, 8)
  process.stderr.write(ue.title('', reason) + '\n')
  if (!L.canBuild()) {
    die('Lobster builds on Windows from its Visual Studio project, not by itself',
      ['git clone https://github.com/Drache93/lobster.git', 'then open dev/lobster/lobster.sln, build Release'],
      [`git checkout ${want}`, 'the commit Creel is tested with'], ['set LOBSTER=<path>\\bin\\lobster.exe', 'so creel finds it'])
  }
  const missing = L.tools().filter((t) => !t.found)
  if (missing.length) {
    for (const t of missing) process.stderr.write(ue.row('bad', t.name, 'not found') + '\n')
    die(`building Lobster needs ${missing.map((t) => t.name).join(' and ')}`, ...[...new Set(missing.map((t) => t.how))].map((how) => [how, '']), ['creel doctor --fix', 'then this again'])
  }
  const live = progress(ue)
  const r = await L.setupLobster((stage, text) => (stage === 'log' ? live.note(ue.dim(`    log: ${ue.path(text)}`)) : live.update(text)))
  live.stop()
  if (!r.ok) {
    const lines = fs.existsSync(r.log) ? fs.readFileSync(r.log, 'utf8').split('\n').filter((l) => l.trim()).slice(-15).join('\n') : ''
    process.stderr.write(ue.row('bad', `${r.what} failed`, `after ${live.elapsed()}`) + '\n' + (lines ? ue.quote(lines) + '\n' : ''))
    die(`couldn't build Lobster ${want}`, [`less ${ue.path(r.log)}`, 'the whole log'], ['creel doctor --fix', 'to try again once it\'s fixed'])
  }
  process.stderr.write(ue.row('ok', `Lobster ${want} ready`, `${ue.path(r.bin)} · built in ${live.elapsed()}`) + '\n\n')
  return r.bin
}

// The Lobster a command runs, set up first if there's none (or Creel's own is older than LOBSTER_VERSION). found: as
// L.findLobster gave it. Returns its path.
// (LOBSTER naming a Lobster of your own that's behind or off the one Creel needs: said once, plainly, on stderr)
function warnYours (found) {
  const v = L.versionOf(found.path)
  if (v.status !== 'older' && v.status !== 'other') return
  process.stderr.write(ue.row('warn', `LOBSTER is your own Lobster, and ${v.status === 'older' ? 'it\'s older than' : 'it isn\'t'} the one Creel needs`, '') +
    ue.next('unset LOBSTER', 'and Creel uses its own, kept at the right version for you') + '\n')
}
async function needLobster (found) {
  if (found.found && !found.own) warnYours(found)
  if (found.found && !(found.own && L.lobsterCommit(found.path) !== L.want())) return found.path
  if (found.found) return process.env.CREEL_NO_SETUP ? found.path : setUp(`Creel moved to Lobster ${L.want().slice(0, 8)}: building it (once)`)
  if (found.from === 'LOBSTER') die(`LOBSTER is ${ue.path(found.path)}, which isn't there`, ['unset LOBSTER', 'to use Creel\'s own Lobster'], ['creel doctor', 'what\'s found where'])
  if (process.env.CREEL_NO_SETUP) die('no Lobster here, and CREEL_NO_SETUP says not to build one', ['creel doctor --fix', 'builds it'], ['LOBSTER=<path to lobster>', 'or use one you have'])
  return setUp('Lobster isn\'t on npm, so Creel builds its own the first time (a few minutes, once)')
}

async function projectWithLobster () {
  const p = loadProject()
  p.lobster = await needLobster(p.found)
  return p
}

// ---- the commands

async function cmdNew ({ args, flags }) {
  let dir = args.dir
  let template = flags.template
  if (!dir) {
    if (!process.stdin.isTTY) die('creel new needs a folder for the game', ['creel new my-game', 'makes my-game/'])
    const rl = require('readline').createInterface({ input: process.stdin, output: process.stdout })
    const ask = (q) => new Promise((resolve) => rl.question(q, resolve))
    say(u.title('new', 'a game on Creel'))
    dir = (await ask(`  ${u.blue('?')} Folder for the game ${u.dim('(my-game)')} `)).trim() || 'my-game'
    if (!template) template = (await ask(`  ${u.blue('?')} Template: ${u.bold('bare')} ${u.dim('(core alone, any game)')} or ${u.bold('rts')} ${u.dim('(strategy addon, fog, isometric look)')} ${u.dim('(bare)')} `)).trim() || 'bare'
    rl.close()
  }
  const name = flags.name || path.basename(path.resolve(dir))
  if (!/^[a-z0-9][a-z0-9-]*$/.test(name || '')) die(`"${name}" can't be a game's name: lower-case letters, digits and -`, [`creel new ${dir} --name ${String(name).toLowerCase().replace(/[^a-z0-9-]+/g, '-').replace(/^-+/, '') || 'my-game'}`, ''])
  template = template || 'bare'
  const from = { bare: 'bare', rts: 'plain' }[template]
  if (!from) die(`no template "${template}"`, ['--template bare', 'core alone, any game'], ['--template rts', 'with the strategy addon, fog and the isometric look'])
  const root = path.resolve(dir)
  // (a folder with only git's files in it is fine: git init first, then creel new .)
  const allowed = new Set(['.git', '.gitignore'])
  const extra = fs.existsSync(root) ? fs.readdirSync(root).filter((n) => !allowed.has(n)) : []
  if (extra.length) die(`${u.path(root)} is there and not empty (${extra.slice(0, 5).join(', ')}); only git's files may be`, [`creel new ${dir}-2`, 'a new folder'], ['git init <dir> && creel new <dir>', 'a folder with git in it is fine'])
  const src = path.join(root, 'src')
  fs.mkdirSync(path.join(src, 'hooks'), { recursive: true })
  const docs = 'https://github.com/Casaide/creel/blob/main'
  const tpl = path.join(CREEL, 'examples', from, 'src')
  for (const h of fs.readdirSync(path.join(tpl, 'hooks'))) fs.copyFileSync(path.join(tpl, 'hooks', h), path.join(src, 'hooks', h))
  // The examples reach Creel's folders by path, as they live inside it; a game gets them on its import path instead (#289).
  const mods = fs.readFileSync(path.join(tpl, 'sim_modules.lobster'), 'utf8').split('\n').filter((l) => !/^import from "\.\.\/\.\.\/\.\.\//.test(l)).join('\n')
  fs.writeFileSync(path.join(src, 'sim_modules.lobster'), mods)
  const bare = template === 'bare'
  const ours = (f) => fs.readFileSync(path.join(tpl, f), 'utf8').split('examples/bare').join(name).split('gl.window("bare"').join(`gl.window("${name}"`).split('../../../mcp/README.md').join(`${docs}/mcp/README.md`)
  if (bare) {
    // the match (its start and its tick), the MCP's side of it, and a window that rebuilds the agent's match for creel_capture
    for (const f of ['game_match.lobster', 'mcp_server.lobster', 'main.lobster']) fs.writeFileSync(path.join(src, f), ours(f))
  } else {
    fs.writeFileSync(path.join(src, 'mcp_server.lobster'), [
      `// ${name}'s side of Creel's MCP (${docs}/mcp/README.md): how a match starts, steps and saves.`,
      'import sim_modules',
      'import mcp.serve',
      '',
      'def mcp_start(args:JV) -> string: return "no match yet: write mcp_start in src/mcp_server.lobster"',
      '',
      'def mcp_step(): step()',
      '',
      'def mcp_save(path:string) -> string: return "no saves yet"',
      '',
      'def mcp_load(path:string) -> string: return "no saves yet"',
      '',
      'mcp_serve()',
      ''].join('\n'))
  }
  fs.writeFileSync(path.join(src, 'test_game.lobster'), [
    `// ${name}'s first test, headless: creel test runs it.`,
    'import sim_modules',
    '',
    'var fails = 0',
    'var passes = 0',
    '',
    'def check(ok:bool, what:string):',
    '    if ok: passes++',
    '    else:',
    '        fails++',
    '        print "FAIL: {what}"',
    '',
    ...(bare
      ? ['world_new(64, 48, 2)',
          'let ship = body_spawn(0, 1, 10000, 10000, 100, 0, 500, -1, Q_BODIES, 0, 0)',
          'for(10): step()',
          'check(bd_x[body_index(ship)] == 11000, "a body flies: {bd_x[body_index(ship)]}")']
      : ['check(vlen(3000, 4000) == 5000, "the engine is there")']),
    '',
    'print "test_game: {passes} passed, {fails} failed"',
    ''].join('\n'))
  const uses = bare ? [] : ['strategy', 'fog']
  const project = {
    name,
    cwd: 'src',
    ...(bare ? { main: 'main.lobster' } : {}),
    check: bare ? ['main.lobster', 'mcp_server.lobster', 'test_game.lobster'] : ['mcp_server.lobster', 'test_game.lobster'],
    tests: { game: ['{lobster}', 'test_game.lobster'] },
    addons: Object.fromEntries(uses.map((n) => [n, addons()[n].version])),  // (the template's sim takes these)
    mcp: {
      server: 'mcp_server.lobster',
      start_help: bare ? 'args: {"w": 64, "h": 48, "players": 2, "bodies": [[owner, kind, x, y, vx, vy, radius], ...]} (a tile is 1000 across)' : 'args: the game\'s own (write them here once mcp_start reads them)',
      ...(bare ? { capture: ['{lobster}', 'main.lobster', '--', 'shot:{png}', 'replay:{replay}'], capture_help: 'the window, drawn at the tick the match is at' } : {})
    }
  }
  fs.writeFileSync(path.join(root, 'creel.json'), JSON.stringify(project, null, 2) + '\n')
  fs.writeFileSync(path.join(root, '.mcp.json'), JSON.stringify({ mcpServers: { [name]: { command: 'creel', args: ['mcp'] } } }, null, 2) + '\n')
  fs.copyFileSync(path.join(CREEL, 'examples', 'plain', 'rules-contract.md'), path.join(root, 'rules-contract.md'))
  fs.writeFileSync(path.join(root, 'README.md'), `# ${name}\n\nA game on [Creel](https://github.com/Casaide/creel)${bare ? '' : ' with the strategy addon'}. \`creel test\` runs its tests, \`creel check\` compiles it, \`creel mcp\` lets an agent play it headless.\nIts rules start as a contract: rules-contract.md.\n`)
  say(u.title('new', name, template === 'bare' ? 'core alone' : 'strategy, fog, isometric'))
  say(u.row('ok', `made ${name}`, u.path(root)))
  say(u.dim('    creel.json, .mcp.json, rules-contract.md, src/ (its sim, its MCP, a first test, hooks)'))
  const found = L.findLobster()
  if (!found.found || (found.own && L.lobsterCommit(found.path) !== L.want())) {
    if (process.env.CREEL_NO_SETUP) say(u.row('warn', 'no Lobster yet', 'creel doctor --fix builds it'))
    else {
      say('')
      try { await needLobster(found) } catch (e) { if (!(e instanceof Stop)) throw e; say(u.row('warn', 'Lobster isn\'t set up yet', e.message)) }
    }
  } else say(u.row('ok', 'Lobster', `${u.path(found.path)}`))
  say(u.head('Next'))
  const there = path.relative(process.cwd(), root) || '.'
  if (there !== '.') say(u.next(`cd ${there}`))
  say(u.next('creel check', 'compile it and run its first test'))
  if (template === 'bare') say(u.next('creel run', 'open its window'))
  say(u.next('claude', 'or any agent: .mcp.json gives it the game headless'))
  say(u.dim(`\n  On the Creel installed at ${u.path(CREEL)}; creel vendor keeps a copy in the game instead.`))
}

// One test suite: its exit, and the last lines of what it said.
async function runSuite (p, n) {
  const suite = p.tests[n]
  if (!suite) return { suite: n, ok: false, missing: true }
  const r = await runAsync(fill(suite, p), p.cwdAbs)
  const t = tail(r.out, r.code === 0 ? 1 : 30)
  return { suite: n, ok: r.code === 0 && !/ [1-9]\d* failed/.test(t), code: r.code, said: t }
}

function suiteLines (results, p, width) {
  for (const s of results) {
    if (s.missing) { say(u.row('bad', s.suite.padEnd(width), `no such suite (creel.json has ${Object.keys(p.tests).join(', ') || 'none'})`)); continue }
    say(u.row(s.ok ? 'ok' : 'bad', s.suite.padEnd(width), s.ok ? (s.said || 'passed') : `failed (exit ${s.code})`))
    if (!s.ok && s.said) say(u.quote(s.said, 6))
  }
}

async function cmdTest ({ flags }, names) {
  const p = await projectWithLobster()
  names = names.length ? names : Object.keys(p.tests)
  if (!names.length) die('no tests in creel.json', ['"tests": { "sim": ["{lobster}", "test_sim.lobster"] }', 'in creel.json names one'])
  const results = await each(names, { doing: 'testing', name: (n) => n, quiet: flags.json }, (n) => runSuite(p, n))
  const bad = results.filter((s) => !s.ok)
  if (flags.json) { say(JSON.stringify({ ok: !bad.length, tests: results }, null, 2)); return bad.length ? 1 : 0 }
  say(u.title('test', p.name, plural(names.length, 'suite')))
  suiteLines(results, p, Math.max(...names.map((n) => n.length)))
  say('')
  say(bad.length ? u.bad(u.bold(`✘ ${plural(bad.length, 'suite')} failed`)) : u.good(u.bold(`✔ ${names.length === 1 ? 'it passes' : `all ${names.length} pass`}`)))
  return bad.length ? 1 : 0
}

async function cmdCheck ({ flags }) {
  const p = await projectWithLobster()
  const programs = await each(p.check || [], { doing: 'compiling', name: (prog) => prog, at: COMPILES, quiet: flags.json }, async (prog) => {
    const r = await runAsync([p.lobster, '--compile-only', ...p.imports, prog], p.cwdAbs)
    const errors = r.out.split('\n').filter((l) => /error:/.test(l))
    return { program: prog, ok: !errors.length && !r.code, errors: errors.length ? errors.slice(0, 10) : r.code ? [tail(r.out, 10)] : [] }
  })
  const known = addons()
  const missing = Object.keys(p.addons).filter((a) => !known[a])
  const tests = await each(Object.keys(p.tests), { doing: 'testing', name: (n) => n, quiet: flags.json }, (n) => runSuite(p, n))
  const bad = programs.filter((x) => !x.ok).length + missing.length + tests.filter((s) => !s.ok).length
  if (flags.json) { say(JSON.stringify({ ok: !bad, programs, tests, addons: { missing, renamed: p.renamed.map((a) => ({ from: a, to: RENAMED[a] })) } }, null, 2)); return bad ? 1 : 0 }
  say(u.title('check', p.name, plural(programs.length, 'program'), plural(tests.length, 'test suite')))
  const w = Math.max(0, ...programs.map((x) => x.program.length), ...tests.map((s) => s.suite.length))
  if (programs.length) say(u.head('Compile'))
  for (const x of programs) {
    say(u.row(x.ok ? 'ok' : 'bad', x.program.padEnd(w), x.ok ? 'compiles' : 'doesn\'t compile'))
    if (!x.ok) say(u.quote(x.errors.join('\n'), 6))
  }
  if (missing.length || p.renamed.length) say(u.head('Addons'))
  for (const a of missing) say(u.row('bad', a, 'not in this Creel (creel addons lists them)'))
  for (const a of p.renamed) say(u.row('warn', a, `addon ${a} is called ${RENAMED[a]} now: creel.json can say so`))
  if (tests.length) { say(u.head('Tests')); suiteLines(tests, p, w) }
  say('')
  if (bad) say(u.bad(u.bold(`✘ ${plural(bad, 'problem')}`)))
  else say(u.good(u.bold('✔ it compiles and its tests pass')) + u.dim('   creel lint checks its layout and warnings'))
  return bad ? 1 : 0
}

// lobsterfmt's layout (Lobster's style guide) for every file of the game's programs, and no compiler warnings in the
// game's own files. --fix writes the layout; warnings are the game's to fix.
async function cmdLint ({ flags }) {
  const p = await projectWithLobster()
  const programs = p.lint || p.check || (p.main ? [p.main] : [])
  if (!programs.length) die('nothing to lint: creel.json names no programs', ['"lint": ["game.lobster"]', 'in creel.json (or "check", or "main")'])
  let fmt = L.findFmt(p.lobster)
  if (!fs.existsSync(fmt) && p.found.own) { await setUp('lobsterfmt isn\'t built yet: building it with Lobster'); fmt = L.findFmt(p.lobster) }
  if (!fs.existsSync(fmt)) {
    die(`your Lobster (LOBSTER is ${u.path(p.lobster)}) has no lobsterfmt beside it, and creel lint needs one`,
      ['unset LOBSTER', 'and Creel uses its own, which has it'], ['LOBSTERFMT=<path>', 'or name a lobsterfmt'])
  }
  const imports = p.imports.flatMap((a) => (a === '--import' ? ['-import'] : [a]))
  const [r] = await each([programs], { doing: flags.fix ? 'formatting' : 'checking layout', name: () => plural(programs.length, 'program'), quiet: flags.json }, (progs) => runAsync([fmt, flags.fix ? '-w' : '-l', ...imports, ...progs], p.cwdAbs))
  if (/unknown flag -import/.test(r.out)) {
    die('this lobsterfmt is older than the one Creel needs', p.found.own ? ['creel doctor --fix', 'builds the one Creel needs'] : ['unset LOBSTER', 'and Creel uses its own, kept at the right version for you'])
  }
  // (a warning names its file as found: from the game's folder, or from an import folder, or Lobster's modules: only a
  // file that's there from the game's folder, inside the game and not in a Creel, is the game's)
  const own = (f) => {
    const abs = path.resolve(p.cwdAbs, f)
    const creels = [CREEL, gameCreel(p)].filter(Boolean)
    return fs.existsSync(abs) && !path.relative(p.root, abs).startsWith('..') && !creels.some((c) => !path.relative(c, abs).startsWith('..'))
  }
  const unformatted = flags.fix ? [] : r.out.split('\n').filter((l) => /\.lobster$/.test(l.trim())).map((l) => path.relative(p.cwdAbs, path.resolve(p.cwdAbs, l.trim())))
  const fmtErrors = r.code !== 0 ? r.out.split('\n').filter((l) => l.trim() && !/\.lobster$/.test(l.trim())) : []
  const warnings = []
  const compiled = await each(programs, { doing: 'compiling', name: (prog) => prog, at: COMPILES, quiet: flags.json }, (prog) => runAsync([p.lobster, '--compile-only', ...p.imports, prog], p.cwdAbs))
  for (const c of compiled) {
    for (const l of c.out.split('\n')) {
      const m = /^(.+?)\((\d+)\): warning: (.*)$/.exec(l.trim())
      if (m && own(m[1]) && !warnings.some((x) => x.line === l.trim())) warnings.push({ file: path.relative(p.cwdAbs, path.resolve(p.cwdAbs, m[1])), at: Number(m[2]), warning: m[3], line: l.trim() })
    }
  }
  const n = unformatted.length + fmtErrors.length + warnings.length
  if (flags.json) { say(JSON.stringify({ ok: !n, fixed: !!flags.fix, unformatted, formatter_errors: fmtErrors, warnings: warnings.map(({ line, ...w }) => w) }, null, 2)); return n ? 1 : 0 }
  say(u.title('lint', p.name, plural(programs.length, 'program')))
  say(u.head('Layout') + u.dim('  lobsterfmt, Lobster\'s style guide'))
  if (fmtErrors.length) { say(u.row('bad', 'lobsterfmt couldn\'t format it')); say(u.quote(fmtErrors.slice(0, 10).join('\n'), 6)) } else if (flags.fix) say(u.row('ok', 'formatted', 'written in lobsterfmt\'s layout'))
  else if (!unformatted.length) say(u.row('ok', 'every file is in lobsterfmt\'s layout'))
  for (const f of unformatted) say(u.row('bad', f, 'not formatted'))
  say(u.head('Warnings') + u.dim('  in the game\'s own files'))
  if (!warnings.length) say(u.row('ok', 'none'))
  for (const w of warnings) say(u.row('bad', `${w.file}:${w.at}`, w.warning))
  say('')
  if (!n) say(u.good(u.bold('✔ clean')))
  else {
    say(u.bad(u.bold(`✘ ${plural(n, 'problem')}`)))
    if (unformatted.length) say(u.next('creel lint --fix', 'writes the layout'))
  }
  return n ? 1 : 0
}

// The game, compiled with code locations and stack traces (#287; creel.json "stack_traces": false: without), its output
// passed through and its tail kept: on an error exit, written to .creel/crash-<time>.log beside creel.json.
// Code locations and stack traces in a VM error (#287), for creel run and every build's pak (#369): a crash on a player's
// machine names the file, line and calls. creel.json "stack_traces": false turns them off.
const stackFlags = (p) => (p.stack_traces === false ? [] : ['--runtime-stack-traces'])

async function cmdRun (rest) {
  const p = await projectWithLobster()
  if (!p.main) die('no "main" in creel.json, so there\'s nothing to run', ['"main": "main.lobster"', 'in creel.json'], ['creel lobster <program>', 'runs any other'])
  const sflags = stackFlags(p)
  const argv = sflags.concat(p.imports, [p.main], rest.length ? ['--'].concat(rest) : [])
  const child = spawn(p.lobster, argv, { cwd: p.cwdAbs, stdio: ['inherit', 'pipe', 'pipe'] })
  let kept = ''
  const keep = (out) => (chunk) => {
    out.write(chunk)
    kept = (kept + chunk.toString('utf8')).slice(-(1 << 16))
  }
  child.stdout.on('data', keep(process.stdout))
  child.stderr.on('data', keep(process.stderr))
  return new Promise((resolve) => {
    child.on('error', (e) => { process.stderr.write(ue.row('bad', `creel run: ${ue.path(p.lobster)}: ${e.message}`) + '\n'); resolve(1) })
    child.on('close', (code, signal) => {
      const status = code === null ? 1 : code
      if (status !== 0) {
        const dir = path.join(p.root, '.creel')
        fs.mkdirSync(dir, { recursive: true })
        if (!fs.existsSync(path.join(dir, '.gitignore'))) fs.writeFileSync(path.join(dir, '.gitignore'), '*\n')
        const file = path.join(dir, `crash-${new Date().toISOString().replace(/[:.]/g, '-')}.log`)
        fs.writeFileSync(file, `${[p.lobster].concat(argv).join(' ')}\n(in ${p.cwdAbs}; exit ${signal || code})\n\n${kept}`)
        process.stderr.write('\n' + ue.row('bad', `${p.name} stopped (${signal || 'exit ' + code})`, `crash log: ${path.relative(process.cwd(), file) || file}`) + '\n')
      }
      resolve(status)
    })
  })
}

// The MCP over stdio: an agent's client starts this and waits, so Lobster is never built here (it takes minutes).
function cmdMcp () {
  const p = loadProject()
  if (!p.found.found) {
    process.stderr.write(ue.row('bad', `creel mcp: no Lobster (${p.found.from === 'LOBSTER' ? 'LOBSTER is ' + p.found.path : 'not set up yet'})`) + '\n' + ue.next('creel doctor --fix', 'sets it up, then restart the MCP') + '\n')
    return 2
  }
  return new Promise((resolve) => {
    const child = spawn(process.execPath, [path.join(CREEL, 'mcp', 'creel-mcp.js'), p.file], { stdio: 'inherit', env: { ...process.env, LOBSTER: p.lobster } })
    child.on('exit', (c) => resolve(c === null ? 1 : c))
  })
}

// MCP tools from the command line (#266), for an agent or a person without the game's MCP attached: one sim for the whole
// list, so a start, steps and queries follow on. Each tool is a name (creel_ may be left off), then its args as JSON if it
// has any. Text goes to stdout, a line a result; pictures are saved as files in --out (the current folder by default).
//   creel call start '{"args":{}}' step '{"ticks":600}' bodies clip --out shots
async function cmdCall ({ flags }, rest) {
  const p = await projectWithLobster()
  const calls = []
  for (let k = 0; k < rest.length; k++) {
    const name = rest[k].startsWith('creel_') ? rest[k] : 'creel_' + rest[k]
    let a = {}
    if (k + 1 < rest.length && /^\s*\{/.test(rest[k + 1])) {
      try { a = JSON.parse(rest[++k]) } catch (e) { die(`${name}'s args aren't JSON: ${rest[k]}`, [`creel call ${name.replace(/^creel_/, '')} '{"key": "value"}'`, 'in single quotes, so the shell leaves them be']) }
    }
    calls.push([name, a])
  }
  if (!calls.length) die('creel call needs a tool', ['creel call list', 'the tools'], ['creel call start \'{"args":{}}\' step \'{"ticks":600}\' bodies', 'several, on one sim'])
  const out = path.resolve(typeof flags.out === 'string' ? flags.out : '.')
  const child = spawn(process.execPath, [path.join(CREEL, 'mcp', 'creel-mcp.js'), p.file], { stdio: ['pipe', 'pipe', 'inherit'], env: { ...process.env, LOBSTER: p.lobster } })
  let buf = ''
  let id = 0
  const waits = new Map()
  child.stdout.on('data', (d) => {
    buf += d
    let n
    while ((n = buf.indexOf('\n')) >= 0) {
      const line = buf.slice(0, n)
      buf = buf.slice(n + 1)
      let m = null
      try { m = JSON.parse(line) } catch (e) { continue }
      const w = waits.get(m.id)
      if (w) { waits.delete(m.id); w(m) }
    }
  })
  const rpc = (method, params) => new Promise((resolve) => { const i = ++id; waits.set(i, resolve); child.stdin.write(JSON.stringify({ jsonrpc: '2.0', id: i, method, params }) + '\n') })
  let bad = 0
  let shots = 0
  await rpc('initialize', { protocolVersion: '2025-06-18', capabilities: {}, clientInfo: { name: 'creel call', version: VERSION } })
  for (const [name, a] of calls) {
    if (name === 'creel_list') {
      const r = await rpc('tools/list', {})
      for (const t of r.result.tools) say(`${u.blue(t.name.replace(/^creel_/, ''))}: ${t.description.split('. ')[0]}`)
      continue
    }
    const r = await rpc('tools/call', { name, arguments: a })
    const res = r.result || { isError: true, content: [{ type: 'text', text: JSON.stringify(r.error) }] }
    if (res.isError) bad++
    for (const c of res.content || []) {
      const label = res.isError ? u.bad(`${name} (error)`) : u.blue(name)
      if (c.type === 'text') say(`${label}: ${c.text}`)
      else if (c.type === 'image') {
        fs.mkdirSync(out, { recursive: true })
        const file = path.join(out, `${name.replace(/^creel_/, '')}-${++shots}.png`)
        fs.writeFileSync(file, Buffer.from(c.data, 'base64'))
        say(`${label}: picture ${file}`)
      }
    }
  }
  child.stdin.end()
  child.kill()
  return bad ? 1 : 0
}

// The newest Creel the game uses (#266, #289): a vendored copy fetched again from its ref; the installed one pulled when
// it's a git clone (npm link), or the npm command to run when it isn't; an old submodule's remote branch. Says what it
// moved from and to.
// Whether dir is a git clone of its own (its top level), not a folder that happens to sit inside some other repo: an
// npm install under ~/.nvm is inside nvm's clone, and git -C there would pull nvm.
function ownClone (dir) {
  const r = spawnSync('git', ['-C', dir, 'rev-parse', '--show-toplevel'], { encoding: 'utf8' })
  if (r.status !== 0) return false
  try { return fs.realpathSync(r.stdout.trim()) === fs.realpathSync(dir) } catch (e) { return false }
}

// A command run quietly, its output kept for when it fails.
function runQuiet (cmd, args, cwd) {
  return new Promise((resolve) => {
    let out = ''
    let child
    try { child = spawn(cmd, args, { cwd, stdio: ['ignore', 'pipe', 'pipe'], shell: process.platform === 'win32' }) } catch (e) { return resolve({ code: 127, out: e.message }) }
    child.stdout.on('data', (b) => { out += b })
    child.stderr.on('data', (b) => { out += b })
    child.on('error', (e) => { out += e.message; resolve({ code: 127, out }) })
    child.on('close', (code) => resolve({ code: code === null ? 1 : code, out }))
  })
}

// The newest Creel: a vendored copy fetched again; a clone of Creel (or its submodule) pulled; an npm install installed
// again by npm. Git only ever runs in Creel's own clone.
async function cmdUpdate () {
  const p = loadProject(false)
  if (p && p.creel_vendored) return vendor(p, p.creel_vendored.ref || 'main', p.creel_vendored.from || REPO, p.creel || 'vendor/creel')
  const dir = (p && gameCreel(p)) || CREEL
  const short = (c) => (c ? c.slice(0, 8) : 'unknown')
  const lobsterWas = L.want()
  const live = progress(u)
  let before, after
  say(u.title('update', 'checking for a newer Creel'))
  if (ownClone(dir)) {
    const head = () => (spawnSync('git', ['-C', dir, 'rev-parse', 'HEAD'], { encoding: 'utf8' }).stdout || '').trim()
    before = head()
    const rel = p ? path.relative(p.root, dir) : '..'
    const sub = !rel.startsWith('..') && (spawnSync('git', ['-C', p.root, 'config', '-f', '.gitmodules', '--get-regexp', 'path'], { encoding: 'utf8' }).stdout || '').split('\n').some((l) => l.split(' ')[1] === rel.split(path.sep).join('/'))
    live.update(sub ? `updating the Creel submodule at ${rel}` : `pulling ${u.path(dir)}`)
    const r = sub ? await runQuiet('git', ['-C', p.root, 'submodule', 'update', '--init', '--remote', rel]) : await runQuiet('git', ['-C', dir, 'pull', '--ff-only', '--quiet'])
    live.stop()
    if (r.code) {
      say(u.quote(tail(r.out, 8)))
      die(`couldn't update the Creel clone at ${u.path(dir)}${/diverg|fast-forward/i.test(r.out) ? ': it has commits of its own that main doesn\'t' : ''}`,
        ['nothing was changed', ''], [`cd ${u.path(dir)}`, 'and merge or rebase it yourself'])
    }
    after = head()
    if (sub && before !== after) say(u.row('ok', 'submodule moved', 'commit it in the game to keep it', 17))
  } else if (dir === CREEL) {
    // (npm's global folder: <prefix>/lib/node_modules/creel, or <prefix>/node_modules/creel on Windows)
    const mods = path.dirname(CREEL)
    const prefix = path.basename(mods) !== 'node_modules' ? null : path.basename(path.dirname(mods)) === 'lib' ? path.resolve(mods, '..', '..') : path.dirname(mods)
    before = installedCommit()
    live.update('asking GitHub for the newest Creel')
    const latest = latestMain()
    if (!latest) { live.stop(); die('couldn\'t reach GitHub to see the newest Creel', ['creel update', 'again once you\'re online']) }
    if (before === latest) {
      live.stop()
      say(u.row('ok', `up to date: Creel ${VERSION}, main at ${short(latest)}`))
      return 0
    }
    live.update(`installing Creel at ${short(latest)} with npm`)
    const r = await runQuiet('npm', ['install', '-g', '--no-fund', '--no-audit', `github:Casaide/creel#${latest}`].concat(prefix ? ['--prefix', prefix] : []))
    live.stop()
    if (r.code) {
      say(u.quote(tail(r.out, 8)))
      die('npm couldn\'t install the newest Creel', ['npm install -g github:Casaide/creel', 'try it yourself to see why'])
    }
    try { fs.writeFileSync(path.join(CREEL, '.creel-commit'), latest + '\n') } catch (e) {}
    after = latest
  } else die(`${u.path(dir)} is neither a clone of Creel nor npm's copy, so there's nothing to update it from`, ['creel vendor', 'keeps a copy of Creel in the game, which update fetches'])
  if (before === after) say(u.row('ok', `up to date: Creel ${VERSION} at ${short(after)}`))
  else say(u.row('ok', before ? `updated Creel ${short(before)} → ${short(after)}` : `installed the newest Creel: main at ${short(after)}`, `in ${live.elapsed()}`))
  if (L.want() !== lobsterWas) say(u.row('info', `Creel now needs Lobster ${L.want().slice(0, 8)}`, 'the next command builds it (once)'))
  return 0
}

// Creel at a ref, inside the game as plain files (#289): a choice a game makes to hold an older or newer Creel than the
// installed one. The copy is whole, its commit named in creel.json, and the installed creel hands commands to it.
function cmdVendor ({ args, flags }) {
  const p = loadProject()
  if (flags.remove) {
    const raw = JSON.parse(fs.readFileSync(p.file, 'utf8'))
    if (!raw.creel_vendored) die('creel.json names no vendored Creel', ['creel vendor <ref>', 'keeps one'])
    const dir = path.resolve(p.root, raw.creel)
    if (path.relative(p.root, dir).startsWith('..')) die(`${u.path(dir)} is outside the game: not removing it`)
    fs.rmSync(dir, { recursive: true, force: true })
    delete raw.creel
    delete raw.creel_vendored
    fs.writeFileSync(p.file, JSON.stringify(raw, null, 2) + '\n')
    say(u.row('ok', `creel: ${path.relative(p.root, dir)} removed`, `the game uses the installed Creel (${u.path(CREEL)})`))
    return 0
  }
  const was = p.creel_vendored || {}
  return vendor(p, args.ref || was.ref || 'main', flags.from || was.from || REPO, flags.to || p.creel || 'vendor/creel')
}

function vendor (p, ref, from, to) {
  const dir = path.resolve(p.root, to)
  const rel = path.relative(p.root, dir).split(path.sep).join('/')
  if (!rel || rel.startsWith('..')) die(`--to ${to}: it has to be a folder inside the game`)
  const fromAbs = fs.existsSync(home(from)) ? path.resolve(home(from)) : from  // (a local clone, or a URL)
  const tmp = fs.mkdtempSync(path.join(os.tmpdir(), 'creel-vendor-'))
  try {
    const git = (a, cwd) => spawnSync('git', a, { cwd, encoding: 'utf8' })
    let r = git(['clone', '--quiet', '--no-checkout', fromAbs, tmp])
    if (r.status !== 0) die(`couldn't clone ${from}: ${(r.stderr || '').trim()}`)
    const branch = git(['rev-parse', '--verify', '--quiet', 'origin/' + ref], tmp).status === 0  // (else a tag or a commit)
    r = git(['checkout', '--quiet', branch ? 'origin/' + ref : ref], tmp)
    if (r.status !== 0) die(`no ${ref} in ${from}: ${(r.stderr || '').trim()}`, ['creel vendor main', 'the newest'])
    const commit = git(['rev-parse', 'HEAD'], tmp).stdout.trim()
    if (!fs.existsSync(path.join(tmp, 'bin', 'creel.js'))) die(`${from} at ${ref} isn't Creel (no bin/creel.js)`)
    const old = p.creel_vendored ? path.resolve(p.root, p.creel || '') : null
    const before = old === dir ? p.creel_vendored.commit : null
    if (old && old !== dir && !path.relative(p.root, old).startsWith('..')) fs.rmSync(old, { recursive: true, force: true })
    fs.rmSync(dir, { recursive: true, force: true })
    fs.mkdirSync(path.dirname(dir), { recursive: true })
    fs.cpSync(tmp, dir, { recursive: true, filter: (x) => path.basename(x) !== '.git' })
    const raw = JSON.parse(fs.readFileSync(p.file, 'utf8'))
    const next = { name: raw.name, creel: rel, creel_vendored: { from, ref, commit } }
    for (const [k, v] of Object.entries(raw)) if (!(k in next)) next[k] = v
    fs.writeFileSync(p.file, JSON.stringify(next, null, 2) + '\n')
    const short = commit.slice(0, 12)
    say(before && before !== commit
      ? u.row('ok', `creel: ${rel} from ${before.slice(0, 12)} to ${short}`, ref)
      : before ? u.row('ok', `creel: ${rel} already at ${short}`, ref) : u.row('ok', `creel: ${rel} is Creel ${ref} at ${short}`, 'every creel command here runs it'))
    return 0
  } finally { fs.rmSync(tmp, { recursive: true, force: true }) }
}

// Lobster with Creel on its import path, in the game's folder: any program of the game's, as creel run runs main.
async function cmdLobster (rest) {
  const p = await projectWithLobster()
  if (!rest.length) die('creel lobster needs a program', ['creel lobster sheet.lobster', 'runs it with Creel on the import path'])
  const r = spawnSync(p.lobster, p.imports.concat(rest), { cwd: p.cwdAbs, stdio: 'inherit' })
  if (r.error) die(`${u.path(p.lobster)}: ${r.error.message}`, ['creel doctor', 'what\'s found where'])
  return r.status === null ? 1 : r.status
}

async function cmdReplay ({ args, flags }) {
  const p = await projectWithLobster()
  const r = spawnSync(process.execPath, [path.join(CREEL, 'mcp', 'creel-run.js'), p.file, args.script].concat(args.out ? [args.out] : [], flags.html ? ['--html', flags.html] : []), { stdio: 'inherit', env: { ...process.env, LOBSTER: p.lobster } })
  return r.status === null ? 1 : r.status
}

function cmdAddons ({ flags }) {
  const p = loadProject(false)
  const all = Object.entries(addons()).sort()
  if (flags.json) { say(JSON.stringify(all.map(([n, a]) => ({ name: n, version: a.version, used: !!(p && p.addons[n]), summary: a.summary, requires: a.requires })), null, 2)); return 0 }
  say(u.title('addons', plural(all.length, 'addon'), p && `${p.name} uses ${Object.keys(p.addons).join(', ') || 'none'}`))
  const w = Math.max(...all.map(([n]) => n.length))
  for (const [n, a] of all) {
    const used = p && p.addons[n]
    say(`  ${used ? u.mark('ok') : u.dim('·')} ${u.bold(n.padEnd(w))}  ${u.dim(a.version + (used ? ' (used)' : ''))}  ${a.summary}`)
    say(u.dim(`  ${' '.repeat(w + 4)}requires ${a.requires.join(', ')}; ${a.status === 'moved' ? a.import_from + ' on the import path once added' : 'in src/ for now'}`))
  }
  say('')
  say(u.next('creel add <addon>', 'takes one, and what it requires'))
  return 0
}

function cmdAdd ({ args }) {
  const p = loadProject()
  const all = addons()
  const n = args.addon
  if (!all[n]) {
    const near = closest(n, Object.keys(all))
    die(`no addon "${n}"`, ...(near ? [[`creel add ${near}`, 'did you mean this?']] : []), ['creel addons', 'lists them'])
  }
  const want = []
  const visit = (x) => { if (x === 'core' || want.includes(x)) return; for (const r of all[x].requires) visit(r); want.push(x) }
  visit(n)
  const raw = JSON.parse(fs.readFileSync(p.file, 'utf8'))
  raw.addons = raw.addons || {}
  for (const x of want) raw.addons[x] = all[x].version
  fs.writeFileSync(p.file, JSON.stringify(raw, null, 2) + '\n')
  say(u.row('ok', `${want.join(', ')} in creel.json`, 'their folders are on Lobster\'s import path in every creel command'))
  for (const x of want) {
    if (all[x].status === 'moved' && all[x].entry) say(u.row('info', x, `import ${all[x].entry} after lib.world: that installs it`))
  }
  return 0
}

// Every file under dir (relative, '/'-separated, sorted), but dotfiles.
function filesUnder (dir, rel = '') {
  const out = []
  for (const e of fs.readdirSync(path.join(dir, rel), { withFileTypes: true }).sort((a, b) => (a.name < b.name ? -1 : 1))) {
    if (e.name.startsWith('.')) continue
    const r = rel ? rel + '/' + e.name : e.name
    if (e.isDirectory()) out.push(...filesUnder(dir, r))
    else out.push(r)
  }
  return out
}

async function cmdPack ({ args, flags }) {
  const dir = path.resolve(args.dir || '.')
  const mf = path.join(dir, 'pack.json')
  if (!fs.existsSync(mf)) die(`no pack.json in ${u.path(dir)}`, ['{ "id": "my_mod", "name": "My mod", "version": "0.1.0" }', 'is the least a pack.json says'])
  let m
  try { m = JSON.parse(fs.readFileSync(mf, 'utf8')) } catch (e) { die(`pack.json isn't JSON: ${e.message}`) }
  const problems = []
  if (!/^[a-z0-9_]+$/.test(m.id || '')) problems.push(['"id"', 'lower-case letters, digits and _'])
  if (!/^\d+\.\d+(\.\d+)?$/.test(m.version || '')) problems.push(['"version"', 'like 0.1.0'])
  if (!m.name) problems.push(['"name"', 'what players see'])
  if (m.data && !fs.existsSync(path.join(dir, m.data))) problems.push(['"data"', `${m.data} isn't there`])
  if (problems.length) {
    say(u.title('pack', u.path(mf)))
    for (const [k, why] of problems) say(u.row('bad', k, why))
    say('\n' + u.bad(u.bold(`✘ pack.json needs ${plural(problems.length, 'fix', 'fixes')}`)))
    return 1
  }
  const p = loadProject(false)
  if (p && p.pack_check) {
    p.lobster = await needLobster(p.found)
    const r = run(fill(p.pack_check, p).map((a) => a.replace('{pack}', dir)), p.cwdAbs)
    say(u.row(r.code === 0 ? 'ok' : 'bad', 'the game\'s check', r.code === 0 ? 'passed' : 'FAILED'))
    if (r.code !== 0) { say(u.quote(tail(r.out, 20), 6)); return 1 }
  }
  const crypto = require('crypto')
  const files = filesUnder(dir).filter((f) => !/^trace\//.test(f))
  const h = crypto.createHash('sha256')
  const entries = files.map((f) => {
    const data = fs.readFileSync(path.join(dir, f))
    h.update(f + '\0' + crypto.createHash('sha256').update(data).digest('hex') + '\n')
    return { name: m.id + '/' + f, data }
  })
  const hash = h.digest('hex').slice(0, 16)
  const outDir = path.resolve(p ? p.root : '.', 'dist', 'packs')
  fs.mkdirSync(outDir, { recursive: true })
  const out = path.join(outDir, `${m.id}-${m.version}.zip`)
  const zipped = require('./zip.js').zip(entries)
  fs.writeFileSync(out, zipped)
  say(u.row('ok', `${m.id}@${m.version}: ${files.length} files, content ${hash}`))
  say(u.dim(`    ${out}`))
  if (flags.sign) {
    const key = crypto.createPrivateKey(fs.readFileSync(path.resolve(flags.sign)))
    const pub = crypto.createPublicKey(key).export({ type: 'spki', format: 'pem' })
    const sha = crypto.createHash('sha256').update(zipped).digest('hex')
    const signed = `creel-pack\n${m.id}\n${m.version}\n${sha}\n`
    const sig = { id: m.id, version: m.version, sha256: sha, signer: fingerprint(pub), key: pub, signature: crypto.sign(null, Buffer.from(signed), key).toString('base64') }
    fs.writeFileSync(out + '.sig', JSON.stringify(sig, null, 1) + '\n')
    say(u.row('ok', `signed by ${sig.signer}`, `${out}.sig`))
  }
  return 0
}

// A public key's short name: the first 16 hex of the sha256 of its DER.
function fingerprint (pubPem) {
  const crypto = require('crypto')
  return crypto.createHash('sha256').update(crypto.createPublicKey(pubPem).export({ type: 'spki', format: 'der' })).digest('hex').slice(0, 16)
}

function cmdKeygen ({ args }) {
  const crypto = require('crypto')
  const name = args.name || 'packs'
  if (!/^[A-Za-z0-9_-]+$/.test(name)) die('a key\'s name is letters, digits, - and _')
  const dir = path.resolve('keys')
  const keyFile = path.join(dir, name + '.key')
  if (fs.existsSync(keyFile)) die(`${u.path(keyFile)} is there already: a new key would orphan what it signed`, [`creel keygen ${name}-2`, 'makes another'])
  fs.mkdirSync(dir, { recursive: true })
  const { publicKey, privateKey } = crypto.generateKeyPairSync('ed25519')
  fs.writeFileSync(keyFile, privateKey.export({ type: 'pkcs8', format: 'pem' }), { mode: 0o600 })
  const pub = publicKey.export({ type: 'spki', format: 'pem' })
  fs.writeFileSync(path.join(dir, name + '.pub'), pub)
  if (!fs.existsSync(path.join(dir, '.gitignore'))) fs.writeFileSync(path.join(dir, '.gitignore'), '*.key\n')
  say(u.title('keygen', `a signing key: ${fingerprint(pub)}`))
  say(u.row('ok', `keys/${name}.key`, 'signs packs: private, kept out of git by keys/.gitignore', 14))
  say(u.row('ok', `keys/${name}.pub`, 'checks them: give it to whoever verifies', 14))
  say(u.next(`creel pack <dir> --sign keys/${name}.key`, 'signs a pack'))
  return 0
}

function cmdVerify ({ args, flags }) {
  const crypto = require('crypto')
  const zipFile = path.resolve(args.zip)
  const name = args.zip
  const no = (why) => { say(u.row('bad', `${name}: ${why}`)); return 1 }
  if (!fs.existsSync(zipFile + '.sig')) return no('not signed (no .sig beside it)')
  let sig
  try { sig = JSON.parse(fs.readFileSync(zipFile + '.sig', 'utf8')) } catch (e) { return no('its .sig isn\'t JSON') }
  const sha = crypto.createHash('sha256').update(fs.readFileSync(zipFile)).digest('hex')
  if (sha !== sig.sha256) return no('CHANGED since it was signed')
  const signed = `creel-pack\n${sig.id}\n${sig.version}\n${sha}\n`
  let ok = false
  try { ok = crypto.verify(null, Buffer.from(signed), crypto.createPublicKey(sig.key), Buffer.from(sig.signature, 'base64')) } catch (e) {}
  if (!ok) return no('the signature is BAD')
  if (flags.key && fingerprint(fs.readFileSync(path.resolve(flags.key), 'utf8')) !== fingerprint(sig.key)) return no(`signed, but by ${fingerprint(sig.key)}, not that key`)
  say(u.row('ok', `${sig.id}@${sig.version}: signed by ${fingerprint(sig.key)}${flags.key ? ' (that key)' : ''}, unchanged`))
  return 0
}

// An OS by any of its names, as Node calls it.
const OS = { linux: 'linux', macos: 'darwin', mac: 'darwin', darwin: 'darwin', windows: 'win32', win: 'win32', win32: 'win32' }
const OS_NAME = { linux: 'linux', darwin: 'macos', win32: 'windows' }

async function cmdBuild ({ args, flags }) {
  const p = await projectWithLobster()
  const prog = args.program || p.main
  if (!prog) die('creel build needs a program', ['creel build game.lobster', ''], ['"main": "game.lobster"', 'in creel.json, to build that by default'])
  if (String(flags.target || '').toLowerCase() === 'android') return buildAndroid(p, prog)
  if (String(flags.target || '').toLowerCase() === 'web') return buildWeb(p, prog, flags)
  const target = flags.target ? OS[String(flags.target).toLowerCase()] : process.platform
  if (!target) die(`--target ${flags.target}: linux, macos, windows, android or web`)
  // The Lobster that runs it there: this one for this OS, else creel.json's "lobster_for" (the pak is the same for all).
  const lf = p.lobster_for || {}
  const runner = target === process.platform && !lf[OS_NAME[target]] ? p.lobster : home(lf[OS_NAME[target]] || lf[target] || '')
  if (!runner) die(`no Lobster for ${OS_NAME[target]}`, [`"lobster_for": { "${OS_NAME[target]}": "<path>" }`, `in creel.json, once it's built there (or from its release)`])
  if (!fs.existsSync(runner)) die(`${u.path(runner)} (Lobster for ${OS_NAME[target]}) isn't there`)
  // What ships is checked before anything is made: each entry inside the project (beside the program's folder is fine)
  const ships = []
  for (const s of p.ship || []) {
    const from = path.resolve(p.cwdAbs, s)
    const rel = path.relative(p.root, from)
    if (!rel || rel.startsWith('..') || path.isAbsolute(rel)) die(`ship: ${s} is outside the game's folder`, ['"ship": ["data", "../assets"]', 'paths from "cwd", inside the folder with creel.json'])
    if (!fs.existsSync(from)) die(`ship: ${s} isn't there`)
    ships.push({ from, rel })
  }
  const app = p.app || {}
  const appArgs = (app.args || []).map(String)
  say(u.title('build', p.name, prog, OS_NAME[target]))
  // The build keeps the game's layout from its root (#361): the program's folder (Lobster, the pak, sidecar/) at its place
  // in it, so what the game reads beside that folder (../data) is beside it here too. On macOS all of it goes in an app.
  const dist = path.join(p.root, 'dist', p.name + '-' + OS_NAME[target])
  const title = String(app.title || p.name)
  const bundle = target === 'darwin' ? path.join(dist, title.replace(/[/:]/g, '-') + '.app') : null
  const out = bundle ? path.join(bundle, 'Contents', 'Resources', p.name) : dist
  const progRel = path.relative(p.root, p.cwdAbs)
  const at = path.join(out, progRel)
  fs.rmSync(dist, { recursive: true, force: true })
  fs.mkdirSync(at, { recursive: true })
  const pak = path.join(p.cwdAbs, 'default.lpak')
  fs.rmSync(pak, { force: true })
  const r = run([p.lobster, ...stackFlags(p), '--rpak', ...p.imports, prog], p.cwdAbs)
  if (!fs.existsSync(pak)) { say(u.row('bad', `${prog} didn't compile`)); say(u.quote(tail(r.out, 20), 6)); return 1 }
  say(u.row('ok', `${prog} compiled`, 'default.lpak'))
  fs.renameSync(pak, path.join(at, 'default.lpak'))
  const bin = path.basename(runner)
  fs.copyFileSync(runner, path.join(at, bin))
  fs.chmodSync(path.join(at, bin), 0o755)
  if (target === 'win32') {  // (the DLLs beside lobster.exe go too)
    for (const f of fs.readdirSync(path.dirname(runner))) if (/\.dll$/i.test(f)) fs.copyFileSync(path.join(path.dirname(runner), f), path.join(at, f))
  }
  // Lobster's own data (its fonts, shaders, controllers), which it looks for beside itself, past a bin/ it sits in
  const lfrom = path.join(path.dirname(runner), path.basename(path.dirname(runner)) === 'bin' ? '..' : '.', 'data')
  if (fs.existsSync(path.join(lfrom, 'shaders'))) fs.cpSync(lfrom, path.join(at, 'data'), { recursive: true })
  for (const s of ships) fs.cpSync(s.from, path.join(out, s.rel), { recursive: true })
  if (ships.length) say(u.row('ok', `shipped ${p.ship.join(', ')}`))
  if (addonNames(p.addons).includes('net-p2p') && shipSidecar(at, target, flags.cpu) !== 0) return 1
  // The launcher starts Lobster in the program's folder with creel.json's "app" "args", then the player's (after --, so
  // Lobster takes none of them as its own).
  const sq = (a) => `'${a.replace(/'/g, `'\\''`)}'`
  const shArgs = appArgs.map(sq).concat(['"$@"']).join(' ')
  let launcher
  if (bundle) {
    launcher = macApp(p, bundle, title, bin, progRel, shArgs)
  } else {
    launcher = { win32: 'run.bat', linux: 'run.sh' }[target]
    const dir = progRel ? '/' + progRel.split(path.sep).join('/') : ''
    fs.writeFileSync(path.join(out, launcher), target === 'win32'
      ? `@echo off\r\ncd /d "%~dp0${dir.split('/').join('\\')}"\r\n${bin} -- ${appArgs.map((a) => `"${a}"`).concat(['%*']).join(' ')}\r\n`
      : `#!/bin/sh\ncd "$(dirname "$0")${dir}" && exec ./${bin} -- ${shArgs}\n`)
    if (target !== 'win32') fs.chmodSync(path.join(out, launcher), 0o755)
  }
  say(u.row('ok', `${p.name}: built for ${OS_NAME[target]}`, u.path(bundle || out)))
  if (flags.zip && !zipBuild(p, bundle || out)) return 1
  say(u.next(bundle ? `open "${path.relative(process.cwd(), bundle)}"` : path.join(path.relative(process.cwd(), out) || '.', launcher), 'runs it'))
  return 0
}

// A macOS app round a build (#361): Contents/Resources/<name> holds it, Contents/MacOS/<name> starts it, and Info.plist
// names it (creel.json "app": { "title", "id", "icon" }). The app may be read-only (a download opened where it is runs from
// a translocated copy), so the game runs from a writable home, ~/Library/Application Support/<id>: the folders down to the
// program's are real there, everything else in them a link back into the app, so what the game writes stays out of the
// app. Its output goes to last_run.log there. Returns the launcher's path in the app.
function macApp (p, bundle, title, bin, progRel, shArgs) {
  const app = p.app || {}
  const id = String(app.id || 'org.creel.' + p.name.replace(/-/g, '_'))
  if (!/^[A-Za-z0-9-]+(\.[A-Za-z0-9-]+)+$/.test(id)) die(`creel.json app.id: "${id}" isn't a bundle id (like com.example.game)`)
  const contents = path.join(bundle, 'Contents')
  fs.mkdirSync(path.join(contents, 'MacOS'), { recursive: true })
  const prog = progRel.split(path.sep).join('/')
  const down = prog ? prog.split('/') : []
  const launch = path.join(contents, 'MacOS', p.name)
  fs.writeFileSync(launch, `#!/bin/sh
# ${title}: the build in ../Resources/${p.name}, run from a writable home (creel build, #361)
build="$(cd "$(dirname "$0")/../Resources/${p.name}" && pwd)"
home="$HOME/Library/Application Support/${id}"
# (each folder down to the program's is real in the home; whatever else the build has is a link into the app, made again
# every start, as a translocated app moves; links to what's gone are taken out)
mirror() {
	mkdir -p "$2"
	find "$2" -maxdepth 1 -type l ! -exec test -e {} \\; -exec rm -f {} \\;
	for e in "$1"/* "$1"/.[!.]*; do
		[ -e "$e" ] || continue
		n="$(basename "$e")"
		[ "$n" = "$3" ] && continue
		[ -e "$2/$n" ] && [ ! -L "$2/$n" ] && continue
		ln -sfn "$e" "$2/$n"
	done
}
b="$build"; h="$home"
for d in ${down.map((d) => `'${d}'`).join(' ')} ''; do
	mirror "$b" "$h" "$d"
	[ -n "$d" ] || break
	b="$b/$d"; h="$h/$d"
done
cd "$h" || exit 1
exec "$b/${bin}" -- ${shArgs} > "$home/last_run.log" 2>&1
`)
  fs.chmodSync(launch, 0o755)
  let icon = ''
  if (app.icon) {
    const from = path.resolve(p.root, app.icon)
    if (!fs.existsSync(from)) die(`creel.json app.icon: ${app.icon} isn't there`)
    fs.mkdirSync(path.join(contents, 'Resources'), { recursive: true })
    const to = path.join(contents, 'Resources', 'AppIcon.icns')
    if (/\.icns$/i.test(from)) { fs.copyFileSync(from, to); icon = 'AppIcon' } else if (process.platform === 'darwin') {
      const set = path.join(fs.mkdtempSync(path.join(os.tmpdir(), 'creel-icon-')), 'AppIcon.iconset')
      fs.mkdirSync(set)
      for (const s of [16, 32, 128, 256, 512]) {
        spawnSync('sips', ['-z', String(s), String(s), from, '--out', path.join(set, `icon_${s}x${s}.png`)])
        spawnSync('sips', ['-z', String(s * 2), String(s * 2), from, '--out', path.join(set, `icon_${s}x${s}@2x.png`)])
      }
      spawnSync('iconutil', ['-c', 'icns', set, '-o', to])
      fs.rmSync(path.dirname(set), { recursive: true, force: true })
      if (fs.existsSync(to)) icon = 'AppIcon'
    }
    say(u.row(icon ? 'ok' : 'info', icon ? 'the app\'s icon' : 'no icon', icon ? app.icon : 'a .png becomes the app\'s icon only when the build runs on a Mac (or give a .icns)'))
  }
  const x = (v) => String(v).replace(/&/g, '&amp;').replace(/</g, '&lt;').replace(/>/g, '&gt;')
  fs.writeFileSync(path.join(contents, 'Info.plist'), `<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
	<key>CFBundleExecutable</key><string>${x(p.name)}</string>
	<key>CFBundleIdentifier</key><string>${x(id)}</string>
	<key>CFBundleName</key><string>${x(title)}</string>
	<key>CFBundleDisplayName</key><string>${x(title)}</string>
	<key>CFBundlePackageType</key><string>APPL</string>
	<key>CFBundleShortVersionString</key><string>${x(app.version || p.version || '0.1')}</string>
	<key>CFBundleVersion</key><string>${x(app.version || p.version || '0.1')}</string>
${icon ? `	<key>CFBundleIconFile</key><string>${icon}</string>\n` : ''}	<key>LSApplicationCategoryType</key><string>${x(app.category || 'public.app-category.games')}</string>
	<key>NSHighResolutionCapable</key><true/>
</dict>
</plist>
`)
  say(u.row('ok', `${path.basename(bundle)}`, `${id}, runs from ~/Library/Application Support/${id}`))
  return launch
}

// The net-p2p addon's sidecar beside a build (#297), where net/swarm looks when $CREEL_SIDECAR isn't set: sidecar.js
// and its packages for the target (the bare runtime and the native prebuilds for that OS and CPU, the others pruned).
function shipSidecar (out, target, cpuOpt) {
  const cpu = cpuOpt || (target === process.platform ? process.arch : 'x64')
  const from = path.join(CREEL, 'sidecar')
  const to = path.join(out, 'sidecar')
  fs.mkdirSync(to, { recursive: true })
  for (const f of ['sidecar.js', 'package.json', 'package-lock.json']) fs.copyFileSync(path.join(from, f), path.join(to, f))
  const npm = process.platform === 'win32' ? 'npm.cmd' : 'npm'
  const r = spawnSync(npm, ['ci', '--omit=dev', '--no-audit', '--no-fund', '--os=' + target, '--cpu=' + cpu], { cwd: to, encoding: 'utf8' })
  if (r.status !== 0) { say(u.row('bad', 'sidecar: npm ci failed')); say(u.quote(tail((r.stdout || '') + (r.stderr || ''), 20), 6)); return 1 }
  const plat = target + '-' + cpu
  for (const f of filesUnder(to)) {  // (other platforms' prebuilds: about 100 MB of the 150)
    const m = f.split(/[\\/]/)
    const k = m.indexOf('prebuilds')
    if (k >= 0 && m[k + 1] && !m[k + 1].startsWith(plat)) fs.rmSync(path.join(to, ...m.slice(0, k + 2)), { recursive: true, force: true })
  }
  const bare = path.join(to, 'node_modules', 'bare-runtime-' + plat, 'bin', target === 'win32' ? 'bare.exe' : 'bare')
  if (!fs.existsSync(bare)) { say(u.row('bad', `sidecar: no bare runtime for ${plat} came with it`)); return 1 }
  if (target !== 'win32') fs.chmodSync(bare, 0o755)  // (npm can lose its exec bit)
  say(u.row('ok', 'sidecar/ for online play (net-p2p)', `bare for ${plat}`))
  return 0
}

// The game's data for a build whose code goes in as C++: its pak, and what it ships at place(<its path from the cwd>),
// into dir. Says what's wrong and returns false when it can't.
function packGame (p, prog, dir, place) {
  const pak = path.join(p.cwdAbs, 'default.lpak')
  fs.rmSync(pak, { force: true })
  const r = run([p.lobster, ...stackFlags(p), '--pak', ...p.imports, prog], p.cwdAbs)
  if (!fs.existsSync(pak)) { say(u.row('bad', `${prog} didn't compile`)); say(u.quote(tail(r.out, 20), 6)); return false }
  fs.copyFileSync(pak, path.join(dir, 'default.lpak'))  // (dir can be on another disk, where a rename fails)
  fs.rmSync(pak)
  for (const s of p.ship || []) {
    const from = path.resolve(p.cwdAbs, s)
    if (!fs.existsSync(from)) { say(u.row('bad', `ship: ${s} isn't there`)); return false }
    fs.cpSync(from, path.join(dir, place(path.relative(p.cwdAbs, from))), { recursive: true })
  }
  return true
}

// The program as C++, which Lobster writes into its own dev/compiled_lobster: the file, or null when it didn't compile.
function compileToCpp (p, prog, lsrc) {
  const cpp = path.join(lsrc, 'dev', 'compiled_lobster', 'src', 'compiled_lobster.cpp')
  fs.rmSync(cpp, { force: true })
  const r = run([p.lobster, ...stackFlags(p), '--cpp', ...p.imports, prog], p.cwdAbs)
  if (fs.existsSync(cpp)) return cpp
  say(u.row('bad', `${prog} didn't compile to C++`)); say(u.quote(tail(r.out, 20), 6))
  return null
}

// One file to hand out, beside the build (dir: its folder, or its macOS app); the zip keeps the run bits. ditto on macOS
// (it keeps an app whole), else zip where it's installed (zip.js holds it all in memory, so it's only for small builds).
// Says what went wrong and returns false when it can't.
function zipBuild (p, dir) {
  const app = dir.endsWith('.app')
  const zipFile = (app ? path.dirname(dir) : dir) + '.zip'
  fs.rmSync(zipFile, { force: true })
  const has = (cmd) => spawnSync(cmd, ['-h'], { stdio: 'ignore' }).error === undefined
  let r = null
  if (process.platform === 'darwin') r = spawnSync('ditto', ['-c', '-k', '--sequesterRsrc', '--keepParent', dir, zipFile], { encoding: 'utf8' })
  else if (has('zip')) {
    const name = app ? path.basename(dir) : p.name
    const stage = app ? path.dirname(dir) : fs.mkdtempSync(path.join(path.dirname(dir), '.zip-'))
    if (!app) fs.symlinkSync(dir, path.join(stage, name))
    r = spawnSync('zip', ['-q', '-r', zipFile, name], { cwd: stage, encoding: 'utf8' })
    if (!app) fs.rmSync(stage, { recursive: true, force: true })
  } else {
    const top = app ? path.basename(dir) : p.name
    const entries = filesUnder(dir).map((f) => ({ name: top + '/' + f, data: fs.readFileSync(path.join(dir, f)), mode: (fs.statSync(path.join(dir, f)).mode & 0o111) ? 0o755 : 0o644 }))
    fs.writeFileSync(zipFile, require('./zip.js').zip(entries))
  }
  if (r && (r.status !== 0 || !fs.existsSync(zipFile))) { say(u.row('bad', 'the zip failed')); say(u.quote(tail((r.stdout || '') + (r.stderr || ''), 10), 6)); return false }
  say(u.row('ok', 'zipped', u.path(zipFile)))
  return true
}

// Android: Lobster's own Android project (its dev/android-project), with the game's pak in its assets and the game
// compiled to C++ (Android runs no JIT), the game's id and name in it. With ANDROID_HOME (or ANDROID_SDK_ROOT) and an
// NDK there, Gradle builds the APK; without, the project is ready for Android Studio.
function buildAndroid (p, prog) {
  const lsrc = home(p.lobster_src || path.resolve(path.dirname(p.lobster), '..'))
  const tpl = path.join(lsrc, 'dev', 'android-project')
  if (!fs.existsSync(tpl)) die(`no ${u.path(tpl)}: Android builds need Lobster's source`, ['"lobster_src": "<the folder with dev/>"', 'in creel.json'])
  const and = p.android || {}
  const id = and.id || 'org.creel.' + p.name.replace(/-/g, '_')
  if (!/^[a-z][a-z0-9_]*(\.[a-z][a-z0-9_]*)+$/.test(id)) die(`creel.json android.id: "${id}" isn't an application id (like com.example.game)`)
  say(u.title('build', p.name, prog, 'android'))
  const out = path.join(p.root, 'dist', p.name + '-android')
  fs.rmSync(out, { recursive: true, force: true })
  fs.cpSync(tpl, out, { recursive: true, filter: (f) => !/[\\/](build|\.gradle|\.cxx|local\.properties)$/.test(f) })
  const assets = path.join(out, 'app', 'src', 'main', 'assets')
  fs.mkdirSync(assets, { recursive: true })
  fs.rmSync(path.join(assets, 'put_lbc_and_other_files_here.txt'), { force: true })
  if (!packGame(p, prog, assets, (rel) => rel)) return 1
  const cpp = compileToCpp(p, prog, lsrc)
  if (!cpp) return 1
  const jni = path.join(out, 'app', 'jni')
  fs.copyFileSync(cpp, path.join(jni, 'compiled_lobster.cpp'))
  const devRel = path.relative(jni, path.join(lsrc, 'dev')).split(path.sep).join('/')
  const mk = path.join(jni, 'Android.mk')
  fs.writeFileSync(mk, fs.readFileSync(mk, 'utf8')
    .replace(/^LOBSTER_PATH := .*$/m, `LOBSTER_PATH := ${devRel}`)
    .replace('$(LOBSTER_PATH)/compiled_lobster/src/compiled_lobster.cpp', 'compiled_lobster.cpp')
    .replace(/^(\s*)\$\(LOBSTER_PATH\)\/dev\/src \\$/m, '$1$(LOCAL_PATH)/$(LOBSTER_PATH)/src \\'))  // (the template's is from where ndk-build runs)
  // the game's id and name
  const gradle = path.join(out, 'app', 'build.gradle')
  const ndk = and.ndk || process.env.ANDROID_NDK_VERSION  // (the NDK to build with, where there are several)
  let gtext = fs.readFileSync(gradle, 'utf8').replace(/applicationId "[^"]*"/, `applicationId "${id}"`)
    .replace(/versionName "[^"]*"/, `versionName "${and.version || p.version || '1.0'}"`)
  if (and.sdk) gtext = gtext.replace(/compileSdkVersion \d+/, `compileSdkVersion ${and.sdk}`).replace(/targetSdkVersion \d+/, `targetSdkVersion ${and.sdk}`)
  if (ndk) gtext = gtext.replace(/(compileSdkVersion \d+)/, `$1\n    ndkVersion "${ndk}"`)
  fs.writeFileSync(gradle, gtext)
  const strings = path.join(out, 'app', 'src', 'main', 'res', 'values', 'strings.xml')
  const label = String(and.label || p.name).replace(/[<&>"]/g, '')
  fs.writeFileSync(strings, fs.readFileSync(strings, 'utf8').replace(/<string name="app_name">[^<]*<\/string>/, `<string name="app_name">${label}</string>`))
  say(u.row('ok', `an Android project for ${prog}`, `${u.path(out)} (${id})`))
  const sdk = process.env.ANDROID_HOME || process.env.ANDROID_SDK_ROOT
  if (!sdk) {
    say(u.row('info', 'no ANDROID_HOME', 'open it in Android Studio (with the NDK), or set ANDROID_HOME and build again for the APK'))
    return 0
  }
  fs.writeFileSync(path.join(out, 'local.properties'), `sdk.dir=${sdk}\n`)
  const gw = path.join(out, process.platform === 'win32' ? 'gradlew.bat' : 'gradlew')
  if (process.platform !== 'win32') fs.chmodSync(gw, 0o755)
  const g = spawnSync(gw, ['assembleDebug'], { cwd: out, stdio: 'inherit' })
  const apk = path.join(out, 'app', 'build', 'outputs', 'apk', 'debug', 'app-debug.apk')
  if (g.status !== 0 || !fs.existsSync(apk)) { say(u.row('bad', 'Gradle didn\'t build the APK', 'its output is above')); return 1 }
  fs.copyFileSync(apk, path.join(p.root, 'dist', p.name + '.apk'))
  say(u.row('ok', 'APK', `${u.path(path.join(p.root, 'dist', p.name + '.apk'))} (a debug build: sign a release one for a store)`))
  return 0
}

// The web (web.js): the game's pak and what it ships packed for the browser, its code compiled with Emscripten, and the
// page round it. Any web host serves the folder.
async function buildWeb (p, prog, flags) {
  const W = require('./web.js')
  const lsrc = home(p.lobster_src || path.resolve(path.dirname(p.lobster), '..'))
  if (!fs.existsSync(path.join(lsrc, 'dev', 'emscripten', 'Makefile'))) die(`no ${u.path(path.join(lsrc, 'dev', 'emscripten'))}: web builds need Lobster's source`, ['"lobster_src": "<the folder with dev/>"', 'in creel.json'])
  const em = W.findEmscripten()
  if (!em) {
    die('no Emscripten, which compiles a game for the browser', ['git clone https://github.com/emscripten-core/emsdk ~/emsdk', 'gets it'],
      ['~/emsdk/emsdk install latest && ~/emsdk/emsdk activate latest', 'sets it up (about 1.5 GB)'], ['EMSDK=<its folder>', 'if it\'s somewhere else'])
  }
  if (!L.onPath('make')) die('no make, which runs Lobster\'s web build', [process.platform === 'darwin' ? 'xcode-select --install' : 'sudo apt-get install make', ''])
  let web
  try { web = W.webConfig(p) } catch (e) { die(e.message) }
  if (!fs.existsSync(web.page)) die(`creel.json web.page: ${u.path(web.page)} isn't there`)
  say(u.title('build', p.name, prog, 'web'))
  const out = path.join(p.root, 'dist', p.name + '-web')
  fs.rmSync(out, { recursive: true, force: true })
  fs.mkdirSync(out, { recursive: true })
  const files = fs.mkdtempSync(path.join(os.tmpdir(), 'creel-web-'))
  try {
    if (!packGame(p, prog, files, W.webPath)) return 1
    const sounds = web.sounds === 'ogg' ? await W.shrinkSounds(files) : 0
    if (sounds > 0) say(u.row('ok', `${sounds} sounds as Ogg Vorbis`))
    if (sounds < 0) say(u.row('info', 'no ffmpeg', 'so its .wav sounds go as they are, about ten times the download'))
    if (!compileToCpp(p, prog, lsrc)) return 1
    say(u.row('ok', `${prog} compiled`, 'to C++'))
    fs.mkdirSync(path.join(L.creelHome(), 'logs'), { recursive: true })
    const log = path.join(L.creelHome(), 'logs', `web-${p.name}.log`)
    fs.writeFileSync(log, `${p.name} for the web\n`)
    say(u.row('info', 'compiling it to WebAssembly', flags.quick ? 'a minute or two (the first build is always whole: several)' : 'several minutes'))
    if (!await W.compile(em, lsrc, files, out, log, flags.quick)) { say(u.row('bad', 'Emscripten didn\'t build it', u.path(log))); say(u.quote(tail(fs.readFileSync(log, 'utf8'), 20), 6)); return 1 }
  } finally { fs.rmSync(files, { recursive: true, force: true }) }
  const data = W.split(path.join(out, 'game.data'))
  const wasm = { name: 'game.wasm', bytes: fs.statSync(path.join(out, 'game.wasm')).size }
  fs.writeFileSync(path.join(out, 'index.html'), W.page(fs.readFileSync(web.page, 'utf8'), web.title, { ...web.game, script: 'game.js', wasm, data }))
  const mb = [...data, wasm].reduce((n, f) => n + f.bytes, 0) / 1e6
  say(u.row('ok', `${p.name}: built for the web, ${mb.toFixed(1)} MB`, u.path(out)))
  if (flags.zip) zipBuild(p, out)
  say(u.next(`python3 -m http.server -d ${path.relative(process.cwd(), out) || '.'}`, 'serves it here, at http://localhost:8000 (a browser won\'t load it from a file)'))
  return 0
}

// ---- doctor: what's found where, what's wrong, and --fix for what Creel can set up itself

// The installed Creel's commit: a clone's HEAD, or what npm installed it from (its global lock file); null if unknown.
function installedCommit () {
  if (fs.existsSync(path.join(CREEL, '.git'))) {
    const r = spawnSync('git', ['-C', CREEL, 'rev-parse', 'HEAD'], { encoding: 'utf8' })
    return r.status === 0 ? r.stdout.trim() : null
  }
  try { return fs.readFileSync(path.join(CREEL, '.creel-commit'), 'utf8').trim() || null } catch (e) {}  // (creel update wrote it: npm keeps no record of the commit)
  try {
    const lock = JSON.parse(fs.readFileSync(path.join(CREEL, '..', '.package-lock.json'), 'utf8'))
    const m = /#([0-9a-f]{40})$/.exec(((lock.packages || {})['node_modules/creel'] || {}).resolved || '')
    return m ? m[1] : null
  } catch (e) { return null }
}

// Whether main has moved past the installed Creel, kept in ~/.creel/update.json for a day; refreshed in the background
// (creel __update-check) so no command waits on the network.
const UPDATE = () => path.join(L.creelHome(), 'update.json')
function latestMain () {
  const r = spawnSync('git', ['ls-remote', REPO, 'refs/heads/main'], { encoding: 'utf8', timeout: 15000 })
  return r.status === 0 ? (r.stdout.split(/\s/)[0] || null) : null
}
function updateCheck () {
  const local = installedCommit()
  const latest = latestMain()
  let behind = null
  if (local && latest) {
    behind = local !== latest
    if (behind && fs.existsSync(path.join(CREEL, '.git'))) {  // (a clone ahead of main, or with main in it, isn't behind)
      behind = spawnSync('git', ['-C', CREEL, 'merge-base', '--is-ancestor', latest, 'HEAD']).status !== 0
    }
  }
  const out = { checked: Date.now(), local, latest, behind }
  fs.mkdirSync(L.creelHome(), { recursive: true })
  fs.writeFileSync(UPDATE(), JSON.stringify(out) + '\n')
  return out
}
function updateNotice () {
  let c = null
  try { c = JSON.parse(fs.readFileSync(UPDATE(), 'utf8')) } catch (e) {}
  if (!c || Date.now() - c.checked > 24 * 3600 * 1000) {
    try { spawn(process.execPath, [__filename, '__update-check'], { detached: true, stdio: 'ignore' }).unref() } catch (e) {}
  }
  if (c && c.behind && c.local === installedCommit()) {
    process.stderr.write('\n' + ue.row('warn', `a newer Creel is on main (${String(c.latest).slice(0, 8)})`, '') + ue.next('creel update', '') + '\n')
  }
}

function doctorReport () {
  const p = loadProject(false)
  const raw = p ? p : null
  const found = p ? p.found : L.findLobster()
  const ver = found.found ? L.versionOf(found.path) : null
  const fmt = found.found ? L.findFmt(found.path) : null
  const fix = []  // what --fix does: 'lobster', 'creel.json', 'vendor'
  const problems = []  // { what, next?, soft? }: one with no next is what --fix sorts out
  const mine = !found.own  // (LOBSTER naming a Lobster of your own)
  const unset = ['unset LOBSTER', 'and Creel uses its own, kept at the right version for you']
  const want = L.want().slice(0, 8)
  if (!found.found) {
    if (mine) problems.push({ what: `LOBSTER is ${u.path(found.path)}, which isn't there`, next: [unset] })
    else { problems.push({ what: 'Creel\'s own Lobster isn\'t built yet' }); fix.push('lobster') }
  } else if (!mine && ver.status !== 'same') {
    problems.push({ what: `Creel's own Lobster is behind: Creel now needs ${want}` }); fix.push('lobster')
  } else if (mine && ver.status === 'older') problems.push({ what: `your Lobster (LOBSTER) is older than the one Creel needs (${want})`, next: [unset] })
  else if (mine && ver.status !== 'same' && ver.status !== 'newer') {
    problems.push({ what: `your Lobster (LOBSTER) ${ver.status === 'other' ? 'isn\'t' : 'may not be'} the one Creel needs (${want})`, next: [unset], soft: true })
  }
  const lobsterOk = found.found && !problems.some((x) => !x.soft)
  if (found.found && !fs.existsSync(fmt)) {
    if (!mine) { if (!fix.includes('lobster')) fix.push('lobster') } else problems.push({ what: 'your Lobster (LOBSTER) has no lobsterfmt beside it, and creel lint needs one', next: [unset] })
  }
  const tools = L.tools()
  const needTools = fix.includes('lobster') ? tools.filter((t) => !t.found) : []
  if (fix.includes('lobster') && !L.canBuild()) problems.push({ what: 'Creel can\'t build Lobster on Windows by itself', next: [['dev/lobster/lobster.sln', 'build Release with Visual Studio, then set LOBSTER to it']] })
  for (const t of needTools) problems.push({ what: `${t.name} isn't installed (building Lobster needs it)`, next: [[t.how, '']] })
  let game = null
  if (p) {
    const own = gameCreel(p)
    const known = addons()
    game = { name: p.name, file: p.file, creel: own ? { path: own, there: fs.existsSync(path.join(own, 'bin', 'creel.js')), vendored: p.creel_vendored || null } : null, tests: Object.keys(p.tests), addons: Object.keys(p.addons), missingAddons: Object.keys(p.addons).filter((a) => !known[a]), renamed: p.renamed, oldLobster: found.ignored }
    if (game.creel && !game.creel.there) {
      if (p.creel_vendored) { problems.push({ what: `the vendored Creel at ${p.creel} isn't there` }); fix.push('vendor') } else problems.push({ what: `creel.json's "creel" is ${own}, which isn't there`, next: [['creel vendor', 'fetches one'], ['take "creel" out of creel.json', 'to use the installed one']] })
    }
    for (const a of game.missingAddons) problems.push({ what: `addon ${a} isn't in this Creel`, next: [['creel addons', 'lists them']] })
    if (found.ignored) { problems.push({ what: `creel.json still has "lobster" (${u.path(found.ignored)}), which Creel no longer uses` }); fix.push('creel.json') }
  }
  let update = null
  try { update = JSON.parse(fs.readFileSync(UPDATE(), 'utf8')) } catch (e) {}
  return { p: raw, creel: { path: CREEL, version: VERSION, commit: installedCommit(), git: fs.existsSync(path.join(CREEL, '.git')), update }, node: process.version, lobster: { ...found, version: ver, lobsterfmt: fmt && fs.existsSync(fmt) ? fmt : null, ok: lobsterOk }, tools, game, problems, fix }
}

// What --fix does, in a line.
function fixSays (fix) {
  const say = { lobster: `builds Lobster ${L.want().slice(0, 8)} into ${u.path(L.ownDir())} (a few minutes, once)`, 'creel.json': 'takes the old "lobster" out of creel.json', vendor: 'fetches the vendored Creel' }
  return fix.map((f) => say[f]).join('; ')
}

async function cmdDoctor ({ flags }) {
  let d = doctorReport()
  if (flags.fix && d.fix.length) {
    if (!flags.json) say(u.title('doctor --fix', fixSays(d.fix)))
    for (const f of d.fix) {
      if (f === 'lobster') await setUp(`building Lobster ${L.want().slice(0, 8)} into ${ue.path(L.ownDir())}`)
      if (f === 'vendor') { const p = d.p; vendor(p, p.creel_vendored.ref || 'main', p.creel_vendored.from || REPO, p.creel || 'vendor/creel') }
      if (f === 'creel.json') {
        const cj = JSON.parse(fs.readFileSync(d.p.file, 'utf8'))
        delete cj.lobster
        fs.writeFileSync(d.p.file, JSON.stringify(cj, null, 2) + '\n')
        if (!flags.json) say(u.row('ok', 'creel.json', 'took out the old "lobster": Creel uses its own', 12))
      }
    }
    if (!flags.json) say('')
    d = doctorReport()
  }
  const hard = d.problems.filter((x) => !x.soft)
  if (flags.json) {
    const { p, ...rest } = d
    say(JSON.stringify({ ok: !hard.length && !d.fix.length, ...rest }, null, 2))
    return hard.length || d.fix.length ? 1 : 0
  }
  const W = d.fix.includes('lobster') ? 22 : 12
  const row = (kind, label, detail) => say(u.row(kind, label, detail, W))
  say(u.title('doctor', 'what\'s found where'))
  say(u.head('Creel'))
  row('ok', `creel ${d.creel.version}`, `${u.path(d.creel.path)} (${d.creel.git ? 'a git clone' : 'npm'}${d.creel.commit ? ' at ' + d.creel.commit.slice(0, 8) : ''})`)
  row('ok', 'node', d.node)
  if (d.creel.update && d.creel.update.behind && d.creel.update.local === d.creel.commit) row('warn', 'update', `a newer Creel is out (${String(d.creel.update.latest).slice(0, 8)}): creel update gets it`)
  say(u.head('Lobster'))
  const lb = d.lobster
  const want = L.want().slice(0, 8)
  if (lb.found) row('ok', 'lobster', `${u.path(lb.path)} (${lb.own ? 'Creel\'s own' : 'yours, from LOBSTER'})`)
  else row('bad', 'lobster', lb.own ? 'not built yet: npm can\'t install Lobster, so Creel builds its own' : `LOBSTER is ${u.path(lb.path)}, which isn't there`)
  if (lb.version) {
    const v = lb.version
    const at = v.commit ? v.commit.slice(0, 8) : null
    if (v.status === 'same') row('ok', 'version', `${at}, the one Creel needs`)
    else if (lb.own) row('bad', 'version', `${at || 'unknown'}, but Creel now needs ${want}`)
    else if (v.status === 'newer') row('ok', 'version', `${at}, newer than the one Creel needs (${want})`)
    else if (v.status === 'older') row('warn', 'version', `${at}, older than the one Creel needs (${want})`)
    else if (v.status === 'other') row('warn', 'version', `${at}, not the one Creel needs (${want})`)
    else row('warn', 'version', `can't tell (it isn't a git clone); Creel needs ${want}`)
  }
  if (lb.found) row(lb.lobsterfmt ? 'ok' : (lb.own ? 'bad' : 'warn'), 'lobsterfmt', lb.lobsterfmt ? 'beside it, for creel lint' : 'not beside it (creel lint needs it)')
  if (d.fix.includes('lobster')) {
    for (const t of d.tools) row(t.found ? 'ok' : 'bad', t.name, t.found ? 'installed' : 'not installed (building Lobster needs it)')
  }
  say(u.head('Game'))
  if (!d.game) { row('skip', 'none here', 'creel new <dir> makes one') } else {
    const g = d.game
    row('ok', g.name, u.path(g.file))
    if (!g.creel) row('ok', 'creel', `uses the installed Creel (${u.path(CREEL)})`)
    else if (!g.creel.there) row('bad', 'creel', `creel.json's "creel" is ${u.path(g.creel.path)}, which isn't there`)
    else row('ok', 'creel', `uses its own Creel at ${path.relative(path.dirname(g.file), g.creel.path) || g.creel.path}${g.creel.vendored ? ` (vendored: ${g.creel.vendored.ref} at ${String(g.creel.vendored.commit).slice(0, 12)})` : ''}`)
    if (g.oldLobster) row('warn', 'lobster', `creel.json names ${u.path(g.oldLobster)}, which Creel no longer uses`)
    row('info', 'tests', g.tests.join(', ') || 'none')
    row('info', 'addons', g.addons.join(', ') || 'none')
    for (const a of g.missingAddons) row('bad', a, 'not in this Creel')
    for (const a of g.renamed) row('warn', a, `called ${RENAMED[a]} now`)
  }
  say('')
  const soft = d.problems.filter((x) => x.soft)
  if (!hard.length && !d.fix.length) {
    say(u.good(u.bold('✔ ready')) + (d.game ? '' : u.dim('   creel new <dir> starts a game')))
    for (const x of soft) { say(u.row('warn', x.what)); for (const [c, why] of x.next || []) say(u.next(c, why)) }
    return 0
  }
  say(u.bad(u.bold(`✘ ${plural(hard.length, 'thing')} to sort out`)))
  for (const x of hard) say(u.row('bad', x.what))
  for (const x of soft) say(u.row('warn', x.what))
  say('')
  const steps = [...new Map([...hard, ...soft].flatMap((x) => x.next || []).map((n) => [n[0], n])).values()]
  for (const [c, why] of steps) say(u.next(c, why))
  if (d.fix.length && L.canBuild()) say(u.next('creel doctor --fix', fixSays(d.fix)))
  return 1
}

// ---- the command line

// A game that names its own Creel gets that copy's creel for everything but what picks the copy (#289). It finds the
// installed Creel's packages through NODE_PATH, so a vendored copy needs no node_modules of its own.
const OWN = new Set(['new', 'vendor', 'update', 'doctor', 'help', '--help', '-h', '--version', '-v', '__update-check', undefined])
function handOver (argv) {
  if (OWN.has(argv[0]) || process.env.CREEL_HANDED) return null
  const p = loadProject(false)
  const own = gameCreel(p)
  if (!own || own === CREEL) return null
  const cli = path.join(own, 'bin', 'creel.js')
  if (!fs.existsSync(cli)) die(`creel.json's creel is ${u.path(own)}, which isn't there: creel vendor fetches it${p.creel_vendored ? '' : ', or take "creel" out of creel.json to use the installed one'}`, ['creel vendor', 'fetches it'], ['creel doctor', 'what\'s found where'])
  const modules = path.dirname(path.dirname(require.resolve('paparam/package.json')))
  const env = { ...process.env, CREEL_HANDED: '1', NODE_PATH: [modules, process.env.NODE_PATH].filter(Boolean).join(path.delimiter) }
  const r = spawnSync(process.execPath, [cli].concat(argv), { stdio: 'inherit', env })
  return r.status === null ? 1 : r.status
}

function cli () {
  const { command, flag, arg, rest, summary, description, header, footer, bail, sloppy } = require('paparam')
  const json = () => flag('--json', 'Print the results as JSON instead (for agents and CI)')
  // (runners return an exit code, or a promise of one)
  const go = (fn) => async (c) => { const code = await fn(c, Array.isArray(c.rest) ? c.rest : []); if (typeof code === 'number') process.exitCode = code }
  const passed = []  // (what came after --: handed on as it is)
  const commands = [
    command('new', summary('Make a new game: creel.json, a headless sim, the MCP wired up, a first test'),
      description('A game on core alone by default (any game), or --template rts with the strategy addon,\nfog and the isometric look. Lobster is set up too if it isn\'t yet. With no folder, it\nasks.'),
      arg('[dir]', 'The game\'s folder (empty, or only git\'s files)'), flag('--name <name>', 'Its name (default: the folder\'s): lower-case letters, digits and -'),
      flag('--template|-t <template>', 'bare (default) or rts'), go(cmdNew)),
    command('check', summary('Compile the game\'s programs and run its tests'), description('The programs are creel.json "check"; the tests, "tests".'), json(), go(cmdCheck)),
    command('test', summary('Run the game\'s test suites (all of them by default)'), rest('[...suite]', 'Only these suites'), json(), go((c, r) => cmdTest(c, r))),
    command('lint', summary('Check the layout (lobsterfmt) and that the game\'s files compile with no warnings'),
      description('Lobster\'s style guide, as lobsterfmt lays it out, for every file of the game\'s\nprograms (creel.json "lint", or "check"), and no compiler warnings in the game\'s own\nfiles. Creel\'s files are Creel\'s.'),
      flag('--fix', 'Write the layout (warnings are still the game\'s to fix)'), json(), go(cmdLint)),
    command('run', summary('Run the game (creel.json "main") with stack traces; a crash keeps a log'),
      description('Arguments go to the game. A crash\'s output is kept in .creel/crash-<time>.log.'), sloppy({ flags: true, args: true }), rest('[...args]', 'The game\'s own arguments'), go((c, r) => cmdRun(r.concat(passed)))),
    command('lobster', summary('Run any Lobster program in the game\'s folder, with Creel on the import path'),
      sloppy({ flags: true, args: true }), rest('[...args]', 'A program and Lobster\'s arguments'), go((c, r) => cmdLobster(r.concat(passed.length ? ['--'].concat(passed) : [])))),
    command('mcp', summary('Serve the game\'s MCP over stdio (what .mcp.json starts)'), go(cmdMcp)),
    command('replay', summary('Drive the headless sim from a script'), arg('<script>', 'A script (.json)'), arg('[out]', 'Where the results go (.json)'),
      flag('--html <page>', 'The run as a page that plays it'), go(cmdReplay)),
    command('call', summary('Call the MCP\'s tools from the command line, on one sim'),
      description('Each tool is a name (creel_ may be left off), then its args as JSON if it has any:\n  creel call start \'{"args":{}}\' step \'{"ticks":600}\' bodies --out shots\ncreel call list names the tools.'),
      sloppy({ args: true }), rest('[...tools]', 'Tools, each with its args'), flag('--out <dir>', 'Where pictures go (default: here)'), go((c, r) => cmdCall(c, r))),
    command('doctor', summary('Say what\'s found where and what\'s missing; --fix sets it up'),
      description('Creel, Lobster (Creel\'s own, or yours from LOBSTER, and whether it\'s the one Creel\nneeds), lobsterfmt, what building Lobster needs, and the game here, then what\'s wrong\nin plain words. --fix builds Creel\'s own Lobster into ~/.creel/lobster (CREEL_HOME\nmoves it), takes an old "lobster" out of creel.json and fetches a vendored Creel\nthat\'s missing.'),
      flag('--fix', 'Set up what\'s missing'), json(), go(cmdDoctor)),
    command('update', summary('Take the newest Creel: npm installs it again, or a vendored copy or clone is fetched'), go(cmdUpdate)),
    command('vendor', summary('Keep Creel at a branch, tag or commit inside the game (vendor/creel)'),
      arg('[ref]', 'A branch, tag or commit (default main, or the one it has)'), flag('--from <repo>', 'Where from (default Casaide/creel)'),
      flag('--to <dir>', 'Where in the game (default vendor/creel)'), flag('--remove', 'Go back to the installed Creel'), go(cmdVendor)),
    command('addons', summary('List the addons, and which the game uses'), json(), go(cmdAddons)),
    command('add', summary('Use an addon (and what it requires): into creel.json and onto the import path'), arg('<addon>', 'Its name (creel addons lists them)'), go(cmdAdd)),
    command('pack', summary('Zip a mod or content pack, its pack.json checked, with a content hash'), arg('[dir]', 'The pack\'s folder (default: here)'),
      flag('--sign <key>', 'Sign it with a key from creel keygen (a .sig beside the zip)'), go(cmdPack)),
    command('keygen', summary('Make a key for signing packs: keys/<name>.key and .pub'), arg('[name]', 'Its name (default packs)'), go(cmdKeygen)),
    command('verify', summary('Check a pack\'s signature'), arg('<zip>', 'The pack'), flag('--key <pub>', 'Only this signer'), go(cmdVerify)),
    command('build', summary('A runnable build: the game as a pak beside Lobster and what it ships'),
      description('For another OS with creel.json "lobster_for" naming its Lobster. android: Lobster\'s\nAndroid project with the game in it (creel.json "android": { "id", "label", "sdk",\n"ndk" }), and the APK where ANDROID_HOME is set. web: a page to put on any web host\n(creel.json "web": { "title", "shape", "args", "keep", "pixels", "sounds",\n"page" }), compiled with Emscripten.'),
      arg('[program]', 'Default: creel.json "main"'), flag('--target <os>', 'linux, macos, windows, android or web (default: this one)'),
      flag('--cpu <arch>', 'For the net-p2p sidecar (default: this one)'), flag('--quick', 'web: compiled in about half the time and a little slower to play, to try a change'),
      flag('--zip', 'A zip of it too'), go(cmdBuild))
  ]
  const names = commands.map((c) => c.name)
  const onbail = (b) => {
    let err = b.err
    if (!err) {
      const at = b.command && b.command.name !== 'creel' ? b.command.name : null
      if (b.reason === 'UNKNOWN_ARG' && !at) {
        const near = closest(String(b.arg && b.arg.value), names)
        err = new Stop(`no command "${b.arg && b.arg.value}"`, [...(near ? [[`creel ${near}`, 'did you mean this?']] : []), ['creel --help', 'lists them']])
      } else {
        const what = b.flag ? `--${b.flag.name}` : b.arg ? `"${b.arg.value}"` : ''
        const why = { UNKNOWN_FLAG: `no ${what} flag`, UNKNOWN_ARG: `didn't expect ${what}`, INVALID_FLAG: `${what} needs a value`, MISSING_ARG: `missing ${b.arg ? b.arg.name || what : 'an argument'}` }[b.reason] || `${b.reason} ${what}`
        err = new Stop(`creel${at ? ' ' + at : ''}: ${why}`, [[`creel ${at ? at + ' ' : ''}--help`, at ? 'its arguments and flags' : 'the commands']])
      }
    }
    if (!(err instanceof Stop)) { process.stderr.write(ue.bad('✘ ') + (err.stack || String(err)) + '\n'); process.exitCode = 1; return }
    process.stderr.write(ue.bad('✘ ') + err.message + '\n')
    for (const n of err.next) process.stderr.write(typeof n === 'string' ? '  ' + ue.dim(n) + '\n' : ue.next(n[0], n[1]) + '\n')
    process.exitCode = 2
  }
  const root = command('creel',
    header(u.bold(u.blue('creel')) + ' ' + VERSION + u.dim(' · a deterministic lockstep game engine in Lobster')),
    summary('One command for a game on Creel: make it, check it, run it, ship it'),
    footer(u.dim('creel <command> --help for its flags · creel doctor when something\'s missing · ') + u.blue('github.com/Casaide/creel')),
    flag('--version|-v', 'Print the version'),
    bail(onbail),
    ...commands,
    command('help', summary('Help for a command'), arg('[command]', 'The command'), (c) => {
      const sub = c.args.command ? root._definedCommands.get(c.args.command) : root
      if (!sub) return onbail({ reason: 'UNKNOWN_ARG', arg: { value: c.args.command }, command: root })
      say(sub.help())
    }),
    (c) => {
      if (c.flags.version) say(`creel ${VERSION}${installedCommit() ? ' (' + installedCommit().slice(0, 8) + ')' : ''} · Lobster ${L.want().slice(0, 8)}`)
      else say(root.help())
    })
  return { root, passed }
}

async function main (argv) {
  if (argv[0] === '__update-check') { updateCheck(); return 0 }
  let handed = null
  try { handed = handOver(argv) } catch (e) {
    if (!(e instanceof Stop)) throw e
    process.stderr.write(ue.bad('✘ ') + e.message + '\n')
    for (const n of e.next) process.stderr.write(ue.next(n[0], n[1]) + '\n')
    return 2
  }
  if (handed !== null) return handed
  const { root, passed } = cli()
  const dash = argv.indexOf('--')
  if (dash >= 0) { passed.push(...argv.slice(dash + 1)); argv = argv.slice(0, dash) }
  const c = root.parse(argv)
  const running = c && c.running
  if (running) await running
  const quiet = new Set(['mcp', 'run', 'lobster', 'call', 'replay'])
  if (process.stdout.isTTY && !argv.includes('--json') && !quiet.has(argv[0]) && !process.env.CREEL_HANDED && !process.env.CREEL_NO_UPDATE_CHECK) updateNotice()
  return process.exitCode
}

if (require.main === module) {
  process.stdout.on('error', (e) => { if (e.code === 'EPIPE') process.exit(0); throw e })
  main(process.argv.slice(2)).then((code) => { if (typeof code === 'number') process.exitCode = code })
}
module.exports = { main, findProject, addons }
