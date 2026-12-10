// ------------------------------------------------------------------ per-tick invariants (#186)
// Named, read-only checks over the whole sim state, run after a tick. The engine's hold for every game on Creel; a pack
// adds its own in Lua (a global `invariants()` that returns nil while its rules hold, or a string saying which broke and
// where), on the view's small budget, and can't turn the engine's off. The first that breaks is the run's answer: its
// tick, its name and the unit or building.
//
//   inv_before()           before a tick (what the checks compare against: where everyone was)
//   inv_after() -> string  after it: "" while every invariant holds, else "<name>: <what, which id>"
//
// The testkit runs them every tick when asked (kit's `invariants` arg, inv_on), and so can the MCP (creel_step's
// invariants). They only read: nothing here writes the sim's state. Imported after every sim module and Lua's.

var inv_on = false        // the testkit checks every tick (wstep)
var inv_broken = ""       // the first that broke, with its tick: "" while none has
var inv_ticks = 0         // the ticks checked
var inv_stuck_limit = 0   // "stuck": a walker held up this many ticks is a break (0: not checked; the rules' invariants.stuck_limit, or the MCP's)

// The rules' "invariants": {"stuck_limit": ticks} (a pack's rules file sets it: how long a walker may be held up), 0 if unset.
def rules_stuck_limit() -> int: return gint(gobj(su_rules, "invariants"), "stuck_limit", 0)

// The engine's invariants by name, in the order they're checked.
let INV_NAMES = [ "columns", "ids", "on_map", "carry", "stock", "holds", "jobs", "solid", "stuck", "pack" ]

def inv_before():
    inv_px = copy(u_x)
    inv_py = copy(u_y)
    inv_pid = copy(u_id)
    let hc = inside_col()
    inv_pin = map(u_id.length) i: if unit_inside(i, hc): 1 else: 0

def inv_sorted(xs:[int]) -> int:  // (the slot of the first id out of order, or -1: index_of's binary search needs them rising)
    for(xs.length - 1) k:
        if xs[k] >= xs[k + 1]: return k + 1
    return -1

// Every unit's and building's columns the same length.
def inv_columns() -> string:
    let n = u_id.length
    for(unit_columns()) col, k:
        if col.length != n: return "unit column {k} has {col.length} rows, u_id {n}"
    if u_orders.length != n or u_mount.length != n or u_inside.length != n: return "a unit\'s lists are {u_orders.length}, {u_mount.length}, {u_inside.length} rows, u_id {n}"
    let m = b_id.length
    for(building_columns()) col, k:
        if col.length != m: return "building column {k} has {col.length} rows, b_id {m}"
    for([ b_queue, b_inside ]) col, k:
        if col.length != m: return "building list {k} has {col.length} rows, b_id {m}"
    return ""

// Ids rising (looked up by binary search) and so never twice.
def inv_ids() -> string:
    let i = inv_sorted(u_id)
    if i >= 0: return "unit {u_id[i]} out of order after {u_id[i - 1]}"
    let b = inv_sorted(b_id)
    if b >= 0: return "building {b_id[b]} out of order after {b_id[b - 1]}"
    return ""

def inv_on_map() -> string:
    for(u_id) uid, i:
        if u_x[i] < 0 or u_y[i] < 0 or u_x[i] >= W * TILE or u_y[i] >= H * TILE: return "unit {uid} at {u_x[i]}, {u_y[i]}, off a {W} x {H} map"
    for(b_id) bid, b:
        if b_cx[b] < 0 or b_cy[b] < 0 or b_cx[b] + b_sx[b] > W or b_cy[b] + b_sy[b] > H: return "building {bid} at {b_cx[b]}, {b_cy[b]}, off the map"
    return ""

// What a unit carries: never below nothing, and always of a resource.
// (Units carry only with an addon's "carry" and "carry_kind" columns: the strategy addon's, #272.)
def inv_carry() -> string:
    for(u_id) uid, i:
        let carry, has = column_value("unit", "carry", i)
        if not has: return ""
        let kind, _ = column_value("unit", "carry_kind", i)
        if carry < 0: return "unit {uid} carries {carry}"
        if kind < 0 or kind > resource_names.length: return "unit {uid} carries resource {kind - 1}"
        if carry > 0 and kind == 0: return "unit {uid} carries {carry} of nothing"
    return ""

def inv_stuck() -> string:
    if inv_stuck_limit <= 0: return ""
    for(u_id) uid, i:
        if u_moving[i] != 0 and u_stuck[i] > inv_stuck_limit: return "unit {uid} held up {u_stuck[i]} ticks at {u_x[i]}, {u_y[i]}"
    return ""

// The packs' own: each pack's `invariants()`, asked as the view asks (read-only, its small budget).
def inv_pack() -> string:
    if not lua_fresh(): return ""
    let view0 = hook_view
    hook_view = true
    var why = ""
    for(l_packs) pk: pk.view_error = ""  // (the view's own note of a failure, not the sim's: so this call's shows)
    lua_each("invariants", []) r:
        if why == "" and r.length and (r[0] & 7) == LT_STR: why = lv_text(r[0])
    hook_view = view0
    for(l_packs) pk:
        if why == "" and pk.view_error != "": why = "{pk.id}\'s invariants failed: {pk.view_error}"
    return why

// Core's own check by that name ("" for one it hasn't), or -1 for a name it doesn't know.
def inv_core(name:string) -> string, bool:
    switch name:
        case "columns": return inv_columns(), true
        case "ids": return inv_ids(), true
        case "on_map": return inv_on_map(), true
        case "carry": return inv_carry(), true
        case "stuck": return inv_stuck(), true
        case "pack": return inv_pack(), true
        default: return "", false

// A check by name: core's, then each addon's of that name (an addon adds to core's "columns" and "ids" with its own
// lists, and has its own: the strategy addon's "stock", "holds", "jobs" and "solid").
def inv_check(name:string) -> string:
    let why, known = inv_core(name)
    if why != "": return why
    var found = known or (find(INV_NAMES): _ == name) >= 0
    for(invariants_added) a:
        if a.name == name:
            found = true
            let f = a.run
            let w = f()
            if w != "": return w
    return if found: "" else: "no invariant {name}"

// After a tick: the first broken, "<name>: <what>", or "". (Columns first: the rest index by slot.)
def inv_after() -> string:
    inv_ticks++
    for(INV_NAMES) name:
        let why = inv_check(name)
        if why != "": return name + ": " + why
    return ""
