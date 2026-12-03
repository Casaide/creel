// Core alone, headless: a game with no addon at all (no strategy addon, no fog) starts an empty world, spawns bodies, steps,
// hashes the same twice and ends a match. ../../../check.sh runs it.
//   lobster test_bare.lobster
import sim_modules

var fails = 0
var passes = 0

def check(ok:bool, what:string):
    if ok: passes++
    else:
        fails++
        print "FAIL: {what}"

def run(ticks:int) -> int:
    world_new(64, 48, 2)
    body_spawn(0, 1, 10000, 10000, 120, 0, 500, 0, 1, 1, 0)
    body_spawn(1, 1, 40000, 10000, -120, 0, 500, 0, 1, 1, 0)
    for(ticks): step()
    return state_hash()

world_new(64, 48, 2)
check(W == 64 and H == 48 and num_players == 2 and teams[1] == 1, "an empty world: {W} by {H}, {num_players} players")
check(u_id.length == 0 and b_id.length == 0, "nothing standing on it")
check(unit_column_names().length == UNIT_COLUMN_NAMES.length and building_column_names().length == BUILDING_COLUMN_NAMES.length,
      "a unit and a building have core\'s columns alone, no addon\'s (#272)")
check((find(unit_column_names()): _ == "carry") < 0 and (find(unit_column_names()): _ == "task") < 0 and (find(unit_column_names()): _ == "foe") < 0,
      "no carrying, tasks or foes without the strategy addon (#272, #273)")
let a = body_spawn(0, 1, 10000, 10000, 100, 0, 500, 0, 1, 1, 0)
check(a > 0 and bd_id.length == 1, "a body spawns: {a}")
let t0 = tick
for(10): step()
check((find(schedule_lines()): starts_with(_, "move")) < 0 and (find(schedule_lines()): _ == "bodies (core)") >= 0,
      "core\'s tick moves bodies, not RTS units: formations are the kit\'s (#273)")
check(tick == t0 + 10, "it steps: tick {tick}")
let bi = body_index(a)
check(bi >= 0 and bd_x[bi] == 11000, "the body moved with its velocity: {if bi >= 0: bd_x[bi] else: -1}")
let h1 = run(200)
let h2 = run(200)
check(h1 == h2, "the same run hashes the same: {h1} {h2}")
check(run(201) != h1, "another tick hashes differently")
check(command_names().length == 0, "no commands from an addon: {command_names()}")
check(end_match(0) and winner == 0, "a match ends")

print "test_bare: {passes} passed, {fails} failed"
