// A models board's meshes, seen through a camera (#280): what the models page draws on a canvas and creel_models draws
// as a PNG for the agent, so the two agree. Plain JS with no packages; the page takes it in where it says creel:mesh3,
// Node requires it. Axes as Creel's 3D view has them (src/view/wire.lobster): x right, y up, z forward (a model's front).
// Angles are degrees. Faces are painted farthest first, each filled and then edged, as a 1984-style solid view does.
'use strict'
const Mesh3 = (() => {
  const sub = (a, b) => [a[0] - b[0], a[1] - b[1], a[2] - b[2]]
  const dot = (a, b) => a[0] * b[0] + a[1] * b[1] + a[2] * b[2]
  const cross = (a, b) => [a[1] * b[2] - a[2] * b[1], a[2] * b[0] - a[0] * b[2], a[0] * b[1] - a[1] * b[0]]
  const norm = (v) => { const l = Math.hypot(v[0], v[1], v[2]); return l > 0 ? [v[0] / l, v[1] / l, v[2] / l] : [0, 1, 0] }
  const RAD = Math.PI / 180

  // A face's normal from its loop (Newell's method: counter-clockwise seen from outside points out).
  function loopNormal (pts) {
    const n = [0, 0, 0]
    for (let k = 0; k < pts.length; k++) {
      const a = pts[k]; const b = pts[(k + 1) % pts.length]
      n[0] += (a[1] - b[1]) * (a[2] + b[2]); n[1] += (a[2] - b[2]) * (a[0] + b[0]); n[2] += (a[0] - b[0]) * (a[1] + b[1])
    }
    return norm(n)
  }

  // How far a mesh reaches from its origin (the camera turns about the origin, so this is what has to fit).
  function reach (mesh) {
    let r = 0
    for (const v of mesh.verts) r = Math.max(r, Math.hypot(v[0], v[1], v[2]))
    return r || 1
  }

  // A camera on a ball round the origin: yaw about y (0 looks at the front, from +z), pitch up, far enough that a ball
  // of radius r fills the view's height at fov degrees.
  function camera (yaw, pitch, r, fov) {
    fov = fov || 30
    const dist = r / Math.tan(fov * RAD / 2)  // (a hair closer than the whole ball needs: its far corners may graze the edge)
    const cy = Math.cos(yaw * RAD); const sy = Math.sin(yaw * RAD); const cp = Math.cos(pitch * RAD); const sp = Math.sin(pitch * RAD)
    const eye = [sy * cp * dist, sp * dist, cy * cp * dist]
    const f = norm(sub([0, 0, 0], eye))
    let rt = cross([0, 1, 0], f)
    if (Math.hypot(rt[0], rt[1], rt[2]) < 1e-6) rt = [-Math.cos(yaw * RAD), 0, Math.sin(yaw * RAD)]  // (straight up or down)
    rt = norm(rt)  // (screen right; the axes are left-handed, as Creel's: looking along +z, +x is to the right)
    const up = cross(f, rt)
    return { eye, right: rt, up, fwd: f, fov }
  }

  // A world point on a w x h screen: [x, y, depth].
  function projector (cam, w, h) {
    const fl = h * 0.5 / Math.tan(cam.fov * RAD / 2)
    return (p) => {
      const d = sub(p, cam.eye)
      const z = Math.max(1e-3, dot(d, cam.fwd))
      return [w / 2 + dot(d, cam.right) * fl / z, h / 2 - dot(d, cam.up) * fl / z, z]
    }
  }

  // A colour as [r, g, b] 0-255 from "#rgb" or "#rrggbb".
  function rgb (hex) {
    const s = String(hex || '#888').replace('#', '')
    const f = s.length === 3 ? s.split('').map((c) => c + c).join('') : s
    return [0, 2, 4].map((o) => parseInt(f.slice(o, o + 2), 16) || 0)
  }
  const css = (c) => 'rgb(' + c.map((v) => Math.max(0, Math.min(255, Math.round(v)))).join(',') + ')'

  // What the camera sees of an item: its faces in paint order, each { pts: [[x, y], ...], fill, edge, width }, and its
  // pins that face the camera, { name, x, y }. mats: name -> resolved material ({ fill: [r,g,b], edge: [r,g,b] | null,
  // shade: [lo, hi], bias, width, cull }). light: a unit vector toward the light, in the model's terms.
  function paint (mesh, mats, cam, w, h, light) {
    const proj = projector(cam, w, h)
    const pv = mesh.verts.map(proj)
    const shown = []
    mesh.faces.forEach((f, k) => {
      const m = mats[mesh.materials[k]] || mats.base
      const n = mesh.normals[k]
      const facing = dot(n, sub(cam.eye, mesh.verts[f[0]])) > 0
      if (!facing && m.cull) return
      let d = 0
      for (const i of f) d += pv[i][2]
      d = d / f.length - (m.bias || 0)
      const lit = Math.max(0, dot(facing ? n : n.map((x) => -x), light))
      const k2 = m.shade[0] + (m.shade[1] - m.shade[0]) * lit
      shown.push({ pts: f.map((i) => [pv[i][0], pv[i][1]]), d, fill: m.fill ? m.fill.map((c) => c * k2) : null, edge: m.edge, width: m.width })
    })
    shown.sort((a, b) => b.d - a.d)
    const pins = []
    for (const p of mesh.pins || []) {
      if (p.out && dot(p.out, sub(cam.eye, p.at)) <= 0) continue
      const s = proj(p.at)
      pins.push({ name: p.name, x: s[0], y: s[1] })
    }
    return { faces: shown, pins }
  }

  // The painted faces on a 2D canvas context.
  function drawCanvas (g, faces, scale) {
    g.lineJoin = 'round'
    for (const f of faces) {
      g.beginPath()
      f.pts.forEach((p, i) => (i ? g.lineTo(p[0], p[1]) : g.moveTo(p[0], p[1])))
      g.closePath()
      if (f.fill) { g.fillStyle = css(f.fill); g.fill() }
      if (f.edge) { g.strokeStyle = css(f.edge); g.lineWidth = f.width * (scale || 1); g.stroke() }
    }
  }

  // A checked board (models.js checks it) ready to draw: shared meshes resolved, normals filled in, each item's
  // materials merged (the board's, its group's, its own) with colours through colour(v): "#rrggbb" or a theme token's
  // name to [r, g, b].
  const VIEWS = [
    { id: 'three-quarter', name: 'Three quarter', yaw: 50, pitch: 28 },
    { id: 'front', name: 'Front', yaw: 0, pitch: 6 },
    { id: 'back', name: 'Back', yaw: 180, pitch: 6 },
    { id: 'side', name: 'Side', yaw: 90, pitch: 0 },
    { id: 'top', name: 'Top', yaw: 0, pitch: 89.9 },
    { id: 'below', name: 'Below', yaw: 50, pitch: -32 }
  ]
  const MATERIAL = { fill: 'line', edge: 'accent', shade: [0.75, 1.15], bias: 0, width: 1.25, cull: true }  // (a drawing's look in light, a vector display's in dark)
  function prepare (b, colour) {
    const mesh = (m) => ({
      verts: m.verts,
      faces: m.faces,
      materials: m.materials || m.faces.map(() => 'base'),
      normals: m.normals ? m.normals.map(norm) : m.faces.map((f) => loopNormal(f.map((i) => m.verts[i]))),
      pins: (m.pins || []).map((p) => ({ name: p.name, at: p.at, out: p.out ? norm(p.out) : null }))
    })
    const shared = {}
    for (const id of Object.keys(b.meshes || {})) shared[id] = mesh(b.meshes[id])
    const groups = b.groups.map((g) => {
      const items = g.items.map((it) => {
        const raw = Object.assign({ base: MATERIAL }, b.materials || {}, g.materials || {}, it.materials || {})
        const mats = {}
        for (const n of Object.keys(raw)) {
          const full = Object.assign({}, MATERIAL, raw[n])
          mats[n] = { fill: full.fill == null ? null : colour(full.fill), edge: full.edge == null ? null : colour(full.edge), shade: full.shade, bias: full.bias, width: full.width, cull: full.cull }
        }
        const ms = typeof it.mesh === 'string' ? shared[it.mesh] : mesh(it.mesh)
        return { id: it.id, name: it.name, text: it.text || '', badge: it.badge || '', mesh: ms, mats, reach: reach(ms) }
      })
      return { id: g.id, title: g.title, text: g.text || '', tone: g.tone || 'accent', pick: !!g.pick, items, reach: Math.max.apply(null, items.map((i) => i.reach)) }
    })
    return { title: b.title, text: b.text || '', views: b.views || VIEWS, scale: b.scale || 'group', light: norm(b.light || [0.4, 0.8, 0.45]), groups, picks: b.picks || {} }
  }

  return { loopNormal, reach, camera, projector, paint, drawCanvas, prepare, rgb, css, dot, norm, VIEWS }
})()
if (typeof module !== 'undefined') module.exports = Mesh3
