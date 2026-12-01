// A top-down picture of a recorded frame, in plain Node (zlib only): the map's terrain, buildings as boxes, units and
// bodies as dots in their owner's colour. creel_clip lays a few of them out as a contact sheet PNG; the viewer
// (viewer.html) draws the same colours. (#264)
'use strict'
const zlib = require('zlib')

const PLAYER_COLOURS = [[66, 133, 244], [234, 67, 53], [251, 188, 5], [52, 168, 83], [171, 71, 188], [0, 172, 193], [255, 112, 67], [158, 157, 36]]
const NEUTRAL = [200, 200, 200]

// A terrain's colour from its name (water blue, forest dark green, ...), else a grey from its index.
function terrainColour (name, k) {
  const n = String(name || '').toLowerCase()
  if (/water|sea|ocean|lake|river/.test(n)) return [52, 92, 140]
  if (/shallow|ford|marsh|swamp/.test(n)) return [70, 120, 130]
  if (/forest|tree|wood|jungle/.test(n)) return [40, 84, 48]
  if (/grass|meadow|field|plain/.test(n)) return [86, 124, 66]
  if (/sand|desert|beach|dune/.test(n)) return [190, 170, 120]
  if (/rock|stone|mountain|cliff|hill/.test(n)) return [120, 116, 110]
  if (/snow|ice/.test(n)) return [220, 226, 232]
  if (/road|dirt|mud/.test(n)) return [130, 104, 76]
  if (/space|void|vacuum/.test(n)) return [8, 10, 18]
  const g = 70 + ((k * 37) % 60)
  return [g, g + 8, g]
}

function playerColour (p) { return p >= 0 ? PLAYER_COLOURS[p % PLAYER_COLOURS.length] : NEUTRAL }

// "[tick,[units],[buildings],[bodies]]" (src/mcp/serve.lobster's) as objects.
function parseFrame (text) {
  const [tick, u, b, d] = typeof text === 'string' ? JSON.parse(text) : text
  const units = []
  for (let i = 0; i + 4 < u.length; i += 5) units.push({ id: u[i], owner: u[i + 1], x: u[i + 2], y: u[i + 3], r: u[i + 4] })
  const buildings = []
  for (let i = 0; i + 5 < b.length; i += 6) buildings.push({ id: b[i], owner: b[i + 1], x0: b[i + 2], y0: b[i + 3], x1: b[i + 4], y1: b[i + 5] })
  const bodies = []
  for (let i = 0; i + 4 < d.length; i += 5) bodies.push({ id: d[i], owner: d[i + 1], x: d[i + 2], y: d[i + 3], r: d[i + 4] })
  return { tick, units, buildings, bodies }
}

class Image {
  constructor (w, h, bg) {
    this.w = w
    this.h = h
    this.px = Buffer.alloc(w * h * 3)
    for (let i = 0; i < w * h; i++) this.px.set(bg || [0, 0, 0], i * 3)
  }

  rect (x0, y0, x1, y1, c) {
    x0 = Math.max(0, Math.floor(x0)); y0 = Math.max(0, Math.floor(y0))
    x1 = Math.min(this.w - 1, Math.ceil(x1)); y1 = Math.min(this.h - 1, Math.ceil(y1))
    for (let y = y0; y <= y1; y++) for (let x = x0; x <= x1; x++) this.px.set(c, (y * this.w + x) * 3)
  }

  outline (x0, y0, x1, y1, c) {
    this.rect(x0, y0, x1, y0, c); this.rect(x0, y1, x1, y1, c); this.rect(x0, y0, x0, y1, c); this.rect(x1, y0, x1, y1, c)
  }

  disc (cx, cy, r, c) {
    r = Math.max(1, r)
    for (let y = Math.floor(cy - r); y <= Math.ceil(cy + r); y++) {
      for (let x = Math.floor(cx - r); x <= Math.ceil(cx + r); x++) {
        if (x >= 0 && y >= 0 && x < this.w && y < this.h && (x - cx) ** 2 + (y - cy) ** 2 <= r * r) this.px.set(c, (y * this.w + x) * 3)
      }
    }
  }

  // Another image's pixels at ox, oy.
  paste (img, ox, oy) {
    for (let y = 0; y < img.h; y++) {
      const ty = oy + y
      if (ty < 0 || ty >= this.h) continue
      img.px.copy(this.px, (ty * this.w + ox) * 3, y * img.w * 3, (y * img.w + Math.min(img.w, this.w - ox)) * 3)
    }
  }

  png () {
    const raw = Buffer.alloc((this.w * 3 + 1) * this.h)
    for (let y = 0; y < this.h; y++) {
      raw[y * (this.w * 3 + 1)] = 0
      this.px.copy(raw, y * (this.w * 3 + 1) + 1, y * this.w * 3, (y + 1) * this.w * 3)
    }
    const chunk = (type, data) => {
      const len = Buffer.alloc(4); len.writeUInt32BE(data.length)
      const td = Buffer.concat([Buffer.from(type), data])
      const crc = Buffer.alloc(4); crc.writeUInt32BE(crc32(td) >>> 0)
      return Buffer.concat([len, td, crc])
    }
    const ihdr = Buffer.alloc(13)
    ihdr.writeUInt32BE(this.w, 0); ihdr.writeUInt32BE(this.h, 4)
    ihdr[8] = 8; ihdr[9] = 2; ihdr[10] = 0; ihdr[11] = 0; ihdr[12] = 0
    return Buffer.concat([Buffer.from([137, 80, 78, 71, 13, 10, 26, 10]), chunk('IHDR', ihdr), chunk('IDAT', zlib.deflateSync(raw)), chunk('IEND', Buffer.alloc(0))])
  }
}

let crcTable = null
function crc32 (buf) {
  if (!crcTable) {
    crcTable = new Int32Array(256)
    for (let n = 0; n < 256; n++) {
      let c = n
      for (let k = 0; k < 8; k++) c = c & 1 ? 0xedb88320 ^ (c >>> 1) : c >>> 1
      crcTable[n] = c
    }
  }
  let c = -1
  for (let i = 0; i < buf.length; i++) c = crcTable[(c ^ buf[i]) & 255] ^ (c >>> 8)
  return c ^ -1
}

// One frame on a size x size picture of the whole map (or the box view: [x0, y0, x1, y1] in sim units).
function drawFrame (map, frame, size, view) {
  const ww = map.w * map.tile
  const wh = map.h * map.tile
  const [vx0, vy0, vx1, vy1] = view || [0, 0, ww, wh]
  const s = size / Math.max(vx1 - vx0, vy1 - vy0, 1)
  const img = new Image(size, size, [0, 0, 0])
  const sx = (x) => (x - vx0) * s
  const sy = (y) => (y - vy0) * s
  const colours = (map.terrains || []).map((n, k) => terrainColour(n, k))
  for (let cy = 0; cy < map.h; cy++) {
    for (let cx = 0; cx < map.w; cx++) {
      const t = map.terrain[cy * map.w + cx]
      img.rect(sx(cx * map.tile), sy(cy * map.tile), sx((cx + 1) * map.tile) - 1, sy((cy + 1) * map.tile) - 1, colours[t] || terrainColour('', t))
    }
  }
  for (const b of frame.buildings) {
    const c = playerColour(b.owner)
    img.rect(sx(b.x0), sy(b.y0), sx(b.x1), sy(b.y1), c.map((v) => v * 0.55))
    img.outline(sx(b.x0), sy(b.y0), sx(b.x1), sy(b.y1), c)
  }
  for (const u of frame.units) img.disc(sx(u.x), sy(u.y), Math.max(2.5, u.r * s), playerColour(u.owner))
  for (const d of frame.bodies) img.disc(sx(d.x), sy(d.y), Math.max(1, d.r * s), [255, 255, 255])
  return img
}

// Frames side by side, cols across, each size square, a thin gap between.
function contactSheet (map, frames, size, cols) {
  const rows = Math.ceil(frames.length / cols)
  const gap = 4
  const sheet = new Image(cols * size + (cols - 1) * gap, rows * size + (rows - 1) * gap, [24, 24, 24])
  frames.forEach((f, k) => sheet.paste(drawFrame(map, f, size), (k % cols) * (size + gap), Math.floor(k / cols) * (size + gap)))
  return sheet.png()
}

module.exports = { parseFrame, drawFrame, contactSheet, terrainColour, playerColour, Image, crc32 }
