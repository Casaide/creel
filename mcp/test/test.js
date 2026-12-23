// Drives creel-mcp.js over stdio against examples/plain's sim side (examples/plain/src/mcp_server.lobster), as an agent
// would: initialize, list the tools, call them. Run by check.sh: LOBSTER=<lobster> node mcp/test/test.js
'use strict'
const path = require('path')
const os = require('os')
const fs = require('fs')
const { spawn } = require('child_process')

const root = path.resolve(__dirname, '../..')
const proc = spawn(process.execPath, [path.join(root, 'mcp/creel-mcp.js'), path.join(root, 'examples/plain/creel-mcp.json')], { stdio: ['pipe', 'pipe', 'inherit'], env: { ...process.env, CREEL_SCRATCH: fs.mkdtempSync(path.join(os.tmpdir(), 'creel-scratch-')) } })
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

let passed = 0
let failed = 0
function check (ok, what) {
  if (ok) passed++
  else { failed++; console.log('FAIL: ' + what) }
}
const body = r => { try { return JSON.parse(r.content[0].text) } catch (e) { return r.content[0].text } }

async function main () {
  const { fill, quiet } = require('../creel-mcp.js')
  const q = quiet('lib/state.lobster(29): warning: use `let` to declare `extras`\nerror: real\nx.lobster(3): warning: other\n')
  check(q === 'error: real\nx.lobster(3): warning: other\n', 'the compiler\'s let advice is left out of what the agent sees, and nothing else (' + JSON.stringify(q) + ')')
  const f = fill(['{lobster}', 'mods:{start.mods}', 'map:{start.map}', 'shot:{png}'], { lobster: 'L', png: 'p.png' }, { mods: ['a', 'b'] })
  check(JSON.stringify(f) === JSON.stringify(['L', 'mods:a,b', 'shot:p.png']), 'capture commands: start args filled, a missing one left out (' + JSON.stringify(f) + ')')

  const init = await rpc('initialize', { protocolVersion: '2025-06-18', capabilities: {}, clientInfo: { name: 'test', version: '0' } })
  check(init.result && init.result.capabilities.tools, 'initialize offers tools')
  proc.stdin.write(JSON.stringify({ jsonrpc: '2.0', method: 'notifications/initialized' }) + '\n')
  const list = (await rpc('tools/list', {})).result.tools.map(t => t.name)
  for (const n of ['creel_start', 'creel_step', 'creel_state', 'creel_units', 'creel_buildings', 'creel_order', 'creel_save', 'creel_invariants', 'creel_events', 'creel_pack_tests', 'creel_run_tests']) check(list.includes(n), 'tools/list has ' + n)
  check(!list.includes('creel_capture'), 'no capture tool without a capture command')

  const st = await tool('creel_state', {})
  check(!st.isError && body(st).tick === 0 && body(st).started === false, 'state before a match: tick 0, not started (' + JSON.stringify(st) + ')')
  check(body(st).winner === -1 && Array.isArray(body(st).defeated) && body(st).over === false, 'state says whether the match is over: winner -1, who is defeated, over false (' + JSON.stringify(st) + ')')
  const stepTool = (await rpc('tools/list', {})).result.tools.find(t => t.name === 'creel_step')
  check(/winner/.test(stepTool.description), 'creel_step says it stops when the match has a winner')
  const names = body(await tool('creel_names', {}))
  check(names.commands[0] === 'move' && names.commands[27] === 'demolish' && names.tile === 1000, 'names: the order names and the tile')
  const early = await tool('creel_step', { ticks: 5 })
  check(early.isError && /start one first/.test(body(early)), 'step before start is refused')
  const pt = await tool('creel_pack_tests', { pack: 'nope' })
  check(pt.isError && /no pack "nope"/.test(body(pt)), 'a pack that isn\'t there has no tests to run')
  const inv = await tool('creel_invariants', {})
  check(inv.isError && /start one first/.test(body(inv)), 'invariants before start is refused')
  const evs = await tool('creel_events', {})
  check(evs.isError && /start one first/.test(body(evs)), 'events before start is refused')
  check(names.events[10] === 'pick' && names.events[19] === 'put', 'names: the event kinds')
  const start = await tool('creel_start', { args: { note: 'x'.repeat(3000) } })
  check(start.isError && /no data/.test(body(start)), 'start reaches the game\'s mcp_start, through a request longer than a line (' + JSON.stringify(start) + ')')
  const bad = await tool('creel_save', { name: '../escape' })
  check(bad.isError && /letters, digits/.test(body(bad)), 'save names can\'t leave the scratch folder')
  const none = await rpc('tools/call', { name: 'creel_run_tests', arguments: { suite: 'rm -rf' } })
  check(none.result.isError, 'only configured suites run')
  const t = await tool('creel_run_tests', { suite: 'edge_scroll' })
  check(!t.isError && body(t).passed && /0 failed/.test(body(t).tail), 'a configured suite runs and passes (' + JSON.stringify(t).slice(0, 300) + ')')
  const badStep = await tool('creel_step', { ticks: 'many' })
  check(badStep.isError && /ticks should be a whole number/.test(body(badStep)), 'a field of the wrong type is an error (' + JSON.stringify(badStep) + ')')
  const after = await tool('creel_state', {})
  check(!after.isError, 'and the sim side goes on (' + JSON.stringify(after) + ')')
  const packs = await tool('creel_pack_tests', { pack: 'only_in_args', args: { mods: ['only_in_args'] } })
  check(packs.isError && /no data/.test(body(packs)), 'pack tests start a match from their args to find a pack they name (' + JSON.stringify(packs) + ')')
  // What any game has, in core's words (#264)
  for (const n of ['creel_schema', 'creel_query', 'creel_entity', 'creel_bodies', 'creel_eval']) check(list.includes(n), 'tools/list has ' + n)
  const schema = body(await tool('creel_schema', {}))
  const sys = (schema.systems || []).map(s => s.name)
  check(sys.indexOf('move') >= 0 && sys.indexOf('bodies') > sys.indexOf('move') && sys.indexOf('attachments') > sys.indexOf('bodies'), 'schema: the systems in order (' + sys.join(' ') + ')')
  check((schema.systems || []).every(s => s.owner), 'schema: each system has its owner')
  const rc = (schema.lua || []).find(f => f.name === 'raycast')
  const bs = (schema.lua || []).find(f => f.name === 'body_spawn')
  check(rc && rc.owner === 'core' && rc.writes === false && bs && bs.writes === true, 'schema: Lua functions with their owner and whether they write')
  const colHp = (schema.columns || []).find(c => c.name === 'hp' && c.per === 'unit')
  const colCarry = (schema.columns || []).find(c => c.name === 'carry' && c.per === 'unit')
  check(colHp && colHp.owner === 'core' && colCarry && colCarry.owner === 'strategy' && list.includes('creel_column'), 'schema: columns by name, with their owner')
  check(schema.events.includes('contact') && schema.masks.all === 7 && schema.tick_hz === 20 && Array.isArray(schema.addons), 'schema: events, masks, the tick rate, addons')
  const ev1 = body(await tool('creel_eval', { code: 'vrotate(1000, 0, 900)' }))
  check(ev1.values && ev1.values[0] === 0 && ev1.values[1] === 1000, 'eval: an expression\'s values (' + JSON.stringify(ev1) + ')')
  const ev2 = body(await tool('creel_eval', { code: 'local t = {}\nfor i = 1, 3 do t[i] = i * i end\nreturn t, "x", true, nil' }))
  check(JSON.stringify(ev2.values) === '[[1,4,9],"x",true,null]', 'eval: a chunk, a table as a list (' + JSON.stringify(ev2) + ')')
  const ev3 = await tool('creel_eval', { code: 'body_spawn(0, 1, 0, 0, 0, 0, 5)' })
  check(ev3.isError && /read-only|only reads|may not/.test(body(ev3)), 'eval: a function that writes fails (' + JSON.stringify(ev3) + ')')
  const ev4 = await tool('creel_eval', { code: 'return (' })
  check(ev4.isError, 'eval: a syntax error is an error')
  const ev5 = await tool('creel_eval', { code: 'while true do end' })
  check(ev5.isError, 'eval: a budget, so a loop ends (' + JSON.stringify(ev5).slice(0, 200) + ')')
  const q0 = await tool('creel_query', { shape: 'ray', x0: 0, y0: 0, x1: 100, y1: 0 })
  check(q0.isError && /start one first/.test(body(q0)), 'query before start is refused')
  // Watching and steering (#264): the viewer, notes, rewind, clips, the MCP App resource
  for (const n of ['creel_viewer', 'creel_notes', 'creel_note_reply', 'creel_rewind', 'creel_clip']) check(list.includes(n), 'tools/list has ' + n)
  const listed = (await rpc('tools/list', {})).result.tools
  check(listed.find(t => t.name === 'creel_viewer')._meta.ui.resourceUri === 'ui://creel/viewer' && listed.find(t => t.name === 'creel_frames')._meta.ui.visibility[0] === 'app', 'the viewer tool names its UI, and the app\'s own tools are for the app')
  const res = (await rpc('resources/read', { uri: 'ui://creel/viewer' })).result
  check(res && res.contents[0].mimeType === 'text/html;profile=mcp-app' && /CREEL_MODE = 'app'/.test(res.contents[0].text), 'the viewer is an MCP App resource')
  check(init.result.capabilities.resources, 'initialize offers resources')
  const rw = await tool('creel_rewind', { tick: 10 })
  check(rw.isError && /no match to rewind/.test(body(rw)), 'nothing to rewind before a start')
  const vw = body(await tool('creel_viewer', {}))
  check(/^http:\/\/127\.0\.0\.1:\d+\/$/.test(vw.url), 'the viewer serves on this machine only (' + vw.url + ')')
  const page = await (await fetch(vw.url)).text()
  check(/Note for the agent/.test(page) && !/CREEL_MODE = 'app'/.test(page), 'its page (' + page.slice(0, 120) + ')')
  const mp = await (await fetch(vw.url + 'api/map')).json()
  check(mp.waiting === true, 'no map before a match')
  const before = body(await tool('creel_note_list', {})).notes.length
  const png = require('../raster.js').contactSheet({ w: 2, h: 2, tile: 1000, terrain: [0, 1, 1, 0], terrains: ['grass', 'water'] }, [{ tick: 0, units: [{ id: 1, owner: 0, x: 500, y: 500, r: 300 }], buildings: [], bodies: [] }], 16, 1)
  check(png.slice(1, 4).toString() === 'PNG', 'a picture of a frame is a PNG')
  const added = await (await fetch(vw.url + 'api/notes', { method: 'POST', headers: { 'content-type': 'application/json' }, body: JSON.stringify({ tick: 40, x: 1500, y: 2500, entity: 7, what: 'unit', text: 'this one is stuck', image: 'data:image/png;base64,' + png.toString('base64') }) })).json()
  check(added.id > 0, 'the page leaves a note (' + JSON.stringify(added) + ')')
  const foreign = await fetch(vw.url + 'api/notes', { method: 'POST', headers: { 'content-type': 'application/json', origin: 'https://elsewhere.example' }, body: JSON.stringify({ text: 'x' }) })
  check(foreign.status === 403, 'but not from another site')
  const got = await tool('creel_notes', { all: true })
  const mine = JSON.parse(got.content[0].text).notes.find(n => n.id === added.id)
  check(mine && mine.tick === 40 && mine.entity === 7 && mine.text === 'this one is stuck' && got.content.some(c => c.type === 'image'), 'creel_notes gives it, with its picture')
  check(body(await tool('creel_note_list', {})).notes.length === before + 1, 'one more note')
  const fresh = JSON.parse((await tool('creel_notes', {})).content[0].text).notes
  check(!fresh.some(n => n.id === added.id), 'and once read it isn\'t new')
  const rp = body(await tool('creel_note_reply', { id: added.id, text: 'unstuck: the gate was shut', done: true }))
  check(rp.status === 'done' && rp.reply === 'unstuck: the gate was shut', 'a reply the page shows under it')
  // Models (#264): .vox files as pictures, the 3D page, notes on a voxel
  const vx = require('../vox.js')
  check(JSON.stringify(vx.rotation(4)) === '[[1,0,0],[0,1,0],[0,0,1]]' && JSON.stringify(vx.rotation(1 | (2 << 2) | 16)) === '[[0,-1,0],[0,0,1],[1,0,0]]', 'a .vox turn byte as rows')
  check(vx.defaultPalette().length === 256, 'MagicaVoxel\'s own palette, for a file without one')
  const vl = await tool('creel_vox', {})
  check(JSON.stringify(vl.structuredContent.files) === '["models/crate.vox"]', 'creel_vox lists the game\'s models (' + JSON.stringify(vl.structuredContent) + ')')
  const vc = await tool('creel_vox', { file: 'models/crate.vox', size: 120 })
  const vi = JSON.parse(vc.content[0].text)
  check(!vc.isError && vi.voxels === 296 && JSON.stringify(vi.size) === '[8,8,8]' && JSON.stringify(vi.min) === '[-4,-4,0]' && vi.objects[0] === 'crate (296)', 'a model\'s size, voxels and objects, placed as its scene has it (' + vc.content[0].text + ')')
  check(vc.content[1].type === 'image' && Buffer.from(vc.content[1].data, 'base64').readUInt32BE(16) === 120 * 4 + 12, 'and its four views as a picture')
  check(vc.structuredContent.file === 'models/crate.vox' && listed.find(t => t.name === 'creel_vox')._meta.ui.resourceUri === 'ui://creel/vox', 'which the app opens on')
  const out = await tool('creel_vox', { file: '../../package.json' })
  check(out.isError && /inside the game/.test(body(out)), 'nothing outside the game\'s folder is read')
  const vd = body(await tool('creel_vox_data', { file: 'models/crate.vox' }))
  check(vd.step === 1 && vd.shown === 296 && Buffer.from(vd.voxels, 'base64').length === 296 * 7 && vd.colours.length === 3, 'the app gets the voxels it can show, packed')
  const big = vx.voxData({ voxels: [].concat(...Array.from({ length: 4096 }, (_, k) => [k % 16, (k >> 4) % 16, k >> 8, 1])), min: [0, 0, 0], size: [16, 16, 16], palette: vx.defaultPalette(), objects: [] }, 500)
  check(big.step === 2 && big.shown <= 500 && JSON.stringify(big.size) === '[8,8,8]', 'a big model is coarsened until it fits (' + big.step + ', ' + big.shown + ')')
  const vpage = await (await fetch(vw.url + 'vox?file=models/crate.vox')).text()
  check(/Note for the agent/.test(vpage) && /--ink/.test(vpage) && /const APP = /.test(vpage) && !/creel:brand \*\//.test(vpage), 'the models page, with the brand and the shared script taken in')
  const vapi = await (await fetch(vw.url + 'api/vox?file=models/crate.vox')).json()
  check(vapi.shown === 296, 'and its data over HTTP')
  const vres = (await rpc('resources/read', { uri: 'ui://creel/vox' })).result
  check(vres && /CREEL_MODE = 'app'/.test(vres.contents[0].text) && vres.contents[0]._meta.ui.csp.resourceDomains.length === 2, 'the models page is an MCP App too')
  const vn = await (await fetch(vw.url + 'api/notes', { method: 'POST', headers: { 'content-type': 'application/json' }, body: JSON.stringify({ what: 'voxel', model: 'models/crate.vox', voxel: [3, -4, 7], text: 'the lid needs a handle' }) })).json()
  const vnote = JSON.parse((await tool('creel_notes', {})).content[0].text).notes.find(n => n.id === vn.id)
  check(vnote && vnote.model === 'models/crate.vox' && JSON.stringify(vnote.voxel) === '[3,-4,7]', 'a note on a model says which and the voxel (' + JSON.stringify(vnote) + ')')
  // Models boards (#280): a strict spec of meshes to compare, checked, drawn, served and saved
  const M = require('../models.js')
  const mb_shapes = JSON.parse(fs.readFileSync(path.join(root, 'examples/plain/models/shapes.models.json'), 'utf8'))
  check(M.checkBoard(mb_shapes).length === 0, 'the example board is right (' + M.checkBoard(mb_shapes).join('; ') + ')')
  const badBoard = M.checkBoard({ creel: 'models/2', title: 'x', groups: [{ id: 'g', title: 'g', items: [{ id: 'a', name: 'a', mesh: { verts: [[0, 0, 0]], faces: [[0, 1, 2]], materials: ['steel'] }, colour: 'red' }] }], picks: { g: 'a' } })
  check(badBoard.includes('board.creel: should be "models/1"') && badBoard.some(e => /items\[0\]\.colour: not a key/.test(e)) && badBoard.some(e => /faces\[0\]: should be 3 or more vertex indexes/.test(e)) && badBoard.some(e => /no material "steel"/.test(e)) && badBoard.some(e => /picks\.g: the group doesn't take a pick/.test(e)), 'a mb_wrong board gives mb_every problem by its path (' + badBoard.join('; ') + ')')
  check(M.checkBoard({ creel: 'models/1', title: 't', theme: { bg: 'red', fonts: ['<x>'] }, groups: [{ id: 'g', title: 'g', items: [{ id: 'a', name: 'a', mesh: 'nope' }] }] }).length === 3, 'and a theme or a mesh that isn\'t there')
  const Mesh3 = require('../mesh3.js')
  const mb_n = Mesh3.loopNormal([[0, 0, 0], [1, 0, 0], [1, 1, 0], [0, 1, 0]])
  check(JSON.stringify(mb_n) === '[0,0,1]', 'a loop going +x then +y faces +z (' + mb_n + ')')
  const mb_front = Mesh3.camera(0, 0, 1)
  const mb_px = Mesh3.projector(mb_front, 100, 100)
  check(mb_front.eye[2] > 0 && mb_px([0.5, 0, 0])[0] < 50 && mb_px([0, 0.5, 0])[1] < 50, 'from the front (yaw 0) a model\'s +x is on the left, as facing it, and +y is up')
  const mb_bl = await tool('creel_models', {})
  check(!mb_bl.isError && JSON.stringify(mb_bl.structuredContent.boards) === '["models/shapes.models.json"]', 'creel_models lists the game\'s boards (' + JSON.stringify(mb_bl.structuredContent) + ')')
  const mb_bs = await tool('creel_models', { file: 'models/shapes.models.json', size: 100 })
  const mb_bsi = JSON.parse(mb_bs.content[0].text)
  const mb_sheetPng = Buffer.from(mb_bs.content[1].data, 'base64')
  check(!mb_bs.isError && mb_bsi.groups.length === 2 && mb_bsi.groups[0].pick && mb_sheetPng.readUInt32BE(16) === 2 * 100 + 4 && mb_sheetPng.readUInt32BE(20) === 2 * 100 + 4, 'and draws one: a row a group, a cell an item (' + mb_bs.content[0].text.slice(0, 200) + ')')
  check(mb_bs.structuredContent.board === 'models/shapes.models.json' && listed.find(t => t.name === 'creel_models')._meta.ui.resourceUri === 'ui://creel/vox', 'which the models app opens on')
  const mb_every = await tool('creel_models', { file: 'models/shapes.models.json', every: true, size: 100 })
  check(Buffer.from(mb_every.content[1].data, 'base64').readUInt32BE(16) === 6 * 100 + 5 * 4, 'every view: a column a view')
  const mb_wrong = await tool('creel_models', { board: { creel: 'models/1', title: 't', groups: [] } })
  check(mb_wrong.isError && /board\.groups: should be a list/.test(mb_wrong.content[0].text), 'an inline board that isn\'t right says why')
  const mb_inl = await tool('creel_models', { board: mb_shapes, name: 'mine', save: 'shapes-page' })
  const mb_inli = JSON.parse(mb_inl.content[0].text)
  check(!mb_inl.isError && mb_inli.file === 'scratch:mine' && fs.existsSync(mb_inli.saved.file), 'an inline board is kept as scratch:<name>, and saved as a page')
  const mb_saved = fs.readFileSync(mb_inli.saved.file, 'utf8')
  check(/CREEL_MODE = 'saved'; window.CREEL_BOARD = /.test(mb_saved) && /<title>Shapes<\/title>/.test(mb_saved) && /const Mesh3 = /.test(mb_saved) && !/creel:mesh3 \*\//.test(mb_saved), 'the saved page has the board and the drawing taken in')
  check(JSON.parse((await tool('creel_vox_list', {})).content[0].text).boards.includes('scratch:mine'), 'the app lists kept boards too')
  const mb_bd = body(await tool('creel_models_data', { file: 'scratch:mine' }))
  check(mb_bd.board && mb_bd.board.title === 'Shapes', 'and reads them back')
  const mb_esc = await tool('creel_models', { file: '../creel-mcp.json' })
  check(mb_esc.isError && /inside the game/.test(body(mb_esc)), 'no board is read from outside the game\'s folder')
  const mb_bapi = await (await fetch(vw.url + 'api/board?file=models/shapes.models.json')).json()
  check(mb_bapi.board && mb_bapi.board.groups.length === 2, 'the board over HTTP for the page')
  const mb_pn = await (await fetch(vw.url + 'api/notes', { method: 'POST', headers: { 'content-type': 'application/json' }, body: JSON.stringify({ what: 'picks', model: 'models/shapes.models.json', picks: { blocks: 'wedge' }, item: 'blocks/wedge', view: { yaw: 40.4, pitch: 12 }, text: 'the wedge' }) })).json()
  const mb_pnote = JSON.parse((await tool('creel_notes', {})).content[0].text).notes.find(x => x.id === mb_pn.id)
  check(mb_pnote && mb_pnote.picks.blocks === 'wedge' && mb_pnote.item === 'blocks/wedge' && mb_pnote.view.yaw === 40, 'a pick or a note on an item reaches creel_notes with which and from where (' + JSON.stringify(mb_pnote) + ')')
  // (a game's look on every page, from its config)
  const look = { accent: '#ffb547', bg: '#050706', mode: 'dark', fonts: ['Barlow Condensed:wght@500;600'], font_head: 'Barlow Condensed' }
  const { viewerHtml: vh, voxHtml: xh } = require('../viewer.js')
  check([vh('web', { theme: look }), xh('app', { theme: look })].every(h => /--ink: #ffb547;/.test(h) && /color-scheme: dark/.test(h) && /family=Barlow\+Condensed:wght@500;600/.test(h)), 'a game\'s theme reaches the viewer and the models page')
  const badLook = path.join(os.tmpdir(), 'creel-bad-theme.json')
  fs.writeFileSync(badLook, JSON.stringify({ server: 'x.lobster', theme: { accent: 'orange' } }))
  let lookErr = ''
  try { require('../creel-mcp.js').loadConfig(badLook) } catch (e) { lookErr = e.message }
  check(/theme\.accent: should be a colour/.test(lookErr), 'and a theme that isn\'t right stops the server with why (' + lookErr + ')')
  // (and from Lobster: view/model_board.lobster writes a board this checker takes)
  const mb_lbFile = path.join(root, 'examples/plain/src/_test_board.models.json')  // (Lobster writes files beside its program)
  try { fs.unlinkSync(mb_lbFile) } catch (e) {}
  const mb_lb = require('child_process').spawnSync(require('../../bin/lobster.js').findLobster().path, ['test_model_board.lobster', '--', '_test_board.models.json'], { cwd: path.join(root, 'examples/plain/src'), encoding: 'utf8' })
  check(/test_model_board: \d+ passed, 0 failed/.test(mb_lb.stdout), 'Lobster builds a board (' + (mb_lb.stdout + mb_lb.stderr).split('\n').filter(l => !/warning/.test(l)).slice(-3).join(' ') + ')')
  let mb_lbBoard = null
  try { mb_lbBoard = JSON.parse(fs.readFileSync(mb_lbFile, 'utf8')) } catch (e) {}
  try { fs.unlinkSync(mb_lbFile) } catch (e) {}
  check(mb_lbBoard && M.checkBoard(mb_lbBoard).length === 0, 'that creel_models takes (' + (mb_lbBoard ? M.checkBoard(mb_lbBoard).join('; ') : 'no file') + ')')
  const unknown = await rpc('no/such', {})
  check(unknown.error && unknown.error.code === -32601, 'an unknown method is an error')

  // The runner (#195): examples/plain's start refuses, so the whole run says so; then a stand-in sim for the rest
  const { spawnSync } = require('child_process')
  const script = path.join(os.tmpdir(), 'creel-run-test.json')
  fs.writeFileSync(script, JSON.stringify({ steps: [{ step: 10 }] }))
  const ran = spawnSync(process.execPath, [path.join(root, 'mcp/creel-run.js'), path.join(root, 'examples/plain/creel-mcp.json'), script], { encoding: 'utf8' })
  let doc = {}
  try { doc = JSON.parse(ran.stdout) } catch (e) {}
  check(ran.status === 1 && doc.ok === false && /no data/.test(doc.error), 'the runner runs the game\'s sim side and says why a run failed (' + ran.stdout.slice(0, 300) + ')')
  const { runScript } = require('../creel-run.js')
  const fake = (breakAt, eventAt) => {
    let tick = 0
    const asked = []
    return {
      asked,
      request: async (cmd, q) => {
        asked.push(cmd + (q.ticks ? ':' + q.ticks : ''))
        if (cmd === 'step') {
          let ev = null
          let broken = ''
          for (let n = 0; n < q.ticks; n++) {
            tick++
            if (tick === breakAt) { broken = 'solid: units 1 and 2'; break }
            if (q.until && tick === eventAt) { ev = { kind: 'built', tick }; break }
          }
          return { ok: true, result: { tick, hash: tick * 7, broken, event: q.until ? ev : undefined } }
        }
        if (cmd === 'units') return { ok: true, result: { total: 1, units: [{ id: 1 }] } }
        return { ok: true, result: { tick, hash: tick * 7 } }
      }
    }
  }
  const cfg = { scratch: os.tmpdir() }
  let sim = fake()
  let r = await runScript(cfg, sim, { start: {}, steps: [{ step: 75 }, { units: {} }] })
  check(r.ok && r.tick === 75 && JSON.stringify(r.hashes) === '[[0,0],[30,210],[60,420]]' && r.steps[1].total === 1, 'the runner steps, keeps the hash every 30 ticks and asks (' + JSON.stringify(r) + ')')
  check(sim.asked.join(' ') === 'start step:30 step:30 step:15 units state', 'in steps that end on the hash ticks (' + sim.asked.join(' ') + ')')
  r = await runScript(cfg, fake(), { start: {}, steps: [{ step: 20 }, { units: {} }, { step: 20 }] })
  check(r.ok && r.tick === 40 && JSON.stringify(r.hashes) === '[[0,0],[30,210]]', 'a step after a query goes on from the tick the match is at (' + JSON.stringify(r) + ')')
  r = await runScript(cfg, fake(40), { start: {}, steps: [{ step: 100 }, { units: {} }] })
  check(!r.ok && /tick 40: solid/.test(r.error) && r.steps.length === 1, 'it stops on a broken invariant (' + r.error + ')')
  r = await runScript(cfg, fake(0, 50), { start: {}, steps: [{ step: 100, until: { kinds: ['built'] } }, { step: 5 }] })
  check(r.ok && r.steps[0].tick === 50 && r.tick === 55, 'a step with until stops on its event (' + JSON.stringify(r.steps) + ')')
  r = await runScript(cfg, fake(), { start: {}, steps: [{ step: 10, until: { kinds: ['built'] } }] })
  check(!r.ok && /no event like/.test(r.error), 'and fails if it never comes')
  r = await runScript(cfg, fake(), { start: {}, steps: [{ fly: 1 }] })
  check(!r.ok && /no "fly"/.test(r.error) && r.failed_step === 0, 'a step it doesn\'t know is an error')
  r = await runScript(cfg, fake(), { start: {}, steps: [{ save: '../x' }] })
  check(!r.ok && /letters, digits/.test(r.error), 'save names stay in the scratch folder')

  proc.stdin.end()
  console.log('test_mcp: ' + passed + ' passed, ' + failed + ' failed')
  process.exit(failed ? 1 : 0)
}
main().catch(e => { console.log('test_mcp: ' + e.stack); process.exit(1) })
