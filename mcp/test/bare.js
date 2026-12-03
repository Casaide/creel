// Drives creel-mcp.js against examples/bare (core alone: no strategy addon, no fog), as an agent making a game that isn't an
// RTS would: start an empty world with bodies, step, look, query, ask Lua, rewind. Run by check.sh:
//   LOBSTER=<lobster> node mcp/test/bare.js
'use strict'
const path = require('path')
const os = require('os')
const fs = require('fs')
const { spawn } = require('child_process')

const root = path.resolve(__dirname, '../..')
const proc = spawn(process.execPath, [path.join(root, 'mcp/creel-mcp.js'), path.join(root, 'examples/bare/creel-mcp.json')], { stdio: ['pipe', 'pipe', 'ignore'], env: { ...process.env, CREEL_SCRATCH: fs.mkdtempSync(path.join(os.tmpdir(), 'creel-scratch-')) } })
let buf = ''
const waiting = new Map()
proc.stdout.on('data', d => {
  buf += d
  let n
  while ((n = buf.indexOf('\n')) >= 0) {
    const m = JSON.parse(buf.slice(0, n))
    buf = buf.slice(n + 1)
    const w = waiting.get(m.id)
    if (w) { waiting.delete(m.id); w(m) }
  }
})
let next = 1
function rpc (method, params) {
  const id = next++
  proc.stdin.write(JSON.stringify({ jsonrpc: '2.0', id, method, params }) + '\n')
  return new Promise(resolve => waiting.set(id, resolve))
}
const tool = async (name, args) => (await rpc('tools/call', { name, arguments: args })).result
const body = r => { try { return JSON.parse(r.content[0].text) } catch (e) { return r.content[0].text } }

let passed = 0
let failed = 0
function check (ok, what) {
  if (ok) passed++
  else { failed++; console.log('FAIL: ' + what) }
}

async function main () {
  await rpc('initialize', { protocolVersion: '2025-06-18', capabilities: {}, clientInfo: { name: 'test', version: '0' } })
  const list = (await rpc('tools/list', {})).result.tools.map(t => t.name)
  const names = body(await tool('creel_names', {}))
  check(names.commands.length === 0 && names.unit_types.length === 0, 'no addon: no RTS commands, no unit types (' + JSON.stringify(names.commands) + ')')
  const ships = [[0, 1, 5000, 5000, 100, 0, 500], [1, 2, 30000, 5000, -100, 0, 500]]
  const st = await tool('creel_start', { args: { w: 40, h: 30, bodies: ships } })
  check(!st.isError && body(st).started === true, 'an empty world starts (' + JSON.stringify(st) + ')')
  const s50 = body(await tool('creel_step', { ticks: 50 }))
  check(s50.tick === 50, 'it steps: tick ' + s50.tick)
  const bodies = body(await tool('creel_bodies', {})).bodies
  check(bodies.length === 2 && bodies[0].x === 10000 && bodies[1].x === 25000, 'the bodies flew with their velocities (' + JSON.stringify(bodies.map(b => b.x)) + ')')
  const ray = body(await tool('creel_query', { shape: 'ray', x0: 0, y0: 5000, x1: 39000, y1: 5000 }))
  check(ray.hits && ray.hits.length === 2 && ray.hits[0].id === 1 && ray.hits[0].x === 9500, 'a ray hits both, nearest first (' + JSON.stringify(ray) + ')')
  const circ = body(await tool('creel_query', { shape: 'circle', x: 25000, y: 5000, r: 1000 }))
  check(JSON.stringify(circ.ids) === '[2]', 'a circle overlaps the one under it (' + JSON.stringify(circ) + ')')
  const ent = body(await tool('creel_entity', { id: 2 }))
  check(ent.body && ent.body.owner === 1, 'an entity by id is the body (' + JSON.stringify(ent).slice(0, 120) + ')')
  const ev = await tool('creel_eval', { code: 'return tick() * 10 + player_count() + team(1) * 100' })
  check(!ev.isError && body(ev).values[0] === 602, 'core\'s Lua reads the match (' + JSON.stringify(body(ev)) + ')')
  const schema = body(await tool('creel_schema', {}))
  const colOwners = new Set(schema.columns.map(c => c.owner))
  check(!colOwners.has('strategy') && schema.columns.some(c => c.name === 'hp' && c.per === 'unit'), 'no strategy addon: only core\'s columns (' + [...colOwners] + ')')
  check(!list.includes('creel_buildings') && !list.includes('creel_players') && !list.includes('creel_cell') && list.includes('creel_units'), 'and none of the kit\'s tools (' + list.join(' ') + ')')
  const kitTool = await tool('creel_cell', { cx: 0, cy: 0 })
  check(kitTool.isError && /strategy addon/.test(body(kitTool)), 'a kit tool called anyway says why not')
  const owners = new Set(schema.systems.map(s => s.owner))
  check(owners.size === 1 && owners.has('core'), 'only core\'s systems run (' + [...owners] + ')')
  const inv = body(await tool('creel_invariants', {}))
  check(inv.broken === '', 'the invariants hold (' + inv.broken + ')')
  const r10 = body(await tool('creel_rewind', { tick: 10 }))
  const again = body(await tool('creel_step', { ticks: 40 }))
  check(r10.tick === 10 && again.hash === s50.hash, 'rewound to 10 and run on to 50, the same hash (' + again.hash + ' ' + s50.hash + ')')
  const frames = body(await tool('creel_frames', { from: 0 }))
  check(frames.frames.length > 0 && /30000/.test(frames.frames[0]), 'the viewer records the bodies')
  const tests = body(await tool('creel_run_tests', { suite: 'bare' }))
  check(tests.passed === true, 'the game\'s own tests run (' + tests.tail + ')')
  const replay = body(await tool('creel_run_tests', { suite: 'replay' }))
  check(replay.passed === true, 'a match rebuilt from a replay is the same match (' + replay.tail + ')')
  // the viewer saved as one page with the match in it (#266), for a person who can't reach this machine
  const bad = await tool('creel_viewer', { save: '../out' })
  check(bad.isError, 'a saved page\'s name stays in the scratch folder')
  const saved = body(await tool('creel_viewer', { save: 'match' }))
  const page = saved.file ? fs.readFileSync(saved.file, 'utf8') : ''
  check(saved.frames > 0 && /window\.CREEL_MODE = 'saved'/.test(page) && /"frames":\["\[0,/.test(page) && /<title>bare<\/title>/.test(page),
    'the saved page has the viewer and every frame (' + JSON.stringify(saved) + ')')
  // a picture by replay (#266): the window rebuilds the match from its start and orders, so a game with no saves has one
  check(list.includes('creel_capture'), 'the bare game offers capture')
  if (process.env.DISPLAY) {
    const shot = await tool('creel_capture', {})
    check(!shot.isError && shot.content[0].type === 'image' && shot.content[0].data.length > 1000, 'a capture by replay gives a picture (' + JSON.stringify(shot).slice(0, 300) + ')')
  } else console.log('(no DISPLAY: creel_capture not run; xvfb-run ./check.sh runs it)')
  console.log(`test_mcp_bare: ${passed} passed, ${failed} failed`)
  proc.kill()
  process.exit(failed ? 1 : 0)
}
main().catch(e => { console.log('FAIL: ' + e.stack); proc.kill(); process.exit(1) })
