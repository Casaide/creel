// Models boards from Lobster (#280): a board written by view/model_board.lobster, read back. mcp/test/test.js runs it
// with a file name and checks the file with creel_models' own checker.
//   lobster test_model_board.lobster [-- out.models.json]
import from "../../../src"
import std
import vec
import view.model_board

var fails = 0
var passes = 0

def check(ok:bool, what:string):
    if ok: passes++
    else:
        fails++
        print "FAIL: {what}"

let b = board_new("Blocks", "A cube and a tent, to pick from.")
board_material(b, "trim", "warn", "text", 0.8, 1.0, 0.01)
let g = board_group(b, "blocks", "Blocks", "", true, "")
var verts = []::float3
for(8) k: verts.push(float3 { if k & 1: 1.0 else: -1.0, if k & 2: 1.0 else: -1.0, if k & 4: 1.0 else: -1.0 })
let faces = [ [ 0, 2, 3, 1 ], [ 4, 5, 7, 6 ], [ 0, 1, 5, 4 ], [ 2, 6, 7, 3 ], [ 0, 4, 6, 2 ], [ 1, 3, 7, 5 ] ]
let cube = board_mesh(verts, faces, [ "base", "trim", "base", "base", "base", "base" ], [])
board_pin(cube, "FRONT", float3 { 0.0, 0.0, 1.0 }, float3 { 0.0, 0.0, 1.0 })
board_item(g, "cube", "Cube", cube, "")
let tent = board_mesh([ float3 { -1.0, -1.0, -1.0 }, float3 { 1.0, -1.0, -1.0 }, float3 { 0.0, 1.0, -1.0 }, float3 { -1.0, -1.0, 1.0 },
                        float3 { 1.0, -1.0, 1.0 }, float3 { 0.0, 1.0, 1.0 } ],
                      [ [ 0, 2, 1 ], [ 3, 4, 5 ], [ 0, 1, 4, 3 ], [ 1, 2, 5, 4 ], [ 2, 0, 3, 5 ] ], [], [])
board_item(g, "tent", "Tent", tent, "new")

let back = parse_json(board_json(b))
check(rstr(back, "creel") == "models/1" and rstr(back, "title") == "Blocks", "the board says what it is")
let items = glist(glist(back, "groups")[0], "items")
check(items.length == 2 and rstr(items[1], "badge") == "new", "its group has both items")
let m = at(items[0], "mesh")
check(glist(m, "verts").length == 8 and glist(m, "faces").length == 6 and gstrs(m, "materials")[1] == "trim", "a mesh keeps its vertices, faces and materials")
check(rstr(glist(m, "pins")[0], "name") == "FRONT", "and its pins")
check(not has(at(items[1], "mesh"), "materials"), "a mesh with no materials leaves them out (base on each)")
check(has(at(at(back, "materials"), "trim"), "bias"), "materials go on the board")
var out = ""
for(command_line_arguments()) a: if ends_with(a, ".models.json"): out = a
if out.length: check(board_write(b, out), "it writes to {out}")
print "test_model_board: {passes} passed, {fails} failed"
