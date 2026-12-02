// The viewer's server side (#264): a page on localhost that plays the match the agent is running (viewer.html), and
// the notes a person leaves on it, kept in the scratch folder for creel_notes. Started by creel-mcp.js on the first
// creel_viewer call. Only 127.0.0.1 is served.
'use strict'
const fs = require('fs')
const http = require('http')
const path = require('path')
const vox = require('./vox')
const models = require('./models')

const NOTE_MAX_TEXT = 4000
const NOTE_MAX_IMAGE = 3 * 1024 * 1024

class Notes {
  constructor (dir) {
    this.dir = dir
    this.file = path.join(dir, 'notes.json')
    fs.mkdirSync(path.join(dir, 'notes'), { recursive: true })
    try { this.all = JSON.parse(fs.readFileSync(this.file, 'utf8')) } catch (e) { this.all = [] }
  }

  save () { fs.writeFileSync(this.file, JSON.stringify(this.all, null, 1)) }

  // A note from the viewer: { tick, x, y, entity, what, text, image (a PNG data: URL) }. Its id, or an error.
  add (n) {
    const text = String(n.text || '').trim().slice(0, NOTE_MAX_TEXT)
    if (!text) throw new Error('a note needs some text')
    const id = this.all.reduce((m, x) => Math.max(m, x.id), 0) + 1
    const note = {
      id,
      at: new Date().toISOString(),
      tick: Math.max(0, Math.floor(Number(n.tick) || 0)),
      x: Math.floor(Number(n.x) || 0),
      y: Math.floor(Number(n.y) || 0),
      entity: Math.max(0, Math.floor(Number(n.entity) || 0)),
      what: String(n.what || '').slice(0, 40),
      text,
      status: 'open',
      reply: ''
    }
    if (n.model) {  // (a note on a model, from the models page: its file and the voxel picked, or a board's item and picks)
      note.model = String(n.model).slice(0, 300)
      if (Array.isArray(n.voxel) && n.voxel.length === 3) note.voxel = n.voxel.map((v) => Math.floor(Number(v) || 0))
      if (typeof n.item === 'string') note.item = n.item.slice(0, 130)
      if (n.view && typeof n.view === 'object') note.view = { yaw: Math.round(Number(n.view.yaw) || 0), pitch: Math.round(Number(n.view.pitch) || 0) }
      if (n.picks && typeof n.picks === 'object' && !Array.isArray(n.picks)) {
        note.picks = {}
        for (const [g, i] of Object.entries(n.picks).slice(0, 64)) note.picks[String(g).slice(0, 64)] = String(i).slice(0, 64)
      }
    }
    const m = /^data:image\/png;base64,([A-Za-z0-9+/=]+)$/.exec(String(n.image || ''))
    if (m && m[1].length * 0.75 <= NOTE_MAX_IMAGE) {
      note.image = path.join(this.dir, 'notes', id + '.png')
      fs.writeFileSync(note.image, Buffer.from(m[1], 'base64'))
    }
    this.all.push(note)
    this.save()
    return note
  }

  // What the page shows: everything but where the pictures are.
  public () { return this.all.map(({ image, ...rest }) => Object.assign(rest, { has_image: !!image })) }

  reply (id, text, done) {
    const n = this.all.find((x) => x.id === id)
    if (!n) throw new Error('no note #' + id)
    if (text !== undefined) n.reply = String(text).slice(0, NOTE_MAX_TEXT)
    n.status = done ? 'done' : (n.status === 'open' ? 'seen' : n.status)
    this.save()
    return n
  }
}

// The match's frames and map from the sim side, for the page (and for an MCP App's tools).
async function frames (sim, since) {
  if (!sim.proc) return { frames: [], first: -1, tick: 0, waiting: true }
  const r = await sim.request('frames', { since: Math.max(0, Math.floor(Number(since) || 0)) })
  return r.ok ? r.result : { frames: [], first: -1, tick: 0, waiting: true, why: r.error }
}

async function mapOf (sim, cfg) {
  if (!sim.proc) return { waiting: true }
  const r = await sim.request('map', {})
  if (!r.ok) return { waiting: true, why: r.error }
  return Object.assign(r.result, { name: cfg.name || 'Creel', tick_hz: cfg.tick_hz || 20 })
}

// A page (viewer.html, vox.html) with what they share taken in: brand.css at creel:brand (then the game's theme over it,
// #280), page.js at creel:page, mesh3.js at creel:mesh3. mode "app" is for an MCP App host (its bridge), else the page
// talks to this server over HTTP.
function pageHtml (file, mode, theme) {
  const read = (f) => fs.readFileSync(path.join(__dirname, f), 'utf8')
  const fonts = models.themeFonts(theme)
  let html = read(file)
    .replace('/* creel:brand */', () => read('brand.css') + models.themeCss(theme))
    .replace('/* creel:page */', () => read('page.js'))
    .replace('/* creel:mesh3 */', () => read('mesh3.js'))
  if (fonts) html = html.replace('</head>', () => '<link rel="stylesheet" href="' + fonts + '">\n</head>')
  return mode === 'app' ? html.replace('<script>', '<script>window.CREEL_MODE = \'app\'</script>\n<script>') : html
}
const viewerHtml = (mode, cfg) => pageHtml('viewer.html', mode, cfg && cfg.theme)

// The viewer as one file that plays a recorded match with no server (#266): the map, the frames and any notes taken in,
// for a person who can't reach this machine (a phone, a cloud session). rec is { map, frames, notes }.
function savedViewerHtml (rec) {
  const data = JSON.stringify({ map: rec.map, frames: rec.frames || [], notes: (rec.notes || []).map(({ image, ...n }) => n) })
    .replace(/</g, '\\u003c').replace(/\u2028/g, '\\u2028').replace(/\u2029/g, '\\u2029')  // (safe inside a <script>)
  const title = String((rec.map && rec.map.name) || 'Creel').replace(/[<&]/g, '') + (rec.title ? ', ' + String(rec.title).replace(/[<&]/g, '') : '')
  return pageHtml('viewer.html', 'web', rec.theme)
    .replace(/<title>[^<]*<\/title>/, () => '<title>' + title + '</title>')
    .replace('<script>', () => '<script>window.CREEL_MODE = \'saved\'; window.CREEL_REC = ' + data + '</script>\n<script>')
}
const voxHtml = (mode, cfg) => pageHtml('vox.html', mode, cfg && cfg.theme)

// A models board as one page with no server behind it (#280): the board and its notes taken in. Picks are kept in the
// page and copied out as a line, since nothing would hear a note.
function savedBoardHtml (cfg, ref, board, notes) {
  const safe = (v) => JSON.stringify(v).replace(/</g, '\\u003c').replace(/\u2028/g, '\\u2028').replace(/\u2029/g, '\\u2029')
  const title = String(board.title || 'Models').replace(/[<&]/g, '')
  return pageHtml('vox.html', 'web', Object.assign({}, cfg.theme || {}, board.theme || {}))
    .replace(/<title>[^<]*<\/title>/, () => '<title>' + title + '</title>')
    .replace('<script>', () => '<script>window.CREEL_MODE = \'saved\'; window.CREEL_BOARD = ' + safe({ file: ref, board, notes: notes || [] }) + '</script>\n<script>')
}

// Where the game's .vox models are looked for: creel.json's "models" folder, else the game's own.
const modelsRoot = (cfg) => path.resolve(cfg.root || '.', cfg.models || '.')

class Viewer {
  constructor (cfg, sim, notes, log) {
    this.cfg = cfg
    this.sim = sim
    this.notes = notes
    this.log = log
    this.server = null
    this.url = null
  }

  start () {
    if (this.url) return Promise.resolve(this.url)
    return new Promise((resolve, reject) => {
      const server = http.createServer((req, res) => this.serve(req, res).catch((e) => { res.writeHead(500); res.end(String(e.message || e)) }))
      server.on('error', reject)
      server.listen(this.cfg.viewer_port || 0, '127.0.0.1', () => {
        this.server = server
        this.url = 'http://127.0.0.1:' + server.address().port + '/'
        resolve(this.url)
      })
    })
  }

  stop () { if (this.server) this.server.close(); this.server = null; this.url = null }

  async serve (req, res) {
    const u = new URL(req.url, 'http://127.0.0.1')
    const json = (v, code) => { res.writeHead(code || 200, { 'content-type': 'application/json', 'cache-control': 'no-store' }); res.end(JSON.stringify(v)) }
    if (req.method === 'GET' && (u.pathname === '/' || u.pathname === '/index.html')) {
      res.writeHead(200, { 'content-type': 'text/html; charset=utf-8', 'cache-control': 'no-store' })
      return res.end(viewerHtml('web', this.cfg))
    }
    if (req.method === 'GET' && u.pathname === '/vox') {
      res.writeHead(200, { 'content-type': 'text/html; charset=utf-8', 'cache-control': 'no-store' })
      return res.end(voxHtml('web', this.cfg))
    }
    if (req.method === 'GET' && u.pathname === '/api/vox/list') return json({ files: vox.listVox(modelsRoot(this.cfg), 2000), boards: models.listBoards(modelsRoot(this.cfg), 500) })
    if (req.method === 'GET' && u.pathname === '/api/board') {
      try {
        const b = models.readBoard(modelsRoot(this.cfg), this.cfg.scratch, u.searchParams.get('file'))
        const errors = models.checkBoard(b)
        return errors.length ? json({ error: errors.join('\n') }, 400) : json({ file: u.searchParams.get('file'), board: b })
      } catch (e) { return json({ error: e.message }, 400) }
    }
    if (req.method === 'GET' && u.pathname === '/api/vox') {
      try { return json(vox.voxData(vox.readVox(modelsRoot(this.cfg), u.searchParams.get('file')))) } catch (e) { return json({ error: e.message }, 400) }
    }
    if (req.method === 'GET' && u.pathname === '/api/map') return json(await mapOf(this.sim, this.cfg))
    if (req.method === 'GET' && u.pathname === '/api/frames') return json(await frames(this.sim, u.searchParams.get('since')))
    if (req.method === 'GET' && u.pathname === '/api/notes') return json({ notes: this.notes.public() })
    if (req.method === 'POST' && u.pathname === '/api/notes') {
      if (!/^http:\/\/(127\.0\.0\.1|localhost)(:\d+)?$/.test(req.headers.origin || 'http://127.0.0.1')) return json({ error: 'not from this page' }, 403)
      const body = await new Promise((resolve, reject) => {
        let s = ''
        req.on('data', (d) => { s += d; if (s.length > NOTE_MAX_IMAGE * 1.5) { reject(new Error('too big')); req.destroy() } })
        req.on('end', () => resolve(s))
      })
      try { return json({ id: this.notes.add(JSON.parse(body)).id }) } catch (e) { return json({ error: e.message }, 400) }
    }
    res.writeHead(404); res.end('no such page')
  }
}

module.exports = { Viewer, Notes, frames, mapOf, viewerHtml, savedViewerHtml, voxHtml, savedBoardHtml, modelsRoot }
