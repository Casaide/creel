// Models boards (#280): a strict JSON spec of 3D meshes to show and compare, grouped, with materials, views, pins and
// picks, that the models page (vox.html) renders and creel_models draws as a PNG. An agent writes the data, never a
// page: everything a board can say is checked here, and anything else is an error with its JSON path. Games theme the
// pages with the same theme a board can carry. Nothing here knows what a model is of.
'use strict'
const fs = require('fs')
const path = require('path')
const Mesh3 = require('./mesh3')
const { Image } = require('./raster')

const SPEC = 'models/1'
const EXT = '.models.json'
const MAX_VERTS = 200000
const MAX_ITEMS = 120

// The theme's keys, and the page's colour token each sets (brand.css).
const THEME_COLOURS = { bg: '--bg', panel: '--bg-2', accent: '--ink', on_accent: '--on-ink', text: '--text', muted: '--muted', line: '--line', grid: '--grid', warn: '--open', good: '--done' }
// Creel's own look in dark, for a PNG drawn with no page (and the tokens a material may name).
const BRAND_DARK = { bg: '#0e1b25', panel: '#13232f', accent: '#8fbfdf', on_accent: '#0e1b25', text: '#dfe3e2', muted: '#a3b1bb', line: '#253846', grid: '#1f3240', warn: '#e0b25c', good: '#8fc79a' }

// ---------------------------------------------------------------- checking

// A checker that collects every problem, by path, instead of stopping at the first.
function checker () {
  const errors = []
  const fail = (at, why) => { if (errors.length < 40) errors.push(at + ': ' + why) }
  const kind = (v) => (Array.isArray(v) ? 'array' : v === null ? 'null' : typeof v)
  const obj = (v, at, keys, required) => {
    if (kind(v) !== 'object') { fail(at, 'should be an object, is ' + kind(v)); return false }
    for (const k of Object.keys(v)) if (!keys.includes(k)) fail(at + '.' + k, 'not a key here (allowed: ' + keys.join(', ') + ')')
    for (const k of required || []) if (v[k] === undefined) fail(at + '.' + k, 'missing')
    return true
  }
  const str = (v, at, max, re) => {
    if (typeof v !== 'string') return fail(at, 'should be a string')
    if (v.length > (max || 200)) fail(at, 'longer than ' + (max || 200))
    if (re && !re.test(v)) fail(at, 'should match ' + re)
  }
  const num = (v, at, lo, hi) => {
    if (typeof v !== 'number' || !isFinite(v)) return fail(at, 'should be a number')
    if ((lo !== undefined && v < lo) || (hi !== undefined && v > hi)) fail(at, 'should be ' + lo + '..' + hi)
  }
  const vec3 = (v, at) => {
    if (!Array.isArray(v) || v.length !== 3 || v.some((x) => typeof x !== 'number' || !isFinite(x))) fail(at, 'should be [x, y, z]')
  }
  return { errors, fail, kind, obj, str, num, vec3 }
}

const ID = /^[A-Za-z0-9_.-]{1,64}$/
const COLOUR = /^#([0-9a-fA-F]{3}|[0-9a-fA-F]{6})$/
const isColour = (v) => typeof v === 'string' && (COLOUR.test(v) || Object.prototype.hasOwnProperty.call(THEME_COLOURS, v))
const FONT = /^[A-Za-z0-9 ]{1,40}$/

function checkTheme (c, t, at) {
  if (!c.obj(t, at, [...Object.keys(THEME_COLOURS), 'mode', 'font_head', 'font_mono', 'fonts', 'caps'])) return
  for (const k of Object.keys(THEME_COLOURS)) if (t[k] !== undefined && !(typeof t[k] === 'string' && COLOUR.test(t[k]))) c.fail(at + '.' + k, 'should be a colour, "#rrggbb"')
  if (t.mode !== undefined && !['light', 'dark'].includes(t.mode)) c.fail(at + '.mode', 'should be "light" or "dark"')
  for (const k of ['font_head', 'font_mono']) if (t[k] !== undefined) c.str(t[k], at + '.' + k, 40, FONT)
  if (t.fonts !== undefined) {
    if (!Array.isArray(t.fonts) || t.fonts.length > 4) c.fail(at + '.fonts', 'should be up to 4 Google Fonts families')
    else t.fonts.forEach((f, k) => c.str(f, at + '.fonts[' + k + ']', 80, /^[A-Za-z0-9 ]+(:[a-z,@;.0-9]+)?$/))
  }
  if (t.caps !== undefined && typeof t.caps !== 'boolean') c.fail(at + '.caps', 'should be true or false')
}

function checkMaterials (c, ms, at) {
  if (!c.obj(ms, at, Object.keys(ms || {}))) return
  for (const [name, m] of Object.entries(ms)) {
    const a = at + '.' + name
    if (!ID.test(name)) c.fail(a, 'a material\'s name is letters, digits, _ . -')
    if (!c.obj(m, a, ['fill', 'edge', 'shade', 'bias', 'width', 'cull'])) continue
    for (const k of ['fill', 'edge']) if (m[k] !== undefined && m[k] !== null && !isColour(m[k])) c.fail(a + '.' + k, 'should be "#rrggbb", a theme colour (' + Object.keys(THEME_COLOURS).join(', ') + ') or null')
    if (m.shade !== undefined) {
      if (!Array.isArray(m.shade) || m.shade.length !== 2) c.fail(a + '.shade', 'should be [darkest, brightest], each 0..2')
      else m.shade.forEach((v, k) => c.num(v, a + '.shade[' + k + ']', 0, 2))
    }
    if (m.bias !== undefined) c.num(m.bias, a + '.bias', -1e6, 1e6)
    if (m.width !== undefined) c.num(m.width, a + '.width', 0, 8)
    if (m.cull !== undefined && typeof m.cull !== 'boolean') c.fail(a + '.cull', 'should be true or false')
  }
}

function checkMesh (c, m, at, materials) {
  if (!c.obj(m, at, ['verts', 'faces', 'materials', 'normals', 'pins'], ['verts', 'faces'])) return 0
  if (!Array.isArray(m.verts) || !m.verts.length) { c.fail(at + '.verts', 'should be a list of [x, y, z]'); return 0 }
  if (m.verts.length > MAX_VERTS) c.fail(at + '.verts', 'more than ' + MAX_VERTS)
  m.verts.forEach((v, k) => { if (k < 2000 || c.errors.length === 0) c.vec3(v, at + '.verts[' + k + ']') })
  if (!Array.isArray(m.faces) || !m.faces.length) { c.fail(at + '.faces', 'should be a list of vertex loops'); return 0 }
  m.faces.forEach((f, k) => {
    if (!Array.isArray(f) || f.length < 3 || f.some((i) => !Number.isInteger(i) || i < 0 || i >= m.verts.length)) c.fail(at + '.faces[' + k + ']', 'should be 3 or more vertex indexes, 0..' + (m.verts.length - 1))
  })
  if (m.materials !== undefined) {
    if (!Array.isArray(m.materials) || m.materials.length !== m.faces.length) c.fail(at + '.materials', 'should be one material name per face (' + m.faces.length + ')')
    else m.materials.forEach((n, k) => { if (n !== 'base' && !materials.has(n)) c.fail(at + '.materials[' + k + ']', 'no material "' + n + '" (named in the board\'s, its group\'s or its item\'s materials)') })
  }
  if (m.normals !== undefined) {
    if (!Array.isArray(m.normals) || m.normals.length !== m.faces.length) c.fail(at + '.normals', 'should be one outward normal per face (' + m.faces.length + ')')
    else m.normals.forEach((n, k) => c.vec3(n, at + '.normals[' + k + ']'))
  }
  if (m.pins !== undefined) {
    if (!Array.isArray(m.pins) || m.pins.length > 64) c.fail(at + '.pins', 'should be up to 64 pins')
    else {
      m.pins.forEach((p, k) => {
        const a = at + '.pins[' + k + ']'
        if (!c.obj(p, a, ['name', 'at', 'out'], ['name', 'at'])) return
        c.str(p.name, a + '.name', 60); c.vec3(p.at, a + '.at')
        if (p.out !== undefined) c.vec3(p.out, a + '.out')
      })
    }
  }
  return m.verts.length
}

// Every problem with a board, as "path: why" lines ([] when it's good).
function checkBoard (b) {
  const c = checker()
  if (!c.obj(b, 'board', ['creel', 'title', 'text', 'theme', 'light', 'views', 'scale', 'materials', 'meshes', 'groups', 'picks'], ['creel', 'title', 'groups'])) return c.errors
  if (b.creel !== SPEC) c.fail('board.creel', 'should be "' + SPEC + '"')
  c.str(b.title, 'board.title', 120)
  if (b.text !== undefined) c.str(b.text, 'board.text', 2000)
  if (b.theme !== undefined) checkTheme(c, b.theme, 'board.theme')
  if (b.light !== undefined) c.vec3(b.light, 'board.light')
  if (b.scale !== undefined && !['group', 'item'].includes(b.scale)) c.fail('board.scale', 'should be "group" (each group at one scale, so sizes compare) or "item" (each fills its cell)')
  if (b.views !== undefined) {
    if (!Array.isArray(b.views) || !b.views.length || b.views.length > 12) c.fail('board.views', 'should be 1 to 12 views')
    else {
      b.views.forEach((v, k) => {
        const a = 'board.views[' + k + ']'
        if (!c.obj(v, a, ['id', 'name', 'yaw', 'pitch'], ['id', 'name', 'yaw', 'pitch'])) return
        c.str(v.id, a + '.id', 64, ID); c.str(v.name, a + '.name', 40); c.num(v.yaw, a + '.yaw', -360, 360); c.num(v.pitch, a + '.pitch', -90, 90)
      })
    }
  }
  const names = new Set()
  const addNames = (ms) => { if (c.kind(ms) === 'object') Object.keys(ms).forEach((n) => names.add(n)) }
  if (b.materials !== undefined) { checkMaterials(c, b.materials, 'board.materials'); addNames(b.materials) }
  if (Array.isArray(b.groups)) {
    for (const g of b.groups) {
      if (c.kind(g) !== 'object') continue
      addNames(g.materials)
      for (const it of Array.isArray(g.items) ? g.items : []) if (c.kind(it) === 'object') addNames(it.materials)
    }
  }
  let verts = 0
  if (b.meshes !== undefined && c.obj(b.meshes, 'board.meshes', Object.keys(b.meshes || {}))) {
    for (const [id, m] of Object.entries(b.meshes)) {
      if (!ID.test(id)) c.fail('board.meshes.' + id, 'a mesh\'s id is letters, digits, _ . -')
      verts += checkMesh(c, m, 'board.meshes.' + id, names)
    }
  }
  if (!Array.isArray(b.groups) || !b.groups.length) { c.fail('board.groups', 'should be a list of 1 or more groups'); return c.errors }
  const gids = new Set()
  let items = 0
  b.groups.forEach((g, gk) => {
    const a = 'board.groups[' + gk + ']'
    if (!c.obj(g, a, ['id', 'title', 'text', 'tone', 'pick', 'materials', 'items'], ['id', 'title', 'items'])) return
    c.str(g.id, a + '.id', 64, ID)
    if (gids.has(g.id)) c.fail(a + '.id', 'another group has "' + g.id + '"')
    gids.add(g.id)
    c.str(g.title, a + '.title', 120)
    if (g.text !== undefined) c.str(g.text, a + '.text', 2000)
    if (g.tone !== undefined && !['accent', 'warn', 'good', 'muted'].includes(g.tone)) c.fail(a + '.tone', 'should be accent, warn, good or muted')
    if (g.pick !== undefined && typeof g.pick !== 'boolean') c.fail(a + '.pick', 'should be true (the person picks one) or false')
    if (g.materials !== undefined) checkMaterials(c, g.materials, a + '.materials')
    if (!Array.isArray(g.items) || !g.items.length) return c.fail(a + '.items', 'should be a list of 1 or more items')
    const iids = new Set()
    g.items.forEach((it, ik) => {
      const ia = a + '.items[' + ik + ']'
      items++
      if (!c.obj(it, ia, ['id', 'name', 'text', 'badge', 'mesh', 'materials'], ['id', 'name', 'mesh'])) return
      c.str(it.id, ia + '.id', 64, ID)
      if (iids.has(it.id)) c.fail(ia + '.id', 'another item in the group has "' + it.id + '"')
      iids.add(it.id)
      c.str(it.name, ia + '.name', 120)
      if (it.text !== undefined) c.str(it.text, ia + '.text', 1000)
      if (it.badge !== undefined) c.str(it.badge, ia + '.badge', 24)
      if (it.materials !== undefined) checkMaterials(c, it.materials, ia + '.materials')
      if (typeof it.mesh === 'string') { if (!b.meshes || !Object.prototype.hasOwnProperty.call(b.meshes, it.mesh)) c.fail(ia + '.mesh', 'no mesh "' + it.mesh + '" in board.meshes') } else verts += checkMesh(c, it.mesh, ia + '.mesh', names)
    })
  })
  if (items > MAX_ITEMS) c.fail('board.groups', 'more than ' + MAX_ITEMS + ' items')
  if (verts > MAX_VERTS) c.fail('board', 'more than ' + MAX_VERTS + ' vertices in all')
  if (b.picks !== undefined && c.obj(b.picks, 'board.picks', Object.keys(b.picks || {}))) {
    for (const [g, id] of Object.entries(b.picks)) {
      const grp = b.groups.find((x) => x && x.id === g)
      if (!grp) c.fail('board.picks.' + g, 'no group "' + g + '"')
      else if (!grp.pick) c.fail('board.picks.' + g, 'the group doesn\'t take a pick')
      else if (!(grp.items || []).some((it) => it && it.id === id)) c.fail('board.picks.' + g, 'no item "' + id + '" in the group')
    }
  }
  return c.errors
}

// ---------------------------------------------------------------- reading

// A board ready to draw (Mesh3.prepare's), its colours resolved against a theme (Creel's dark when there's none), and
// the theme's tokens as tokens. Throws on a bad board.
function resolveBoard (b, theme) {
  const errors = checkBoard(b)
  if (errors.length) { const e = new Error('the board isn\'t right:\n' + errors.join('\n')); e.errors = errors; throw e }
  const tokens = Object.assign({}, BRAND_DARK, theme || {}, b.theme || {})
  return Object.assign(Mesh3.prepare(b, (v) => Mesh3.rgb(v.startsWith('#') ? v : tokens[v])), { tokens })
}

// The boards under a folder (the game's): every *.models.json, as paths from it.
function listBoards (root, limit) {
  const out = []
  const walk = (dir, depth) => {
    if (out.length >= limit || depth > 8) return
    let entries = []
    try { entries = fs.readdirSync(dir, { withFileTypes: true }) } catch (e) { return }
    entries.sort((a, b) => a.name.localeCompare(b.name))
    for (const e of entries) {
      if (out.length >= limit) return
      if (e.name.startsWith('.') || e.name === 'node_modules' || e.name === 'dist') continue
      const p = path.join(dir, e.name)
      if (e.isDirectory()) walk(p, depth + 1)
      else if (e.isFile() && e.name.toLowerCase().endsWith(EXT)) out.push(path.relative(root, p).split(path.sep).join('/'))
    }
  }
  walk(root, 0)
  return out
}

// A board by its name: a path from the game's folder (root) ending .models.json, or "scratch:<name>" for one an agent
// sent inline (kept in the scratch folder). Nothing outside those two is read.
function boardPath (root, scratch, ref) {
  ref = String(ref || '')
  const m = /^scratch:([A-Za-z0-9_-]{1,64})$/.exec(ref)
  if (m) return path.join(scratch, 'boards', m[1] + EXT)
  const p = path.resolve(root, ref)
  const rel = path.relative(root, p)
  if (!ref || rel.startsWith('..') || path.isAbsolute(rel)) throw new Error('a board is a ' + EXT + ' path inside the game\'s folder, or scratch:<name>')
  if (!p.toLowerCase().endsWith(EXT)) throw new Error('a board\'s file ends ' + EXT + ': ' + ref)
  return p
}
function readBoard (root, scratch, ref) {
  const p = boardPath(root, scratch, ref)
  let text
  try { text = fs.readFileSync(p, 'utf8') } catch (e) { throw new Error('no board ' + ref) }
  try { return JSON.parse(text) } catch (e) { throw new Error(ref + ' isn\'t JSON: ' + e.message) }
}
// Keeps a board an agent sent inline, under scratch:<name>.
function keepBoard (scratch, name, b) {
  const p = path.join(scratch, 'boards', name + EXT)
  fs.mkdirSync(path.dirname(p), { recursive: true })
  fs.writeFileSync(p, JSON.stringify(b))
  return 'scratch:' + name
}

// ---------------------------------------------------------------- the agent's picture

// Fills a polygon (any shape, even-odd) on img, in pixels.
function fillPoly (img, pts, c) {
  let y0 = Infinity; let y1 = -Infinity
  for (const p of pts) { y0 = Math.min(y0, p[1]); y1 = Math.max(y1, p[1]) }
  const n = pts.length
  for (let y = Math.max(0, Math.floor(y0)); y <= Math.min(img.h - 1, Math.ceil(y1)); y++) {
    const yc = y + 0.5
    const xs = []
    for (let k = 0; k < n; k++) {
      const a = pts[k]; const b = pts[(k + 1) % n]
      if ((a[1] <= yc && b[1] > yc) || (b[1] <= yc && a[1] > yc)) xs.push(a[0] + (yc - a[1]) / (b[1] - a[1]) * (b[0] - a[0]))
    }
    xs.sort((p, q) => p - q)
    for (let k = 0; k + 1 < xs.length; k += 2) {
      const xa = Math.max(0, Math.round(xs[k])); const xb = Math.min(img.w - 1, Math.round(xs[k + 1]) - 1)
      for (let x = xa; x <= xb; x++) img.px.set(c, (y * img.w + x) * 3)
    }
  }
}
function line (img, a, b, c, w) {
  const steps = Math.ceil(Math.max(Math.abs(b[0] - a[0]), Math.abs(b[1] - a[1]))) + 1
  const r = Math.max(0, Math.round(w / 2 - 0.5))
  for (let k = 0; k <= steps; k++) {
    const x = Math.round(a[0] + (b[0] - a[0]) * k / steps); const y = Math.round(a[1] + (b[1] - a[1]) * k / steps)
    for (let dy = -r; dy <= r; dy++) for (let dx = -r; dx <= r; dx++) if (x + dx >= 0 && y + dy >= 0 && x + dx < img.w && y + dy < img.h) img.px.set(c, ((y + dy) * img.w + x + dx) * 3)
  }
}
const clamp = (c) => c.map((v) => Math.max(0, Math.min(255, Math.round(v))))

// One item from one view on a w x h picture, drawn twice the size and halved, so edges are smooth.
function drawItem (board, group, item, view, w, h) {
  const S = 2
  const img = new Image(w * S, h * S, Mesh3.rgb(board.tokens.panel))
  const r = board.scale === 'item' ? item.reach : group.reach
  const cam = Mesh3.camera(view.yaw, view.pitch, r)
  const { faces, pins } = Mesh3.paint(item.mesh, item.mats, cam, w * S, h * S, board.light)
  for (const f of faces) {
    if (f.fill) fillPoly(img, f.pts, clamp(f.fill))
    if (f.edge) for (let k = 0; k < f.pts.length; k++) line(img, f.pts[k], f.pts[(k + 1) % f.pts.length], clamp(f.edge), f.width * S)
  }
  const ink = Mesh3.rgb(board.tokens.warn)
  for (const p of pins) img.disc(p.x, p.y, 2.5 * S, ink)
  const out = new Image(w, h, [0, 0, 0])
  for (let y = 0; y < h; y++) {
    for (let x = 0; x < w; x++) {
      for (let ch = 0; ch < 3; ch++) {
        let s = 0
        for (let dy = 0; dy < S; dy++) for (let dx = 0; dx < S; dx++) s += img.px[((y * S + dy) * img.w + x * S + dx) * 3 + ch]
        out.px[(y * w + x) * 3 + ch] = s / (S * S)
      }
    }
  }
  return out
}

// The board as one PNG: a row a group, a cell an item, from one view (by id, else the first); or, with every, each
// item in each of the board's views, an item a row. What's where comes back as cells: [{ group, item, x, y }].
function boardSheet (board, opts) {
  opts = opts || {}
  const size = Math.min(400, Math.max(100, Math.floor(opts.size || 220)))
  const gap = 4
  const rows = []
  if (opts.every) {
    for (const g of board.groups) for (const it of g.items) rows.push(board.views.map((v) => ({ g, it, v })))
  } else {
    const v = board.views.find((x) => x.id === opts.view) || board.views[0]
    for (const g of board.groups) rows.push(g.items.map((it) => ({ g, it, v })))
  }
  const cols = Math.max(...rows.map((r) => r.length))
  const sheet = new Image(cols * size + (cols - 1) * gap, rows.length * size + (rows.length - 1) * gap, Mesh3.rgb(board.tokens.line))
  const cells = []
  rows.forEach((row, ry) => row.forEach((c, cx) => {
    sheet.paste(drawItem(board, c.g, c.it, c.v, size, size), cx * (size + gap), ry * (size + gap))
    cells.push({ group: c.g.id, item: c.it.id, view: c.v.id, row: ry, col: cx })
  }))
  return { png: sheet.png(), cells, size }
}

// What a board says, in words, for the agent: its groups and items and their sizes.
function summary (board) {
  return {
    title: board.title,
    views: board.views.map((v) => v.id),
    groups: board.groups.map((g) => ({ id: g.id, title: g.title, pick: g.pick, items: g.items.map((it) => it.id + ' (' + it.mesh.verts.length + ' verts, ' + it.mesh.faces.length + ' faces)') }))
  }
}

// ---------------------------------------------------------------- themes

// A theme's page CSS: its colours over brand.css's tokens, its fonts, and a fixed light or dark if it says one.
function themeCss (t) {
  if (!t) return ''
  const vars = Object.entries(THEME_COLOURS).filter(([k]) => t[k]).map(([k, v]) => v + ': ' + t[k] + ';')
  if (t.font_head) vars.push("--slab: '" + t.font_head + "', Rockwell, Georgia, serif;")
  if (t.font_mono) vars.push("--mono: '" + t.font_mono + "', ui-monospace, monospace;")
  let css = ':root, :root[data-theme=light], :root[data-theme=dark] { ' + vars.join(' ') + (t.mode ? ' color-scheme: ' + t.mode + ';' : '') + ' }\n'
  if (t.caps) css += '.title, h2, .caps { text-transform: uppercase; letter-spacing: 0.12em; }\n'
  return css
}
// Google Fonts' address for a theme's fonts (or '' for none).
function themeFonts (t) {
  const fams = (t && t.fonts) || []
  return fams.length ? 'https://fonts.googleapis.com/css2?' + fams.map((f) => 'family=' + f.replace(/ /g, '+')).join('&') + '&display=swap' : ''
}
// Every problem with a game's theme (its config's "theme"), as lines.
function checkGameTheme (t) {
  const c = checker()
  checkTheme(c, t, 'theme')
  return c.errors
}

module.exports = { SPEC, EXT, checkBoard, resolveBoard, listBoards, boardPath, readBoard, keepBoard, boardSheet, summary, themeCss, themeFonts, checkGameTheme }
