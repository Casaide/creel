// ------------------------------------------------------------------ 3D cameras and wireframe meshes (#264)
// What any engine's 3D view starts with: a camera (where, which way, how wide) and meshes drawn through it. Here the
// meshes are lines: vertices, the edges between them, and optionally the faces each edge borders, so an edge whose
// faces both turn away is hidden (the 1984 space-trader look, and any debug or vector view). The projection is done
// here, in floats, and the lines are drawn in 2D: it's the view's, never the sim's, and works the same headless, so
// tests can check what the camera sees. Angles are in degrees, as Lobster's sin and cos take them. +y is up, a camera
// with no turn looks down +z, and screen y grows downwards.
import vec

class Cam3:
    pos:float3
    right:float3  // the camera's own axes, unit vectors
    up:float3
    fwd:float3
    fov:float     // the vertical field of view, degrees
    near:float    // nothing nearer than this along fwd is drawn

def v3dot(a:float3, b:float3) -> float: return a.x * b.x + a.y * b.y + a.z * b.z

def v3cross(a:float3, b:float3) -> float3:
    return float3 { a.y * b.z - a.z * b.y, a.z * b.x - a.x * b.z, a.x * b.y - a.y * b.x }

// A camera at pos, turned by yaw (about up, from +z towards +x), then pitch (nose up), then roll (about its own fwd).
def cam3_look(pos:float3, yaw:float, pitch:float, roll:float, fov:float) -> Cam3:
    let fwd = float3 { sin(yaw) * cos(pitch), sin(pitch), cos(yaw) * cos(pitch) }
    let right0 = float3 { cos(yaw), 0.0, -sin(yaw) }
    let up0 = v3cross(fwd, right0)
    let right = right0 * cos(roll) + up0 * sin(roll)
    let up = up0 * cos(roll) - right0 * sin(roll)
    return Cam3 { pos, right, up, fwd, fov, 0.1 }

// A camera from its own axes (a ship's orientation, a basis a script keeps): right, up and fwd as they are.
def cam3_basis(pos:float3, right:float3, up:float3, fwd:float3, fov:float) -> Cam3: return Cam3 { pos, right, up, fwd, fov, 0.1 }

// A world point in the camera's terms: x right, y up, z ahead.
def cam3_view(c:Cam3, p:float3) -> float3:
    let d = p - c.pos
    return float3 { v3dot(d, c.right), v3dot(d, c.up), v3dot(d, c.fwd) }

// A point in the camera's terms (z > 0) on a screen of `size` pixels.
def cam3_screen(c:Cam3, v:float3, size:float2) -> float2:
    let f = size.y * 0.5 / tan(c.fov * 0.5)
    return float2 { size.x * 0.5 + v.x * f / v.z, size.y * 0.5 - v.y * f / v.z }

// A world point on the screen, and whether it's in front of the camera.
def cam3_project(c:Cam3, p:float3, size:float2) -> float2, bool:
    let v = cam3_view(c, p)
    if v.z < c.near: return float2_0, false
    return cam3_screen(c, v, size), true

// A world segment on the screen, cut where it passes behind the near plane; false if none of it is in front.
def cam3_segment(c:Cam3, a:float3, b:float3, size:float2) -> float2, float2, bool:
    var va = cam3_view(c, a)
    var vb = cam3_view(c, b)
    if va.z < c.near and vb.z < c.near: return float2_0, float2_0, false
    if va.z < c.near:
        va = va + (vb - va) * ((c.near - va.z) / (vb.z - va.z))
    elif vb.z < c.near:
        vb = vb + (va - vb) * ((c.near - vb.z) / (va.z - vb.z))
    return cam3_screen(c, va, size), cam3_screen(c, vb, size), true

// A mesh of lines. faces are optional: with them, each edge names the one or two faces it borders (-1 for none), and
// an edge is drawn only when one of its faces turns towards the camera. A face is its outward normal and any point on
// it, in the mesh's own terms.
class WireMesh:
    verts:[float3]
    edges:[int2]
    edge_faces:[int2] = []  // per edge, its faces (or empty: every edge drawn)
    face_normals:[float3] = []
    face_points:[float3] = []

// A placed mesh: where, and its axes (x, y, z as world vectors: a rotation, scaled if they're not unit).
class WireBody:
    mesh:WireMesh
    pos:float3
    ax:float3
    ay:float3
    az:float3

def wire_place(mesh:WireMesh, pos:float3) -> WireBody:
    return WireBody { mesh, pos, float3 { 1.0, 0.0, 0.0 }, float3 { 0.0, 1.0, 0.0 }, float3 { 0.0, 0.0, 1.0 } }

def wire_world(w:WireBody, v:float3) -> float3: return w.pos + w.ax * v.x + w.ay * v.y + w.az * v.z

// The screen segments the camera sees of a placed mesh: two points an edge.
def wire_segments(c:Cam3, w:WireBody, size:float2) -> [float2]:
    let m = w.mesh
    let out = []::float2
    let world = map(m.verts) v: wire_world(w, v)
    let facing = map(m.face_normals) n, k:
        let wn = w.ax * n.x + w.ay * n.y + w.az * n.z
        v3dot(wn, c.pos - wire_world(w, m.face_points[k])) > 0.0
    for(m.edges) e, k:
        var shown = true
        if m.edge_faces.length:
            let f = m.edge_faces[k]
            shown = (f.x < 0 and f.y < 0) or (f.x >= 0 and facing[f.x]) or (f.y >= 0 and facing[f.y])
        if shown:
            let a, b, ok = cam3_segment(c, world[e.x], world[e.y], size)
            if ok:
                out.push(a)
                out.push(b)
    return out

// Draws segments (wire_segments') as lines in the current colour, in 2D.
def wire_draw(segs:[float2], thickness:float):
    var k = 0
    while k + 1 < segs.length:
        gl.line(segs[k], segs[k + 1], thickness)
        k += 2

// A box of half-sizes hx, hy, hz about its centre, with its six faces (so its back edges hide).
def wire_box(hx:float, hy:float, hz:float) -> WireMesh:
    let verts = []::float3
    for(8) k: verts.push(float3 { if k & 1: hx else: -hx, if k & 2: hy else: -hy, if k & 4: hz else: -hz })
    // faces: -x, +x, -y, +y, -z, +z
    let normals = [ float3 { -1.0, 0.0, 0.0 }, float3 { 1.0, 0.0, 0.0 }, float3 { 0.0, -1.0, 0.0 }, float3 { 0.0, 1.0, 0.0 },
                    float3 { 0.0, 0.0, -1.0 }, float3 { 0.0, 0.0, 1.0 } ]
    let points = map(normals) n: float3 { n.x * hx, n.y * hy, n.z * hz }
    let edges = []::int2
    let faces = []::int2
    for(8) a:
        for(3) axis:
            let bit = 1 << axis
            if not (a & bit):
                let b = a | bit
                edges.push(int2 { a, b })
                // the two faces it borders: the other two axes' sides that hold it
                let others = filter([ 0, 1, 2 ]) o: o != axis
                let f0 = others[0] * 2 + (if a & (1 << others[0]): 1 else: 0)
                let f1 = others[1] * 2 + (if a & (1 << others[1]): 1 else: 0)
                faces.push(int2 { f0, f1 })
    return WireMesh { verts: verts, edges: edges, edge_faces: faces, face_normals: normals, face_points: points }
