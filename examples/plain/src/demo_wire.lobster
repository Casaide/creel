// A look at view/wire (#264): a camera drifting past a few wireframe meshes, hidden edges hidden, green on black.
//   lobster demo_wire.lobster [-- shot:<file.png>]   (with shot:, it draws a few frames, saves one and stops)
import from "../../../src"
import std
import vec
import color
import gl
import view.wire

// A wedge: a flat-backed arrowhead, its faces outward (a hull to start a ship from).
def wedge() -> WireMesh:
    let verts = [ float3 { 0.0, 0.0, 3.0 }, float3 { -2.0, 0.0, -1.5 }, float3 { 2.0, 0.0, -1.5 }, float3 { 0.0, 0.8, -1.5 },
                  float3 { 0.0, -0.5, -1.5 } ]
    let edges = [ int2 { 0, 1 }, int2 { 0, 2 }, int2 { 0, 3 }, int2 { 0, 4 }, int2 { 1, 3 }, int2 { 3, 2 }, int2 { 2, 4 },
                  int2 { 4, 1 } ]
    // faces: top left (0 1 3), top right (0 3 2), bottom right (0 2 4), bottom left (0 4 1), back (1 3 2 4)
    let tri = [ [ 0, 1, 3 ], [ 0, 3, 2 ], [ 0, 2, 4 ], [ 0, 4, 1 ], [ 1, 2, 3 ] ]
    let centre = float3 { 0.0, 0.0, -0.5 }
    let normals = map(tri) t:
        let n = v3cross(verts[t[1]] - verts[t[0]], verts[t[2]] - verts[t[0]])
        let out = if v3dot(n, verts[t[0]] - centre) < 0.0: -n else: n  // (outward, whichever way the corners go round)
        out / sqrt(v3dot(out, out))
    let points = map(tri) t: verts[t[0]]
    let faces = [ int2 { 0, 3 }, int2 { 1, 2 }, int2 { 0, 1 }, int2 { 2, 3 }, int2 { 0, 4 }, int2 { 1, 4 }, int2 { 2, 4 },
                  int2 { 3, 4 } ]
    return WireMesh { verts: verts, edges: edges, edge_faces: faces, face_normals: normals, face_points: points }

let shot = find_string(concat_string(command_line_arguments(), " "), "shot:") >= 0
var shot_path = ""
for(command_line_arguments()) a: if find_string(a, "shot:") == 0: shot_path = substring(a, 5, -1)
fatal(gl.window("wire", 960, 540, gl.window_init_no_vsync))
let w = wedge()
let box = wire_box(1.0, 1.0, 1.0)
var t = 0.0
var frames = 0
while gl.frame() and gl.button("escape") != 1:
    t += if shot: 1.0 / 30.0 else: gl.delta_time()
    frames++
    gl.clear(color_black)
    let size = float(gl.window_size())
    let cam = cam3_look(float3 { sin(t * 10.0) * 2.0, 1.5, -12.0 }, sin(t * 7.0) * 6.0, -4.0, sin(t * 13.0) * 8.0, 60.0)
    gl.color(color { 0.3, 1.0, 0.4, 1.0 })
    for(3) k:
        let a = t * 40.0 + k * 120.0
        let body = WireBody { w, float3 { (k - 1) * 6.0, 0.0, 4.0 + k * 3.0 }, float3 { cos(a), 0.0, -sin(a) },
                              float3 { 0.0, 1.0, 0.0 }, float3 { sin(a), 0.0, cos(a) } }
        wire_draw(wire_segments(cam, body, size), 2.0)
    gl.color(color { 1.0, 0.85, 0.3, 1.0 })
    let spin = t * 25.0
    let cube = WireBody { box, float3 { 0.0, 3.5, 14.0 }, float3 { cos(spin), sin(spin) * 0.3, -sin(spin) },
                          float3 { 0.0, 1.0, 0.0 }, float3 { sin(spin), 0.0, cos(spin) } }
    wire_draw(wire_segments(cam, cube, size), 2.0)
    if shot and frames == 20:
        gl.screenshot(shot_path)
        return
