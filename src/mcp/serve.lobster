// ------------------------------------------------------------------ the MCP's sim side (#196)
// One headless sim, driven one request at a time from mcp/creel-mcp.js, which speaks MCP to an agent. A request is a line
// of JSON on stdin ({"id": n, "cmd": "...", ...}); a long one comes as lines starting with "+", the last without. Each
// reply is one line on stdout starting with MCP_PREFIX, so the compiler's and the game's own prints pass by it.
//
// What any game on Creel can be asked is here: step, order, the state and its hash. How a match starts, how one tick
// runs and how a save is made are the game's, through these hooks, which a game defines before importing this:
//   mcp_start(args:JV) -> string   a fresh match from the agent's args; "" or why not
//   mcp_step()                     one tick, the game's way (bots, the sim's step, anything else a tick runs)
//   mcp_save(path:string) -> string, mcp_load(path:string) -> string   "" or why not
// examples/plain/src/mcp_server.lobster is the smallest game side. A program that imports this without calling mcp_serve
// (a game's window) can rebuild the agent's match with mcp_replay, for creel_capture.
//
// Imported after every sim module. Nothing here writes the sim's state except through issue_cmd, as a player's order.

import testkit.invariants
import testkit.pack_tests

let MCP_PREFIX = "@mcp "
let MCP_REPLY_PIECE = 60000
let MCP_MAX_STEP = 72000  // one hour of ticks a request at most

var mcp_started = false
let MCP_EVENTS_KEPT = 20000  // the events kept for creel_events, newest (older ones are dropped and counted)
var mcp_events = []::Event
var mcp_event_ticks = []::int
var mcp_events_dropped = 0

def mcp_ev_name(k:int) -> string: return ev_name(k)

def mcp_ev_kind(v:JV) -> int:  // (a name or a code)
    if v.kind == J_STR:
        return ev_kind(v.s)
    return as_int(v)

// ---- what the viewer plays (#264): a frame every MCP_FRAME_EVERY ticks, every entity as ints, kept on this side so
// stepping a thousand ticks costs one request. A frame is "[tick,[units],[buildings],[bodies]]": a unit is id, owner,
// x, y, radius; a building id, owner, x0, y0, x1, y1; a body id, owner, x, y, radius. Sim units.
let MCP_FRAME_EVERY = 5
let MCP_FRAMES_KEPT = 12000
var mcp_frames = []::string
var mcp_frame_ticks = []::int

def mcp_frame_text() -> string:
    var s = "[{tick},["
    for(u_id) id, i:
        if i: s += ","
        s += "{id},{u_owner[i]},{u_x[i]},{u_y[i]},{u_radius[i]}"
    s += "],["
    for(b_id) id, b:
        let x0, y0, x1, y1 = building_rect(b)
        if b: s += ","
        s += "{id},{b_owner[b]},{x0},{y0},{x1},{y1}"
    s += "],["
    var first = true
    for(bd_id) id, j:
        if bd_alive[j] != 0:
            if not first: s += ","
            first = false
            s += "{id},{bd_owner[j]},{bd_x[j]},{bd_y[j]},{bd_radius[j]}"
    return s + "]]"

def mcp_record():
    while mcp_frame_ticks.length and top(mcp_frame_ticks) >= tick:  // (a load or a rewind went back)
        mcp_frames.pop()
        mcp_frame_ticks.pop()
    mcp_frames.push(mcp_frame_text())
    mcp_frame_ticks.push(tick)
    if mcp_frames.length > MCP_FRAMES_KEPT:
        mcp_frames.remove_range(0, mcp_frames.length - MCP_FRAMES_KEPT)
        mcp_frame_ticks.remove_range(0, mcp_frame_ticks.length - MCP_FRAMES_KEPT)

// The frames from tick `since` on, at most `limit`.
def mcp_frames_of(q:JV) -> JV:
    let since = gint(q, "since", 0)
    let limit = gint(q, "limit", 400)
    let out = []::JV
    for(mcp_frames) f, k:
        if mcp_frame_ticks[k] >= since and out.length < limit: out.push(jstr(f))
    let o = jobj()
    o.set("tick", jint(tick))
    o.set("first", jint(if mcp_frame_ticks.length: mcp_frame_ticks[0] else: -1))
    o.set("frames", jarr(out))
    return o

// The map the frames stand on: its size, tile, players and teams, and each cell's terrain (by index into terrains).
def mcp_map() -> JV:
    let o = jobj()
    o.set("w", jint(W))
    o.set("h", jint(H))
    o.set("tile", jint(TILE))
    o.set("players", jint(num_players))
    o.set("teams", mcp_ints(teams))
    o.set("terrains", jstrs(tr_names))
    o.set("terrain", mcp_ints(terrain))
    return o

// One tick the game's way, its events kept.
def mcp_tick():
    mcp_step()
    if tick % MCP_FRAME_EVERY == 0: mcp_record()
    for(events) e:
        mcp_events.push(e)
        mcp_event_ticks.push(tick - 1)
    if mcp_events.length > MCP_EVENTS_KEPT:
        let n = mcp_events.length - MCP_EVENTS_KEPT
        mcp_events.remove_range(0, n)
        mcp_event_ticks.remove_range(0, n)
        mcp_events_dropped += n

def mcp_ev_matches(q:JV, e:Event) -> bool:
    let kinds = glist(q, "kinds")
    if kinds.length:
        let wanted = exists(kinds) kv: mcp_ev_kind(kv) == e.kind
        if not wanted: return false
    if has(q, "a") and gint(q, "a", 0) != e.a: return false
    if has(q, "b") and gint(q, "b", 0) != e.b: return false
    if has(q, "c") and gint(q, "c", 0) != e.c: return false
    return true

def mcp_event(e:Event, t:int) -> JV:
    let o = jobj()
    o.set("tick", jint(t))
    o.set("kind", jstr(mcp_ev_name(e.kind)))
    o.set("a", jint(e.a))
    o.set("b", jint(e.b))
    o.set("c", jint(e.c))
    o.set("n", jint(e.n))
    o.set("x", jint(e.x))
    o.set("y", jint(e.y))
    return o

// The events kept since the last start, filtered by kinds (names or codes), a, b, c and since (a tick), at most limit.
def mcp_events_of(q:JV) -> JV:
    let out = []::JV
    let since = gint(q, "since", 0)
    let limit = gint(q, "limit", 200)
    var total = 0
    for(mcp_events) e, k:
        if mcp_event_ticks[k] >= since and mcp_ev_matches(q, e):
            total++
            if out.length < limit: out.push(mcp_event(e, mcp_event_ticks[k]))
    let o = jobj()
    o.set("total", jint(total))
    o.set("dropped", jint(mcp_events_dropped))
    o.set("events", jarr(out))
    return o

def mcp_reply(id:int, ok:bool, v:JV):
    let o = jobj()
    o.set("id", jint(id))
    o.set("ok", jbool(ok))
    o.set(if ok: "result" else: "error", v)
    let text = stringify(o)
    // (a print holds 100,000 characters at most: a long reply goes in pieces, each but the last marked "+")
    var k = 0
    while text.length - k > MCP_REPLY_PIECE:
        print MCP_PREFIX + "+" + substring(text, k, MCP_REPLY_PIECE)
        k += MCP_REPLY_PIECE
    print MCP_PREFIX + substring(text, k, text.length - k)
    flush_output()

def mcp_ints(xs:[int]) -> JV: return jarr(map(xs) x: jint(x))

// One request: its lines joined. "" at the end of input.
def mcp_read() -> string:
    var s = ""
    while true:
        let line = get_line("")
        if not line.length: return ""
        if line[0] == '+':
            s += substring(line, 1, line.length - 1)
        else:
            return s + line

def mcp_in_rect(o:JV, x:int, y:int) -> bool:
    let r = glist(o, "rect")  // [x0, y0, x1, y1] in sim units (TILE a tile)
    if r.length != 4: return true
    return x >= as_int(r[0]) and y >= as_int(r[1]) and x <= as_int(r[2]) and y <= as_int(r[3])

def mcp_wanted(o:JV, key:string, v:int) -> bool:
    let xs = glist(o, key)
    if not xs.length: return true
    return exists(xs): as_int(_) == v

def mcp_state() -> JV:
    let o = jobj()
    o.set("tick", jint(tick))
    o.set("hash", jint(state_hash()))
    o.set("started", jbool(mcp_started))
    o.set("winner", jint(winner))  // (the winning team; -1 while the match runs)
    o.set("defeated", mcp_ints(defeated))  // (per player: the tick it was defeated, 0 while it plays)
    o.set("over", jbool(winner >= 0))
    return o

def mcp_unit(i:int) -> JV:
    let o = jobj()
    o.set("id", jint(u_id[i]))
    o.set("kind", jint(u_kind[i]))
    o.set("type", jstr(if u_kind[i] < t_slot.length: t_slot[u_kind[i]] else: ""))
    o.set("owner", jint(u_owner[i]))
    o.set("x", jint(u_x[i]))
    o.set("y", jint(u_y[i]))
    o.set("hp", jint(u_hp[i]))
    for([ "task", "target", "carry", "carry_kind", "work" ]) n:  // (an addon's: the strategy addon's, #272, #273)
        let v, has = column_value("unit", n, i)
        if has: o.set(n, jint(v))
    o.set("moving", jint(u_moving[i]))
    o.set("stuck", jint(u_stuck[i]))
    o.set("orders", jint(u_orders[i].length))
    let named = lua_task_name(i)  // (what the panel says it's doing: a pack's own task's name, read-only, #225)
    if named != "": o.set("task_name", jstr(named))
    return o

def mcp_building(b:int) -> JV:
    let o = jobj()
    o.set("id", jint(b_id[b]))
    o.set("kind", jint(b_kind[b]))
    o.set("type", jstr(if b_kind[b] < bt_name.length: bt_name[b_kind[b]] else: ""))
    o.set("owner", jint(b_owner[b]))
    o.set("cx", jint(b_cx[b]))
    o.set("cy", jint(b_cy[b]))
    o.set("hp", jint(b_hp[b]))
    o.set("done", jint(b_done[b]))
    o.set("progress", jint(b_progress[b]))
    mcp_list_fields(o, "building", b)  // (an addon's: the strategy addon's hold, want, coming and site_needs)
    return o

// An addon's lists for a building or player (list_field_add), each that isn't empty.
def mcp_list_fields(o:JV, per:string, i:int):
    for(list_fields) lf:
        if lf.per == per:
            let f = lf.get
            let xs = f(i)
            if xs.length:
                if lf.by_resource:
                    let r = jobj()
                    for(xs) n, k:
                        if k < resource_names.length: r.set(resource_names[k], jint(n))
                    o.set(lf.name, r)
                else:
                    o.set(lf.name, mcp_ints(xs))

// Units or buildings, filtered by ids, owner, kind and a rect, at most limit (200 by default).
def mcp_units(q:JV) -> JV:
    let out = []::JV
    let limit = gint(q, "limit", 200)
    var total = 0
    for(u_id) uid, i:
        if mcp_wanted(q, "ids", uid) and mcp_wanted(q, "owner", u_owner[i]) and mcp_wanted(q, "kind", u_kind[i]) and
           mcp_in_rect(q, u_x[i], u_y[i]):
            total++
            if out.length < limit: out.push(mcp_unit(i))
    let o = jobj()
    o.set("total", jint(total))
    o.set("units", jarr(out))
    return o

def mcp_buildings(q:JV) -> JV:
    let out = []::JV
    let limit = gint(q, "limit", 200)
    var total = 0
    for(b_id) bid, b:
        if mcp_wanted(q, "ids", bid) and mcp_wanted(q, "owner", b_owner[b]) and mcp_wanted(q, "kind", b_kind[b]) and
           mcp_in_rect(q, b_cx[b] * TILE, b_cy[b] * TILE):
            total++
            if out.length < limit: out.push(mcp_building(b))
    let o = jobj()
    o.set("total", jint(total))
    o.set("buildings", jarr(out))
    return o

// Each player, with an addon's columns and lists for players (the strategy addon's pop, pop_cap and stock).
def mcp_players() -> JV:
    let out = []::JV
    for(num_players) p:
        let o = jobj()
        o.set("player", jint(p))
        for(columns_added) c:
            if c.per == "player":
                let f = c.get
                o.set(c.name, jint(f(p)))
        mcp_list_fields(o, "player", p)
        out.push(o)
    return jarr(out)

def mcp_cell(q:JV) -> string, JV:
    let cx = gint(q, "cx", -1)
    let cy = gint(q, "cy", -1)
    if cx < 0 or cy < 0 or cx >= W or cy >= H: return "no cell {cx}, {cy} on a {W} x {H} map", jnull()
    let c = cy * W + cx
    let o = jobj()
    o.set("cx", jint(cx))
    o.set("cy", jint(cy))
    o.set("area", jint(if nav_area.length: nav_area[c] else: 0))
    o.set("occupied", jint(if c < occupied.length: occupied[c] else: 0))
    for(columns_added) col:  // (an addon's per-cell columns: the strategy addon's amount and resource)
        if col.per == "cell":
            let f = col.get
            o.set(col.name, jint(f(c)))
    return "", o

def mcp_names() -> JV:
    let o = jobj()
    o.set("unit_types", jstrs(t_slot))
    o.set("building_types", jstrs(bt_name))
    o.set("resources", jstrs(resource_names))
    o.set("commands", jstrs(command_names()))
    o.set("tile", jint(TILE))
    o.set("ticks_per_turn", jint(TICKS_PER_TURN))
    o.set("map", mcp_ints([ W, H ]))
    o.set("events", jstrs(EV_NAMES))
    return o

// A player's order, run when every order runs (order_run_tick).
def mcp_order(q:JV) -> string, JV:
    let p = gint(q, "player", 0)
    if p < 0 or p >= next_seq.length: return "no player {p}", jnull()
    var code = -1
    let cv = q.get("command")
    if cv:
        if cv.kind == J_STR: code = find(command_names()): _ == cv.s
        else: code = as_int(cv)
    if cv and cv.kind == J_STR and cv.s == "input":  // (#303: what player p holds: "ids" its axes, "a" its buttons)
        let axes = map(glist(q, "ids")) v: as_int(v)
        input_resend()  // (an agent's input always goes out, as it says)
        input_set(p, axes, gint(q, "a", 0))
        let io = jobj()
        io.set("runs_at", jint(order_run_tick()))
        io.set("command", jint(CMD_INPUT))
        return "", io
    if code < 0 or (code >= command_names().length and code < HOOK_ORDER_BASE):
        return "no command {if cv: stringify(cv) else: "(none)"}; the names are in creel_names (or \"input\")", jnull()
    let ids = map(glist(q, "ids")) v: as_int(v)
    issue_cmd(p, code, ids, gint(q, "a", 0), gint(q, "b", 0), gint(q, "c", 0), gint(q, "d", 0), gint(q, "queue", 0))
    let o = jobj()
    o.set("runs_at", jint(order_run_tick()))
    o.set("command", jint(code))
    return "", o

// ---- what any game has, in core's words (#264): its schema, the colliders and queries, entities by id, bodies, and a
// read-only look through Lua

// Lua's functions, core's among them, before any match has declared them (and never over a match's packs).
def mcp_lua_ready():
    lua_core_api()
    if l_packs.length == 0 and l_api_names.length != lua_base_names().length + lua_exts.length:
        l_api_names = lua_api_names()
        lua_reset()
        lua_consts_run()

// What this build has: its systems in order and who added each, the event kinds, the Lua functions and who added
// each, the commands, the query masks, the tick rate and the tile.
def mcp_schema() -> JV:
    if not schedule_set: sim_schedule()  // (as the first step would)
    mcp_lua_ready()
    let o = jobj()
    let sys = map(systems) s:
        let v = jobj()
        v.set("name", jstr(s.name))
        v.set("owner", jstr(s.owner))
        v
    o.set("systems", jarr(sys))
    o.set("events", jstrs(filter(EV_NAMES) n: n != ""))
    let base_owner = if lua_bases.length: lua_bases[0].owner else: "core"
    let fns = map(lua_base_names()) n:
        let v = jobj()
        v.set("name", jstr(n))
        v.set("owner", jstr(base_owner))
        v
    for(lua_exts) e:
        let v = jobj()
        v.set("name", jstr(e.name))
        v.set("owner", jstr(e.owner))
        v.set("writes", jbool(e.writes))
        fns.push(v)
    o.set("lua", jarr(fns))
    o.set("commands", jstrs(command_names()))
    let masks = jobj()
    masks.set("units", jint(Q_UNITS))
    masks.set("buildings", jint(Q_BUILDINGS))
    masks.set("bodies", jint(Q_BODIES))
    masks.set("all", jint(Q_ALL))
    o.set("masks", masks)
    let cols = map(columns_all()) c:
        let v = jobj()
        v.set("name", jstr(c.name))
        v.set("owner", jstr(c.owner))
        v.set("per", jstr(c.per))
        v
    o.set("columns", jarr(cols))
    o.set("tick_hz", jint(TICK_HZ))
    o.set("tile", jint(TILE))
    o.set("map", mcp_ints([ W, H ]))
    return o

def mcp_what_name(what:int) -> string:
    return if what == Q_UNITS or what == E_UNIT: "unit" elif what == Q_BUILDINGS or what == E_BUILDING: "building" elif what == Q_BODIES or what == E_BODY: "body" else: "none"

def mcp_hit(h:Hit) -> JV:
    let o = jobj()
    o.set("id", jint(h.id))
    o.set("what", jstr(mcp_what_name(h.what)))
    o.set("dist", jint(h.dist))
    o.set("x", jint(h.x))
    o.set("y", jint(h.y))
    o.set("nx", jint(h.nx))
    o.set("ny", jint(h.ny))
    return o

// The mask from a list of names or numbers ("units", "buildings", "bodies", or Q_* values); all if there's none.
def mcp_mask(q:JV) -> int:
    let xs = glist(q, "mask")
    if not xs.length: return Q_ALL
    var m = 0
    for(xs) v: m |= as_int(v)
    return m

// A raycast (shape "ray": x0, y0 to x1, y1, every hit), a shape cast ("cast": the same with a radius r), or an overlap
// ("circle": x, y, r; "box": x0, y0, x1, y1). Sim units. mask: Q_* values (creel_schema), skip: an id to leave out.
def mcp_query(q:JV) -> string, JV:
    let shape = gstr(q, "shape", "ray")
    let mask = mcp_mask(q)
    let o = jobj()
    if shape == "ray" or shape == "cast":
        let hits = shapecast_all(gint(q, "x0", 0), gint(q, "y0", 0), gint(q, "x1", 0), gint(q, "y1", 0),
                                 if shape == "cast": max(0, gint(q, "r", 0)) else: 0, mask, gint(q, "skip", 0))
        o.set("hits", jarr(map(hits) h: mcp_hit(h)))
        return "", o
    if shape == "circle":
        o.set("ids", mcp_ints(overlap_circle(gint(q, "x", 0), gint(q, "y", 0), max(0, gint(q, "r", 0)), mask)))
        return "", o
    if shape == "box":
        o.set("ids", mcp_ints(overlap_box(gint(q, "x0", 0), gint(q, "y0", 0), gint(q, "x1", 0), gint(q, "y1", 0), mask)))
        return "", o
    return "no shape \"{shape}\": ray, cast, circle or box", jnull()

def mcp_body(j:int) -> JV:
    let o = jobj()
    for([ "id", "owner", "kind", "x", "y", "vx", "vy", "rot", "radius", "life", "mask", "stop", "skip" ]) name, k:
        o.set(name, jint(body_columns()[k][j]))
    return o

// Any entity by id: what it is, where, whose, who commands it, what it rides; and a unit's, building's or body's own
// fields.
def mcp_entity(q:JV) -> string, JV:
    let id = gint(q, "entity", 0)  // ("id" is the request's)
    let what = entity_what(id)
    if what == E_NONE: return "no entity {id}", jnull()
    let o = jobj()
    o.set("id", jint(id))
    o.set("what", jstr(mcp_what_name(what)))
    let x, y = entity_xy(id)
    o.set("x", jint(x))
    o.set("y", jint(y))
    o.set("owner", jint(entity_owner(id)))
    o.set("controller", jint(controller_of(id)))
    o.set("attached_to", jint(attached_to(id)))
    let per = if what == E_UNIT: "unit" elif what == E_BUILDING: "building" else: "body"
    let slot = if what == E_UNIT: index_of(id) elif what == E_BUILDING: b_index_of(id) else: body_index(id)
    let cv = jobj()
    for(columns_all()) c:
        if c.per == per:
            let v, ok = column_value(per, c.name, slot)
            if ok: cv.set(c.name, jint(v))
    o.set("columns", cv)
    if what == E_UNIT: o.set("unit", mcp_unit(index_of(id)))
    elif what == E_BUILDING: o.set("building", mcp_building(b_index_of(id)))
    else: o.set("body", mcp_body(body_index(id)))
    return "", o

// One column across the match: each unit's, building's, body's, player's or cell's value (ids to pick some), at most limit.
def mcp_column(q:JV) -> string, JV:
    let name = gstr(q, "name", "")
    let per = gstr(q, "per", "unit")
    let limit = gint(q, "limit", 500)
    let known = exists(columns_all()) c: c.per == per and c.name == name
    if not known:
        return "no {per} column \"{name}\" (creel_schema lists them)", jnull()
    let ids = if per == "unit": u_id elif per == "building": b_id elif per == "body": bd_id elif per == "cell": map(W * H) c: c else: map(num_players) p: p
    let out = []::JV
    for(ids) id, slot:
        if out.length < limit and mcp_wanted(q, "ids", id) and (per != "body" or bd_alive[slot] != 0):
            let v, _ok = column_value(per, name, slot)
            out.push(mcp_ints([ id, v ]))
    let o = jobj()
    o.set("per", jstr(per))
    o.set("name", jstr(name))
    o.set("values", jarr(out))  // [id (a player's number for per player, a cell's index for per cell), value]
    return "", o

def mcp_bodies(q:JV) -> JV:
    let out = []::JV
    let limit = gint(q, "limit", 200)
    var total = 0
    for(bd_id) id, j:
        if bd_alive[j] != 0 and mcp_wanted(q, "ids", id) and mcp_wanted(q, "owner", bd_owner[j]) and
           mcp_wanted(q, "kind", bd_kind[j]) and mcp_in_rect(q, bd_x[j], bd_y[j]):
            total++
            if out.length < limit: out.push(mcp_body(j))
    let o = jobj()
    o.set("total", jint(total))
    o.set("bodies", jarr(out))
    return o

// A Lua value as JSON: a table's list part as a list (its keyed part as an object when it has no list part), two deep.
def mcp_lua_json(v:int, depth:int) -> JV:
    let t = v & 7
    if t == LT_INT: return jint(v >> 3)
    if t == LT_STR: return jstr(lv_text(v))
    if v == LV_TRUE: return jbool(true)
    if v == LV_FALSE: return jbool(false)
    if v == LV_NIL: return jnull()
    if t == LT_TAB and depth < 3:
        let n = lua_len(v)
        if n > 0:
            let out = []::JV
            for(min(n, 500)) k: out.push(mcp_lua_json(lua_get(v, lv_int(k + 1)), depth + 1))
            return jarr(out)
        let o = jobj()
        let tab = v >> 3
        for(lt_keys[tab]) key, k:
            if o.keys.length < 500: o.set(lua_tostring(key), mcp_lua_json(lt_vals[tab][k], depth + 1))
        return o
    return jstr(lua_tostring(v))

// Runs a Lua chunk read-only against the sim as it is now (the Lua API's and core's functions, none that write), with the
// view's small budget, and gives what it returns. A bare expression is returned as is. Nothing it makes is kept, and it
// changes nothing: an agent's question, not a move.
def mcp_eval(q:JV) -> string, JV:
    let code = gstr(q, "code", "")
    if code == "": return "no code", jnull()
    mcp_lua_ready()
    let tabs = lt_arr.length
    let clos = lc_proto.length
    let boxes = lbox.length
    let strs = ls_text.length
    let bytes = ls_bytes
    let protos = l_protos.length
    var src = code
    if find_string(code, "return") < 0 and find_string(code, "\n") < 0 and find_string(code, "=") < 0: src = "return " + code
    var err = ""
    var got = []::int
    let proto, why = lua_compile("(eval)", src)
    if why != "":
        err = why
    else:
        let pk = LPack { "(eval)", lua_new_env() }
        lc_proto.push(proto)
        lc_ups.push([])
        let ro = lua_read_only
        lua_read_only = true
        l_view = true
        let ok = lua_run(pk, ((lc_proto.length - 1) << 3) | LT_FUN, [], L_BUDGET_VIEW)
        l_view = false
        lua_read_only = ro
        if ok: got = copy(rets)
        else: err = pk.view_error
    let out = map(got) v: mcp_lua_json(v, 0)
    // (and what it made goes)
    truncate(lt_arr, tabs)
    truncate(lt_keys, tabs)
    truncate(lt_vals, tabs)
    truncate(lt_map, tabs)
    truncate(lc_proto, clos)
    truncate(lc_ups, clos)
    truncate(lbox, boxes)
    var j = strs
    while j < ls_text.length:
        ls_ids.del(ls_text[j])
        j++
    truncate(ls_text, strs)
    ls_bytes = bytes
    truncate(l_protos, protos)
    if err != "": return err, jnull()
    let o = jobj()
    o.set("values", jarr(out))
    return "", o

// A request's fields, checked before it's read: one of the wrong type is refused with an error, and the sim side goes
// on (the readers below assert on a type they don't expect). The game's own start args are its mcp_start's to check.
let MCP_INTS = [ "a", "b", "c", "d", "cx", "cy", "id", "limit", "player", "queue", "since", "stuck_limit", "ticks", "x", "y",
    "x0", "y0", "x1", "y1", "r", "skip", "entity" ]
let MCP_INT_LISTS = [ "ids", "owner", "kind", "rect", "mask" ]
let MCP_STRS = [ "cmd", "pack", "path", "shape", "code", "name", "per" ]

def mcp_whole(v:JV) -> bool: return v.kind == J_INT or (v.kind == J_FLOAT and float(int(v.f)) == v.f)  // (the reader reads every number as a float)

def mcp_bad(q:JV, where:string) -> string:
    if q.kind != J_OBJ: return "{where} should be an object"
    for(q.keys) k, j:
        let v = q.a[j]
        let at_ = if where == "": k else: "{where}.{k}"
        if (find(MCP_INTS): _ == k) >= 0 and not mcp_whole(v): return "{at_} should be a whole number"
        if (find(MCP_STRS): _ == k) >= 0 and v.kind != J_STR: return "{at_} should be a string"
        if (find(MCP_INT_LISTS): _ == k) >= 0:
            if v.kind != J_ARR: return "{at_} should be a list of whole numbers"
            for(v.a) x: if not mcp_whole(x): return "{at_} should be a list of whole numbers"
        if k == "kinds":
            if v.kind != J_ARR: return "{at_} should be a list of event names or codes"
            for(v.a) x: if not mcp_whole(x) and x.kind != J_STR: return "{at_} should be a list of event names or codes"
        if k == "invariants" and v.kind != J_BOOL: return "{at_} should be true or false"
        if k == "until":
            let why = mcp_bad(v, at_)
            if why != "": return why
    return ""

def mcp_handle(q:JV) -> string, JV:
    let cmd = gstr(q, "cmd", "")
    if cmd == "start":
        let err = mcp_start(gobj(q, "args"))
        if err.length: return err, jnull()
        mcp_started = true
        events_on = true
        inv_stuck_limit = rules_stuck_limit()  // (a step's stuck_limit overrides it)
        mcp_events = []
        mcp_event_ticks = []
        mcp_events_dropped = 0
        mcp_frames = []
        mcp_frame_ticks = []
        mcp_record()
        return "", mcp_state()
    if cmd == "pack_tests":  // (#190: a pack's tests/*.lua, each in a fresh match from args; the last one's is left running)
        let id = gstr(q, "pack", "")
        var started = ""
        if (find(lib_packs) p: p.id == id) < 0: started = mcp_start(gobj(q, "args"))  // (the args' mods aren't loaded yet: a match from them loads them)
        if (find(lib_packs) p: p.id == id) < 0:
            let why = if started.length: "; a match from the args didn\'t start: {started}" else: ""
            return "no pack \"{id}\" (packs: {concat_string(map(lib_packs) p: p.id, ", ")}){why}", jnull()
        var why = ""
        let ran = pack_tests_of(id):
            let err = mcp_start(gobj(q, "args"))
            if why == "": why = err
        fn: mcp_step()
        if why != "": return why, jnull()
        if not ran.length: return "the pack {id} has no tests (data/tests/*.lua)", jnull()
        mcp_started = true
        events_on = true
        let o = mcp_state()
        o.set("tests", jstrs(ran))
        o.set("failed", jint((filter(ran) l: starts_with(l, "FAIL")).length))
        return "", o
    if cmd == "state": return "", mcp_state()
    if cmd == "names": return "", mcp_names()
    if cmd == "schema": return "", mcp_schema()
    if cmd == "eval": return mcp_eval(q)
    if not mcp_started: return "no match yet: start one first", jnull()
    switch cmd:
        case "step":
            let n = gint(q, "ticks", 1)
            if n < 1 or n > MCP_MAX_STEP: return "ticks must be 1 to {MCP_MAX_STEP}", jnull()
            let checked = gbool(q, "invariants", false)
            inv_stuck_limit = gint(q, "stuck_limit", inv_stuck_limit)
            let until = gobj(q, "until")  // (an event to stop on: kinds, a, b, c as creel_events filters)
            let stopping = has(q, "until")
            var broken = ""
            var met = jnull()
            let running = winner < 0  // (a match already over may be stepped on: its end is watched)
            for(n):
                if broken == "" and met.kind == J_NULL and not (running and winner >= 0):
                    if checked: inv_before()
                    mcp_tick()
                    if checked: broken = inv_after()
                    if stopping:
                        for(events) e: if met.kind == J_NULL and mcp_ev_matches(until, e): met = mcp_event(e, tick - 1)
            let o = mcp_state()
            if checked: o.set("broken", jstr(broken))  // (the first invariant broken, on the tick the state gives: the run stops there)
            if stopping: o.set("event", met)  // (the event it stopped on, or null if none came)
            return "", o
        case "events": return "", mcp_events_of(q)
        case "invariants":
            inv_before()  // (no tick: nobody moved, so "solid" has nothing to compare)
            let o = mcp_state()
            o.set("names", jstrs(INV_NAMES))
            o.set("broken", jstr(inv_after()))
            return "", o
        case "order": return mcp_order(q)
        case "units": return "", mcp_units(q)
        case "buildings": return "", mcp_buildings(q)
        case "players": return "", mcp_players()
        case "cell": return mcp_cell(q)
        case "query": return mcp_query(q)
        case "entity": return mcp_entity(q)
        case "bodies": return "", mcp_bodies(q)
        case "frames": return "", mcp_frames_of(q)
        case "column": return mcp_column(q)
        case "map": return "", mcp_map()
        case "save", "load":
            let path = gstr(q, "path", "")
            if not path.length: return "no path", jnull()
            let err = if cmd == "save": mcp_save(path) else: mcp_load(path)
            if err.length: return err, jnull()
            if cmd == "load": mcp_record()
            return "", mcp_state()
        default: return "no command \"{cmd}\"", jnull()

// Serve until stdin ends or a "quit" comes.
// A match rebuilt from a replay file (#266), as creel_capture writes one for a "{replay}" in its command:
//   {"args": the start's args, "orders": [{"tick": t, "order": {creel_order's fields}}, ...], "tick": t}
// It starts the match, gives each order at its tick and steps between, all through the game's hooks, so a program that
// defines them (a game's window, taking a picture) has the match exactly as the agent has it, with no save. "" or why not.
def mcp_replay(path:string) -> string:
    let text = read_file(path)
    if not text: return "no replay at {path}"
    let r = parse_json(text)
    if r.kind != J_OBJ: return "a replay is a JSON object"
    let err = mcp_start(gobj(r, "args"))
    if err.length: return err
    mcp_started = true
    for(glist(r, "orders")) o:
        let at = gint(o, "tick", 0)
        while tick < at: mcp_step()
        let why, _v = mcp_order(gobj(o, "order"))
        if why.length: return "the order at tick {at}: {why}"
    let to = gint(r, "tick", 0)
    while tick < to: mcp_step()
    return ""

def mcp_serve():
    print MCP_PREFIX + "\{\"ready\":true\}"
    flush_output()
    while true:
        let line = mcp_read()
        if not line.length: return
        let q = parse_json(line)
        let bad = mcp_bad(q, "")
        let idv = if q.kind == J_OBJ: get(q, "id") else: nil
        let id = if idv and mcp_whole(idv): as_int(idv) else: 0  // (a bad request still gets its answer, by its id)
        if bad == "" and gstr(q, "cmd", "") == "quit":
            mcp_reply(id, true, jnull())
            return
        if bad != "": mcp_reply(id, false, jstr(bad))
        else:
            let err, v = mcp_handle(q)
            mcp_reply(id, not err.length, if err.length: jstr(err) else: v)
