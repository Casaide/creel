#!/usr/bin/env node
// creel: one command for a game on Creel (#264). Plain Node 18 or newer, no packages.
//
//   creel new <dir> [--name <name>] [--template bare|rts]   a new game: creel.json, a headless sim, the MCP wired up, a first
//                                     test; bare is core alone (any game), rts adds the strategy addon, fog and the isometric look
//   creel test [suite ...]            run the game's test suites (creel.json "tests"), all by default
//   creel check                       compile the game's programs (creel.json "check") and run its tests
//   creel run [args ...]              run the game (creel.json "main") with stack traces; a crash's output is kept in
//                                     .creel/crash-<time>.log ("stack_traces": false: compiled without them)
//   creel lobster [args ...]          Lobster in the game's folder with Creel on its import path (any program: a sheet,
//                                     an audit, a screenshot)
//   creel mcp                         serve the game's MCP over stdio (what .mcp.json starts)
//   creel replay <script.json> [out] [--html page.html]
//                                     drive the headless sim from a script (mcp/creel-run.js); --html: the run as a page
//   creel call <tool> ['<json>'] ...  MCP tools from the command line, one sim for the list (pictures saved: --out <dir>)
//   creel update                      the newest Creel the game uses: a vendored copy fetched again from its ref, or the
//                                     installed one (a git clone pulled; an npm install says the command)
//   creel vendor [<ref>] [--from <repo>] [--to <dir>] [--remove]
//                                     keep Creel at a branch, tag or commit inside the game (vendor/creel by default),
//                                     as plain files named in creel.json; --remove: back to the installed Creel
//   creel addons                      the addons there are, and which the game uses
//   creel add <addon>                 use an addon: into creel.json, which puts its folder on Lobster's import path
//   creel pack <dir> [--sign <key>]   a mod or content pack as a zip, its pack.json checked, with a content hash;
//                                     signed with a key from creel keygen, a .sig beside it
//   creel keygen [name]               a signing key for packs: keys/<name>.key (keep it) and keys/<name>.pub (share it)
//   creel verify <zip> [--key <pub>]  a pack's signature: the zip is what was signed, by that key if one is given
//   creel build [program] [--target <os>] [--cpu <arch>] [--zip]
//                                     a runnable build: the game compiled to a pak, beside Lobster and what it ships;
//                                     for another OS (linux, macos, windows) with creel.json "lobster_for" naming its
//                                     Lobster; android: Lobster's Android project with the game in it as a pak and C++
//                                     (creel.json "android": { "id", "label", "sdk", "ndk" }), and the APK where ANDROID_HOME is set
//   creel doctor                      what's found where: Lobster, its version, Creel, the game
//
// Creel is installed once (npm install -g github:Casaide/creel, or npm link in a clone) and games use that copy. A game
// that keeps its own (creel vendor) names it in creel.json's "creel", and the installed creel hands every command to
// that copy's, so the command, the MCP and the modules always match (#289). Each Lobster run gets --import for Creel's
// src and the game's addons, so a game's sources need no import from "../creel/..." lines.
//
// The game's creel.json (found from the current folder up):
//   { "name": "my-game", "lobster": "~/Dev/lobster/bin/lobster", "cwd": "src",
//     "main": "game.lobster", "check": ["game.lobster", "mcp_server.lobster"],
//     "tests": { "sim": ["{lobster}", "test_sim.lobster"] },
//     "addons": { "synth": "0.1.0" },
//     "ship": ["data", "assets"], "lobster_for": { "windows": "~/lobster-win/lobster.exe" }, "pack_check": ["{lobster}", "check_pack.lobster", "{pack}"],
//     "mcp": { "server": "mcp_server.lobster", "start_help": "...", "capture": [...] } }
// LOBSTER in the environment overrides "lobster". "creel": "vendor/creel" with "creel_vendored": { "from", "ref", "commit" }
// is a vendored Creel (creel vendor writes both).
'use strict'
const fs = require('fs')
const os = require('os')
const path = require('path')
const { spawnSync, spawn } = require('child_process')

const { CREEL, RENAMED, addonNames, lobsterImports, withImports } = require('./imports.js')
const REPO = 'https://github.com/Casaide/creel.git'
const home = (p) => (p && p.startsWith('~/') ? path.join(os.homedir(), p.slice(2)) : p)
const say = (s) => process.stdout.write(s + '\n')
const die = (s) => { process.stderr.write('creel: ' + s + '\n'); process.exit(2) }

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
  if (!file) { if (need) die('no creel.json here or above (creel new <dir> makes a game)'); return null }
  const p = JSON.parse(fs.readFileSync(file, 'utf8'))
  p.file = file
  p.root = path.dirname(file)
  p.lobster = home(process.env.LOBSTER || p.lobster || 'lobster')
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

// args without its --flags, and the flags: --name value, or --name alone (true).
function flags (args, valued) {
  const rest = []; const f = {}
  for (let k = 0; k < args.length; k++) {
    const m = /^--([a-z-]+)$/.exec(args[k])
    if (!m) { rest.push(args[k]); continue }
    if (valued.includes(m[1])) { if (k + 1 >= args.length) die(`--${m[1]} needs a value`); f[m[1]] = args[++k] } else f[m[1]] = true
  }
  return [rest, f]
}

const fill = (args, p) => withImports(args, p.lobster, p.imports)

function run (args, cwd) {
  const r = spawnSync(args[0], args.slice(1), { cwd, encoding: 'utf8', maxBuffer: 1 << 28 })
  if (r.error) return { code: 127, out: String(r.error.message) }
  return { code: r.status === null ? 1 : r.status, out: (r.stdout || '') + (r.stderr || '') }
}

const tail = (out, n) => out.split('\n').filter((l) => l.trim() && !/warning/.test(l)).slice(-n).join('\n')

// ---- the commands

function cmdNew (args) {
  const [rest, f] = flags(args, ['name', 'template'])
  const dir = rest[0]
  if (!dir) die('creel new <dir> [--template bare|rts]')
  const name = f.name || path.basename(path.resolve(dir))
  if (!/^[a-z0-9][a-z0-9-]*$/.test(name || '')) die('a game\'s name is lower-case letters, digits and -')
  const template = f.template || 'bare'
  const from = { bare: 'bare', rts: 'plain' }[template]
  if (!from) die(`no template "${template}": bare (core alone, any game) or rts (with the strategy addon, fog and the isometric look)`)
  const root = path.resolve(dir)
  // (a folder with only git's files in it is fine: git init first, then creel new .)
  const allowed = new Set(['.git', '.gitignore'])
  const extra = fs.existsSync(root) ? fs.readdirSync(root).filter((n) => !allowed.has(n)) : []
  if (extra.length) die(root + ' is there and not empty (' + extra.slice(0, 5).join(', ') + '); only git\'s files may be')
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
    lobster: '~/Dev/lobster/bin/lobster',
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
  say(`made ${name} in ${root}`)
  say(`  creel.json, .mcp.json, src/sim_modules.lobster, src/mcp_server.lobster, src/test_game.lobster, src/hooks/`)
  say(`  next: cd ${dir} && creel test   (on the Creel installed at ${CREEL}; creel vendor keeps a copy in the game instead)`)
}

function cmdTest (args) {
  const p = loadProject()
  const names = args.length ? args : Object.keys(p.tests)
  if (!names.length) die('no tests in creel.json')
  let bad = 0
  for (const n of names) {
    const suite = p.tests[n]
    if (!suite) { say(`${n}: no such suite (${Object.keys(p.tests).join(', ')})`); bad++; continue }
    const r = run(fill(suite, p), p.cwdAbs)
    say(`${n}: ${r.code === 0 ? 'passed' : 'FAILED (exit ' + r.code + ')'}`)
    const t = tail(r.out, r.code === 0 ? 1 : 30)
    if (t) say(t.split('\n').map((l) => '  ' + l).join('\n'))
    if (r.code !== 0 || / [1-9]\d* failed/.test(t)) bad++
  }
  return bad ? 1 : 0
}

function cmdCheck () {
  const p = loadProject()
  let bad = 0
  for (const prog of p.check || []) {
    const r = run([p.lobster, '--compile-only', ...p.imports, prog], p.cwdAbs)
    const errs = r.out.split('\n').filter((l) => /error:/.test(l))
    say(`${prog}: ${errs.length || r.code ? 'FAILED' : 'compiles'}`)
    if (errs.length || r.code) { bad++; say(errs.slice(0, 10).map((l) => '  ' + l).join('\n') || tail(r.out, 10)) }
  }
  const known = addons()
  for (const a of Object.keys(p.addons)) if (!known[a]) { say(`addon ${a}: not in this Creel`); bad++ }
  for (const a of p.renamed) say(`addon ${a} is called ${RENAMED[a]} now: creel.json can say so`)
  return cmdTest([]) || (bad ? 1 : 0)
}

// The game, compiled with code locations and stack traces (#287; creel.json "stack_traces": false: without), its output
// passed through and its tail kept: on an error exit, written to .creel/crash-<time>.log beside creel.json.
function cmdRun (args) {
  const p = loadProject()
  if (!p.main) die('no "main" in creel.json')
  const flags = p.stack_traces === false ? [] : ['--runtime-stack-traces']
  const argv = flags.concat(p.imports, [p.main], args.length ? ['--'].concat(args) : [])
  const child = spawn(p.lobster, argv, { cwd: p.cwdAbs, stdio: ['inherit', 'pipe', 'pipe'] })
  let kept = ''
  const keep = (out) => (chunk) => {
    out.write(chunk)
    kept = (kept + chunk.toString('utf8')).slice(-(1 << 16))
  }
  child.stdout.on('data', keep(process.stdout))
  child.stderr.on('data', keep(process.stderr))
  return new Promise((resolve) => {
    child.on('error', (e) => { say(`creel run: ${p.lobster}: ${e.message}`); resolve(1) })
    child.on('close', (code, signal) => {
      const status = code === null ? 1 : code
      if (status !== 0) {
        const dir = path.join(p.root, '.creel')
        fs.mkdirSync(dir, { recursive: true })
        if (!fs.existsSync(path.join(dir, '.gitignore'))) fs.writeFileSync(path.join(dir, '.gitignore'), '*\n')
        const file = path.join(dir, `crash-${new Date().toISOString().replace(/[:.]/g, '-')}.log`)
        fs.writeFileSync(file, `${[p.lobster].concat(argv).join(' ')}\n(in ${p.cwdAbs}; exit ${signal || code})\n\n${kept}`)
        say(`crash log: ${path.relative(process.cwd(), file) || file}`)
      }
      resolve(status)
    })
  })
}

function cmdMcp () {
  const p = loadProject()
  const child = spawn(process.execPath, [path.join(CREEL, 'mcp', 'creel-mcp.js'), p.file], { stdio: 'inherit' })
  child.on('exit', (c) => process.exit(c === null ? 1 : c))
}

// MCP tools from the command line (#266), for an agent or a person without the game's MCP attached: one sim for the whole
// list, so a start, steps and queries follow on. Each tool is a name (creel_ may be left off), then its args as JSON if it
// has any. Text goes to stdout, a line a result; pictures are saved as files in --out (the current folder by default).
//   creel call start '{"args":{}}' step '{"ticks":600}' bodies clip --out shots
function cmdCall (args) {
  const p = loadProject()
  const [rest, f] = flags(args, ['out'])
  const calls = []
  for (let k = 0; k < rest.length; k++) {
    const name = rest[k].startsWith('creel_') ? rest[k] : 'creel_' + rest[k]
    let a = {}
    if (k + 1 < rest.length && /^\s*\{/.test(rest[k + 1])) {
      try { a = JSON.parse(rest[++k]) } catch (e) { die(`${name}'s args aren't JSON: ${rest[k]}`) }
    }
    calls.push([name, a])
  }
  if (!calls.length) die('creel call <tool> [\'<args as JSON>\'] [<tool> ...] [--out <dir>]   (the tools: creel call list)')
  const out = path.resolve(typeof f.out === 'string' ? f.out : '.')
  const child = spawn(process.execPath, [path.join(CREEL, 'mcp', 'creel-mcp.js'), p.file], { stdio: ['pipe', 'pipe', 'inherit'] })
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
  return (async () => {
    let bad = 0
    let shots = 0
    await rpc('initialize', { protocolVersion: '2025-06-18', capabilities: {}, clientInfo: { name: 'creel call', version: '1' } })
    for (const [name, a] of calls) {
      if (name === 'creel_list') {
        const r = await rpc('tools/list', {})
        for (const t of r.result.tools) say(`${t.name.replace(/^creel_/, '')}: ${t.description.split('. ')[0]}`)
        continue
      }
      const r = await rpc('tools/call', { name, arguments: a })
      const res = r.result || { isError: true, content: [{ type: 'text', text: JSON.stringify(r.error) }] }
      if (res.isError) bad++
      for (const c of res.content || []) {
        if (c.type === 'text') say(`${name}${res.isError ? ' (error)' : ''}: ${c.text}`)
        else if (c.type === 'image') {
          fs.mkdirSync(out, { recursive: true })
          const file = path.join(out, `${name.replace(/^creel_/, '')}-${++shots}.png`)
          fs.writeFileSync(file, Buffer.from(c.data, 'base64'))
          say(`${name}: picture ${file}`)
        }
      }
    }
    child.stdin.end()
    child.kill()
    process.exitCode = bad ? 1 : 0
  })()
}

// The newest Creel the game uses (#266, #289): a vendored copy fetched again from its ref; the installed one pulled when
// it's a git clone (npm link), or the npm command to run when it isn't; an old submodule's remote branch. Says what it
// moved from and to.
function cmdUpdate () {
  const p = loadProject()
  if (p.creel_vendored) return vendor(p, p.creel_vendored.ref || 'main', p.creel_vendored.from || REPO, p.creel || 'vendor/creel')
  const dir = gameCreel(p) || CREEL
  const head = () => (spawnSync('git', ['-C', dir, 'rev-parse', '--short', 'HEAD'], { encoding: 'utf8' }).stdout || '').trim()
  const before = head()
  if (!before && dir === CREEL) { say(`creel: installed at ${CREEL}, not a git clone: npm install -g github:Casaide/creel takes the newest`); return 0 }
  if (!before) die(`${dir} isn't a git checkout of Creel`)
  const rel = path.relative(p.root, dir)
  const sub = !rel.startsWith('..') && spawnSync('git', ['-C', p.root, 'config', '-f', '.gitmodules', '--get-regexp', 'path'], { encoding: 'utf8' }).stdout.split('\n').some((l) => l.split(' ')[1] === rel.split(path.sep).join('/'))
  const r = sub
    ? spawnSync('git', ['-C', p.root, 'submodule', 'update', '--init', '--remote', rel], { stdio: 'inherit' })
    : spawnSync('git', ['-C', dir, 'pull', '--ff-only'], { stdio: 'inherit' })
  if (r.status !== 0) return r.status || 1
  const after = head()
  say(before === after ? `creel: already at ${after}` : `creel: ${before} to ${after}${sub ? ' (commit the submodule to keep it)' : ''}`)
  return 0
}

// Creel at a ref, inside the game as plain files (#289): a choice a game makes to hold an older or newer Creel than the
// installed one. The copy is whole, its commit named in creel.json, and the installed creel hands commands to it.
function cmdVendor (argv) {
  const [args, f] = flags(argv, ['from', 'to'])
  const p = loadProject()
  if (f.remove) {
    const raw = JSON.parse(fs.readFileSync(p.file, 'utf8'))
    if (!raw.creel_vendored) die('creel.json names no vendored Creel')
    const dir = path.resolve(p.root, raw.creel)
    if (path.relative(p.root, dir).startsWith('..')) die(`${dir} is outside the game: not removing it`)
    fs.rmSync(dir, { recursive: true, force: true })
    delete raw.creel
    delete raw.creel_vendored
    fs.writeFileSync(p.file, JSON.stringify(raw, null, 2) + '\n')
    say(`creel: ${path.relative(p.root, dir)} removed; the game uses the installed Creel (${CREEL})`)
    return 0
  }
  const was = p.creel_vendored || {}
  return vendor(p, args[0] || was.ref || 'main', f.from || was.from || REPO, f.to || p.creel || 'vendor/creel')
}

function vendor (p, ref, from, to) {
  const dir = path.resolve(p.root, to)
  const rel = path.relative(p.root, dir).split(path.sep).join('/')
  if (!rel || rel.startsWith('..')) die(`--to ${to}: a folder inside the game`)
  const fromAbs = fs.existsSync(home(from)) ? path.resolve(home(from)) : from  // (a local clone, or a URL)
  const tmp = fs.mkdtempSync(path.join(os.tmpdir(), 'creel-vendor-'))
  try {
    const git = (a, cwd) => spawnSync('git', a, { cwd, encoding: 'utf8' })
    let r = git(['clone', '--quiet', '--no-checkout', fromAbs, tmp])
    if (r.status !== 0) die(`couldn't clone ${from}: ${(r.stderr || '').trim()}`)
    const branch = git(['rev-parse', '--verify', '--quiet', 'origin/' + ref], tmp).status === 0  // (else a tag or a commit)
    r = git(['checkout', '--quiet', branch ? 'origin/' + ref : ref], tmp)
    if (r.status !== 0) die(`no ${ref} in ${from}: ${(r.stderr || '').trim()}`)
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
    say(before && before !== commit ? `creel: ${rel} from ${before.slice(0, 12)} to ${short} (${ref})` : before ? `creel: ${rel} already at ${short} (${ref})` : `creel: ${rel} is Creel ${ref} at ${short}; every creel command here runs it`)
    return 0
  } finally { fs.rmSync(tmp, { recursive: true, force: true }) }
}

// Lobster with Creel on its import path, in the game's folder: any program of the game's, as creel run runs main.
function cmdLobster (args) {
  const p = loadProject()
  const r = spawnSync(p.lobster, p.imports.concat(args), { cwd: p.cwdAbs, stdio: 'inherit' })
  if (r.error) die(`${p.lobster}: ${r.error.message}`)
  return r.status === null ? 1 : r.status
}

function cmdReplay (args) {
  const p = loadProject()
  if (!args[0]) die('creel replay <script.json> [out.json] [--html page.html]')
  const r = spawnSync(process.execPath, [path.join(CREEL, 'mcp', 'creel-run.js'), p.file].concat(args), { stdio: 'inherit' })
  return r.status === null ? 1 : r.status
}

function cmdAddons () {
  const p = loadProject(false)
  for (const [n, a] of Object.entries(addons()).sort()) {
    const used = p && p.addons[n] ? ' (used)' : ''
    say(`${n} ${a.version}${used}: ${a.summary}`)
    say(`  requires ${a.requires.join(', ')}; ${a.status === 'moved' ? a.import_from + ' on the import path once added' : 'in src/ for now'}`)
  }
}

function cmdAdd (args) {
  const p = loadProject()
  const all = addons()
  const n = args[0]
  if (!all[n]) die(`no addon "${n}" (creel addons lists them)`)
  const want = []
  const visit = (x) => { if (x === 'core' || want.includes(x)) return; for (const r of all[x].requires) visit(r); want.push(x) }
  visit(n)
  const raw = JSON.parse(fs.readFileSync(p.file, 'utf8'))
  raw.addons = raw.addons || {}
  for (const x of want) raw.addons[x] = all[x].version
  fs.writeFileSync(p.file, JSON.stringify(raw, null, 2) + '\n')
  say(`${want.join(', ')} in creel.json: their folders are on Lobster's import path in every creel command`)
  for (const x of want) {
    if (all[x].status === 'moved' && all[x].entry) say(`  ${x}: import ${all[x].entry} after lib.world: that installs it`)
  }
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

function cmdPack (argv) {
  const [args, opt] = flags(argv, ['sign'])
  const dir = path.resolve(args[0] || '.')
  const mf = path.join(dir, 'pack.json')
  if (!fs.existsSync(mf)) die(`no pack.json in ${dir}`)
  let m
  try { m = JSON.parse(fs.readFileSync(mf, 'utf8')) } catch (e) { die(`pack.json isn't JSON: ${e.message}`) }
  const problems = []
  if (!/^[a-z0-9_]+$/.test(m.id || '')) problems.push('"id": lower-case letters, digits and _')
  if (!/^\d+\.\d+(\.\d+)?$/.test(m.version || '')) problems.push('"version": like 0.1.0')
  if (!m.name) problems.push('"name": what players see')
  if (m.data && !fs.existsSync(path.join(dir, m.data))) problems.push(`"data": ${m.data} isn't there`)
  if (problems.length) { say('pack.json needs:'); for (const p of problems) say('  ' + p); return 1 }
  const p = loadProject(false)
  if (p && p.pack_check) {
    const r = run(fill(p.pack_check, p).map((a) => a.replace('{pack}', dir)), p.cwdAbs)
    say(`the game's check: ${r.code === 0 ? 'passed' : 'FAILED'}`)
    if (r.code !== 0) { say(tail(r.out, 20)); return 1 }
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
  say(`${m.id}@${m.version}: ${files.length} files, content ${hash}`)
  say(`  ${out}`)
  if (opt.sign) {
    const key = crypto.createPrivateKey(fs.readFileSync(path.resolve(opt.sign)))
    const pub = crypto.createPublicKey(key).export({ type: 'spki', format: 'pem' })
    const sha = crypto.createHash('sha256').update(zipped).digest('hex')
    const signed = `creel-pack\n${m.id}\n${m.version}\n${sha}\n`
    const sig = { id: m.id, version: m.version, sha256: sha, signer: fingerprint(pub), key: pub, signature: crypto.sign(null, Buffer.from(signed), key).toString('base64') }
    fs.writeFileSync(out + '.sig', JSON.stringify(sig, null, 1) + '\n')
    say(`  signed by ${sig.signer}: ${out}.sig`)
  }
  return 0
}

// A public key's short name: the first 16 hex of the sha256 of its DER.
function fingerprint (pubPem) {
  const crypto = require('crypto')
  return crypto.createHash('sha256').update(crypto.createPublicKey(pubPem).export({ type: 'spki', format: 'der' })).digest('hex').slice(0, 16)
}

function cmdKeygen (args) {
  const crypto = require('crypto')
  const name = args[0] || 'packs'
  if (!/^[A-Za-z0-9_-]+$/.test(name)) die('a key name is letters, digits, - and _')
  const dir = path.resolve('keys')
  const keyFile = path.join(dir, name + '.key')
  if (fs.existsSync(keyFile)) die(`${keyFile} is there already: a new key would orphan what it signed`)
  fs.mkdirSync(dir, { recursive: true })
  const { publicKey, privateKey } = crypto.generateKeyPairSync('ed25519')
  fs.writeFileSync(keyFile, privateKey.export({ type: 'pkcs8', format: 'pem' }), { mode: 0o600 })
  const pub = publicKey.export({ type: 'spki', format: 'pem' })
  fs.writeFileSync(path.join(dir, name + '.pub'), pub)
  if (!fs.existsSync(path.join(dir, '.gitignore'))) fs.writeFileSync(path.join(dir, '.gitignore'), '*.key\n')
  say(`key ${fingerprint(pub)}: ${keyFile} signs (keep it out of git; keys/.gitignore does), ${name}.pub checks`)
  return 0
}

function cmdVerify (argv) {
  const crypto = require('crypto')
  const [args, opt] = flags(argv, ['key'])
  if (!args[0]) die('creel verify <zip> [--key <pub>]')
  const zipFile = path.resolve(args[0])
  if (!fs.existsSync(zipFile + '.sig')) { say(`${args[0]}: not signed (no .sig beside it)`); return 1 }
  let sig
  try { sig = JSON.parse(fs.readFileSync(zipFile + '.sig', 'utf8')) } catch (e) { say(`${args[0]}.sig isn't JSON`); return 1 }
  const sha = crypto.createHash('sha256').update(fs.readFileSync(zipFile)).digest('hex')
  if (sha !== sig.sha256) { say(`${args[0]}: CHANGED since it was signed`); return 1 }
  const signed = `creel-pack\n${sig.id}\n${sig.version}\n${sha}\n`
  let ok = false
  try { ok = crypto.verify(null, Buffer.from(signed), crypto.createPublicKey(sig.key), Buffer.from(sig.signature, 'base64')) } catch (e) {}
  if (!ok) { say(`${args[0]}: the signature is BAD`); return 1 }
  if (opt.key && fingerprint(fs.readFileSync(path.resolve(opt.key), 'utf8')) !== fingerprint(sig.key)) {
    say(`${args[0]}: signed, but by ${fingerprint(sig.key)}, not that key`); return 1
  }
  say(`${sig.id}@${sig.version}: signed by ${fingerprint(sig.key)}${opt.key ? ' (that key)' : ''}, unchanged`)
  return 0
}

// An OS by any of its names, as Node calls it.
const OS = { linux: 'linux', macos: 'darwin', mac: 'darwin', darwin: 'darwin', windows: 'win32', win: 'win32', win32: 'win32' }
const OS_NAME = { linux: 'linux', darwin: 'macos', win32: 'windows' }

function cmdBuild (argv) {
  const [args, opt] = flags(argv, ['target', 'cpu'])
  const p = loadProject()
  const prog = args[0] || p.main
  if (!prog) die('creel build <program> (or "main" in creel.json)')
  if (String(opt.target || '').toLowerCase() === 'android') return buildAndroid(p, prog)
  const target = opt.target ? OS[String(opt.target).toLowerCase()] : process.platform
  if (!target) die(`--target: linux, macos, windows or android`)
  // The Lobster that runs it there: this one for this OS, else creel.json's "lobster_for" (the pak is the same for all).
  const lf = p.lobster_for || {}
  const runner = target === process.platform && !lf[OS_NAME[target]] ? p.lobster : home(lf[OS_NAME[target]] || lf[target] || '')
  if (!runner) die(`no Lobster for ${OS_NAME[target]}: build it there (or get its release) and name it in creel.json "lobster_for": { "${OS_NAME[target]}": "<path>" }`)
  if (!fs.existsSync(runner)) die(`${runner} (Lobster for ${OS_NAME[target]}) isn't there`)
  const out = path.join(p.root, 'dist', p.name + '-' + OS_NAME[target])
  fs.rmSync(out, { recursive: true, force: true })
  fs.mkdirSync(out, { recursive: true })
  const pak = path.join(p.cwdAbs, 'default.lpak')
  fs.rmSync(pak, { force: true })
  const r = run([p.lobster, '--rpak', ...p.imports, prog], p.cwdAbs)
  if (!fs.existsSync(pak)) { say(`${prog}: didn't compile`); say(tail(r.out, 20)); return 1 }
  fs.renameSync(pak, path.join(out, 'default.lpak'))
  const bin = path.basename(runner)
  fs.copyFileSync(runner, path.join(out, bin))
  fs.chmodSync(path.join(out, bin), 0o755)
  if (target === 'win32') {  // (the DLLs beside lobster.exe go too)
    for (const f of fs.readdirSync(path.dirname(runner))) if (/\.dll$/i.test(f)) fs.copyFileSync(path.join(path.dirname(runner), f), path.join(out, f))
  }
  for (const s of p.ship || []) {
    const from = path.resolve(p.cwdAbs, s)
    if (!fs.existsSync(from)) { say(`ship: ${s} isn't there`); return 1 }
    fs.cpSync(from, path.join(out, path.relative(p.cwdAbs, from)), { recursive: true })
  }
  if (addonNames(p.addons).includes('net-p2p') && shipSidecar(out, target, opt.cpu) !== 0) return 1
  const launcher = { win32: 'run.bat', darwin: 'run.command', linux: 'run.sh' }[target]  // (the game's args after --, so Lobster takes none of them as its own)
  fs.writeFileSync(path.join(out, launcher), target === 'win32' ? `@echo off\r\ncd /d "%~dp0"\r\n${bin} -- %*\r\n` : `#!/bin/sh\ncd "$(dirname "$0")" && exec ./${bin} -- "$@"\n`)
  if (target !== 'win32') fs.chmodSync(path.join(out, launcher), 0o755)
  say(`${p.name}: built ${prog} for ${OS_NAME[target]} in ${out}`)
  say(`  ${launcher} runs it; ${(p.ship || []).length} folders shipped beside it`)
  if (opt.zip) {  // (one file to hand out; the zip keeps the run bits)
    const entries = filesUnder(out).map((f) => ({ name: p.name + '/' + f, data: fs.readFileSync(path.join(out, f)), mode: (fs.statSync(path.join(out, f)).mode & 0o111) ? 0o755 : 0o644 }))
    fs.writeFileSync(out + '.zip', require('./zip.js').zip(entries))
    say(`  ${out}.zip`)
  }
  return 0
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
  if (r.status !== 0) { say('sidecar: npm ci failed'); say(tail((r.stdout || '') + (r.stderr || ''), 20)); return 1 }
  const plat = target + '-' + cpu
  for (const f of filesUnder(to)) {  // (other platforms' prebuilds: about 100 MB of the 150)
    const m = f.split(/[\\/]/)
    const k = m.indexOf('prebuilds')
    if (k >= 0 && m[k + 1] && !m[k + 1].startsWith(plat)) fs.rmSync(path.join(to, ...m.slice(0, k + 2)), { recursive: true, force: true })
  }
  const bare = path.join(to, 'node_modules', 'bare-runtime-' + plat, 'bin', target === 'win32' ? 'bare.exe' : 'bare')
  if (!fs.existsSync(bare)) { say(`sidecar: no bare runtime for ${plat} came with it`); return 1 }
  if (target !== 'win32') fs.chmodSync(bare, 0o755)  // (npm can lose its exec bit)
  say(`  sidecar/ for online play (net-p2p), bare for ${plat}`)
  return 0
}

// Android: Lobster's own Android project (its dev/android-project), with the game's pak in its assets and the game
// compiled to C++ (Android runs no JIT), the game's id and name in it. With ANDROID_HOME (or ANDROID_SDK_ROOT) and an
// NDK there, Gradle builds the APK; without, the project is ready for Android Studio.
function buildAndroid (p, prog) {
  const lsrc = home(p.lobster_src || path.resolve(path.dirname(p.lobster), '..'))
  const tpl = path.join(lsrc, 'dev', 'android-project')
  if (!fs.existsSync(tpl)) die(`no ${tpl}: Android builds need Lobster's source (creel.json "lobster_src": the folder with dev/)`)
  const and = p.android || {}
  const id = and.id || 'org.creel.' + p.name.replace(/-/g, '_')
  if (!/^[a-z][a-z0-9_]*(\.[a-z][a-z0-9_]*)+$/.test(id)) die(`creel.json android.id: "${id}" isn't an application id (like com.example.game)`)
  const out = path.join(p.root, 'dist', p.name + '-android')
  fs.rmSync(out, { recursive: true, force: true })
  fs.cpSync(tpl, out, { recursive: true, filter: (f) => !/[\\/](build|\.gradle|\.cxx|local\.properties)$/.test(f) })
  // the pak (the data; the code goes in as C++)
  const pak = path.join(p.cwdAbs, 'default.lpak')
  fs.rmSync(pak, { force: true })
  let r = run([p.lobster, '--pak', ...p.imports, prog], p.cwdAbs)
  if (!fs.existsSync(pak)) { say(`${prog}: didn't compile`); say(tail(r.out, 20)); return 1 }
  const assets = path.join(out, 'app', 'src', 'main', 'assets')
  fs.mkdirSync(assets, { recursive: true })
  fs.rmSync(path.join(assets, 'put_lbc_and_other_files_here.txt'), { force: true })
  fs.renameSync(pak, path.join(assets, 'default.lpak'))
  for (const sh of p.ship || []) {
    const from = path.resolve(p.cwdAbs, sh)
    if (!fs.existsSync(from)) { say(`ship: ${sh} isn't there`); return 1 }
    fs.cpSync(from, path.join(assets, path.relative(p.cwdAbs, from)), { recursive: true })
  }
  // the code, as C++ (Lobster writes it into its own dev/compiled_lobster)
  const cpp = path.join(lsrc, 'dev', 'compiled_lobster', 'src', 'compiled_lobster.cpp')
  fs.rmSync(cpp, { force: true })
  r = run([p.lobster, '--cpp', ...p.imports, prog], p.cwdAbs)
  if (!fs.existsSync(cpp)) { say(`${prog}: didn't compile to C++`); say(tail(r.out, 20)); return 1 }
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
  say(`${p.name}: an Android project for ${prog} in ${out} (${id})`)
  const sdk = process.env.ANDROID_HOME || process.env.ANDROID_SDK_ROOT
  if (!sdk) {
    say('  no ANDROID_HOME: open it in Android Studio (with the NDK), or set ANDROID_HOME and build again for the APK')
    return 0
  }
  fs.writeFileSync(path.join(out, 'local.properties'), `sdk.dir=${sdk}\n`)
  const gw = path.join(out, process.platform === 'win32' ? 'gradlew.bat' : 'gradlew')
  if (process.platform !== 'win32') fs.chmodSync(gw, 0o755)
  const g = spawnSync(gw, ['assembleDebug'], { cwd: out, stdio: 'inherit' })
  const apk = path.join(out, 'app', 'build', 'outputs', 'apk', 'debug', 'app-debug.apk')
  if (g.status !== 0 || !fs.existsSync(apk)) { say('  Gradle didn\'t build the APK (its output is above)'); return 1 }
  fs.copyFileSync(apk, path.join(p.root, 'dist', p.name + '.apk'))
  say(`  ${path.join(p.root, 'dist', p.name + '.apk')} (a debug build: sign a release one for a store)`)
  return 0
}

function cmdDoctor () {
  const p = loadProject(false)
  const lobster = p ? p.lobster : home(process.env.LOBSTER || '~/Dev/lobster/bin/lobster')
  say(`creel: ${CREEL}`)
  const want = fs.readFileSync(path.join(CREEL, 'LOBSTER_VERSION'), 'utf8').trim()
  say(`lobster: ${lobster} ${fs.existsSync(lobster) ? 'found' : 'NOT FOUND (set LOBSTER or creel.json "lobster")'}; Creel was last tested with ${want}`)
  if (!fs.existsSync(lobster)) {
    say('  to build it (Linux; macOS has dev/build_osx.sh), with SDL\'s build dependencies installed (on Ubuntu, the list in')
    say(`  ${path.join(CREEL, '.github', 'workflows', 'android.yml')}):`)
    say('    git clone https://github.com/Drache93/lobster.git ~/Dev/lobster')
    say(`    git -C ~/Dev/lobster checkout ${want}`)
    say('    cd ~/Dev/lobster/dev && cmake -DCMAKE_BUILD_TYPE=Release . && make -j4   (it lands in ~/Dev/lobster/bin/lobster)')
  }
  say(`node: ${process.version}`)
  if (p) {
    say(`game: ${p.name} (${p.file})`)
    const own = gameCreel(p)
    const v = p.creel_vendored
    if (!own) say(`  uses the installed Creel (${CREEL})`)
    else if (!fs.existsSync(path.join(own, 'bin', 'creel.js'))) say(`  creel.json's creel is ${own}, which isn't there: creel vendor fetches it${v ? '' : ', or take "creel" out to use the installed one'}`)
    else say(`  uses its own Creel at ${own}${v ? ` (vendored: ${v.ref} at ${String(v.commit).slice(0, 12)})` : ''}${own === CREEL ? '' : `, not the installed ${CREEL}`}`)
    say(`  tests: ${Object.keys(p.tests).join(', ') || 'none'}; addons: ${Object.keys(p.addons).join(', ') || 'none'}`)
  } else say('game: none here (creel new <dir>)')
}

// A game that names its own Creel gets that copy's creel for everything but what picks the copy (#289).
const OWN = new Set(['new', 'vendor', 'update', 'doctor', 'help', '--help', undefined])
function handOver (argv) {
  if (OWN.has(argv[0]) || process.env.CREEL_HANDED) return null
  const p = loadProject(false)
  const own = gameCreel(p)
  if (!own || own === CREEL) return null
  const cli = path.join(own, 'bin', 'creel.js')
  if (!fs.existsSync(cli)) die(`creel.json's creel is ${own}, which isn't there: creel vendor fetches it${p.creel_vendored ? '' : ', or take "creel" out of creel.json to use the installed one'}`)
  const r = spawnSync(process.execPath, [cli].concat(argv), { stdio: 'inherit', env: { ...process.env, CREEL_HANDED: '1' } })
  return r.status === null ? 1 : r.status
}

function main (argv) {
  const handed = handOver(argv)
  if (handed !== null) return handed
  const [cmd, ...args] = argv
  switch (cmd) {
    case 'new': return cmdNew(args)
    case 'test': return cmdTest(args)
    case 'check': return cmdCheck()
    case 'run': return cmdRun(args)
    case 'mcp': return cmdMcp()
    case 'replay': return cmdReplay(args)
    case 'call': return cmdCall(args)
    case 'update': return cmdUpdate()
    case 'vendor': return cmdVendor(args)
    case 'lobster': return cmdLobster(args)
    case 'addons': return cmdAddons()
    case 'add': return cmdAdd(args)
    case 'doctor': return cmdDoctor()
    case 'pack': return cmdPack(args)
    case 'build': return cmdBuild(args)
    case 'keygen': return cmdKeygen(args)
    case 'verify': return cmdVerify(args)
    default: {
      const lines = fs.readFileSync(__filename, 'utf8').split('\n')
      const head = lines.slice(2, lines.findIndex((l) => /^\/\/ {3}creel doctor/.test(l)) + 1).map((l) => l.replace(/^\/\/ ?/, '')).join('\n')
      say(head)
      return cmd && cmd !== 'help' && cmd !== '--help' ? 2 : 0
    }
  }
}

if (require.main === module) {
  process.stdout.on('error', (e) => { if (e.code === 'EPIPE') process.exit(0); throw e })
  const code = main(process.argv.slice(2))
  if (typeof code === 'number') process.exitCode = code
  else if (code && typeof code.then === 'function') code.then((c) => { process.exitCode = c })
}
module.exports = { main, findProject, addons }
