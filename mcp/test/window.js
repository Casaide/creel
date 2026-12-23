// Plays a real window through creel_window and creel_input (#366), as an agent would: examples/plain's demo_input.lobster
// on a virtual display, keys, a click, the wheel, typed text and a gamepad, and a picture back. The window writes what it
// saw to the scratch folder. Needs Xvfb and a Lobster with the input feed (skipped without them):
//   LOBSTER=<lobster> node mcp/test/window.js
'use strict'
const path = require('path')
const os = require('os')
const fs = require('fs')
const { spawn } = require('child_process')
const { hasXvfb, feedLines } = require('../window.js')

const root = path.resolve(__dirname, '../..')
let passed = 0
let failed = 0
function check (ok, what) {
  if (ok) passed++
  else { failed++; console.log('FAIL: ' + what) }
}

// The steps as feed lines, with no window.
const f = feedLines([{ key: 'escape' }, { click: [10, 20], button: 3 }, { pad: 'a', down: true }, { shot: 'x' }], '/s')
check(!f.error && f.lines.join('|') === 'key escape down|frames 2|key escape up|frames 2|move 10 20|frames 1|button 3 down|frames 2|button 3 up|frames 2|pad a down|shot /s/window-x.png|frames 1', 'steps as feed lines: ' + JSON.stringify(f))
check(feedLines([{ key: 'esc\nape' }], '/s').error, 'a key with a line break refused')
check(feedLines([{ text: 'a\nb' }], '/s').error, 'text with a line break refused')
check(feedLines([{ shot: '../x' }], '/s').error, 'a shot outside the scratch folder refused')
check(feedLines([{ nope: 1 }], '/s').error, 'an unknown step refused')

// The command from a game's main and app.args (no "window" in its config): its arguments after --, so Lobster takes none
// of them as its own (#372).
const { GameWindow } = require('../window.js')
const cmd = new GameWindow({ main: 'game.lobster', app: { args: ['none', 'lobby'] } }, () => {}).command(['mute:1'])
check(JSON.stringify(cmd) === JSON.stringify(['{lobster}', 'game.lobster', '--', 'none', 'lobby', 'mute:1']), 'main + app.args + args after --: ' + JSON.stringify(cmd))
const bare = new GameWindow({ main: 'game.lobster' }, () => {}).command([])
check(JSON.stringify(bare) === JSON.stringify(['{lobster}', 'game.lobster']), 'main alone, no --: ' + JSON.stringify(bare))
check(new GameWindow({}, () => {}).command([]) === null, 'no window and no main: none')

async function live () {
  const scratch = fs.mkdtempSync(path.join(os.tmpdir(), 'creel-scratch-'))
  const proc = spawn(process.execPath, [path.join(root, 'mcp/creel-mcp.js'), path.join(root, 'examples/plain/creel-mcp.json')], { stdio: ['pipe', 'pipe', 'inherit'], env: { ...process.env, CREEL_SCRATCH: scratch } })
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
  const rpc = (method, params) => { const id = next++; proc.stdin.write(JSON.stringify({ jsonrpc: '2.0', id, method, params }) + '\n'); return new Promise(resolve => waiting.set(id, resolve)) }
  const tool = async (name, args) => (await rpc('tools/call', { name, arguments: args })).result
  await rpc('initialize', {})
  const names = (await rpc('tools/list', {})).result.tools.map((t) => t.name)
  check(names.includes('creel_window') && names.includes('creel_input'), 'the window tools are offered')
  check((await tool('creel_input', { steps: [{ key: 'a' }] })).isError, 'input with no window refused')
  const open = await tool('creel_window', { size: [640, 400] })
  check(!open.isError, 'the window opens: ' + open.content[0].text)
  if (!open.isError) {
    const r = await tool('creel_input', { steps: [
      { key: 'space' }, { move: [200, 150] }, { click: [320, 200] }, { wheel: 2 }, { text: 'héllo' },
      { pad: 'on' }, { pad: 'a' }, { pad: 'dpdown' }, { axis: 0, value: 0.9 }, { frames: 3 }, { axis: 0, value: 0 },
      { key: 'left shift' }, { click: [100, 100], down: true }, { shot: 'held' }, { click: [100, 100], down: false }
    ] })
    check(!r.isError, 'the steps run: ' + r.content[0].text)
    const img = r.content.find((c) => c.type === 'image')
    check(img && Buffer.from(img.data, 'base64').slice(1, 4).toString() === 'PNG', 'a picture comes back')
    const saw = fs.readFileSync(path.join(scratch, 'demo_input.txt'), 'utf8').trim().split('\n')
    for (const want of ['open', 'key space', 'click 320 200', 'wheel 2', 'text héllo', 'pad controller_a', 'pad controller_dpdown', 'stick right', 'key left shift', 'click 100 100']) {
      check(saw.includes(want), 'the window saw "' + want + '" (it saw: ' + saw.join(', ') + ')')
    }
    const bad = await tool('creel_input', { steps: [{ key: 'nosuchkey' }] })
    check(bad.isError && /no key called nosuchkey/.test(bad.content[0].text), 'a key the window doesn\'t know comes back as an error')
    check((await tool('creel_window', { close: true })).content[0].text === 'closed', 'the window closes')
  }
  proc.stdin.end()
}

;(async () => {
  if (!hasXvfb()) console.log('test_window: the live part skipped (no Xvfb)')
  else await live()
  console.log('test_window: ' + passed + ' passed, ' + failed + ' failed')
  process.exit(failed ? 1 : 0)
})()
