// Core's primitives (#264), headless: maths, colliders and queries, bodies, seats, attachment, ending a match, and
// the same from Lua. ../../../check.sh runs it.
//   lobster test_primitives.lobster
import sim_modules
import build.globals
import core.grid

var fails = 0
var passes = 0

def check(ok:bool, what:string):
    if ok: passes++
    else:
        fails++
        print "FAIL: {what}"

// ---- maths
check(sin_d(300) == 32768 and sin_d(900) == 65536 and sin_d(2700) == -65536 and cos_d(0) == 65536, "sin and cos in tenths")
check(sin_d(-900) == -65536 and cos_d(3600 + 1800) == -65536, "angles wrap")
check(angle_of(0, 1000) == 900 and angle_of(-1000, 0) == 1800 and angle_of(1000, 1000) == 450, "angle_of: {angle_of(1000, 1000)}")
check(angle_gap(3500, 100) == 200 and angle_gap(100, 3500) == -200, "angle_gap the short way round")
check(vlen(3000, 4000) == 5000 and vdist(1, 1, 4, 5) == 5, "lengths")
let rx, ry = vrotate(1000, 0, 900)
check(rx == 0 and ry == 1000, "a quarter turn: {rx}, {ry}")
let fx, fy = from_angle(1800, 2000)
check(fx == -2000 and fy == 0, "a vector from an angle: {fx}, {fy}")
check(bearing(0, 0, 0, -10) == 2700, "bearing")
// two movers: b at 10000 coming at 100 a tick, a still: closing at 100, closest at tick 100, within 500 at tick 95
check(closing_rate(0, 0, 0, 0, 10000, 0, -100, 0) == 100, "closing rate")
let ct, cd = closest_approach(0, 0, 0, 0, 10000, 300, -100, 0)
check(ct == 100 and cd == 300, "closest approach: tick {ct}, {cd} apart")
check(time_to_reach(0, 0, 0, 0, 10000, 0, -100, 0, 500) == 95, "time to reach: {time_to_reach(0, 0, 0, 0, 10000, 0, -100, 0, 500)}")
check(time_to_reach(0, 0, 0, 0, 10000, 3000, -100, 0, 500) == -1, "never within reach")
check(closing_rate(0, 0, 0, 0, 10000, 0, 100, 0) == -100, "opening")

// ---- a small field: 20 by 20 tiles, three units, one building
W = 20
H = 20
num_players = 3
teams = [ 0, 0, 1 ]
defeated = [ 0, 0, 0 ]
occupied = map(W * H): 0
spatial_clear()
u_id = [ 1, 2, 3 ]
u_owner = [ 0, 1, 2 ]
u_x = [ 5000, 7000, 15000 ]
u_y = [ 5000, 5000, 15000 ]
u_radius = [ 400, 400, 400 ]
sp_items = [ 0, 0, 0 ]
sp_cell = [ 0, 0, 0 ]
spatial_build()
b_id = [ 10 ]
b_owner = [ 1 ]
b_cx = [ 10 ]
b_cy = [ 2 ]
b_sx = [ 2 ]
b_sy = [ 2 ]
b_diag = [ 0 ]
for(2) yy:
    for(2) xx: occupied[(2 + yy) * W + 10 + xx] = 10
next_id = 10

let h1 = raycast(1000, 5000, 9000, 5000, Q_ALL, 0)
check(h1 != nil and h1.id == 1 and h1.x == 4600 and h1.y == 5000 and h1.nx == -Q16 and h1.ny == 0 and h1.dist == 3600, "a raycast\'s first hit, where and its normal")
let all = map(raycast_all(1000, 5000, 9000, 5000, Q_ALL, 0)) h: h.id
check(all.length == 2 and all[0] == 1 and all[1] == 2, "every hit, nearest first: {all}")
let skipped = raycast(1000, 5000, 9000, 5000, Q_ALL, 1)
check(skipped != nil and skipped.id == 2, "a ray that leaves its shooter out")
check(raycast(1000, 5000, 9000, 5000, Q_BUILDINGS, 0) == nil, "the mask leaves units out")
let hb = raycast(0, 2500, 19000, 2500, Q_ALL, 0)
check(hb != nil and hb.id == 10 and hb.x == 10000 and hb.nx == -Q16, "a box\'s side and its normal")
let inside = raycast(5000, 5000, 5000, 9000, Q_UNITS, 0)
check(inside != nil and inside.id == 1 and inside.dist == 0, "a ray that starts inside")
let sc = shapecast(1000, 5800, 9000, 5800, 500, Q_UNITS, 0)
check(sc != nil and sc.id == 1, "a circle swept past a unit touches it where a ray wouldn\'t")
check(raycast(1000, 5800, 9000, 5800, Q_UNITS, 0) == nil, "the ray alone misses")
check(clear_line(1000, 9000, 19000, 9000, Q_ALL, 0, 0), "a clear line")
check(not clear_line(1000, 5000, 9000, 5000, Q_ALL, 0, 2), "a line with a unit in the way")
check(clear_line(6000, 5000, 9000, 5000, Q_ALL, 0, 2), "a line to its own target")
let oc = overlap_circle(6000, 5000, 700, Q_ALL)
check(oc.length == 2 and oc[0] == 1 and oc[1] == 2, "overlap a circle: {oc}")
let ob = overlap_box(9000, 0, 19000, 6000, Q_ALL)
check(ob.length == 1 and ob[0] == 10, "overlap a box: {ob}")

// ---- bodies: a shot that stops on what it hits, a probe that passes through, one that runs out
let h_none = bodies_hash(12345)
check(h_none == 12345, "no bodies: the hash is what it was")
events_on = true
let shot = body_spawn(0, 7, 1000, 5000, 1000, 0, 50, -1, Q_UNITS, 1, 0)
let probe = body_spawn(0, 8, 1000, 15000, 2000, 0, 50, -1, Q_UNITS, 0, 0)
let spark = body_spawn(0, 9, 0, 0, 0, 0, 0, 2, 0, 0, 0)
check(bodies_hash(12345) != 12345, "bodies are hashed")
var contacts = []::Event
for(10):
    events.remove_range(0, events.length)
    bodies_tick()
    for(events) e:
        if e.kind == EV_CONTACT or e.kind == EV_EXPIRED: contacts.push(e)
let shot_hit = filter(contacts) e: e.a == shot
check(shot_hit.length == 1 and shot_hit[0].b == 1 and shot_hit[0].x == 4550 and shot_hit[0].c == 1800, "the shot touches the first unit once, its normal facing back")
check(body_index(shot) < 0, "and is gone")
let probe_hits = filter(contacts) e: e.a == probe and e.kind == EV_CONTACT
check(probe_hits.length == 1 and probe_hits[0].b == 3, "the probe passes through the third unit, said once")
check(body_index(probe) >= 0 and bd_x[body_index(probe)] == 21000, "and goes on")
check((find(contacts) e: e.kind == EV_EXPIRED and e.a == spark) >= 0 and body_index(spark) < 0, "a body whose life runs out")

// ---- a body resting on two others: a contact with each as it starts, none while it stays, one again on coming back (#267)
let rest_hash0 = bodies_hash(1)
let rock = body_spawn(0, 20, 60000, 60000, 0, 0, 500, -1, Q_BODIES, 0, 0)
let left = body_spawn(1, 21, 59700, 60000, 0, 0, 500, -1, 0, 0, 0)
let right = body_spawn(1, 22, 60300, 60000, 0, 0, 500, -1, 0, 0, 0)
def rock_contacts(ticks:int) -> [int]:
    let got = []::int
    for(ticks):
        events.remove_range(0, events.length)
        bodies_tick()
        for(events) e: if e.kind == EV_CONTACT and e.a == rock: got.push(e.b)
    return got
let first = rock_contacts(1)
check(first.length == 2 and (find(first): _ == left) >= 0 and (find(first): _ == right) >= 0, "touching two: a contact with each ({first})")
let held = rock_contacts(20)
check(held.length == 0, "and none while it stays on them ({held})")
bd_x[body_index(right)] = 90000  // (one moves away, then back)
check(rock_contacts(3).length == 0, "nothing new as one leaves")
bd_x[body_index(right)] = 60300
let back = rock_contacts(3)
check(back.length == 1 and back[0] == right, "one again as it comes back ({back})")
check(bodies_hash(1) != rest_hash0, "what bodies touch is hashed with them")
for([ rock, left, right ]) id: body_destroy(id)
bodies_tick()
check(bd_touching.length == 0, "a body that\'s gone touches nothing")

// ---- seats
check(may_command(0, 1, 0) and not may_command(1, 1, 0), "a player commands what it owns")
control_grant(1, 0)
check(may_command(1, 1, 0) and commands_unit(1, 0) and not commands_unit(1, 2), "a grant: player 1 crews player 0\'s")
set_controller(1, 2)
check(not may_command(0, 1, 0) and not may_command(1, 1, 0) and may_command(2, 1, 0), "an entity\'s own controller overrides both")
set_controller(1, -1)
check(control_revoke(1, 0) and not may_command(1, 1, 0), "revoked")
check(control_hash(77) == 77, "nothing granted: the hash is what it was")

// ---- attachment
let rider = body_spawn(0, 1, 0, 0, 0, 0, 0, -1, 0, 0, 0)
check(attach(rider, 3, 100, -50), "a body rides a unit")
u_x[2] = 16000
attachments_tick()
check(bd_x[body_index(rider)] == 16100 and bd_y[body_index(rider)] == 14950, "and is carried")
check(attached_to(rider) == 3 and detach(rider) and attached_to(rider) == 0, "and let go")
check(not attach(rider, rider, 0, 0), "nothing rides itself")

// ---- ending the match
check(end_match(1) and winner == 1 and defeated[0] > 0 and defeated[1] > 0 and defeated[2] == 0, "a team wins, the rest are out")
check(not end_match(0), "once")

// ---- from Lua
winner = -1
defeated = [ 0, 0, 0 ]
lua_core_api()
l_api_names = append(LA_NAMES, map(lua_exts) e: e.name)
lua_reset()
lua_api_consts()
lua_quiet = true
let src = concat_string([
    "function first() local id, x, y, nx, ny, d = raycast(1000, 5000, 9000, 5000) return id, x, nx, d end",
    "function all() local hits = raycast_all(1000, 5000, 9000, 5000, 1) return #hits, hits[1], hits[2] end",
    "function near() local ids = overlap_circle(6000, 5000, 700) return #ids end",
    "function maths() local x, y = vrotate(1000, 0, 900) return x, y, sin_d(300), bearing(0, 0, 0, -10) end",
    "function spawn() return body_spawn(0, 3, 0, 0, 10, 0, 5) end",
    "function draws() return rng(1, 1000000), rng(1, 1000000), rng() end",
    "function seat() control_grant(1, 0) return may_command(1, 1) end",
    "function bad() return raycast(1, 2) end" ], "\n")
check(lua_load_pack("p", [ "p.lua" ], [ src ], L_BUDGET_LOAD) == "", "the pack loads")
let pk = l_packs[0]
def call(name:string) -> [int]:
    let ok = lua_run(pk, lua_hook_fn(pk, name), []::int, L_BUDGET_CALL)
    return if ok: map(rets) v: v >> 3 else: [ -999 ]
let r1 = call("first")
check(r1.length == 4 and r1[0] == 1 and r1[1] == 4600 and r1[2] == -Q16 and r1[3] == 3600, "raycast from Lua: {r1}")
let r2 = call("all")
check(r2[0] == 2 and r2[1] == 1 and r2[2] == 2, "raycast_all from Lua: {r2}")
check(call("near")[0] == 2, "overlap_circle from Lua")
let r3 = call("maths")
check(r3[0] == 0 and r3[1] == 1000 and r3[2] == 32768 and r3[3] == 2700, "maths from Lua: {r3}")
let made = call("spawn")[0]
check(made > 0 and body_index(made) >= 0, "a body from Lua")
sim_seed = 42
tick = 5
let d1 = call("draws")
let d1b = call("draws")
rng_tick = -1  // (another machine at the same tick)
let d2 = call("draws")
check(d1[0] == d2[0] and d1[1] == d2[1] and d1[2] == d2[2] and d1[0] != d1[1], "a stream gives the same draws for the same seed and tick: {d1} {d2}")
check(d1b[0] != d1[0], "and goes on within the tick")
tick = 6
rng_tick = -1
let d3 = call("draws")
check(d3[0] != d1[0], "and others the next tick")
sim_seed = 43
tick = 5
rng_tick = -1
check(call("draws")[0] != d1[0], "and others for another seed")
check(call("seat")[0] == 1, "seats from Lua")
check(call("bad")[0] == -999, "a bad call is the pack\'s error, not a crash")

// ---- event kinds a game adds
let ek = event_kind_add("docked")
check(ek > EV_EXPIRED and ek < EV_PACK and event_kind_add("docked") == ek and ev_kind("docked") == ek and ev_name(ek) == "docked", "an event kind of the game\'s own")

// ---- columns by name
check(unit_column_names().length == unit_columns().length and building_column_names().length == building_columns().length and BODY_COLUMN_NAMES.length == body_columns().length, "every engine column has a name")
check((find(unit_column_names()): _ == "carry") >= UNIT_COLUMN_NAMES.length and (find(columns_all()): _.name == "carry" and _.owner == "strategy") >= 0,
      "the strategy addon adds its own unit columns after core\'s (#272)")
check(kit_unit_layout().length == 57 and kit_building_layout().length == 15 and UNIT_HASHED == 47,
      "the kit\'s layout keeps unit_fields order: scenario files and hashes as before")
let hpv, hpok = column_value("unit", "x", 0)
let _nv, nope = column_value("unit", "nope", 0)
check(hpok and hpv == u_x[0] and not nope, "a column by name")
column_add("heat", "game", "unit") i: u_x[i] / 100
let heat, heatok = column_value("unit", "heat", 1)
check(heatok and heat == u_x[1] / 100 and (find(columns_all()) c: c.name == "heat" and c.owner == "game") >= 0, "a game\'s own column: {heat}")

// ---- the sim's globals, for a game's reset and save code
let gfiles = creel_sim_files()
check((find(gfiles): _ == "core/state.lobster") >= 0 and (find(gfiles): _ == "lib/world.lobster") >= 0 and (find(gfiles): _ == "lib/fog.lobster") >= 0 and (find(gfiles): _ == "lib/combat.lobster") >= 0, "the engine\'s sim files: {gfiles.length}")
let globs = sim_globals(gfiles)
check((find(globs) g: g.name == "bd_id" and g.full == "[int]") >= 0, "core\'s state is found")
check((find(globs) g: g.name == "systems" or g.name == "seat_running") < 0, "what isn\'t state is left out")
let rsrc = reset_source(globs, "// test")
check(find_string(rsrc, "    bd_id = []::int\n") >= 0 and find_string(rsrc, "    stashed_sim_seed = sim_seed\n") >= 0, "reset and stash code")
check(find_string(save_fields_source(globs), "    bodies_made:int\n") >= 0, "a save record\'s fields")

// ---- a scene change inside the match (#282): the kept bodies stay, the rest go, the run goes on
let sc_hash0 = core_state_hash()
check(scene_index == 0, "no scene change yet: the hash leaves the count out")
let ship = body_spawn(0, 30, 5000, 6000, 10, 0, 300, -1, 0, 0, 0)
let gun = body_spawn(0, 31, 5100, 6000, 0, 0, 0, -1, 0, 0, 0)
let wreck = body_spawn(1, 32, 8000, 8000, 0, 0, 500, -1, 0, 0, 0)
check(attach(gun, ship, 100, 0), "a gun rides the ship")
set_controller(ship, 1)
tick = 40
let sc_next = next_id
let sc_units = u_x.length
let sc_ship_x = bd_x[body_index(ship)]
events.remove_range(0, events.length)
scene_new(30, 20, [ ship, gun ])
check(W == 30 and H == 20 and u_x.length == 0 and b_id.length == 0 and sc_units > 0, "a fresh map, every unit and building gone")
check(body_index(wreck) < 0 and body_index(ship) >= 0 and body_index(gun) >= 0 and bd_id.length == 2, "the kept bodies stay, the rest go")
check(bd_x[body_index(ship)] == sc_ship_x and bd_kind[body_index(ship)] == 30 and bd_vx[body_index(ship)] == 10, "with their columns")
check(attached_to(gun) == ship and may_command(1, ship, 0) and not may_command(0, ship, 0), "and their attachments and seats")
check(tick == 40 and next_id == sc_next and scene_index == 1, "the tick and the ids carry on, the count rises")
check((find(events) e: e.kind == EV_SCENE and e.a == 1) >= 0 and ev_name(EV_SCENE) == "scene", "a scene event says so")
check(core_state_hash() != sc_hash0, "the hash changes")
let sc_h1 = core_state_hash()
scene_index = 0
check(core_state_hash() != sc_h1, "and counts the scene")
scene_index = 1
check(body_spawn(0, 30, 0, 0, 0, 0, 0, -1, 0, 0, 0) == sc_next + 1, "a new body takes the next id")
world_new(10, 10, 3)
check(scene_index == 0 and tick == 0, "a new match starts at scene 0")
check((find(sim_globals(creel_sim_files())) g: g.name == "scene_index") >= 0, "the count is saved with the sim")

// ---- input state (#303): what a player holds, a tick, sent only when it changes
// (world.step's command part alone: this test world has no economy set up for the strategy systems)
def in_step():
    for(take_pending()) c: command_run(c)
    tick++
let in_h0 = core_state_hash()
check(input_axis(1, 0) == 0 and input_buttons(1) == 0, "nothing held at first")
order_turns = 0
let in_pend0 = pending.length
input_set(1, [ 500, -250 ], 5)
check(pending.length == in_pend0 + 1 and pending[pending.length - 1].code == CMD_INPUT, "a change goes out as an input record")
input_set(1, [ 500, -250, 0 ], 5)
check(pending.length == in_pend0 + 1, "the same again sends nothing")
check(input_axis(1, 0) == 0, "and it waits for its tick")
in_step()
check(input_axis(1, 0) == 500 and input_axis(1, 1) == -250 and input_axis(1, 3) == 0 and input_held(1, 4) and input_held(1, 1) and not input_held(1, 2),
      "it applies on the next tick, alone: {input_axis(1, 0)}, {input_buttons(1)}")
check(input_axis(0, 0) == 0 and input_axis(1, INPUT_AXES) == 0 and input_axis(9, 0) == 0, "other players\' and other axes stay 0")
check(core_state_hash() != in_h0, "what\'s held is in the hash")
in_step()
check(input_axis(1, 0) == 500, "and stays held tick after tick, with nothing sent")
order_turns = 2
let in_t = tick
input_set(1, [ 0, 0 ], 0)
check(pending[pending.length - 1].run_tick == (in_t / TICKS_PER_TURN + 2) * TICKS_PER_TURN, "with a peer, two turns on like an order")
while tick < (in_t / TICKS_PER_TURN + 2) * TICKS_PER_TURN: in_step()
check(input_axis(1, 0) == 500, "not before")
in_step()
check(input_axis(1, 0) == 0 and input_buttons(1) == 0, "then let go")
order_turns = 0
input_set(2, [ 7 ], 1)
in_step()
order_turns = 2
let in_keep = body_spawn(0, 30, 0, 0, 0, 0, 0, -1, 0, 0, 0)
scene_new(10, 10, [ in_keep ])
check(input_axis(2, 0) == 7 and input_buttons(2) == 1, "what\'s held carries into a new scene")
check((find(sim_globals(creel_sim_files())) g: g.name == "in_axes") >= 0 and (find(sim_globals(creel_sim_files())) g: g.name == "in_sent") < 0,
      "held input is saved with the sim; what this machine last sent isn\'t")
world_new(10, 10, 3)
check(input_axis(2, 0) == 0 and in_axes.length == 0, "a new match holds nothing")

// ---- grids (#291): a 10 by 10 grid, a wall down x = 5 from y = 0 to y = 8, a gap at the foot
let gd = grid_new(10, 10, 10)
for(9) y: gd.cost[grid_cell(gd, 5, y)] = 0
let gw = grid_path(gd, grid_cell(gd, 2, 2), grid_cell(gd, 8, 2), [], 0)
check(gw.length > 0 and gw[gw.length - 1] == grid_cell(gd, 8, 2), "a path to the far side: {gw.length} cells")
check((find(gw) c: grid_y(gd, c) == 9 and grid_x(gd, c) == 5) >= 0, "round the wall\'s foot")
check((find(gw) c: gd.cost[c] == 0) < 0, "never through the wall")
let gw2 = grid_path(gd, grid_cell(gd, 2, 2), grid_cell(gd, 8, 2), [], 0)
check(gw2.length == gw.length and (find(gw.length) i: gw[i] != gw2[i]) < 0, "the same path every time")
gd.cost[grid_cell(gd, 5, 9)] = 0
check(grid_path(gd, grid_cell(gd, 2, 2), grid_cell(gd, 8, 2), [], 0).length == 0, "no way through, no path")
check(grid_path(gd, grid_cell(gd, 2, 2), grid_cell(gd, 5, 3), [], 0).length == 0, "a blocked goal, no path")
// a corner isn't cut: a 3 by 3 grid, its top middle shut
let go = grid_new(3, 3, 10)
go.cost[grid_cell(go, 1, 0)] = 0
check(grid_path(go, grid_cell(go, 0, 1), grid_cell(go, 1, 0), [], 0).length == 0 and grid_path(go, grid_cell(go, 0, 0), grid_cell(go, 2, 0), [], 0).length == 4, "round a blocked cell, never across its corner")
// an extra cost steers: an open field, the straight row costly, the path keeps off it
let gf = grid_new(9, 5, 10)
let gx = map(45) c: if grid_y(gf, c) == 2 and grid_x(gf, c) > 0 and grid_x(gf, c) < 8: 100 else: 0
let gs = grid_path(gf, grid_cell(gf, 0, 2), grid_cell(gf, 8, 2), [], 0)
let gk = grid_path(gf, grid_cell(gf, 0, 2), grid_cell(gf, 8, 2), gx, 0)
check(gs.length == 8 and (find(gk) c: gx[c] > 0) < 0, "an extra cost keeps the path off the row: {gk}")
check(grid_dist(gf, 0, grid_cell(gf, 3, 4)) == 4000 + 3 * 414, "octile distance: {grid_dist(gf, 0, grid_cell(gf, 3, 4))}")
check(grid_line(gf, grid_cell(gf, 0, 0), grid_cell(gf, 4, 2)).length == 5, "a line of cells")
// sight over a ridge: flat ground, a ridge 3 high at x = 4
let gr = grid_new(9, 1, 10)
gr.ground[4] = 3
gr.top[4] = 3
check(not grid_sight(gr, 0, 1, 8, 1), "a ridge hides what\'s behind it")
check(grid_sight(gr, 3, 1, 8, 1) == false and grid_sight(gr, 0, 1, 4, 1), "the ridge itself is seen")
gr.ground[0] = 9
gr.top[0] = 9
check(grid_sight(gr, 0, 1, 8, 1), "from high ground, over it")
gr.ground[0] = 0
gr.top[0] = 0
gr.top[6] = 2
check(not grid_sight(gr, 5, 1, 8, 1) and grid_sight(gr, 5, 1, 6, 1), "what stands on a cell blocks too; next door is seen")

// ---- the order delay (#301): an order runs at the start of turn + order_turns, or with 0 on the next tick
let tick_was = tick
tick = 5
check(order_run_tick() == 12, "two turns on by default: {order_run_tick()}")
order_turns = 0
check(order_run_tick() == 5, "with no delay, the next tick: {order_run_tick()}")
order_turns = 2
tick = tick_was

// ---- rollback (#304): a peer's input that comes late is put right, and the run ends as if it had come in time
class RbSnap:
    at:int
    xs:[int]
    axes:[int]
    buttons:[int]
    waiting:[Cmd]
    seqs:[int]
rollback_set("test", fn(): flexbuffers_value_to_binary(RbSnap { tick, copy(bd_x), copy(in_axes), copy(in_buttons), copy(pending), copy(next_seq) }, 100)) snap:
    let v, _err = flexbuffers_binary_to_value(typeof RbSnap, snap)
    let r = v
    if r:
        tick = r.at
        bd_x = r.xs
        in_axes = r.axes
        in_buttons = r.buttons
        pending = r.waiting
        next_seq = r.seqs
def rb_world():
    world_new(10, 10, 3)
    schedule_clear()
    schedule_set = true
    schedule_add("toy", "test"):  // (each player's body moves by what they hold, more on some ticks than others)
        for(3) q: bd_x[q] += input_axis(q, 0) * (tick % 7 + 1) + input_buttons(q)
        // (and the sim gives itself an order now and then, as an AI does, from what the players have done: a rewind
        // gives it again, and it runs once)
        if tick % 9 == 4: issue_cmd(2, CMD_INPUT, [ (bd_x[0] + bd_x[1]) % 11 - 5 ], 0, 0, 0, 0)
    for(3) q: body_spawn(q, 1, 0, 0, 0, 0, 0, -1, 0, 0, 0)
// player 0's input (ours) and player 1's (the peer's), by the tick each runs on
let rb_ours = [ [ 3, 5, 1 ], [ 17, -2, 0 ], [ 30, 9, 2 ] ]
let rb_theirs = [ [ 6, 4, 1 ], [ 12, -7, 0 ], [ 28, 3, 3 ], [ 41, 0, 0 ] ]  // (28: when one of the sim's own orders runs)
def rb_cmd(p:int, at:int, x:int, bt:int, seq:int) -> Cmd: return Cmd { at, CMD_INPUT, p, bt, 0, 0, 0, [ x ], seq }
rb_world()
for(rb_ours) o, k: pending.push(rb_cmd(0, o[0], o[1], o[2], k))
for(rb_theirs) o, k: pending.push(rb_cmd(1, o[0], o[1], o[2], k))
while tick < 60: step()
let rb_want = copy(bd_x)
let rb_want_h = core_state_hash()
check(rb_want[0] != 0 and rb_want[1] != 0, "the reference run moves both: {rb_want}")
// again with rollback: ours on time, theirs only once we're past them
rb_world()
rollback_on(true)
check(rb_on, "rollback is on with a snapshotter")
for(rb_ours) o, k: pending.push(rb_cmd(0, o[0], o[1], o[2], k))
while tick < 20: step()
for(2) k: check(rb_input(rb_cmd(1, rb_theirs[k][0], rb_theirs[k][1], rb_theirs[k][2], k)), "a late input is kept: tick {rb_theirs[k][0]}")
rb_rewind()
check(tick == 20 and rb_rewinds == 1 and rb_resteps == 14, "back to tick 6 and forward again to 20: {rb_resteps}")
pending.push(rb_cmd(1, rb_theirs[3][0], rb_theirs[3][1], rb_theirs[3][2], 3))  // (one that comes in time)
while tick < 50: step()
check(rb_input(rb_cmd(1, rb_theirs[2][0], rb_theirs[2][1], rb_theirs[2][2], 2)), "another, later")
rb_rewind()
while tick < 60: step()
check(bd_x[0] == rb_want[0] and bd_x[1] == rb_want[1] and bd_x[2] == rb_want[2], "the same as if it had all come in time: {bd_x} vs {rb_want}")
check(core_state_hash() == rb_want_h, "the same hash")
check(rb_want[2] != 0, "the sim\'s own orders ran: {rb_want[2]}")
check(not rb_input(rb_cmd(1, tick - ROLLBACK_MAX - 1, 1, 0, 9)), "too late to put right: older than the history")
check(rb_tick.length == ROLLBACK_MAX and rb_tick[0] == tick - ROLLBACK_MAX, "history is kept for ROLLBACK_MAX ticks")
rollback_on(false)
check(not rb_on and rb_tick.length == 0, "and off")
check((find(sim_globals(creel_sim_files())) g: g.name == "rb_tick" or g.name == "rb_snap" or g.name == "rb_on") < 0, "none of it is state")

// ---- an order the sim gives itself as it steps, alone (#307): it runs on the next tick, not never
world_new(10, 10, 3)
schedule_clear()
schedule_set = true
schedule_add("ai", "test"):
    if tick == 3: issue_cmd(2, CMD_INPUT, [ 9 ], 1, 0, 0, 0)
order_turns = 0
while tick < 5: step()
check(input_axis(2, 0) == 9 and input_buttons(2) == 1 and pending.length == 0, "with no delay, an AI\'s order runs on the next tick: {input_axis(2, 0)}, {pending.length} waiting")
order_turns = 2

// a new world's roomy grids are its own (#304 found the last world's lanes kept, one more each time)
world_new(10, 10, 2)
world_new(10, 10, 2)
check(roomy.length == walks.length and tight.length == walks.length, "a new world has one roomy grid a lane: {roomy.length}")

// ---- navigation areas on a free-moving map (#343): read at a point, a field now that goes round a dear one, and gone
// in the next world
world_new(10, 10, 2)
check(area_at(5000, 5000) == -1, "no areas yet")
area_speed = [ 50 ]
area_cost = [ 5000 ]
area_centre = [ 0 ]
for(8) y: set_area(y * 10 + 5, 0)  // (a dear strip down x = 5, open at the foot)
check(area_at(5500, 3200) == 0 and area_at(4900, 3200) == -1 and area_at(-1, 0) == -1, "area_at reads the area under a point")
let fnow = field_now(9, 0)
check(field_now(9, 0) == fnow and field_index(9 * LANES * 4 + FIELD_CELL * LANES) >= 0, "field_now caches under field_for\'s key")
var walk = 0  // (from the far side of the strip, down the field to the goal: round the strip's foot, not through it)
var crossed = 0
while walk != 9 and fnow.next[walk] >= 0:
    if nav_area[walk] != 0: crossed++
    walk = fnow.next[walk]
check(walk == 9 and crossed == 0, "the field goes round a dear area: {crossed} of its cells crossed")
world_new(10, 10, 2)
check(nav_area.length == 0 and step_s.length == 0 and area_at(5500, 3200) == -1, "a new world has none of the last one\'s areas")

print "test_primitives: {passes} passed, {fails} failed"
