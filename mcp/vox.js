// MagicaVoxel .vox models for the MCP (#264): read a file's models and scene into one list of voxels, and draw them
// (iso, front, side, top) as a PNG for the chat. The vox viewer (vox.html) turns the same voxels in 3D. Plain Node, as
// src/view/vox.lobster reads them for the game: github.com/ephtracy/voxel-model's format, chunks we don't use skipped.
'use strict'
const fs = require('fs')
const path = require('path')
const { Image } = require('./raster')

// MagicaVoxel's own palette, for a file without RGBA: 0xRRGGBB, entry i - 1 for palette index i.
function defaultPalette () {
  const six = [0xff, 0xcc, 0x99, 0x66, 0x33, 0x00]
  const ten = [0xee, 0xdd, 0xbb, 0xaa, 0x88, 0x77, 0x55, 0x44, 0x22, 0x11]
  const p = []
  for (const r of six) for (const g of six) for (const b of six) if (p.length < 215) p.push((r << 16) | (g << 8) | b)
  for (const v of ten) p.push(v << 16)
  for (const v of ten) p.push(v << 8)
  for (const v of ten) p.push(v)
  for (const v of ten) p.push((v << 16) | (v << 8) | v)
  p.push(0)
  return p
}

// A rotation byte as three rows (bits 0-1: row 0's one's column, 2-3: row 1's, bits 4, 5, 6: a row negative).
function rotation (r) {
  const i0 = r & 3; const i1 = (r >> 2) & 3; const i2 = 3 - i0 - i1
  if (i0 === i1 || i0 > 2 || i1 > 2) return [[1, 0, 0], [0, 1, 0], [0, 0, 1]]
  const row = (i, neg) => { const v = [0, 0, 0]; v[i] = neg ? -1 : 1; return v }
  return [row(i0, r & 16), row(i1, r & 32), row(i2, r & 64)]
}
// A voxel's place as one number (each axis -1024..1023), for sets and maps.
const key = (x, y, z) => ((x + 1024) * 2048 + (y + 1024)) * 2048 + (z + 1024)
const mul = (a, b) => a.map((row) => [0, 1, 2].map((j) => row[0] * b[0][j] + row[1] * b[1][j] + row[2] * b[2][j]))
const apply = (m, v) => m.map((row) => row[0] * v[0] + row[1] * v[1] + row[2] * v[2])

// Bytes in: { models: [{ size, xyzi }], palette, objects: [{ name, model, voxels }], voxels: [x, y, z, index, ...]
// in the scene's place (z up), size and min of them all }. Throws on a file that isn't a .vox.
function parseVox (buf) {
  if (buf.length < 8 || buf.toString('latin1', 0, 4) !== 'VOX ') throw new Error('not a MagicaVoxel .vox file')
  const models = []
  let palette = null
  const nodes = new Map()
  let at = 8
  const str = (b, o) => { const n = b.readInt32LE(o); return [b.toString('utf8', o + 4, o + 4 + n), o + 4 + n] }
  const dict = (b, o) => {
    const n = b.readInt32LE(o); o += 4
    const d = {}
    for (let k = 0; k < n; k++) { let key, val; [key, o] = str(b, o); [val, o] = str(b, o); d[key] = val }
    return [d, o]
  }
  let size = null
  while (at + 12 <= buf.length) {
    const id = buf.toString('latin1', at, at + 4)
    const n = buf.readInt32LE(at + 4)
    const kids = buf.readInt32LE(at + 8)
    const o = at + 12
    if (id === 'MAIN') { at = o + n; continue }  // (its children follow)
    if (id === 'SIZE') size = [buf.readInt32LE(o), buf.readInt32LE(o + 4), buf.readInt32LE(o + 8)]
    else if (id === 'XYZI') {
      const count = buf.readInt32LE(o)
      models.push({ size: size || [0, 0, 0], xyzi: buf.subarray(o + 4, o + 4 + count * 4) })
    } else if (id === 'RGBA') {
      palette = []
      for (let k = 0; k < 255; k++) palette.push((buf[o + k * 4] << 16) | (buf[o + k * 4 + 1] << 8) | buf[o + k * 4 + 2])
    } else if (id === 'nTRN') {
      let p = o; const nid = buf.readInt32LE(p); p += 4
      let attrs; [attrs, p] = dict(buf, p)
      const child = buf.readInt32LE(p); p += 12  // (child, reserved, layer)
      const frames = buf.readInt32LE(p); p += 4
      let f = {}
      if (frames > 0) [f] = dict(buf, p)
      const t = (f._t || '0 0 0').split(' ').map(Number)
      nodes.set(nid, { kind: 'trn', name: attrs._name || '', hidden: attrs._hidden === '1', child, t, r: rotation(Number(f._r || 4)) })
    } else if (id === 'nGRP') {
      let p = o; const nid = buf.readInt32LE(p); p += 4
      ;[, p] = dict(buf, p)
      const count = buf.readInt32LE(p); p += 4
      const children = []
      for (let k = 0; k < count; k++) children.push(buf.readInt32LE(p + k * 4))
      nodes.set(nid, { kind: 'grp', children })
    } else if (id === 'nSHP') {
      let p = o; const nid = buf.readInt32LE(p); p += 4
      ;[, p] = dict(buf, p)
      nodes.set(nid, { kind: 'shp', model: buf.readInt32LE(p + 4) })
    }
    at = o + n + kids
  }
  palette = palette || defaultPalette()
  // The scene, flattened: each shape under the turns and moves above it. A file without one is its models at 0.
  const objects = []
  const place = (model, m, t, name) => {
    const md = models[model]
    if (!md) return
    const half = md.size.map((s) => Math.floor(s / 2))
    const v = []
    for (let k = 0; k + 3 < md.xyzi.length; k += 4) {
      const w = apply(m, [md.xyzi[k] - half[0], md.xyzi[k + 1] - half[1], md.xyzi[k + 2] - half[2]])
      v.push(w[0] + t[0], w[1] + t[1], w[2] + t[2], md.xyzi[k + 3])
    }
    objects.push({ name: name || 'model ' + model, model, voxels: v })
  }
  const walk = (nid, m, t, name, depth) => {
    const nd = nodes.get(nid)
    if (!nd || depth > 64) return
    if (nd.kind === 'trn') {
      if (nd.hidden) return
      walk(nd.child, mul(m, nd.r), apply(m, nd.t).map((x, k) => x + t[k]), nd.name || name, depth + 1)
    } else if (nd.kind === 'grp') for (const c of nd.children) walk(c, m, t, name, depth + 1)
    else place(nd.model, m, t, name)
  }
  if (nodes.has(0)) walk(0, [[1, 0, 0], [0, 1, 0], [0, 0, 1]], [0, 0, 0], '', 0)
  else models.forEach((_, k) => place(k, [[1, 0, 0], [0, 1, 0], [0, 0, 1]], [0, 0, 0], ''))
  // One voxel a place (the later object's), and the box round them.
  const seen = new Map()
  for (const ob of objects) for (let k = 0; k < ob.voxels.length; k += 4) seen.set(key(ob.voxels[k], ob.voxels[k + 1], ob.voxels[k + 2]), ob.voxels[k + 3])
  const voxels = []
  const lo = [Infinity, Infinity, Infinity]; const hi = [-Infinity, -Infinity, -Infinity]
  for (const [kk, c] of seen) {
    const z = (kk % 2048) - 1024; const y = (Math.floor(kk / 2048) % 2048) - 1024; const x = Math.floor(kk / 2048 / 2048) - 1024
    const p = [x, y, z]
    for (let a = 0; a < 3; a++) { lo[a] = Math.min(lo[a], p[a]); hi[a] = Math.max(hi[a], p[a]) }
    voxels.push(x, y, z, c)
  }
  const box = voxels.length ? { min: lo, size: hi.map((h, a) => h - lo[a] + 1) } : { min: [0, 0, 0], size: [0, 0, 0] }
  return { models: models.map((m) => ({ size: m.size, count: m.xyzi.length / 4 })), palette, objects: objects.map((o) => ({ name: o.name, model: o.model, count: o.voxels.length / 4 })), voxels, min: box.min, size: box.size }
}

// The .vox files under a folder (the game's), as paths from it; folders like .git and node_modules left out.
function listVox (root, limit) {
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
      else if (e.isFile() && e.name.toLowerCase().endsWith('.vox')) out.push(path.relative(root, p).split(path.sep).join('/'))
    }
  }
  walk(root, 0)
  return out
}

// A .vox under root by its path from root, or an error: nothing outside root is read.
function readVox (root, file) {
  const p = path.resolve(root, String(file || ''))
  const rel = path.relative(root, p)
  if (!file || rel.startsWith('..') || path.isAbsolute(rel)) throw new Error('a model is a .vox path inside the game\'s folder')
  if (!p.toLowerCase().endsWith('.vox')) throw new Error('not a .vox file: ' + file)
  return parseVox(fs.readFileSync(p))
}

// ---- drawing

const shade = (rgb, k) => [(rgb >> 16) & 255, (rgb >> 8) & 255, rgb & 255].map((v) => Math.max(0, Math.min(255, Math.round(v * k))))

// Fills a convex polygon ([x, y, ...] in pixels) on img.
function fillPoly (img, pts, c) {
  let y0 = Infinity; let y1 = -Infinity
  for (let k = 1; k < pts.length; k += 2) { y0 = Math.min(y0, pts[k]); y1 = Math.max(y1, pts[k]) }
  for (let y = Math.max(0, Math.floor(y0)); y <= Math.min(img.h - 1, Math.ceil(y1)); y++) {
    const yc = y + 0.5
    let xa = Infinity; let xb = -Infinity
    const n = pts.length / 2
    for (let k = 0; k < n; k++) {
      const ax = pts[k * 2]; const ay = pts[k * 2 + 1]; const bx = pts[((k + 1) % n) * 2]; const by = pts[((k + 1) % n) * 2 + 1]
      if ((ay <= yc && by > yc) || (by <= yc && ay > yc)) {
        const x = ax + (yc - ay) / (by - ay) * (bx - ax)
        xa = Math.min(xa, x); xb = Math.max(xb, x)
      }
    }
    if (xa <= xb) img.rect(Math.round(xa), y, Math.round(xb) - 1, y, c)
  }
}

// One view of the voxels on a size x size picture: "iso" (from the front left, above), "front" (looking along +y),
// "side" (along -x) or "top" (down). turn: quarter turns about z first. bg: the picture's colour.
function drawVox (m, view, size, turn, bg) {
  const img = new Image(size, size, bg || [233, 229, 217])
  if (!m.voxels.length) return img
  const q = ((turn || 0) % 4 + 4) % 4
  const cx = m.min[0] + m.size[0] / 2; const cy = m.min[1] + m.size[1] / 2
  // Turned about the middle, so each view is centred.
  // (each voxel's lower corner, turned about the middle: x, y in -W/2..W/2)
  const turned = []
  for (let k = 0; k < m.voxels.length; k += 4) {
    let x = m.voxels[k] + 0.5 - cx; let y = m.voxels[k + 1] + 0.5 - cy
    for (let t = 0; t < q; t++) { const nx = -y; y = x; x = nx }
    turned.push(Math.floor(x), Math.floor(y), m.voxels[k + 2] - m.min[2], m.palette[m.voxels[k + 3] - 1] || 0)
  }
  const solid = new Set()
  for (let k = 0; k < turned.length; k += 4) solid.add(key(turned[k], turned[k + 1], turned[k + 2]))
  const at = (x, y, z) => solid.has(key(x, y, z))
  const W = Math.max(m.size[0], m.size[1]); const H = m.size[2]
  if (view === 'iso') {
    // x to the right and down, y to the left and down, z up: a voxel is a hexagon of three faces.
    // (fitted to where the voxels land, not their box)
    let u0 = Infinity; let u1 = -Infinity; let v0 = Infinity; let v1 = -Infinity
    for (let k = 0; k < turned.length; k += 4) {
      const u = (turned[k] - turned[k + 1]) * 0.866; const v = (turned[k] + turned[k + 1]) * 0.5 - turned[k + 2] * 1.15
      if (u < u0) u0 = u; if (u > u1) u1 = u; if (v < v0) v0 = v; if (v > v1) v1 = v
    }
    u0 -= 1; u1 += 1; v0 -= 1.2; v1 += 1.2
    const s = (size - 8) / Math.max(u1 - u0, v1 - v0)
    const ox = size / 2 - (u0 + u1) / 2 * s; const oy = size / 2 - (v0 + v1) / 2 * s
    const px = (x, y, z) => [ox + (x - y) * 0.866 * s, oy + ((x + y) * 0.5 - z * 1.15) * s]
    const order = []
    for (let k = 0; k < turned.length; k += 4) order.push(k)
    order.sort((a, b) => (turned[a] + turned[a + 1] + turned[a + 2]) - (turned[b] + turned[b + 1] + turned[b + 2]))
    for (const k of order) {
      const x = turned[k]; const y = turned[k + 1]; const z = turned[k + 2]; const c = turned[k + 3]
      const P = (a, b, d) => px(x + a, y + b, z + d)
      if (!at(x, y, z + 1)) fillPoly(img, [...P(0, 0, 1), ...P(1, 0, 1), ...P(1, 1, 1), ...P(0, 1, 1)], shade(c, 1.0))
      if (!at(x + 1, y, z)) fillPoly(img, [...P(1, 0, 1), ...P(1, 1, 1), ...P(1, 1, 0), ...P(1, 0, 0)], shade(c, 0.62))
      if (!at(x, y + 1, z)) fillPoly(img, [...P(0, 1, 1), ...P(1, 1, 1), ...P(1, 1, 0), ...P(0, 1, 0)], shade(c, 0.8))
    }
    return img
  }
  // Face on: the nearest voxel in each column wins, darker the further back it is.
  const axes = { front: [0, 2, 1, 1], side: [1, 2, 0, -1], top: [0, 1, 2, -1] }[view] || [0, 2, 1, 1]
  const [ua, va, da, dir] = axes
  const ext = [W, W, H]
  const s = (size - 8) / Math.max(ext[ua], ext[va], 1)
  const zbuf = new Map()  // (by column: the nearest voxel's depth and colour)
  for (let k = 0; k < turned.length; k += 4) {
    const p = [turned[k] + Math.floor(W / 2), turned[k + 1] + Math.floor(W / 2), turned[k + 2]]
    const col = p[ua] * 4096 + p[va]
    const depth = dir > 0 ? p[da] : -p[da]
    const was = zbuf.get(col)
    if (!was || depth < was.depth) zbuf.set(col, { depth, c: turned[k + 3], u: p[ua], v: p[va] })
  }
  const span = ext[da] || 1
  const ox = (size - ext[ua] * s) / 2; const oy = (size - ext[va] * s) / 2
  for (const { depth, c, u, v } of zbuf.values()) {
    const back = (dir > 0 ? depth : depth + span) / span
    const vv = view === 'top' ? v : ext[va] - 1 - v
    img.rect(ox + u * s, oy + vv * s, ox + (u + 1) * s - 1, oy + (vv + 1) * s - 1, shade(c, 1 - 0.35 * Math.max(0, Math.min(1, back))))
  }
  return img
}

// The four views side by side (iso, front, side, top), as a PNG.
function voxSheet (m, size, turn) {
  const views = ['iso', 'front', 'side', 'top']
  const gap = 4
  const sheet = new Image(views.length * size + (views.length - 1) * gap, size, [207, 201, 184])
  views.forEach((v, k) => sheet.paste(drawVox(m, v, size, turn), k * (size + gap), 0))
  return sheet.png()
}

// What the vox viewer needs: the voxels a person can see (one with a free side), in base64 of 7 bytes each (x, y, z as
// int16 from the model's corner, then a colour), and the colours. A big model is merged 2x2x2 (then 4x4x4 ...) until
// at most max voxels are left: step says how many voxels one is.
function voxData (m, max) {
  max = max || 200000
  let step = 1
  let cells = new Map()  // key -> palette index
  for (let k = 0; k < m.voxels.length; k += 4) cells.set(key(m.voxels[k] - m.min[0], m.voxels[k + 1] - m.min[1], m.voxels[k + 2] - m.min[2]), m.voxels[k + 3])
  const unkey = (kk) => [Math.floor(kk / 2048 / 2048) - 1024, (Math.floor(kk / 2048) % 2048) - 1024, (kk % 2048) - 1024]
  const surface = (c) => {
    const out = []
    for (const [kk, idx] of c) {
      const [x, y, z] = unkey(kk)
      if (!c.has(key(x + 1, y, z)) || !c.has(key(x - 1, y, z)) || !c.has(key(x, y + 1, z)) || !c.has(key(x, y - 1, z)) || !c.has(key(x, y, z + 1)) || !c.has(key(x, y, z - 1))) out.push(x, y, z, idx)
    }
    return out
  }
  let seen = surface(cells)
  while (seen.length / 4 > max && step < 64) {
    const next = new Map()
    for (const [kk, idx] of cells) {
      const [x, y, z] = unkey(kk)
      const nk = key(Math.floor(x / 2), Math.floor(y / 2), Math.floor(z / 2))
      if (!next.has(nk)) next.set(nk, idx)
    }
    cells = next
    step *= 2
    seen = surface(cells)
  }
  const used = new Map()
  const bytes = Buffer.alloc(seen.length / 4 * 7)
  for (let k = 0, o = 0; k < seen.length; k += 4, o += 7) {
    const idx = seen[k + 3]
    if (!used.has(idx)) used.set(idx, used.size)
    bytes.writeInt16LE(seen[k], o); bytes.writeInt16LE(seen[k + 1], o + 2); bytes.writeInt16LE(seen[k + 2], o + 4); bytes[o + 6] = used.get(idx)
  }
  const colours = [...used.keys()].map((idx) => '#' + (m.palette[idx - 1] || 0).toString(16).padStart(6, '0'))
  return { size: m.size.map((n) => Math.ceil(n / step)), min: m.min, step, count: m.voxels.length / 4, shown: seen.length / 4, colours, voxels: bytes.toString('base64'), objects: m.objects }
}

module.exports = { parseVox, listVox, readVox, drawVox, voxSheet, voxData, defaultPalette, rotation }
