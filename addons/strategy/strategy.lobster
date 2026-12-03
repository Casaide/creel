// ------------------------------------------------------------------ the strategy addon's systems (#264, #293)
// Training, research, work, trade, recipes, carrying, repair, garrisons, walls, boarding, animals, healing, combat,
// heroes, the match's win rules, trails, growing things, abilities and the order queue. A game takes it with
//   creel add strategy      (its folder, and fog's, on Lobster's import path)
//   import strategy         (after lib.world and before the addons that sit by its systems, like fog's visibility)
// Each system goes just before a core one, so the tick runs in the order it always has (World.step's).

import lib.kit_state  // (the kit's own state, #268)
import lib.orders
import lib.movement
import lib.steering
import lib.scenario

// The kit's commands by code, in their order in lib/consts (CMD_MOVE is 0).
let KIT_COMMAND_NAMES = [ "move", "attack_move", "stance", "gather", "build", "help_build", "train", "rally", "reseed", "age_up",
    "research", "call_to_arms", "back_to_work", "attack", "stop", "cancel", "drop_off", "surrender", "auto_reseed", "garrison",
    "ungarrison", "repair", "trade", "route", "pen", "release", "ability", "demolish" ]

// What the kit puts in core's own steps: its orders, its whole state's hash, and the fight's scratch a unit.
commands_set("strategy", KIT_COMMAND_NAMES) c: run(c)
state_hash_set("strategy"): kit_state_hash()
fence_set("strategy") i, v, axis: pen_fence(i, v, axis)
ground_speed_set("strategy") cell: trail_pct(cell)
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
