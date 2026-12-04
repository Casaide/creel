// ------------------------------------------------------------------ Lua functions by registration (#264)
// Core, addons and games add Lua functions by name, each with its owner and whether it changes the sim (a read-only
// hook may not call one that does). They come after lua/api's own (LA_NAMES), in the order added, and a dotted name
// lands in a table (`visibility.visible`). Core's own are here: maths, random streams, colliders and queries, bodies,
// seats, attachment and ending the match (docs/lua.md).

import core.control

def lua_ext_fn(a:[int]) -> void

class LuaExt:
    name:string
    owner:string
    writes:bool
    run:lua_ext_fn

var lua_exts = []::LuaExt

def lua_ext_add(name:string, owner:string, writes:bool, run:lua_ext_fn):
    assert (find(lua_exts): _.name == name) < 0  // (and not one of lua/api's: lua_declare would shadow it)
    lua_exts.push(LuaExt { name, owner, writes, run })

// ---- core's

var lua_core_added = false
var rng_pack = ""    // the stream last drawn from: its pack and tick, and how many it has drawn this tick
var rng_tick = -1
var rng_drawn = 0

def lx_int(a:[int], j:int, name:string) -> int: return lx_want_int(a, j, name)

// An entity id that's there, or a failure.
def lx_entity(a:[int], j:int, name:string) -> int:
    let id = lx_want_int(a, j, name)
    if lfail: return 0
    if entity_what(id) == E_NONE:
        lua_fail("{name}: no entity {id}")
        return 0
    return id

def lx_body(a:[int], j:int, name:string) -> int:
    let id = lx_want_int(a, j, name)
    if lfail: return -1
    let k = body_index(id)
    if k < 0 or bd_alive[k] == 0:
        lua_fail("{name}: no body {id}")
        return -1
    return k

def lx_player(a:[int], j:int, name:string) -> int:
    let p = lx_want_int(a, j, name)
    if lfail: return -1
    if p < 0 or p >= num_players:
        lua_fail("{name}: no player {p}")
        return -1
    return p

def lx_hit(h:Hit?):
    if h:
        for([ h.id, h.x, h.y, h.nx, h.ny, h.dist ]) v: lx_ret(lv_int(v))
    else: lx_ret(LV_NIL)

def lx_ids(ids:[int]): lx_ret(lua_list(map(ids) v: lv_int(v)))

// The pack whose Lua is running (its stream), or "".
def lua_running_pack() -> string: return l_pack_id

// A draw from the running pack's stream: from the match's seed, the pack and the tick, and the draws before it this
// tick. The same everywhere; no state to save between ticks.
def lua_rng_next() -> int:
    let pk = lua_running_pack()
    if pk != rng_pack or tick != rng_tick:
        rng_pack = pk
        rng_tick = tick
        rng_drawn = 0
    rng_drawn++
    let r = new_rng(mix(mix(mix(sim_seed, hash_text(pk)), tick), rng_drawn))
    next_u32(r)
    return next_u32(r)

def lua_core_api():
    if lua_core_added: return
    lua_core_added = true
    // maths (core/maths)
    lua_ext_add("sin_d", "core", false) a: lx_ret(lv_int(sin_d(lx_int(a, 0, "sin_d"))))
    lua_ext_add("cos_d", "core", false) a: lx_ret(lv_int(cos_d(lx_int(a, 0, "cos_d"))))
    lua_ext_add("angle_of", "core", false) a: lx_ret(lv_int(angle_of(lx_int(a, 0, "angle_of"), lx_int(a, 1, "angle_of"))))
    lua_ext_add("angle_gap", "core", false) a: lx_ret(lv_int(angle_gap(lx_int(a, 0, "angle_gap"), lx_int(a, 1, "angle_gap"))))
    lua_ext_add("isqrt", "core", false) a:
        let n = lx_int(a, 0, "isqrt")
        if n < 0: lua_fail("isqrt: {n} is below 0")
        else: lx_ret(lv_int(isqrt_any(n)))
    lua_ext_add("vlen", "core", false) a: lx_ret(lv_int(vlen(lx_int(a, 0, "vlen"), lx_int(a, 1, "vlen"))))
    lua_ext_add("vdist", "core", false) a:
        lx_ret(lv_int(vdist(lx_int(a, 0, "vdist"), lx_int(a, 1, "vdist"), lx_int(a, 2, "vdist"), lx_int(a, 3, "vdist"))))
    lua_ext_add("vdot", "core", false) a:
        lx_ret(lv_int(vdot(lx_int(a, 0, "vdot"), lx_int(a, 1, "vdot"), lx_int(a, 2, "vdot"), lx_int(a, 3, "vdot"))))
    lua_ext_add("vcross", "core", false) a:
        lx_ret(lv_int(vcross(lx_int(a, 0, "vcross"), lx_int(a, 1, "vcross"), lx_int(a, 2, "vcross"), lx_int(a, 3, "vcross"))))
    lua_ext_add("bearing", "core", false) a:
        lx_ret(lv_int(bearing(lx_int(a, 0, "bearing"), lx_int(a, 1, "bearing"), lx_int(a, 2, "bearing"), lx_int(a, 3, "bearing"))))
    lua_ext_add("from_angle", "core", false) a:
        let x, y = from_angle(lx_int(a, 0, "from_angle"), lx_int(a, 1, "from_angle"))
        lx_ret(lv_int(x))
        lx_ret(lv_int(y))
    lua_ext_add("vrotate", "core", false) a:
        let x, y = vrotate(lx_int(a, 0, "vrotate"), lx_int(a, 1, "vrotate"), lx_int(a, 2, "vrotate"))
        lx_ret(lv_int(x))
        lx_ret(lv_int(y))
    lua_ext_add("closing_rate", "core", false) a:
        let v = map(8) j: lx_int(a, j, "closing_rate")
        if not lfail: lx_ret(lv_int(closing_rate(v[0], v[1], v[2], v[3], v[4], v[5], v[6], v[7])))
    lua_ext_add("closest_approach", "core", false) a:
        let v = map(8) j: lx_int(a, j, "closest_approach")
        if not lfail:
            let t, d = closest_approach(v[0], v[1], v[2], v[3], v[4], v[5], v[6], v[7])
            lx_ret(lv_int(t))
            lx_ret(lv_int(d))
    lua_ext_add("time_to_reach", "core", false) a:
        let v = map(9) j: lx_int(a, j, "time_to_reach")
        if not lfail: lx_ret(lv_int(time_to_reach(v[0], v[1], v[2], v[3], v[4], v[5], v[6], v[7], v[8])))
    // random streams
    lua_ext_add("rng", "core", false) a:
        if a.length == 0: lx_ret(lv_int(lua_rng_next()))
        else:
            let lo = lx_int(a, 0, "rng")
            let hi = lx_int(a, 1, "rng")
            if not lfail:
                if hi < lo: lua_fail("rng: {hi} is below {lo}")
                else: lx_ret(lv_int(lo + lua_rng_next() % (hi - lo + 1)))
    // colliders and queries (core/physics); masks: Q_UNITS 1, Q_BUILDINGS 2, Q_BODIES 4
    lua_ext_add("raycast", "core", false) a:
        let v = map(4) j: lx_int(a, j, "raycast")
        let mask = if a.length > 4: lx_int(a, 4, "raycast") else: Q_ALL
        let skip = if a.length > 5: lx_int(a, 5, "raycast") else: 0
        if not lfail: lx_hit(raycast(v[0], v[1], v[2], v[3], mask, skip))
    lua_ext_add("raycast_all", "core", false) a:
        let v = map(4) j: lx_int(a, j, "raycast_all")
        let mask = if a.length > 4: lx_int(a, 4, "raycast_all") else: Q_ALL
        let skip = if a.length > 5: lx_int(a, 5, "raycast_all") else: 0
        if not lfail: lx_ids(map(raycast_all(v[0], v[1], v[2], v[3], mask, skip)) h: h.id)
    lua_ext_add("shapecast", "core", false) a:
        let v = map(5) j: lx_int(a, j, "shapecast")
        let mask = if a.length > 5: lx_int(a, 5, "shapecast") else: Q_ALL
        let skip = if a.length > 6: lx_int(a, 6, "shapecast") else: 0
        if not lfail: lx_hit(shapecast(v[0], v[1], v[2], v[3], v[4], mask, skip))
    lua_ext_add("overlap_circle", "core", false) a:
        let v = map(3) j: lx_int(a, j, "overlap_circle")
        let mask = if a.length > 3: lx_int(a, 3, "overlap_circle") else: Q_ALL
        if not lfail: lx_ids(overlap_circle(v[0], v[1], v[2], mask))
    lua_ext_add("overlap_box", "core", false) a:
        let v = map(4) j: lx_int(a, j, "overlap_box")
        let mask = if a.length > 4: lx_int(a, 4, "overlap_box") else: Q_ALL
        if not lfail: lx_ids(overlap_box(v[0], v[1], v[2], v[3], mask))
    lua_ext_add("clear_line", "core", false) a:
        let v = map(4) j: lx_int(a, j, "clear_line")
        let mask = if a.length > 4: lx_int(a, 4, "clear_line") else: Q_ALL
        let skip = if a.length > 5: lx_int(a, 5, "clear_line") else: 0
        let target = if a.length > 6: lx_int(a, 6, "clear_line") else: 0
        if not lfail: lx_ret(lv_bool(clear_line(v[0], v[1], v[2], v[3], mask, skip, target)))
    // entities, whatever they are
    lua_ext_add("entity_what", "core", false) a:
        let id = lx_int(a, 0, "entity_what")
        if not lfail: lx_ret(lv_str([ "", "unit", "building", "", "body" ][entity_what(id)]))
    lua_ext_add("entity_pos", "core", false) a:
        let id = lx_entity(a, 0, "entity_pos")
        if not lfail:
            let x, y = entity_xy(id)
            lx_ret(lv_int(x))
            lx_ret(lv_int(y))
    lua_ext_add("entity_owner", "core", false) a:
        let id = lx_entity(a, 0, "entity_owner")
        if not lfail: lx_ret(lv_int(entity_owner(id)))
    lua_ext_add("entity_move", "core", true) a:
        let id = lx_entity(a, 0, "entity_move")
        let x = lx_int(a, 1, "entity_move")
        let y = lx_int(a, 2, "entity_move")
        if not lfail and not entity_move(id, x, y): lua_fail("entity_move: entity {id} stays where it is built")
    // bodies (core/bodies)
    lua_ext_add("body_spawn", "core", true) a:
        let v = map(6) j: lx_int(a, j, "body_spawn")
        let radius = if a.length > 6: lx_int(a, 6, "body_spawn") else: 0
        let life = if a.length > 7: lx_int(a, 7, "body_spawn") else: -1
        let mask = if a.length > 8: lx_int(a, 8, "body_spawn") else: Q_ALL
        let stop = if a.length > 9 and lv_truthy(a[9]): 1 else: 0
        let skip = if a.length > 10: lx_int(a, 10, "body_spawn") else: 0
        if not lfail: lx_ret(lv_int(body_spawn(v[0], v[1], v[2], v[3], v[4], v[5], radius, life, mask, stop, skip)))
    lua_ext_add("body_destroy", "core", true) a:
        let k = lx_body(a, 0, "body_destroy")
        if k >= 0: bd_alive[k] = 0
    lua_ext_add("bodies", "core", false) a: lx_ids(filter(bd_id) id: bd_alive[body_index(id)] != 0)
    lua_ext_add("body_get", "core", false) a:  // owner, kind, x, y, vx, vy, rot, radius, life
        let k = lx_body(a, 0, "body_get")
        if k >= 0:
            for([ bd_owner, bd_kind, bd_x, bd_y, bd_vx, bd_vy, bd_rot, bd_radius, bd_life ]) col: lx_ret(lv_int(col[k]))
    lua_ext_add("set_body_vel", "core", true) a:
        let k = lx_body(a, 0, "set_body_vel")
        let vx = lx_int(a, 1, "set_body_vel")
        let vy = lx_int(a, 2, "set_body_vel")
        if k >= 0 and not lfail:
            bd_vx[k] = vx
            bd_vy[k] = vy
    lua_ext_add("set_body_rot", "core", true) a:
        let k = lx_body(a, 0, "set_body_rot")
        let r = lx_int(a, 1, "set_body_rot")
        if k >= 0 and not lfail: bd_rot[k] = (r % 3600 + 3600) % 3600
    lua_ext_add("set_body_life", "core", true) a:
        let k = lx_body(a, 0, "set_body_life")
        let n = lx_int(a, 1, "set_body_life")
        if k >= 0 and not lfail: bd_life[k] = n
    // seats (core/control)
    lua_ext_add("control_grant", "core", true) a:
        let p = lx_player(a, 0, "control_grant")
        let o = lx_player(a, 1, "control_grant")
        if p >= 0 and o >= 0: control_grant(p, o)
    lua_ext_add("control_revoke", "core", true) a:
        let p = lx_player(a, 0, "control_revoke")
        let o = lx_player(a, 1, "control_revoke")
        if p >= 0 and o >= 0: lx_ret(lv_bool(control_revoke(p, o)))
    lua_ext_add("set_controller", "core", true) a:
        let id = lx_entity(a, 0, "set_controller")
        let p = lx_int(a, 1, "set_controller")
        if not lfail:
            if p >= num_players: lua_fail("set_controller: no player {p}")
            else: set_controller(id, p)
    lua_ext_add("controller", "core", false) a:
        let id = lx_entity(a, 0, "controller")
        if not lfail: lx_ret(lv_int(controller_of(id)))
    lua_ext_add("may_command", "core", false) a:
        let p = lx_player(a, 0, "may_command")
        let id = lx_entity(a, 1, "may_command")
        if p >= 0 and not lfail: lx_ret(lv_bool(may_command(p, id, entity_owner(id))))
    // attachment
    lua_ext_add("attach", "core", true) a:
        let c = lx_entity(a, 0, "attach")
        let p = lx_entity(a, 1, "attach")
        let dx = if a.length > 2: lx_int(a, 2, "attach") else: 0
        let dy = if a.length > 3: lx_int(a, 3, "attach") else: 0
        if not lfail: lx_ret(lv_bool(attach(c, p, dx, dy)))
    lua_ext_add("detach", "core", true) a:
        let c = lx_int(a, 0, "detach")
        if not lfail: lx_ret(lv_bool(detach(c)))
    lua_ext_add("attached_to", "core", false) a:
        let c = lx_int(a, 0, "attached_to")
        if not lfail: lx_ret(lv_int(attached_to(c)))
    // the match
    lua_ext_add("end_match", "core", true) a:
        let team = lx_int(a, 0, "end_match")
        if not lfail: lx_ret(lv_bool(end_match(team)))
    lua_ext_add("winner", "core", false) a: lx_ret(lv_int(winner))
    // input state (#303): what a player holds this tick
    lua_ext_add("input_axis", "core", false) a:
        let p = lx_int(a, 0, "input_axis")
        let n = lx_int(a, 1, "input_axis")
        if not lfail: lx_ret(lv_int(input_axis(p, n)))
    lua_ext_add("input_buttons", "core", false) a:
        let p = lx_int(a, 0, "input_buttons")
        if not lfail: lx_ret(lv_int(input_buttons(p)))
    // the match (the strategy addon has its own of the same names: a game with the kit calls the kit's, which do the same)
    lua_ext_add("tick", "core", false) a: lx_ret(lv_int(tick))
    lua_ext_add("player_count", "core", false) a: lx_ret(lv_int(num_players))
    lua_ext_add("team", "core", false) a:
        let p = lx_int(a, 0, "team")
        if p < 0 or p >= num_players: lua_fail("team: no player {p}")
        else: lx_ret(lv_int(teams[p]))
    // events: a pack's own, EV_PACK + code (0 to 899), and this tick's so far
    lua_ext_add("emit", "core", true) a:
        let code = lx_int(a, 0, "emit")
        let v = map(4) j: lx_int(a, j + 1, "emit")
        if code < 0 or code >= 900: lua_fail("emit: a pack\'s event code is 0 to 899, not {code}")
        elif events_on: events.push(Event { EV_PACK + code, v[0], v[1], v[2], 0, 0, v[3] })
    lua_ext_add("event_count", "core", false) a: lx_ret(lv_int(events.length))
    lua_ext_add("event_get", "core", false) a:
        let i = lx_int(a, 0, "event_get")
        let f = lx_int(a, 1, "event_get")
        if i < 0 or i >= events.length or f < 0 or f > 6: lua_fail("event_get: no event {i} field {f} ({events.length} this tick)")
        else:
            let e = events[i]
            lx_ret(lv_int([ e.kind, e.a, e.b, e.c, e.n, e.x, e.y ][f]))

// A body touched something (core/bodies): each pack's on_contact(body, hit, x, y, normal).
def lua_on_contact(body:int, hit:int, x:int, y:int, normal:int):
    if not lua_fresh(): return
    lua_each("on_contact", map([ body, hit, x, y, normal ]) v: lv_int(v)) r:
        pass()
