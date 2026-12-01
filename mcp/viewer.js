// The viewer's server side (#264): a page on localhost that plays the match the agent is running (viewer.html), and
// the notes a person leaves on it, kept in the scratch folder for creel_notes. Started by creel-mcp.js on the first
// creel_viewer call. Only 127.0.0.1 is served.
'use strict'
const fs = require('fs')
const http = require('http')
const path = require('path')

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

function viewerHtml (mode) {
  const html = fs.readFileSync(path.join(__dirname, 'viewer.html'), 'utf8')
  return mode === 'app' ? html.replace('<script>', '<script>window.CREEL_MODE = \'app\'</script>\n<script>') : html
}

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
      return res.end(viewerHtml('web'))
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

module.exports = { Viewer, Notes, frames, mapOf, viewerHtml }
