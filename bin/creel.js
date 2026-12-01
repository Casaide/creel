#!/usr/bin/env node
// creel: one command for a game on Creel (#264). Plain Node 18 or newer, no packages.
//
//   creel new <dir> [--name <name>]   a new game: creel.json, a headless sim, the MCP wired up, a first test
//   creel test [suite ...]            run the game's test suites (creel.json "tests"), all by default
//   creel check                       compile the game's programs (creel.json "check") and run its tests
//   creel run [args ...]              run the game (creel.json "main")
//   creel mcp                         serve the game's MCP over stdio (what .mcp.json starts)
//   creel replay <script.json> [out]  drive the headless sim from a script (mcp/creel-run.js)
//   creel addons                      the addons there are, and which the game uses
//   creel add <addon>                 use an addon: into creel.json, and the import line to add
//   creel doctor                      what's found where: Lobster, its version, Creel, the game
//
// The game's creel.json (found from the current folder up):
//   { "name": "my-game", "creel": "creel", "lobster": "~/Dev/lobster/bin/lobster", "cwd": "src",
//     "main": "game.lobster", "check": ["game.lobster", "mcp_server.lobster"],
//     "tests": { "sim": ["{lobster}", "test_sim.lobster"] },
//     "addons": { "synth": "0.1.0" },
//     "mcp": { "server": "mcp_server.lobster", "start_help": "...", "capture": [...] } }
// LOBSTER in the environment overrides "lobster".
'use strict'
const fs = require('fs')
const os = require('os')
const path = require('path')
const { spawnSync, spawn } = require('child_process')

const CREEL = path.resolve(__dirname, '..')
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
  return p
}

function addons () {
  const out = {}
  const dir = path.join(CREEL, 'addons')
  for (const n of fs.readdirSync(dir)) {
    const f = path.join(dir, n, 'addon.json')
    if (fs.existsSync(f)) out[n] = JSON.parse(fs.readFileSync(f, 'utf8'))
  }
  return out
}

const fill = (args, p) => args.map((a) => a.replace('{lobster}', p.lobster))

function run (args, cwd) {
  const r = spawnSync(args[0], args.slice(1), { cwd, encoding: 'utf8', maxBuffer: 1 << 28 })
  if (r.error) return { code: 127, out: String(r.error.message) }
  return { code: r.status === null ? 1 : r.status, out: (r.stdout || '') + (r.stderr || '') }
}

const tail = (out, n) => out.split('\n').filter((l) => l.trim() && !/warning/.test(l)).slice(-n).join('\n')

// ---- the commands

function cmdNew (args) {
  const dir = args.find((a) => !a.startsWith('--'))
  if (!dir) die('creel new <dir>')
  const ni = args.indexOf('--name')
  const name = ni >= 0 ? args[ni + 1] : path.basename(path.resolve(dir))
  if (!/^[a-z0-9][a-z0-9-]*$/.test(name || '')) die('a game\'s name is lower-case letters, digits and -')
  const root = path.resolve(dir)
  if (fs.existsSync(root) && fs.readdirSync(root).length) die(root + ' is there and not empty')
  const src = path.join(root, 'src')
  fs.mkdirSync(path.join(src, 'hooks'), { recursive: true })
  const creelRel = path.relative(root, CREEL).split(path.sep).join('/')
  const fromSrc = path.relative(src, CREEL).split(path.sep).join('/')
  const plain = path.join(CREEL, 'examples', 'plain', 'src')
  for (const f of fs.readdirSync(path.join(plain, 'hooks'))) fs.copyFileSync(path.join(plain, 'hooks', f), path.join(src, 'hooks', f))
  const mods = fs.readFileSync(path.join(plain, 'sim_modules.lobster'), 'utf8').split('import from "../../../').join(`import from "${fromSrc}/`)
  fs.writeFileSync(path.join(src, 'sim_modules.lobster'), mods)
  fs.writeFileSync(path.join(src, 'mcp_server.lobster'), [
    `// ${name}'s side of Creel's MCP (${creelRel}/mcp/README.md): how a match starts, steps and saves.`,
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
    'check(vlen(3000, 4000) == 5000, "the engine is there")',
    '',
    'print "test_game: {passes} passed, {fails} failed"',
    ''].join('\n'))
  const project = {
    name,
    creel: creelRel,
    lobster: '~/Dev/lobster/bin/lobster',
    cwd: 'src',
    check: ['mcp_server.lobster', 'test_game.lobster'],
    tests: { game: ['{lobster}', 'test_game.lobster'] },
    addons: Object.fromEntries(['visibility', 'fog-look'].map((n) => [n, addons()[n].version])),  // (the template's sim takes these)
    mcp: { server: 'mcp_server.lobster', start_help: 'args: the game\'s own (write them here once mcp_start reads them)' }
  }
  fs.writeFileSync(path.join(root, 'creel.json'), JSON.stringify(project, null, 2) + '\n')
  fs.writeFileSync(path.join(root, '.mcp.json'), JSON.stringify({ mcpServers: { [name]: { command: 'node', args: [`${creelRel}/bin/creel.js`, 'mcp'] } } }, null, 2) + '\n')
  fs.copyFileSync(path.join(CREEL, 'examples', 'plain', 'rules-contract.md'), path.join(root, 'rules-contract.md'))
  fs.writeFileSync(path.join(root, 'README.md'), `# ${name}\n\nA game on [Creel](${creelRel}). \`creel test\` runs its tests, \`creel check\` compiles it, \`creel mcp\` lets an agent play it headless.\nIts rules start as a contract: rules-contract.md.\n`)
  say(`made ${name} in ${root}`)
  say(`  creel.json, .mcp.json, src/sim_modules.lobster, src/mcp_server.lobster, src/test_game.lobster, src/hooks/`)
  say(`  next: cd ${dir} && creel test   (creel is ${path.join(CREEL, 'bin', 'creel.js')}; npm link in ${CREEL} puts it on the PATH)`)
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
    const r = run([p.lobster, '--compile-only', prog], p.cwdAbs)
    const errs = r.out.split('\n').filter((l) => /error:/.test(l))
    say(`${prog}: ${errs.length || r.code ? 'FAILED' : 'compiles'}`)
    if (errs.length || r.code) { bad++; say(errs.slice(0, 10).map((l) => '  ' + l).join('\n') || tail(r.out, 10)) }
  }
  const known = addons()
  for (const a of Object.keys(p.addons)) if (!known[a]) { say(`addon ${a}: not in this Creel`); bad++ }
  return cmdTest([]) || (bad ? 1 : 0)
}

function cmdRun (args) {
  const p = loadProject()
  if (!p.main) die('no "main" in creel.json')
  const r = spawnSync(p.lobster, [p.main].concat(args.length ? ['--'].concat(args) : []), { cwd: p.cwdAbs, stdio: 'inherit' })
  return r.status === null ? 1 : r.status
}

function cmdMcp () {
  const p = loadProject()
  const child = spawn(process.execPath, [path.join(CREEL, 'mcp', 'creel-mcp.js'), p.file], { stdio: 'inherit' })
  child.on('exit', (c) => process.exit(c === null ? 1 : c))
}

function cmdReplay (args) {
  const p = loadProject()
  if (!args[0]) die('creel replay <script.json> [out.json]')
  const r = spawnSync(process.execPath, [path.join(CREEL, 'mcp', 'creel-run.js'), p.file].concat(args), { stdio: 'inherit' })
  return r.status === null ? 1 : r.status
}

function cmdAddons () {
  const p = loadProject(false)
  for (const [n, a] of Object.entries(addons()).sort()) {
    const used = p && p.addons[n] ? ' (used)' : ''
    say(`${n} ${a.version}${used}: ${a.summary}`)
    say(`  requires ${a.requires.join(', ')}; ${a.status === 'moved' ? 'import from "<creel>/' + a.import_from + '"' : 'in src/ for now: nothing to add'}`)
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
  say(`${want.join(', ')} in creel.json`)
  const creelFromSrc = path.relative(p.cwdAbs, CREEL).split(path.sep).join('/')
  for (const x of want) {
    if (all[x].status !== 'moved') continue
    say(`  ${x}: import from "${creelFromSrc}/${all[x].import_from}" beside the game's import from Creel's src, then its modules`)
    if (all[x].entry) say(`    and import ${all[x].entry} after lib.world: that installs it`)
  }
}

function cmdDoctor () {
  const p = loadProject(false)
  const lobster = p ? p.lobster : home(process.env.LOBSTER || '~/Dev/lobster/bin/lobster')
  say(`creel: ${CREEL}`)
  const want = fs.readFileSync(path.join(CREEL, 'LOBSTER_VERSION'), 'utf8').trim()
  say(`lobster: ${lobster} ${fs.existsSync(lobster) ? 'found' : 'NOT FOUND (set LOBSTER or creel.json "lobster")'}; Creel was last tested with ${want}`)
  say(`node: ${process.version}`)
  if (p) {
    say(`game: ${p.name} (${p.file})`)
    const pinned = p.creel ? path.resolve(p.root, p.creel) : null
    if (pinned && pinned !== CREEL) say(`  creel.json's creel is ${pinned}, but this is ${CREEL}`)
    say(`  tests: ${Object.keys(p.tests).join(', ') || 'none'}; addons: ${Object.keys(p.addons).join(', ') || 'none'}`)
  } else say('game: none here (creel new <dir>)')
}

function main (argv) {
  const [cmd, ...args] = argv
  switch (cmd) {
    case 'new': return cmdNew(args)
    case 'test': return cmdTest(args)
    case 'check': return cmdCheck()
    case 'run': return cmdRun(args)
    case 'mcp': return cmdMcp()
    case 'replay': return cmdReplay(args)
    case 'addons': return cmdAddons()
    case 'add': return cmdAdd(args)
    case 'doctor': return cmdDoctor()
    default: {
      const head = fs.readFileSync(__filename, 'utf8').split('\n').slice(2, 14).map((l) => l.replace(/^\/\/ ?/, '')).join('\n')
      say(head)
      return cmd && cmd !== 'help' && cmd !== '--help' ? 2 : 0
    }
  }
}

if (require.main === module) {
  process.stdout.on('error', (e) => { if (e.code === 'EPIPE') process.exit(0); throw e })
  const code = main(process.argv.slice(2))
  if (typeof code === 'number') process.exitCode = code
}
module.exports = { main, findProject, addons }
