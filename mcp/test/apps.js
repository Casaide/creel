// The MCP Apps in a host (#264): a browser page plays the host's side of the protocol (ui/initialize with a theme, the
// tool calls, the tool's result, a message to the chat) around each ui:// page as resources/read hands it out, the way a
// chat client embeds it. Needs Playwright (skipped without it):
//   LOBSTER=<lobster> node mcp/test/apps.js [shots folder]
'use strict'
const path = require('path')
const os = require('os')
const fs = require('fs')
const { spawn } = require('child_process')

let chromium
try { chromium = require('playwright').chromium } catch (e) { console.log('test_apps: skipped (no Playwright)'); process.exit(0) }

const root = path.resolve(__dirname, '../..')
const shots = process.argv[2] || ''

function server (config) {
  const proc = spawn(process.execPath, [path.join(root, 'mcp/creel-mcp.js'), path.join(root, config)], { stdio: ['pipe', 'pipe', 'ignore'], env: { ...process.env, CREEL_SCRATCH: fs.mkdtempSync(path.join(os.tmpdir(), 'creel-scratch-')) } })
  let buf = ''
  let next = 1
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
  const rpc = (method, params) => {
    const id = next++
    proc.stdin.write(JSON.stringify({ jsonrpc: '2.0', id, method, params }) + '\n')
    return new Promise(resolve => waiting.set(id, resolve))
  }
  return { rpc, tool: async (name, args) => (await rpc('tools/call', { name, arguments: args })).result, kill: () => proc.kill() }
}

let passed = 0
let failed = 0
function check (ok, what) {
  if (ok) passed++
  else { failed++; console.log('FAIL: ' + what) }
}

// The host: the app in a sandboxed iframe, every message from it answered as a host would.
const HOST = `<!doctype html><html><body style="margin:0;background:#202020">
<iframe id="app" sandbox="allow-scripts" style="width:960px;height:620px;border:0"></iframe>
<script>
window.chat = []
window.inits = []
const frame = document.getElementById('app')
window.addEventListener('message', async (ev) => {
  if (ev.source !== frame.contentWindow) return
  const m = ev.data
  if (!m || m.jsonrpc !== '2.0' || !m.method) return
  const reply = (result) => frame.contentWindow.postMessage({ jsonrpc: '2.0', id: m.id, result }, '*')
  if (m.method === 'ui/initialize') { window.inits.push(m.params); reply({ protocolVersion: '2026-01-26', hostInfo: { name: 'harness', version: '0' }, hostCapabilities: {}, hostContext: { theme: window.THEME } }) }
  else if (m.method === 'tools/call') reply(await window.hostCall(JSON.stringify(m.params)))
  else if (m.method === 'ui/message') { window.chat.push(m.params); reply({}) }
  else if (m.id !== undefined) reply({})
})
window.load = (html, theme) => { window.THEME = theme; frame.srcdoc = html }
window.toolResult = (params) => frame.contentWindow.postMessage({ jsonrpc: '2.0', method: 'ui/notifications/tool-result', params }, '*')
window.themeChange = (theme) => frame.contentWindow.postMessage({ jsonrpc: '2.0', method: 'ui/notifications/host-context-changed', params: { theme } }, '*')
</script></body></html>`

async function open (browser, srv, uri, theme) {
  const page = await browser.newPage({ viewport: { width: 960, height: 620 } })
  await page.route(/fonts\.(googleapis|gstatic)\.com/, r => r.abort())
  await page.exposeFunction('hostCall', async (params) => { const p = JSON.parse(params); return srv.tool(p.name, p.arguments) })
  await page.setContent(HOST)
  const res = (await srv.rpc('resources/read', { uri })).result.contents[0]
  await page.evaluate(([html, t]) => window.load(html, t), [res.text, theme])
  const app = page.frames().find(f => f !== page.mainFrame())
  return { page, app, res }
}

// How much of the canvas isn't its background: something was drawn.
const inked = (app) => app.evaluate(() => {
  const c = document.getElementById('view')
  const shot = document.createElement('canvas'); shot.width = c.width; shot.height = c.height
  const g = shot.getContext('2d'); g.drawImage(c, 0, 0)
  const d = g.getImageData(0, 0, shot.width, shot.height).data
  const counts = new Map()
  for (let i = 0; i < d.length; i += 16) { const k = (d[i] << 16) | (d[i + 1] << 8) | d[i + 2]; counts.set(k, (counts.get(k) || 0) + 1) }
  const top = Math.max(...counts.values())
  return 1 - top / (d.length / 16)
})

async function main () {
  const browser = await chromium.launch()
  const game = server('examples/bare/creel-mcp.json')
  const models = server('examples/plain/creel-mcp.json')
  try {
    // ---- the viewer, on a game that has started
    await game.rpc('initialize', { protocolVersion: '2025-06-18', capabilities: {}, clientInfo: { name: 'test', version: '0' } })
    const tools = (await game.rpc('tools/list', {})).result.tools
    const vt = tools.find(t => t.name === 'creel_viewer')
    check(vt && vt._meta && vt._meta.ui && vt._meta.ui.resourceUri === 'ui://creel/viewer', 'creel_viewer names its app')
    await game.tool('creel_start', { args: { w: 40, h: 30, bodies: [[0, 1, 5000, 15000, 60, 0, 600], [1, 2, 35000, 15000, -60, 0, 600]] } })
    await game.tool('creel_step', { ticks: 100 })
    const v = await open(browser, game, 'ui://creel/viewer', 'dark')
    check(v.res.mimeType === 'text/html;profile=mcp-app', 'the viewer is an MCP App (' + v.res.mimeType + ')')
    await v.page.waitForFunction(() => window.inits.length > 0, null, { timeout: 10000 })
    const init = await v.page.evaluate(() => window.inits[0])
    check(init && init.clientInfo && init.clientInfo.name === 'creel-viewer', 'it says ui/initialize as creel-viewer')
    await v.app.waitForFunction(() => document.documentElement.dataset.theme === 'dark', null, { timeout: 5000 })
    check(true, 'it takes the host\'s dark theme')
    await v.app.waitForFunction(() => /tick \d+/.test(document.getElementById('tick').textContent) && !/tick 0\b/.test(document.getElementById('tick').textContent), null, { timeout: 15000 }).catch(() => {})
    const tickText = await v.app.evaluate(() => document.getElementById('tick').textContent)
    check(/\d/.test(tickText), 'it has the match\'s frames through the host (' + tickText + ')')
    check(await inked(v.app) > 0.001, 'it draws the match')
    await v.page.evaluate(() => window.themeChange('light'))
    await v.app.waitForFunction(() => document.documentElement.dataset.theme === 'light', null, { timeout: 5000 })
    check(true, 'and follows the host to light')
    if (shots) await v.page.screenshot({ path: path.join(shots, 'app-viewer.png') })
    // a note: click the map, write, send, tell the chat
    const box = await v.app.locator('#view').boundingBox()
    await v.app.locator('#view').click({ position: { x: box.width / 2, y: box.height / 2 } })
    await v.app.fill('#text', 'the two ships should turn before they meet')
    if (!(await v.app.isChecked('#tell'))) await v.app.check('#tell')
    await v.app.click('#send')
    await v.page.waitForFunction(() => window.chat.length > 0, null, { timeout: 10000 }).catch(() => {})
    const chat = await v.page.evaluate(() => window.chat)
    check(chat.length === 1 && /ships should turn/.test(chat[0].content.text), 'the note reaches the chat as ui/message (' + JSON.stringify(chat).slice(0, 160) + ')')
    const notes = JSON.parse((await game.tool('creel_notes', {})).content[0].text)
    const list = notes.notes || notes
    const n = list.find(x => /ships should turn/.test(x.text))
    check(n && typeof n.tick === 'number' && typeof n.x === 'number', 'and creel_notes has it with its tick and spot (' + JSON.stringify(n || notes).slice(0, 200) + ')')
    await v.page.close()

    // ---- the models page, opened by creel_vox
    await models.rpc('initialize', { protocolVersion: '2025-06-18', capabilities: {}, clientInfo: { name: 'test', version: '0' } })
    const vox = await models.tool('creel_vox', { file: 'models/crate.vox' })
    check(vox.structuredContent && vox.structuredContent.file === 'models/crate.vox', 'creel_vox hands its app the file (' + JSON.stringify(vox.structuredContent) + ')')
    const m = await open(browser, models, 'ui://creel/vox', 'light')
    await m.page.waitForFunction(() => window.inits.length > 0, null, { timeout: 10000 })
    await m.page.evaluate((p) => window.toolResult(p), vox)
    await m.app.waitForFunction(() => /voxel/i.test(document.getElementById('info').textContent), null, { timeout: 15000 }).catch(() => {})
    const info = await m.app.evaluate(() => document.getElementById('info').textContent)
    check(/voxel/i.test(info), 'the tool\'s file opens in the app (' + info + ')')
    check(await m.app.evaluate(() => document.documentElement.dataset.theme) === 'light', 'it takes the host\'s light theme')
    check(await inked(m.app) > 0.01, 'it draws the model')
    if (shots) await m.page.screenshot({ path: path.join(shots, 'app-vox.png') })
    const vb = await m.app.locator('#view').boundingBox()
    await m.app.locator('#view').click({ position: { x: vb.width / 2, y: vb.height / 2 } })
    const picked = await m.app.evaluate(() => document.getElementById('picked').textContent)
    await m.app.fill('#text', 'the lid is too thin')
    await m.app.click('#send')
    await new Promise(r => setTimeout(r, 800))
    const vn = JSON.parse((await models.tool('creel_notes', {})).content[0].text)
    const vl = vn.notes || vn
    const note = vl.find(x => /lid is too thin/.test(x.text))
    check(note && note.model === 'models/crate.vox' && Array.isArray(note.voxel), 'a note on a voxel reaches creel_notes (' + picked + '; ' + JSON.stringify(note || vn).slice(0, 200) + ')')
    await m.page.close()

    // ---- a models board (#280), opened by creel_models: turn, pick, send, and a board's own theme
    const board = await models.tool('creel_models', { file: 'models/shapes.models.json', size: 100 })
    check(board.structuredContent && board.structuredContent.board === 'models/shapes.models.json', 'creel_models hands its app the board')
    const bp = await open(browser, models, 'ui://creel/vox', 'light')
    await bp.page.waitForFunction(() => window.inits.length > 0, null, { timeout: 10000 })
    await bp.page.evaluate((p) => window.toolResult(p), board)
    await bp.app.waitForFunction(() => document.querySelectorAll('.cell canvas').length === 3, null, { timeout: 15000 }).catch(() => {})
    check(await bp.app.evaluate(() => document.querySelectorAll('.group').length === 2 && document.querySelectorAll('.cell canvas').length === 3), 'the board shows as its groups and items')
    await bp.app.click('[data-bview="three-quarter"]')
    await new Promise(r => setTimeout(r, 300))
    const drawn = await bp.app.evaluate(() => {
      const c = document.querySelector('.cell canvas')
      const d = c.getContext('2d').getImageData(0, 0, c.width, c.height).data
      const counts = new Map()
      for (let i = 0; i < d.length; i += 16) { const k = (d[i] << 16) | (d[i + 1] << 8) | d[i + 2]; counts.set(k, (counts.get(k) || 0) + 1) }
      return 1 - Math.max(...counts.values()) / (d.length / 16)
    })
    check(drawn > 0.05, 'each item is drawn (' + drawn.toFixed(3) + ' of the cell)')
    if (shots) await bp.page.screenshot({ path: path.join(shots, 'app-board.png') })
    // drag one: with Turn together on, the others follow
    const cv = bp.app.locator('.cell canvas').first()
    const cb = await cv.boundingBox()
    await bp.page.mouse.move(cb.x + cb.width / 2, cb.y + cb.height / 2)
    await bp.page.mouse.down(); await bp.page.mouse.move(cb.x + cb.width / 2 + 60, cb.y + cb.height / 2, { steps: 5 }); await bp.page.mouse.up()
    check(await bp.app.evaluate(() => !document.querySelector('[data-bview="three-quarter"]').classList.contains('on')), 'dragging turns it off the preset view')
    await bp.app.locator('.cell .pick').nth(1).click()
    check(/Wedge/.test(await bp.app.evaluate(() => document.getElementById('picklist').textContent)), 'a pick shows in Picks')
    await bp.app.click('#sendpicks')
    await bp.page.waitForFunction(() => window.chat.some((c) => /Picks on Shapes/.test(c.content.text)), null, { timeout: 10000 }).catch(() => {})
    check(await bp.page.evaluate(() => window.chat.some((c) => /Blocks = Wedge/.test(c.content.text))), 'and Send picks tells the chat')
    const bn = JSON.parse((await models.tool('creel_notes', {})).content[0].text)
    const pickNote = (bn.notes || bn).find(x => x.picks && x.picks.blocks === 'wedge')
    check(pickNote && pickNote.model === 'models/shapes.models.json', 'and creel_notes has the picks (' + JSON.stringify(pickNote || bn).slice(0, 200) + ')')
    await bp.app.locator('.cell canvas').nth(2).click()
    await bp.app.fill('#text', 'the spire should be taller')
    await bp.app.click('#send')
    await new Promise(r => setTimeout(r, 800))
    const sn = JSON.parse((await models.tool('creel_notes', {})).content[0].text)
    const itemNote = (sn.notes || sn).find(x => /spire should be taller/.test(x.text))
    check(itemNote && itemNote.item === 'spires/spire' && itemNote.view, 'a note says which item it\'s about and from where (' + JSON.stringify(itemNote || sn).slice(0, 200) + ')')
    const full = await bp.app.evaluate(() => !document.getElementById('full').hidden)
    check(full, 'it offers full screen')
    // a board with its own theme wears it
    const themed = JSON.parse(fs.readFileSync(path.join(root, 'examples/plain/models/shapes.models.json'), 'utf8'))
    themed.theme = { bg: '#050706', panel: '#0b0f0e', accent: '#ffb547', text: '#cfeede', mode: 'dark', caps: true }
    const tb = await models.tool('creel_models', { board: themed, name: 'themed' })
    await bp.page.evaluate((p) => window.toolResult(p), tb)
    await bp.app.waitForFunction(() => getComputedStyle(document.documentElement).getPropertyValue('--ink').trim() === '#ffb547', null, { timeout: 10000 }).catch(() => {})
    const ink = await bp.app.evaluate(() => [getComputedStyle(document.documentElement).getPropertyValue('--ink').trim(), getComputedStyle(document.querySelector('h2')).textTransform])
    check(ink[0] === '#ffb547' && ink[1] === 'uppercase', 'a board\'s theme reaches the page (' + ink + ')')
    if (shots) await bp.page.screenshot({ path: path.join(shots, 'app-board-themed.png') })
    await bp.page.close()

    // ---- the saved board: one file, no server, picks copied out
    const sv = JSON.parse((await models.tool('creel_models', { file: 'models/shapes.models.json', save: 'shapes' })).content[0].text)
    const sp = await browser.newPage({ viewport: { width: 400, height: 800 } })
    await sp.route(/fonts\.(googleapis|gstatic)\.com/, r => r.abort())
    const errs = []
    sp.on('pageerror', e => errs.push(e.message))
    await sp.goto('file://' + sv.saved.file)
    await sp.waitForFunction(() => document.querySelectorAll('.cell canvas').length === 3, null, { timeout: 10000 }).catch(() => {})
    const st = await sp.evaluate(() => [document.querySelectorAll('.cell').length, document.getElementById('sendpicks').textContent, getComputedStyle(document.getElementById('send')).display])
    check(st[0] === 3 && st[1] === 'Copy picks' && st[2] === 'none' && !errs.length, 'the saved board plays with no server, picks to copy (' + st + '; ' + errs.join('; ') + ')')
    if (shots) await sp.screenshot({ path: path.join(shots, 'saved-board-phone.png') })
    await sp.close()
  } finally {
    await browser.close()
    game.kill()
    models.kill()
  }
  console.log(`test_apps: ${passed} passed, ${failed} failed`)
  process.exit(failed ? 1 : 0)
}
main().catch(e => { console.log('FAIL: ' + e.stack); process.exit(1) })
