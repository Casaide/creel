// ------------------------------------------------------------------ the world (World.step, the scenario file)
// The tick in the order World.step runs the systems, the command stream (issue, take), the state
// hash export.gd checks, and the scenario loader. Imported last: it uses every module.

import core.schedule
import core.control
import core.input
import core.columns

// ------------------------------------------------------------------ the tick

var scenario_mode = ""
var cmds = []::Cmd  // recorded orders, in run order (replaying a scenario's)
var next_cmd = 0
var pending = []::Cmd   // orders the bots issued, waiting for their turn (bots mode)
var next_seq = []::int  // per player

// How long an order waits before it runs: lockstep's input delay (#301). Not state: the program sets it. With
// `order_turns` above 0 an order runs at the start of turn + order_turns (2, so a peer's orders for the turn are in);
// a match with nobody to wait for may set 0, and its orders run on the next tick: `tick` from the frame code, `tick + 1`
// for one the sim gives itself as it steps (#307: `tick` is then the tick running, its commands already taken).
var order_turns = 2  // not state
var stepping = false  // not state: inside step_cmds
def order_run_tick() -> int: return if order_turns > 0: (tick / TICKS_PER_TURN + order_turns) * TICKS_PER_TURN elif stepping: tick + 1 else: tick

// Rollback's history (#304, below): none of it state.
def snap_take_fn() -> string
def snap_put_fn(snap:string) -> void

class Snapshotter:
    owner:string
    take:snap_take_fn
    put:snap_put_fn

let ROLLBACK_MAX = 40  // ticks of history kept: two seconds
var snapshotters = []::Snapshotter  // not state
var rb_on = false  // not state: rollback on (lockstep turns it on for a match that asks)
var rb_tick = []::int  // not state: the ticks with a snapshot, oldest first
var rb_snap = []::string  // not state
var rb_ext = []::Cmd  // not state: the commands from outside the sim (orders and input, ours and the others'), by run tick
var rb_stepping = false  // not state
var rb_late = -1  // not state: the earliest tick a late input came for, -1 for none
var rb_out = []::Cmd  // not state: our own input records, for lockstep to send at once
var rb_rewinds = 0  // not state: rollbacks done, and ticks run again (for tests and stats)
var rb_resteps = 0  // not state
var rb_hash_every = 0  // not state: with rollback on, the hash at every tick a multiple of it, kept till it's confirmed
var rb_hashes = dictionary<int, int>(64)  // not state

// Issue an order now: it runs at order_run_tick(), after the earlier orders that run then, by (player, seq)
// (Commands.issue and take).
def issue_cmd(p:int, code:int, ids:[int], a:int, b:int, c:int, d:int, queue:int = 0):
    let cmd = Cmd { order_run_tick(), code, p, a, b, c, d, ids, next_seq[p] }
    cmd.queue = queue
    pending.push(cmd)
    next_seq[p]++
    if not rb_stepping: rb_outside(cmd)  // (#304: one the sim gives itself as it steps, an AI's, it gives again on a rewind)

// What player p holds now (#303, core/input), from this machine's frame code: sent as an input record, on the order
// stream, only when it changed; it applies at order_run_tick() like an order.
def input_set(p:int, axes:[int], buttons:int):
    if not input_changed(p, axes, buttons): return
    issue_cmd(p, CMD_INPUT, axes, buttons, 0, 0, 0)
    if rb_on:  // (#304: with rollback, our own input runs on the next tick here, and goes out to the others at once)
        let c = pending[pending.length - 1]
        c.run_tick = tick
        rb_out.push(c)

// When input issued now runs here: the next tick with rollback on (#304), else as an order does.
def input_run_tick() -> int: return if rb_on: tick else: order_run_tick()

// The pending orders that run now, in (player, seq) order.
def take_pending() -> [Cmd]:
    let keys = []::int
    for(pending) c, k:
        if c.run_tick == tick: keys.push((c.player << 40) | (c.seq << 20) | k)
    sort_ints(keys)
    let out = map(keys) key: pending[key & ((1 << 20) - 1)]
    pending = filter(pending): _.run_tick != tick
    return out

// ------------------------------------------------------------------ what addons put in core's steps (#264)
// An addon's module fills these at its top level: the arrays it keeps a slot a unit in (grown with the units), how a
// command runs, and the hash of the state it keeps. Not state: the program sets them up as it starts.

def unit_count_fn(n:int) -> void
def command_fn(c:Cmd) -> void
def hash_fn() -> int

class ScratchGrower:
    owner:string
    run:unit_count_fn

class CommandRunner:
    owner:string
    names:[string]  // the commands by code from 0 (the MCP's creel_order takes these names)
    run:command_fn

class Hasher:
    owner:string
    run:hash_fn

var scratch_growers = []::ScratchGrower  // not state
var command_runners = []::CommandRunner  // not state
var hashers = []::Hasher  // not state

// What an addon sizes or empties with a new map (its own per-cell arrays and terrain tables): run at the end of world_new.
def world_new_fn() -> void
class WorldMaker:
    owner:string
    run:world_new_fn
var world_makers = []::WorldMaker  // not state: filled at import (world_new_add)
def world_new_add(owner:string, run:world_new_fn): world_makers.push(WorldMaker { owner, run })

// More arrays with a slot a unit: `run` grows them to n.
def scratch_add(owner:string, run:unit_count_fn): scratch_growers.push(ScratchGrower { owner, run })

// What runs a command (the kit's orders, say), in place of core's: Lua's hooked orders only. names: its commands by
// code from 0.
def commands_set(owner:string, names:[string], run:command_fn): command_runners = [ CommandRunner { owner, names, run } ]

def command_names() -> [string]: return if command_runners.length: command_runners[0].names else: []::string

// The state's hash, in place of core's (an addon whose state is the match's: the strategy addon's covers all of it).
def state_hash_set(owner:string, run:hash_fn): hashers = [ Hasher { owner, run } ]

def command_run(c:Cmd):
    if c.code == CMD_INPUT:  // (#303: an input record, core's own)
        input_apply(c.player, c.ids, c.a)
        return
    if command_runners.length:
        let f = command_runners[0].run
        f(c)
    elif c.code >= HOOK_ORDER_BASE:
        hook_on_order(c.code, c.player, c.ids, c.a, c.b)

def state_hash() -> int:
    if hashers.length:
        let f = hashers[0].run
        return f()
    return core_state_hash()

// Core's own: the tick, the ids, every unit's and building's core columns, Lua's columns, bodies and control.
def core_state_hash() -> int:
    var h = FNV_START
    h = mix(h, tick)
    h = mix(h, next_id)
    if scene_index != 0: h = mix(h, scene_index)
    for(hook_unit_cols) col:
        for(col) v: h = mix(h, v)
    for(hook_player_cols) col:
        for(col) v: h = mix(h, v)
    for(hook_building_cols) col:
        for(col) v: h = mix(h, v)
    h = mix(h, u_x.length)
    for(core_unit_columns()) col:
        for(col) v: h = mix(h, v)
    h = mix(h, b_id.length)
    for(core_building_columns()) col:
        for(col) v: h = mix(h, v)
    for(unit_columns_added) a:  // (an addon's own columns, unless it hashes the whole state itself)
        let f = a.cols
        for(f()) col:
            for(col) v: h = mix(h, v)
    for(building_columns_added) a:
        let f = a.cols
        for(f()) col:
            for(col) v: h = mix(h, v)
    h = bodies_hash(h)
    return input_hash(control_hash(h))

// The scratch arrays grow with the units (training adds them).
def grow_scratch():
    let n = u_x.length
    for([ sp_items, sp_cell ]) a:
        while a.length < n: a.push(0)
    for(scratch_growers) g:
        let f = g.run
        f(n)

// ------------------------------------------------------------------ live scenes (#357)
// A match may keep several scenes live, on one clock: each has its own map, units, buildings, bodies and whatever the
// game keeps a scene. One is in the globals at a time (scene_now, its key), so everything written for one map works in
// it; the others are held whole. A tick runs its orders and the schedule once in each, in key order whichever is in,
// then the game's after-steps (scenes_after: what goes from one scene to another), then counts. It leaves in the scene
// it found, so each machine shows the one its player is in.
//
// The match's own state (MATCH_GLOBALS in build/globals: the tick, ids, orders, players, seed, input) isn't any scene's:
// all of them share it. The game's generated code holds the scenes (build/globals' scenes_source) and gives it here
// (scenes_set); a match that never opens a second scene runs as if none of this were here.
def scene_key_fn(key:int) -> void
def scene_keys_fn() -> [int]

class SceneKeeper:
    owner:string
    keys:scene_keys_fn   // the scenes held (not the one that's in), in any order
    hold:scene_key_fn    // hold the globals as scene `key`
    bring:scene_key_fn   // held scene `key` into the globals, no longer held
    part:scene_key_fn    // the globals' arrays copied, so filling the next scene leaves the one just held alone

var scene_keepers = []::SceneKeeper  // not state: filled at import (scenes_set)
var scene_afters = []::System  // not state: the same (scenes_after)
var scenes_stepped = false  // not state: every scene has run this tick (the after-steps are running)

def scenes_set(owner:string, keys:scene_keys_fn, hold:scene_key_fn, bring:scene_key_fn, part:scene_key_fn):
    scene_keepers = [ SceneKeeper { owner, keys, hold, bring, part } ]

// `run` once a tick, after every scene's schedule, whichever scene is in: it goes to the ones it needs (scene_to).
def scenes_after(name:string, owner:string, run:system_fn): scene_afters.push(System { name, owner, run })

// Every live scene's key, rising: the one that's in, and those held.
def scene_keys() -> [int]:
    var out = [ scene_now ]
    if scene_keepers.length:
        let f = scene_keepers[0].keys
        out = append(out, f())
    sort_ints(out)
    return out

def scene_live(key:int) -> bool: return key == scene_now or (find(scene_keys()): _ == key) >= 0

// Scene `key` into the globals, the one there held. It must be live.
def scene_to(key:int):
    if key == scene_now: return
    assert scene_live(key)
    let hold = scene_keepers[0].hold
    hold(scene_now)
    let bring = scene_keepers[0].bring
    bring(key)
    scene_now = key

// A new, empty scene, `key`, of w by h tiles. It's in from here on; the one that was in is held, live.
def scene_open(key:int, w:int, h:int):
    assert scene_keepers.length and not scene_live(key)
    let hold = scene_keepers[0].hold
    hold(scene_now)
    let part = scene_keepers[0].part
    part(key)
    scene_now = key
    scene_new(w, h, [])

// Runs f with each live scene in, in key order, and leaves in the one that was.
def scenes_each(f):
    let shown = scene_now
    for(scene_keys()) key:
        scene_to(key)
        f()
    scene_to(shown)

// How much detail a scene runs at (#357): `every`, asked in each scene each tick, gives 0 or 1 for all of it, the whole
// schedule every tick, or n for roughly: the scene puts its ticks off (scene_lag) and runs n of them at once, or what
// it owes sooner: when something in it is due, it's wanted in full again, or bodies are carried in or out. Those run from one thing due to the next:
// the end of a body's leg or life (core's bodies_due), or the next tick the game's own `due` names (-1: none). The bodies
// go straight there, touching nothing (core's bodies_coast), then the game's `run` does what's due, with `tick` set to
// that tick. Nothing depends on how the ticks are parcelled, so one step of n leaves what n steps of one would: two
// machines may take different n and still have the same scene once both are up to date (scenes_level).
//
// `run` must keep to that: act only on what's due at its tick, never "once a call". And in a match over a network
// `every` says whether it's rough or in full from the match's state, never from what this machine shows.
def rough_every_fn() -> int
def rough_due_fn() -> int
def rough_run_fn() -> void
class SceneRough:
    owner:string
    every:rough_every_fn
    due:rough_due_fn
    run:rough_run_fn
var scene_roughs = []::SceneRough  // not state: filled at import (scenes_rough)
def scenes_rough(owner:string, every:rough_every_fn, due:rough_due_fn, run:rough_run_fn):
    scene_roughs = [ SceneRough { owner, every, due, run } ]

// How roughly the scene that's in runs now: 0 or 1, in full.
def scene_rough() -> int:
    if not scene_roughs.length: return 0
    let f = scene_roughs[0].every
    return f()

// The next tick after `since` something's due in the scene that's in, or MAX_DUE for never.
let MAX_DUE = 1 << 40
def scene_due(since:int) -> int:
    let due = scene_roughs[0].due
    var next = MAX_DUE
    for([ bodies_due(since), due() ]) d: if d >= 0: next = min(next, max(d, since + 1))
    return next

// The scene that's in runs the ticks it owes, up to tick `to`.
def scene_catch_up(to:int):
    if scene_lag == 0: return
    let was = tick
    tick = to - scene_lag
    scene_lag = 0
    let run = scene_roughs[0].run
    while tick < to:
        let next = min(to, scene_due(tick))
        bodies_coast(tick, next - tick)
        tick = next
        run()
    tick = was

// Whether id is a body, unit or building of the scene that's in.
def scene_has(id:int) -> bool: return entity_what(id) != E_NONE

// Every scene brought up to date between ticks: to save the match, show it, or check its hash against another machine's.
def scenes_level():
    if scene_roughs.length: scenes_each(): scene_catch_up(tick)

// Bodies `ids` of the scene that's in go to live scene `key`, as they are: their ids, columns, seats, and attachments to
// each other. What the game keeps for them is the game's to carry; it leaves in the scene it found. Both are brought up to date
// first; a leg a body was on stays behind.
def scene_carry(ids:[int], key:int):
    guard key != scene_now: return
    let upto = if scenes_stepped: tick + 1 else: tick
    scene_catch_up(upto)
    let going = filter(ids): body_index(_) >= 0
    let rows = map(going) id: map(body_columns()) col: col[body_index(id)]
    let ents = filter(ctrl_ent.length) k: exists(going) id: id == ctrl_ent[k]
    let ent_rows = map(ents) k: [ ctrl_ent[k], ctrl_player[k] ]
    let rides = filter(at_child.length) k: (exists(going) id: id == at_child[k]) and (exists(going) id: id == at_parent[k])
    let ride_rows = map(rides) k: [ at_child[k], at_parent[k], at_dx[k], at_dy[k] ]
    for(going) id: body_drop(id)
    let was = scene_now
    scene_to(key)
    scene_catch_up(upto)
    for(rows) row:
        let _found, at = binary_search(bd_id, row[0])  // (bodies stay in id order, whoever's here already)
        for(body_columns()) col, c: col.insert(at, row[c])
    for(ent_rows) r:
        ctrl_ent.push(r[0])
        ctrl_player.push(r[1])
    for(ride_rows) r: for([ at_child, at_parent, at_dx, at_dy ]) col, c: col.push(r[c])
    scene_to(was)

// The match's hash over every live scene: `one` is a scene's own. The same whichever is in; with one scene, its own.
def scenes_hash(one:hash_fn) -> int:
    let keys = scene_keys()
    if keys.length == 1: return one()
    var h = FNV_START
    scenes_each():
        h = mix(mix(mix(h, scene_now), scene_lag), one())
    return h

// World.step, for the systems ported: commands, training, jobs, combat, fog, map changes,
// flow-field solves, moves, separation.
def step():
    // (on any tick: an order runs on its tick, a turn's start unless the match set order_turns to 0)
    if rb_on: rb_keep()  // (#304: before this tick's commands are taken, so a rewind to it runs them again)
    let now = []::Cmd
    while next_cmd < cmds.length and cmds[next_cmd].run_tick == tick:
        now.push(cmds[next_cmd])
        next_cmd++
    if pending.length: for(take_pending()) c: now.push(c)
    step_cmds(now)

// A tick, with the commands that run on it.
def step_cmds(now:[Cmd]):
    events.remove_range(0, events.length)  // (World.step: the last tick's events go)
    rb_stepping = rb_on
    stepping = true
    if not schedule_set: sim_schedule()
    scenes_each():
        if scene_lag > 0 and (exists(now) c: not c.ids.length or exists(c.ids) id: scene_has(id)): scene_catch_up(tick)
        for(now) c: command_run(c)  // (with several scenes live, each has the tick's orders: one acts where its ids are)
        let rough = scene_rough()
        if rough <= 1:
            scene_catch_up(tick)
            schedule_run()
        else:
            scene_lag++
            if scene_lag >= rough or scene_due(tick + 1 - scene_lag) <= tick + 1: scene_catch_up(tick + 1)
    scenes_stepped = true
    for(scene_afters) a:
        let f = a.run
        f()
    scenes_stepped = false
    rb_stepping = false
    stepping = false
    tick++
    if rb_on and rb_hash_every > 0 and tick % rb_hash_every == 0: rb_hashes.set(tick, state_hash())

// ------------------------------------------------------------------ rollback (#304)
// So a player's own input never waits on a peer: it runs here on the next tick, and the others' input is taken to be
// what they held last (input state stays held) until theirs comes. One that comes for a tick already run means the guess
// was wrong: the sim goes back to that tick's snapshot and runs forward again to now, with it (rb_rewind), inside the
// frame. Orders keep lockstep's delay and are never late. The game says how to snapshot its whole state (rollback_set);
// a snapshot is taken before every tick for the last ROLLBACK_MAX ticks. Events of the ticks run again are dropped
// (the game heard them once already); only the last tick's are left. None of this is state.
def rollback_set(owner:string, take:snap_take_fn, put:snap_put_fn): snapshotters = [ Snapshotter { owner, take, put } ]

// Rollback on or off (the history goes either way).
def rollback_on(on:bool):
    rb_on = on and snapshotters.length > 0
    rb_tick = []
    rb_snap = []
    rb_ext = []
    rb_late = -1
    rb_out = []

def rb_keep():
    let f = snapshotters[0].take
    rb_tick.push(tick)
    rb_snap.push(f())
    while rb_tick.length > ROLLBACK_MAX:
        rb_tick.remove(0)
        rb_snap.remove(0)
    if rb_ext.length: rb_ext = filter(rb_ext) c: c.run_tick >= rb_tick[0]

// A command from outside the sim, onto pending (issue_cmd's, or one that came from another machine, lockstep's): kept
// while rollback is on, so a rewind past the time it came still has it.
def rb_outside(c:Cmd):
    if rb_on: rb_ext.push(c)

def rb_has(cs:[Cmd], c:Cmd) -> bool: return exists(cs) x: rb_same(x, c)

def rb_same(a:Cmd, b:Cmd) -> bool:
    return a.player == b.player and a.seq == b.seq and a.code == b.code and a.run_tick == b.run_tick and a.a == b.a

// An input record that came for a tick already run: kept for the rewind. False if it's older than the history.
def rb_input(c:Cmd) -> bool:
    if not rb_tick.length or c.run_tick < rb_tick[0]: return false
    rb_ext.push(c)
    rb_late = if rb_late < 0: c.run_tick else: min(rb_late, c.run_tick)
    return true

// Back to the earliest tick a late input came for, and forward again to now with it.
def rb_rewind():
    if rb_late < 0: return
    let to = tick
    let k = find(rb_tick): _ == rb_late
    rb_late = -1
    if k < 0: return
    // Back to it, with what came from outside the sim for then or later (orders and input, ours and the others', the
    // late one too), run already or still to run: the snapshot's pending has those that came before it, and the sim
    // gives its own again as it steps.
    let back = rb_tick[k]
    let f = snapshotters[0].put
    f(rb_snap[k])
    tick = back
    for(rb_ext) c:
        if c.run_tick >= back:
            if not rb_has(pending, c): pending.push(c)
            next_seq[c.player] = max(next_seq[c.player], c.seq + 1)
    rb_tick.truncate(k)
    rb_snap.truncate(k)
    while tick < to:
        step()
        rb_resteps++
    rb_rewinds++

// Core's systems (#264), in World.step's order: Lua's hooks, the spatial index, the tile map, movement, bodies. Then the
// addons the program imported install theirs, in import order (the strategy addon's around these, the fog addon's after the
// kit's "match"). A game adds its own, or takes one out, after this and before the first tick.
var units_before_fight = 0  // unit_changes before healing and fighting: the spatial index is rebuilt if they changed it

def sim_schedule():
    schedule_set = true
    schedule_add("grow_scratch", "core"): grow_scratch()
    schedule_add("lua_tick", "core"): hook_tick()
    schedule_add("grow_scratch_born", "core"): grow_scratch()  // (a lamb born in a pen)
    schedule_add("spatial", "core"):
        spatial_build()
        units_before_fight = unit_changes
    schedule_add("lua_unit_tick", "core"):
        if hook_tick_types.length:
            for(u_kind) k, i:
                if contains(hook_tick_types, k): hook_unit_tick(i)
    schedule_add("spatial_after_deaths", "core"):
        if unit_changes != units_before_fight: spatial_build()
    schedule_add("trace_start", "core"): trace("start")
    schedule_add("map_sync", "core"): sync_map()
    schedule_add("paths", "core"): solve_queued()
    schedule_add("bodies", "core"): bodies_tick()
    schedule_add("attachments", "core"): attachments_tick()
    installs_run()  // (the addons the program imported: the strategy addon, then the fog addon's after "match")

var trace_tick = -1

def unit_line(i:int) -> string:
    if unit_lines.length:
        let f = unit_lines[0].run
        return f(i)
    return concat_string(map(core_unit_columns()) col: string(col[i]), " ")

// Every unit's fields at the start of the tick's moves, after them and after separation (export.gd's trace:<tick>).
def trace(what:string):
    if tick != trace_tick: return
    for(u_x.length) i: print "{what} {unit_line(i)}"

def zeros(n:int) -> [int]: return map(n): 0

// An empty world of w by h tiles for `players` players, each on its own team, with no scenario file: one terrain
// ("ground"), every cell open, nothing standing anywhere. A game that isn't built from a map (ships in open space, a
// board, an arena) starts here and spawns its bodies; the strategy addon's start_world loads a whole scenario instead.
def world_new(w:int, h:int, players:int):
    for(unit_columns()) col: col.remove_range(0, col.length)
    for(building_columns()) col: col.remove_range(0, col.length)
    for(body_columns()) col: col.remove_range(0, col.length)
    for([ ctrl_by, ctrl_owner, ctrl_ent, ctrl_player, at_child, at_parent, at_dx, at_dy, shots, field_keys, field_queue, in_axes, in_buttons ]) col:
        col.remove_range(0, col.length)
    input_resend()
    u_orders = []
    u_mount = []
    u_inside = []
    b_queue = []
    b_inside = []
    hook_unit_cols = []
    hook_player_cols = []
    hook_building_cols = []
    field_vals = []
    cmds = []
    next_cmd = 0
    pending = []
    tick = 0
    next_id = 0
    bodies_made = 0
    bd_touching = []
    for(leg_columns()) col: col.remove_range(0, col.length)
    scene_lag = 0
    winner = -1
    scene_index = 0
    unit_changes++
    W = w
    H = h
    let cells = W * H
    num_players = players
    teams = map(players) p: p
    lane_base = map(players): 0
    defeated = map(players): 0
    lost = map(players): 0
    walks = [ map(cells): 1 ]
    speed_pct = [ map(cells): 100 ]
    speed_row = [ [ 100 ] ]  // (its one terrain at full speed, so an area set on it has a speed to scale, #343)
    terrain = zeros(cells)
    occupied = zeros(cells)
    walk_over = zeros(cells)
    cliff = zeros(cells)
    ramp = zeros(cells)
    level = zeros(cells)
    deck = zeros(cells)
    high = zeros(cells)
    opaque = zeros(cells)
    pass_team = zeros(cells)
    nav_area = []  // (no navigation areas till the game sets one: the kinds, area_*, are its rules and stay, #343)
    step_s = []
    step_d = []
    tr_walk = [ 1 ]
    tr_move = [ (1 << NUM_CLASSES) - 1 ]
    tr_opaque = [ 0 ]
    tr_names = [ "ground" ]
    if ring.length < RING:
        for(RING - ring.length): ring.push([]::int)
    spatial_clear()
    fresh_at = zeros(cells)
    grow_scratch()
    make_room()
    make_chunks()
    next_seq = map(players): 0
    for(world_makers) maker:
        let f = maker.run
        f()

// A scene change inside the running match (#282): a fresh map of w by h tiles, as world_new makes one, with every unit,
// building and body gone but the bodies in `keep`, which stay as they are (their ids, columns, contacts, seats and
// attachments to each other). The run goes on: the tick, the recorded and pending orders, the next id, the players and
// their teams, the seed and the grants. `scene_index` counts the changes and an EV_SCENE event says so (a: the new count).
// What a scene is, what's in it and what carries over are the game's: it calls this, then spawns the new scene.

def scene_new(w:int, h:int, keep:[int]):
    let kept = filter(bd_id.length) j: bd_alive[j] != 0 and (find(keep): _ == bd_id[j]) >= 0
    let rows = map(body_columns()) col: map(kept) j: col[j]
    let ids = map(kept) j: bd_id[j]
    def is_kept(id:int) -> bool: return (find(ids): _ == id) >= 0
    let touching = filter(bd_touching) t: is_kept(t >> 32) and is_kept(t & 0xFFFFFFFF)
    let seats = filter(ctrl_ent.length) k: is_kept(ctrl_ent[k])
    let seat_ent = map(seats) k: ctrl_ent[k]
    let seat_player = map(seats) k: ctrl_player[k]
    let rides = filter(at_child.length) k: is_kept(at_child[k]) and is_kept(at_parent[k])
    let ride_rows = map([ at_child, at_parent, at_dx, at_dy ]) col: map(rides) k: col[k]
    let legs = filter(lg_id.length) k: is_kept(lg_id[k])
    let leg_rows = map(leg_columns()) col: map(legs) k: col[k]
    let grant_by = copy(ctrl_by)
    let grant_owner = copy(ctrl_owner)
    let held = [ copy(in_axes), copy(in_buttons) ]  // (#303: what the players hold carries into the new scene)
    let run = [ tick, next_id, next_cmd, bodies_made, winner, scene_index ]
    let run_cmds = cmds
    let run_pending = pending
    let run_seq = next_seq
    let run_teams = teams
    let run_lanes = lane_base
    let run_defeated = defeated
    let run_lost = lost
    world_new(w, h, num_players)
    for(body_columns()) col, c:
        for(rows[c]) v: col.push(v)
    for(touching) t: bd_touching.push(t)
    for(seat_ent) e, k:
        ctrl_ent.push(e)
        ctrl_player.push(seat_player[k])
    for([ at_child, at_parent, at_dx, at_dy ]) col, c:
        for(ride_rows[c]) v: col.push(v)
    for(leg_columns()) col, c: for(leg_rows[c]) v: col.push(v)
    for(grant_by) p, k:
        ctrl_by.push(p)
        ctrl_owner.push(grant_owner[k])
    for([ in_axes, in_buttons ]) col, c:
        for(held[c]) v: col.push(v)
    tick = run[0]
    next_id = run[1]
    next_cmd = run[2]
    bodies_made = run[3]
    winner = run[4]
    cmds = run_cmds
    pending = run_pending
    next_seq = run_seq
    teams = run_teams
    lane_base = run_lanes
    defeated = run_defeated
    lost = run_lost
    scene_index = run[5] + 1
    if events_on: events.push(Event { EV_SCENE, scene_index, 0, 0, 0, 0, 0 })

// Roomy and tight grids per lane (SimMap.roomy_grid), worked out at the start; refresh keeps them.
def make_room():
    room_cw = (W + ROOM_CHUNK - 1) / ROOM_CHUNK
    roomy = []  // (a new world's: not the last one's lanes, then these after them)
    tight = []
    for(walks.length) k: add_room(k)

// Lane k's roomy and tight grids, from its walk grid as it stands (a lane made later: a team's pass cells').
def add_room(k:int):
    let ch = (H + ROOM_CHUNK - 1) / ROOM_CHUNK
    let g = walks[k]
    let room = zeros(W * H)
    let tg = zeros(room_cw * ch)
    for(W * H) c:
        let cx = c % W
        let cy = c / W
        var ok = cx > 0 and cy > 0 and cx < W - 1 and cy < H - 1
        if ok:
            for(3) dy:
                for(3) dx:
                    if g[(cy - 1 + dy) * W + cx - 1 + dx] == 0: ok = false
        room[c] = if ok: 1 else: 0
        if not ok: tg[(cy / ROOM_CHUNK) * room_cw + cx / ROOM_CHUNK]++
    roomy.push(room)
    tight.push(tg)

