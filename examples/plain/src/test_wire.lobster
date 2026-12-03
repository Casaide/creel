// 3D cameras and wireframe meshes (#264), headless: what a camera sees, hidden edges, the near plane. ../../../check.sh
// runs it.
//   lobster test_wire.lobster
import from "../../../src"
import std
import vec
import view.wire
import view.hdr_scene

var fails = 0
var passes = 0

def check(ok:bool, what:string):
    if ok: passes++
    else:
        fails++
        print "FAIL: {what}"

def near(a:float, b:float) -> bool: return abs(a - b) < 0.01

let size = float2 { 800.0, 600.0 }
let cam = cam3_look(float3_0, 0.0, 0.0, 0.0, 60.0)
let c, ok = cam3_project(cam, float3 { 0.0, 0.0, 10.0 }, size)
check(ok and near(c.x, 400.0) and near(c.y, 300.0), "straight ahead is the middle: {c}")
let r, _ = cam3_project(cam, float3 { 1.0, 1.0, 10.0 }, size)
check(r.x > 400.0 and r.y < 300.0, "right is right, up is up: {r}")
let _b, behind = cam3_project(cam, float3 { 0.0, 0.0, -10.0 }, size)
check(not behind, "behind isn\'t seen")
let side = cam3_look(float3_0, 90.0, 0.0, 0.0, 60.0)
let s, sok = cam3_project(side, float3 { 10.0, 0.0, 0.0 }, size)
check(sok and near(s.x, 400.0) and near(s.y, 300.0), "a quarter yaw looks down +x: {s}")
let rolled = cam3_look(float3_0, 0.0, 0.0, 90.0, 60.0)
let u, _u = cam3_project(rolled, float3 { 0.0, 1.0, 10.0 }, size)
check(u.x > 400.0 and near(u.y, 300.0), "rolled a quarter, up is to the side: {u}")
let p1, p2, cut = cam3_segment(cam, float3 { 0.0, 0.0, -5.0 }, float3 { 0.0, 1.0, 5.0 }, size)
check(cut and p2.y < 300.0 and p1.y < p2.y and near(p1.x, 400.0), "a line through the near plane is cut there (and its near end flies off the top): {p1} {p2}")

let box = wire_box(1.0, 1.0, 1.0)
check(box.verts.length == 8 and box.edges.length == 12, "a box: 8 corners, 12 edges")
let ahead = wire_place(box, float3 { 0.0, 0.0, 10.0 })
check(wire_segments(cam, ahead, size).length == 8, "face on, only the near face\'s 4 edges show: {wire_segments(cam, ahead, size).length / 2}")
let corner = wire_place(box, float3 { 5.0, 5.0, 10.0 })
check(wire_segments(cam, corner, size).length == 18, "from a corner, three faces\' 9 edges: {wire_segments(cam, corner, size).length / 2}")
let all = WireMesh { box.verts, box.edges }
check(wire_segments(cam, wire_place(all, float3 { 0.0, 0.0, 10.0 }), size).length == 24, "with no faces, every edge")
check(wire_segments(cam, wire_place(box, float3 { 0.0, 0.0, -10.0 }), size).length == 0, "a box behind: nothing")
let turned = WireBody { box, float3 { 0.0, 0.0, 10.0 }, float3 { 0.0, 0.0, 1.0 }, float3 { 0.0, 1.0, 0.0 }, float3 { -1.0, 0.0, 0.0 } }
check(wire_segments(cam, turned, size).length == 8, "turned a quarter, still a face on")

// the HDR pass's matrices (#299): the GPU sees what cam3_project sees
let vp = cam_view_proj(cam, size.x / size.y, 0.05, 600.0)
def ndc_px(p:float3) -> float2, float:
    let k = mat_apply(vp, p)
    return float2 { (k.x / k.w * 0.5 + 0.5) * size.x, (0.5 - k.y / k.w * 0.5) * size.y }, k.z / k.w
let g1, z1 = ndc_px(float3 { 1.0, 1.0, 10.0 })
check(near(g1.x, r.x) and near(g1.y, r.y), "the view-projection lands where cam3_project does: {g1} {r}")
let gn, zn = ndc_px(float3 { 0.0, 0.0, 0.05 })
let gf, zf = ndc_px(float3 { 0.0, 0.0, 600.0 })
check(near(zn, -1.0) and near(zf, 1.0) and z1 > zn and z1 < zf, "depth runs -1 at near to 1 at far: {zn} {z1} {zf}")
let mm = model_matrix(float3 { 0.0, 0.0, 10.0 }, float3 { 0.0, 0.0, 1.0 }, float3 { 0.0, 1.0, 0.0 }, float3 { -1.0, 0.0, 0.0 })
let w = mat_apply(mm, float3 { 1.0, 2.0, 3.0 })
check(near(w.x, wire_world(turned, float3 { 1.0, 2.0, 3.0 }).x) and near(w.z, wire_world(turned, float3 { 1.0, 2.0, 3.0 }).z) and near(w.w, 1.0), "the model matrix places as wire_world does: {w}")

print "test_wire: {passes} passed, {fails} failed"
