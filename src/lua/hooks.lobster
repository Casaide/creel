// ------------------------------------------------------------------ Lua's hook points, and the API's dispatch (#264)
// What runs a pack's Lua for the sim and the view: loading the packs as a match starts (lua_declare), the budgets, the
// hooks every game has (on_tick, on_unit_tick, on_hit, on_hurt, on_death, on_order, task_name), and a pack's tests'
// state. The functions a pack calls come first from an addon's base (the strategy addon's u_task, b_hold ...: lua_base_set)
// and then from lua_ext_add's (lua/core_api), in that order of ids.

import lua.lua
import lua.process
import lua.core_api

var lua_read_only = false
var lua_bots = []::int  // per player: 1 when a bot plays it this tick. The harness sets it before each step (match_loop's
                        // sim_run by the rule it runs the bots by); derived, the same on every machine, never saved (#255)

// A pack's tests (testkit/pack_tests): what the phase that's running asked for, read by the runner when it returns.
var lua_testing = false          // a test's phase is running: the test functions answer
var lt_wait = 0                  // ticks to run before the next phase (or at most, waiting for an event)
var lt_until = -1                // the event kind it waits for (-1: none), and its a, b, c (LV_NIL: any)
let lt_until_abc = [ 0, 0, 0 ]
let lt_until_set = [ false, false, false ]
var lt_failed = []::string       // what expect() found wrong
var lt_keep_names = []::string   // keep(name, v): what a test carries from one phase to the next
var lt_keep_vals = []::int
var lt_rets = []::int            // a test function's results (lua_api_call)

var hook_view = false  // the view is asking a hook (the placement preview, the panel): it may only read, and a failure
                       // there mustn't change the sim (it runs on one machine). Not the match's state.
var lua_on = false  // a pack has Lua: the hooks below have something to call
var lua_test_id = ""                 // a pack's tests, loaded after the packs while they run (testkit/pack_tests)
var lua_test_files = []::string
var lua_test_sources = []::string
var lua_rules = jobj()  // the rules the packs' Lua last loaded with: a new match or a loaded save loads it again
let L_BUDGET_TICK = 4000000  // a pack's steps in one tick, all its calls together
let L_BUDGET_VIEW = 100000   // a call the view makes (the placement preview, the panel)

def lua_call_fn(id:int, a:[int]) -> void
def lua_consts_fn() -> void

class LuaBase:
    owner:string
    names:[string]
    call:lua_call_fn

class LuaConsts:
    owner:string
    run:lua_consts_fn

var lua_bases = []::LuaBase  // not state: what the program's addons gave
var lua_consts_from = []::LuaConsts  // not state

// The first functions a pack's Lua has, by id from 0, and what runs them (an addon's: the strategy addon's).
def lua_base_set(owner:string, names:[string], call:lua_call_fn): lua_bases = [ LuaBase { owner, names, call } ]

// The constants a pack's Lua sees (l_consts, l_const_vals), set as a match starts.
def lua_consts_set(owner:string, run:lua_consts_fn): lua_consts_from = [ LuaConsts { owner, run } ]

def lua_base_names() -> [string]: return if lua_bases.length: lua_bases[0].names else: []::string

def lua_consts_run():
    if lua_consts_from.length:
        let f = lua_consts_from[0].run
        f()
    else:
        l_consts = [ "TICK_HZ", "HOOK_ORDER_BASE" ]
        l_const_vals = map([ TICK_HZ, HOOK_ORDER_BASE ]) v: lv_int(v)

// A call from Lua by id: the base's, then lua_ext_add's.
def lua_api_call(id:int, a:[int]):
    let nb = lua_base_names().length
    if id < nb:
        let f = lua_bases[0].call
        f(id, a)
        return
    let e = lua_exts[id - nb]
    if lua_read_only and e.writes:
        lua_fail("{e.name}: this hook only reads (it isn\'t the sim)")
        return
    let f = e.run
    f(a)

def lt_r_int(n:int): lt_rets.push(lv_int(n))

// The pack stopped in the sim: noted in the match's state (saved and hashed), so it stays stopped through a save.
def lx_note_stop(pk:LPack):
    if pk.error == "" or (find(hook_stopped) id: id == pk.id) >= 0: return
    hook_stopped.push(pk.id)
    hook_stopped_why.push(pk.error)

// A pack's files or sources with Creel's process library first (lua/process).
def with_process(xs:[string], first:string) -> [string]:
    let out = [ first ]
    for(xs) x: out.push(x)
    return out

// As a match starts (the game's hook_declare): every pack's Lua runs, the game's first, and is then read-only. A pack
// the match's state says stopped stays stopped (a loaded save).
// Lua's functions by id: the base's (an addon's whole API), then the extensions'. An extension whose name the base has
// already (core's tick beside the strategy addon's) is there by id but not by name: the base's keeps it, so a game's packs
// call what they always called.
def lua_api_names() -> [string]:
    let base = lua_base_names()
    return append(base, map(lua_exts) e: if (find(base): _ == e.name) >= 0: "(" + e.name + ")" else: e.name)

def lua_declare() -> void:
    lua_core_api()
    l_api_names = lua_api_names()
    lua_reset()
    lua_consts_run()
    lua_rules = su_rules
    lua_on = false
    for(lib_packs) p:
        pack_lua(p)
        if p.lua_files.length:
            lua_on = true
            let files = map(p.lua_files) f: p.id + "/hooks/" + f
            lua_load_pack(p.id, with_process(files, LUA_PROCESS_FILE), with_process(p.lua_sources, LUA_PROCESS))
            let pk = top(l_packs)
            let was = find(hook_stopped) id: id == p.id
            if was >= 0: pk.error = hook_stopped_why[was]
            else: lx_note_stop(pk)
    if lua_test_files.length:  // (a pack's tests, last: testkit/pack_tests)
        lua_on = true
        lua_load_pack(lua_test_id, with_process(lua_test_files, LUA_PROCESS_FILE), with_process(lua_test_sources, LUA_PROCESS))
    if lua_on: events_on = true  // (a pack may read this tick's events: they're there whoever else reads them)
    lua_freeze()

// The packs' Lua for this match: loaded again if the rules aren't the ones it loaded with (a save was loaded). Never
// from the view: it waits for the sim's next call.
def lua_fresh() -> bool:
    if lua_rules != su_rules:
        if hook_view: return false
        lua_declare()
    return lua_on

// The packs that stopped, and why (a load error, a run-time error or the step budget).
def lua_errors() -> [string]:
    let out = []::string
    for(l_packs) pk:
        if pk.error != "": out.push("{pk.id}: {pk.error}")
    return out

// Calls f in pack pk for a hook. From the sim: within its call's and its tick's budget, and a failure stops the pack
// (noted in the match's state). From the view (hook_view: the placement preview, the panel): read-only, a small budget,
// and a failure is only logged: the view runs on one machine, and mustn't change what the sim does on it.
def lua_hook_run(pk:LPack, f:int, args:[int]) -> bool:
    if hook_view:
        let ro = lua_read_only
        lua_read_only = true
        l_view = true
        let ok = lua_run(pk, f, args, L_BUDGET_VIEW)
        l_view = false
        lua_read_only = ro
        return ok
    if ldepth == 0 and pk.at != tick:
        pk.at = tick
        pk.spent = 0
    let ok = lua_run(pk, f, args, min(L_BUDGET_CALL, L_BUDGET_TICK - pk.spent))
    if not ok: lx_note_stop(pk)
    return ok

// Calls each pack's `name` that it defines, in load order; then the region ends.
// (The callback gets each call's results, before they go.)
def lua_each(name:string, args:[int], got):
    for(l_packs) pk:
        let f = lua_hook_fn(pk, name)
        if f != LV_NIL:
            if lua_hook_run(pk, f, args): got(rets)
    lua_region_end()

def lua_tick():
    if not lua_fresh(): return
    lua_each("on_tick", []::int) r:
        pass()

def lua_unit_tick(i:int):
    if not lua_fresh(): return
    lua_each("on_unit_tick", [ lv_int(i) ]) r:
        pass()

def lua_on_hit(by:int, target:int, damage:int) -> int:
    if not lua_fresh(): return damage
    var d = damage
    for(l_packs) pk:
        let f = lua_hook_fn(pk, "on_hit")
        if f != LV_NIL and lua_hook_run(pk, f, [ lv_int(by), lv_int(target), lv_int(d) ]):
            if rets.length and lv_is_int(rets[0]): d = rets[0] >> 3
    lua_region_end()
    return d

def lua_on_hurt(target:int, by:int):
    if not lua_fresh(): return
    lua_each("on_hurt", [ lv_int(target), lv_int(by) ]) r:
        pass()

def lua_on_death(i:int, killer:int):
    if not lua_fresh(): return
    lua_each("on_death", [ lv_int(i), lv_int(killer) ]) r:
        pass()

def lua_on_order(code:int, p:int, ids:[int], x:int, y:int):
    if not lua_fresh(): return
    for(l_packs) pk:
        let f = lua_hook_fn(pk, "on_order")
        if f != LV_NIL:
            let list = lua_list(map(ids) v: lv_int(v))
            lua_hook_run(pk, f, [ lv_int(code), lv_int(p), list, lv_int(x), lv_int(y) ])
    lua_region_end()

// What the panel says unit slot i is doing, when a pack made the task up ("" for the engine's own tasks). The view
// asks: it only reads, and a failure doesn't stop the pack.
def lua_task_name(i:int) -> string:
    let view0 = hook_view
    hook_view = true
    var name = ""
    if lua_fresh():
        lua_each("task_name", [ lv_int(i) ]) r:
            if name == "" and r.length and (r[0] & 7) == LT_STR: name = lv_text(r[0])
    hook_view = view0
    return name
