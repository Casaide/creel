// ------------------------------------------------------------------ models boards from a game's code (#280)
// A models board is strict JSON ("creel": "models/1") that the MCP's models page shows and creel_models checks and
// draws: groups of items to compare, each a face mesh with a material per face and labelled pins. This writes one from
// Lobster, so a game exports the meshes it really draws instead of hand-copying them. Axes as Creel's 3D view has them
// (view/wire.lobster): x right, y up, z forward. The spec is in mcp/README.md; nothing here knows what a mesh is of.
import std
import vec
import dictionary
import gen.json

// A board: its title, a line about it, and its groups so far.
def board_new(title:string, text:string) -> JV:
    let b = jobj()
    b.set("creel", jstr("models/1"))
    b.set("title", jstr(title))
    if text.length: b.set("text", jstr(text))
    b.set("groups", jarr([]))
    return b

// A number as the board keeps it (a tenth of a thousandth is plenty for a picture).
def board_num(f:float) -> JV:
    let o = JV { J_FLOAT }
    o.f = float(round(f * 10000.0)) / 10000.0
    return o
def board_vec(v:float3) -> JV: return jarr([ board_num(v.x), board_num(v.y), board_num(v.z) ])

// How faces of one material look: fill and edge are "#rrggbb", a theme colour's name (accent, text, muted, line, warn,
// good, ...), or "" for none; shade is the darkest and brightest the light makes the fill; bias draws the face this
// much nearer than it is (a decal over the face it sits on). Set on the board, a group or an item (the nearest wins).
def board_material(on:JV, name:string, fill:string, edge:string, shade_lo:float, shade_hi:float, bias:float):
    let m = jobj()
    m.set("fill", if fill.length: jstr(fill) else: jnull())
    m.set("edge", if edge.length: jstr(edge) else: jnull())
    m.set("shade", jarr([ board_num(shade_lo), board_num(shade_hi) ]))
    if bias != 0.0: m.set("bias", board_num(bias))
    var ms = get(on, "materials")
    if not ms:
        ms = jobj()
        on.set("materials", ms)
    ms.set(name, m)

// A group of items to compare, on the board; pick: the person picks one of them. tone: "" or accent, warn, good, muted.
def board_group(b:JV, id:string, title:string, text:string, pick:bool, tone:string) -> JV:
    let g = jobj()
    g.set("id", jstr(id))
    g.set("title", jstr(title))
    if text.length: g.set("text", jstr(text))
    if pick: g.set("pick", jbool(true))
    if tone.length: g.set("tone", jstr(tone))
    g.set("items", jarr([]))
    at(b, "groups").a.push(g)
    return g

// A face mesh: vertices, faces (loops of vertex indexes), a material name per face (or [] for "base" on each), and
// each face's outward normal (or [] for the loop's, by the right-hand rule: a loop going +x then +y faces +z).
def board_mesh(verts:[float3], faces:[[int]], materials:[string], normals:[float3]) -> JV:
    let m = jobj()
    m.set("verts", jarr(map(verts) v: board_vec(v)))
    m.set("faces", jarr(map(faces) f: jarr(map(f) i: jint(i))))
    if materials.length: m.set("materials", jstrs(materials))
    if normals.length: m.set("normals", jarr(map(normals) n: board_vec(n)))
    return m

// A labelled point on a mesh; out is the way it faces (its label shows only from that side), or float3_0 for always.
def board_pin(mesh:JV, name:string, p:float3, out:float3):
    let pin = jobj()
    pin.set("name", jstr(name))
    pin.set("at", board_vec(p))
    if out != float3_0: pin.set("out", board_vec(out))
    var pins = get(mesh, "pins")
    if not pins:
        pins = jarr([])
        mesh.set("pins", pins)
    pins.a.push(pin)

// An item in a group: its id, its name, and its mesh. badge: a word shown by its name ("" for none).
def board_item(g:JV, id:string, name:string, mesh:JV, badge:string) -> JV:
    let it = jobj()
    it.set("id", jstr(id))
    it.set("name", jstr(name))
    it.set("mesh", mesh)
    if badge.length: it.set("badge", jstr(badge))
    at(g, "items").a.push(it)
    return it

// The board as text, or written to a file (a path ending .models.json, for creel_models and the models page).
def board_json(b:JV) -> string: return stringify(b)
def board_write(b:JV, path:string) -> bool: return write_file(path, board_json(b))
