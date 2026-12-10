// ------------------------------------------------------------------ the strategy addon's systems (#264, #293)
// Training, research, work, trade, recipes, carrying, repair, garrisons, walls, boarding, animals, healing, combat,
// heroes, the match's win rules, trails, growing things, abilities and the order queue. A game takes it with
//   creel add strategy      (its folder, and fog's, on Lobster's import path)
//   import strategy         (after lib.world and before the addons that sit by its systems, like fog's visibility)
// Each system goes just before a core one, so the tick runs in the order it always has (World.step's).

import lib.kit_state  // (the kit's own state, #268)
import lib.kit_map    // (resources on the map, #342)
import lib.orders
import lib.movement
import lib.steering
import lib.scenario
import gen.kit_mods

// The kit's commands by code, in their order in lib/consts (CMD_MOVE is 0).
let KIT_COMMAND_NAMES = [ "move", "attack_move", "stance", "gather", "build", "help_build", "train", "rally", "reseed", "age_up",
    "research", "call_to_arms", "back_to_work", "attack", "stop", "cancel", "drop_off", "surrender", "auto_reseed", "garrison",
    "ungarrison", "repair", "trade", "route", "pen", "release", "ability", "demolish" ]

// What the kit puts in core's own steps: its orders, its whole state's hash, and the fight's scratch a unit.
commands_set("strategy", KIT_COMMAND_NAMES) c: run(c)
state_hash_set("strategy"): kit_state_hash()
fence_set("strategy") i, v, axis: pen_fence(i, v, axis)
ground_speed_set("strategy") cell: trail_pct(cell)

// A building's lists go with it, and what a store held leaves its owner's stock.
building_remove_add("strategy") b:
    if r_stocked and bt_store[b_kind[b]]:
        for(b_hold[b]) n, r: stock[r][b_owner[b]] -= n
    b_hold.remove(b)
    b_want.remove(b)
    b_resv.remove(b)
    b_coming.remove(b)
    b_make.remove(b)
    b_site.remove(b)

// A save from an older build: what it lacks comes back empty, so pad it (D-141).
saved_pad_add("strategy"):
    if r_dock_holds == 0: r_dock_holds = DOCK_HOLDS  // (a save from before #157)
    if r_trade_lot == 0: trade_rules_default()  // (a save from before #189)
    while b_hold.length < b_id.length: b_hold.push([])  // (a save from before #48: a pool economy's empty holds)
    while b_want.length < b_id.length: b_want.push([])
    while b_resv.length < b_id.length: b_resv.push([])
    while b_coming.length < b_id.length: b_coming.push([])
    while b_make.length < b_id.length: b_make.push(0)
    while b_site.length < b_id.length: b_site.push([])
    while bt_road.length < bt_ladder.length: bt_road.push(-1)  // (a save from before road plans, #51)
    while bt_bridge.length < bt_ladder.length: bt_bridge.push(0)
    while bt_ground.length < bt_ladder.length: bt_ground.push(-1)  // (a save from before, #123)
    while bt_drag.length < bt_ladder.length: bt_drag.push(0)
    while bt_foundation.length < bt_ladder.length: bt_foundation.push(-1)  // (a save from before, #192)
    while bt_stages.length < bt_ladder.length: bt_stages.push([])  // (a save from before, #193)
    if gate.length and not pass_team.length:  // (a save from before #342: a gate's team + 1 is a team pass cell now)
        pass_team = gate
        gate = []
    if rd_pct.length and not area_speed.length:  // (a save from before #268: its road kinds and roads are areas now)
        area_speed = rd_pct
        area_cost = rd_cost
        area_centre = rd_middle
        nav_area = road
        road = []
        rd_pct = []
        rd_cost = []
        rd_middle = []

// A mod may change the kit's own files, checked by gen/kit_mods after core's checks.
pack_data_add("strategy", [ "buildings.json", "tech.json", "ai.json", "terrain.json" ]) d: kit_check_mod(d)

// Resources on the map (lib/kit_map): sized with the map, remembered under the fog, and shown on a cell.
world_new_add("strategy"): kit_map_new()
cell_memory_add("strategy", fn: kit_map_memory(), fn p, c: fog_left[p][c] = left_at(c), fn giver, taker: fog_left[taker] = copy(fog_left[giver]))
column_add("amount", "strategy", "cell") c: if c < amount.length: amount[c] else: 0
column_add("resource", "strategy", "cell") c: if c < amount.length: res_at(c) else: 0

// The economy by name: what the MCP shows (creel_players, creel_buildings) and fog remembers (a building's owner's age).
column_add("age", "strategy", "player") p: if p < ages.length: ages[p] else: 0
column_add("pop", "strategy", "player") p: if p < pop.length: pop[p] else: 0
column_add("pop_cap", "strategy", "player") p: if p < pop_cap.length: pop_cap[p] else: 0
list_field_add("player", "stock", "strategy", true) p: map(stock) per: if p < per.length: per[p] else: 0
list_field_add("building", "hold", "strategy", false) b: b_hold[b]
list_field_add("building", "want", "strategy", false) b: b_want[b]
list_field_add("building", "coming", "strategy", false) b: b_coming[b]
list_field_add("building", "site_needs", "strategy", false) b: b_site[b]

// The economy's invariants (testkit/invariants runs them in their places in INV_NAMES): no stock below nothing.
def inv_stock() -> string:
    for(stock) per, r:
        for(per) n, p:
            if n < 0: return "player {p} has {n} {if r < resource_names.length: resource_names[r] else: string(r)}"
    return ""

// A building holds, wants, has on its way and keeps for carriers never below nothing. (What it keeps for carriers may
// be more than it holds: a cost paid from a store can take goods kept for a carrier, who then takes what's left.)
def inv_holds() -> string:
    for(b_id) bid, b:
        for([ b_hold[b], b_want[b], b_resv[b], b_coming[b], b_site[b] ]) xs, k:
            for(xs) n, r:
                if n < 0: return "building {bid}\'s {[ "hold", "want", "resv", "coming", "site" ][k]} of resource {r} is {n}"
    return ""

// The economy's lists as long as the buildings, and the jobs' columns one length (core's "columns" goes on to these).
def inv_kit_columns() -> string:
    let m = b_id.length
    if b_make.length != m: return "b_make has {b_make.length} rows, b_id {m}"
    for([ b_hold, b_want, b_resv, b_coming, b_site ]) col, k:
        if col.length != m: return "building list {[ "hold", "want", "resv", "coming", "site" ][k]} has {col.length} rows, b_id {m}"
    let jn = jb_id.length
    for([ jb_unit, jb_from, jb_to, jb_res, jb_n, jb_phase, jb_want ]) col, k:
        if col.length != jn: return "job column {k} has {col.length} rows, jb_id {jn}"
    return ""

// The jobs' ids rise, as index lookups need (core's "ids" goes on to these).
def inv_kit_ids() -> string:
    for(jb_id.length - 1) k:
        if jb_id[k] >= jb_id[k + 1]: return "job {jb_id[k + 1]} out of order after {jb_id[k]}"
    return ""

// A carrier's job always has its carrier, and what it moves is more than nothing.
def inv_jobs() -> string:
    for(jb_id) jid, j:
        if index_of(jb_unit[j]) < 0: return "job {jid} has no carrier (unit {jb_unit[j]} is gone)"
        if jb_n[j] <= 0: return "job {jid} moves {jb_n[j]}"
    return ""

invariant_add("columns", "strategy"): inv_kit_columns()
invariant_add("ids", "strategy"): inv_kit_ids()
invariant_add("stock", "strategy"): inv_stock()
invariant_add("holds", "strategy"): inv_holds()
invariant_add("jobs", "strategy"): inv_jobs()
invariant_add("solid", "strategy"): inv_solid()
inside_set("strategy") i: kit_inside(i)
scratch_add("strategy") n:
    for([ slot_x, slot_y, slot_block, slot_bx, slot_by, f_ahead, f_side, s_pushx, s_pushy, s_planted, s_inside,
          c_hurt, c_hurt_by, c_engaged, c_inbound ]) a:
        while a.length < n: a.push(0)

addon_install("strategy"):
    schedule_before("grow_scratch", "train", "strategy"): train()
    schedule_before("lua_tick", "tech", "strategy"): tech_tick()
    schedule_before("lua_tick", "work", "strategy"): work()
    schedule_before("lua_tick", "trade", "strategy"): trade_tick()
    schedule_before("lua_tick", "recipes", "strategy"): recipes_tick()
    schedule_before("grow_scratch_born", "carry", "strategy"): carry_tick()
    schedule_before("grow_scratch_born", "pack_tick", "strategy"): pack_tick()
    schedule_before("grow_scratch_born", "repair", "strategy"): repair_tick()
    schedule_before("grow_scratch_born", "garrison", "strategy"): garrison_tick()
    schedule_before("grow_scratch_born", "walls", "strategy"): walls_tick()
    schedule_before("grow_scratch_born", "board", "strategy"): board_tick()
    schedule_before("grow_scratch_born", "animals", "strategy"): animals_tick()
    schedule_before("lua_unit_tick", "heal", "strategy"): heal_tick()
    schedule_before("lua_unit_tick", "combat", "strategy"): combat_tick()
    schedule_before("lua_unit_tick", "heroes", "strategy"): hero_tick()
    schedule_before("spatial_after_deaths", "match", "strategy"): match_tick()
    schedule_before("spatial_after_deaths", "trails", "strategy"): trails_tick()
    schedule_before("spatial_after_deaths", "grows", "strategy"): grows_tick()
    schedule_before("spatial_after_deaths", "abilities", "strategy"): abilities_tick()
    schedule_before("trace_start", "orders", "strategy"): next_orders()
    // Units' moves (#273): formations and marching blocks, steering, separation, solid bodies.
    schedule_before("bodies", "move", "strategy"):
        solid_before()
        move()
        trace("move")
        spatial_build()
        if r_solid != 0:
            solid_tick()
            spatial_build()
            solid_before()  // (separate()'s pushes are steps too: none into another's body)
    schedule_before("bodies", "separate", "strategy"):
        separate()
        if r_solid != 0:
            spatial_build()
            solid_tick()
        trace("separate")
