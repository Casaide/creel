// Several scenes live in one match (#357), headless: they all run on one clock, bodies go between them, and nothing
// depends on which is shown. ../../../check.sh runs it.
//   lobster test_scenes.lobster
import sim_modules
import scenes_state
import gen_scenes

var fails = 0
var passes = 0

def check(ok:bool, what:string):
    if ok: passes++
    else:
        fails++
        print "FAIL: {what}"

// (core's systems alone: a world with no scenario has nothing for the strategy addon's)
sim_schedule()
systems = filter(systems): _.owner == "core"

scenes_set("test", fn(): scenes_held_keys(), fn(key): scene_hold(key), fn(key): scene_bring(key), fn(key): scene_part(key))

check(read_file("scenes_state.lobster", 1) == scenes_state_source(), "scenes_state.lobster is up to date (run gen_scenes.lobster)")

def x_of(id:int) -> int: return bd_x[body_index(id)]
def all_hash() -> int: return scenes_hash(fn(): core_state_hash())

// ---- one scene: as it was before there could be more
world_new(20, 20, 2)
let a = body_spawn(0, 30, 1000, 1000, 10, 0, 300, -1, 0, 0, 0)
step()
check(scene_keys().length == 1 and all_hash() == core_state_hash(), "one scene: the match\'s hash is its own")

// ---- two
let was_x = x_of(a)
scene_open(7, 30, 40)
check(scene_now == 7 and W == 30 and H == 40 and bd_id.length == 0, "a new scene is in, its own size, empty")
check(tick == 1 and num_players == 2, "on the match\'s clock, with its players")
let b = body_spawn(1, 31, 5000, 5000, 0, 20, 300, -1, 0, 0, 0)
check(b > a, "no two bodies of the match share an id, whichever scene they\'re in")
check(scene_keys().length == 2 and scene_live(0) and scene_live(7) and not scene_live(3), "both are live")
for(10): step()
check(scene_now == 7 and bd_y[body_index(b)] == 5000 + 200 and body_index(a) < 0, "a tick ends in the scene it began in")
check(tick == 11, "and the clock counts it once")
scene_to(0)
check(W == 20 and x_of(a) == was_x + 100 and body_index(b) < 0, "the scene that wasn\'t in went on too")

// ---- which one is in changes nothing
let h0 = all_hash()
scene_to(7)
check(all_hash() == h0 and scene_now == 7, "the hash is the same whichever is in")

// ---- orders reach the scene their ids are in
var ran = 0
commands_set("test", [ "push" ]) c:
    for(c.ids) id:
        let j = body_index(id)
        if j >= 0:
            bd_vx[j] = c.a
            ran++
order_turns = 0
issue_cmd(0, 0, [ a ], 50, 0, 0, 0)
for(2): step()
scene_to(0)
check(ran == 1 and bd_vx[body_index(a)] == 50, "an order acts once, where its body is")

// ---- bodies go between scenes
let rider = body_spawn(0, 33, 0, 0, 0, 0, 0, -1, 0, 0, 0)
let late = body_spawn(0, 34, 0, 0, 0, 0, 0, -1, 0, 0, 0)
check(attach(rider, late, 100, 0), "one rides another")
set_controller(late, 1)
scene_to(7)
let c7 = body_spawn(1, 35, 0, 0, 0, 0, 0, -1, 0, 0, 0)
scene_to(0)
scene_carry([ late, rider ], 7)
check(scene_now == 0 and body_index(late) < 0 and body_index(rider) < 0 and at_child.length == 0 and ctrl_ent.length == 0, "they leave with their seats and attachments")
scene_to(7)
check(body_index(late) >= 0 and attached_to(rider) == late and may_command(1, late, 0) and not may_command(0, late, 0), "and arrive with them")
check(not (exists(bd_id.length - 1) k: bd_id[k] > bd_id[k + 1]) and body_index(c7) >= 0, "among those already there, in id order")

// ---- what goes between them, after them all
var after = 0
scenes_after("count", "test"): after++
step()
check(after == 1, "an after-step runs once a tick, not once a scene")

// ---- roughly
var rough_n = 5
def no_rule(): pass()
scenes_rough("test", fn(): (if scene_now == 7: rough_n else: 0), fn(): -1, fn(): no_rule())
scenes_level()
scene_to(7)
let y0 = bd_y[body_index(b)]
for(4): step()
check(bd_y[body_index(b)] == y0 and scene_lag == 4, "a rough scene puts its ticks off")
step()
check(bd_y[body_index(b)] == y0 + 100 and scene_lag == 0, "and runs them at once")
scene_to(0)
let x1 = x_of(a)
step()
check(x_of(a) == x1 + 50, "while another runs in full")
scene_carry([ a ], 7)
scene_to(7)
check(scene_lag == 0 and bd_y[body_index(b)] == y0 + 120 and body_index(a) >= 0, "a scene is brought up to date before a body comes in")

// ---- n ticks at once is n ticks one by one
// (bodies on timed legs that turn at their ends, others coasting and running out, and a rule of the game's on a timer)
var next_rule = 0
var arrivals = 0
def corners(id:int): body_leg(id, 1000 + (tick * 7919 + id * 104729) % 30000, 1000 + (tick * 6101 + id * 1299709) % 30000, 11 + (tick + id) % 97)
def rough_rule():
    for(bd_id) id, j:
        if bd_kind[j] == 40 and leg_of(id) < 0:
            arrivals++
            corners(id)
    if tick == next_rule:
        next_rule += 37
        body_spawn(1, 41, 9000, 9000, tick % 13 - 6, 5, 50, 23 + tick % 30, 0, 0, 0)
def travelled(n:int, ticks:int) -> int:
    scenes_clear()
    world_new(40, 40, 2)
    rough_n = n
    next_rule = 10
    arrivals = 0
    scenes_rough("test", fn(): (if scene_now == 7: rough_n else: 0), fn(): next_rule, fn(): rough_rule())
    scene_open(7, 40, 40)
    for(6) k: corners(body_spawn(1, 40, 3000 * (k + 1), 5000, 0, 0, 300, -1, 0, 0, 0))
    for(ticks): step()
    scenes_level()
    return mix(all_hash(), arrivals)
let ones = travelled(2, 1003)
check(arrivals > 60, "the travellers turned many times ({arrivals})")
for([ 3, 20, 77, 1000, 5000 ]) n: check(travelled(n, 1003) == ones, "steps of {n} leave what steps of 2 do")

// (and a leg run in full, tick by tick, is the same leg)
def one_leg(n:int) -> int:
    scenes_clear()
    world_new(40, 40, 2)
    rough_n = n
    scenes_rough("test", fn(): rough_n, fn(): -1, fn(): no_rule())
    let id = body_spawn(1, 40, 3000, 5000, 0, 0, 300, -1, 0, 0, 0)
    body_spawn(1, 41, 100, 100, 7, 3, 50, 33, 0, 0, 0)
    body_leg(id, 17003, 9001, 91)
    var h = 0
    for([ 20, 47, 40 ]) t:
        for(t): step()
        scenes_level()
        h = mix(h, all_hash())
    check(bd_x[0] == 17003 and bd_y[0] == 9001 and bd_vx[0] == 0 and lg_id.length == 0, "a leg ends where it was going, still")
    return h
check(one_leg(1) == one_leg(16), "a leg run in full matches one run roughly, on the way and at its end")
scenes_rough("test", fn(): 0, fn(): -1, fn(): no_rule())

// ---- two machines that show different scenes agree
def played(show:int) -> int:
    scenes_clear()
    world_new(20, 20, 2)
    body_spawn(0, 30, 1000, 1000, 10, 0, 300, 60, Q_BODIES, 0, 0)
    body_spawn(1, 30, 3000, 1000, -10, 0, 300, -1, Q_BODIES, 1, 0)
    scene_open(7, 20, 20)
    body_spawn(1, 31, 5000, 5000, 7, 3, 300, -1, 0, 0, 0)
    scene_to(show)
    for(100): step()
    return all_hash()
check(played(0) == played(7), "the same match, whichever scene a machine shows")

print "test_scenes: {passes} passed, {fails} failed"
