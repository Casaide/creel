// ------------------------------------------------------------------ the RTS kit's systems (#264)
// Training, research, work, trade, recipes, carrying, repair, garrisons, walls, boarding, animals, healing, combat,
// heroes, the match's win rules, trails, growing things, abilities and the order queue. A game takes it with
//   import from "<creel>/addons/rts-kit"
//   import rts_kit          (after lib.world and before the addons that sit by its systems, like visibility)
// Each system goes just before a core one, so the tick runs in the order it always has (World.step's).

import lib.kit_state  // (the kit's own state, #268)
import lib.scenario

// The kit's commands by code, in their order in lib/consts (CMD_MOVE is 0).
let KIT_COMMAND_NAMES = [ "move", "attack_move", "stance", "gather", "build", "help_build", "train", "rally", "reseed", "age_up",
    "research", "call_to_arms", "back_to_work", "attack", "stop", "cancel", "drop_off", "surrender", "auto_reseed", "garrison",
    "ungarrison", "repair", "trade", "route", "pen", "release", "ability", "demolish" ]

// What the kit puts in core's own steps: its orders, its whole state's hash, and the fight's scratch a unit.
commands_set("rts-kit", KIT_COMMAND_NAMES) c: run(c)
state_hash_set("rts-kit"): kit_state_hash()
fence_set("rts-kit") i, v, axis: pen_fence(i, v, axis)
ground_speed_set("rts-kit") cell: trail_pct(cell)
scratch_add("rts-kit") n:
    for([ c_hurt, c_hurt_by, c_engaged, c_inbound ]) a:
        while a.length < n: a.push(0)

addon_install("rts-kit"):
    schedule_before("grow_scratch", "train", "rts-kit"): train()
    schedule_before("lua_tick", "tech", "rts-kit"): tech_tick()
    schedule_before("lua_tick", "work", "rts-kit"): work()
    schedule_before("lua_tick", "trade", "rts-kit"): trade_tick()
    schedule_before("lua_tick", "recipes", "rts-kit"): recipes_tick()
    schedule_before("grow_scratch_born", "carry", "rts-kit"): carry_tick()
    schedule_before("grow_scratch_born", "pack_tick", "rts-kit"): pack_tick()
    schedule_before("grow_scratch_born", "repair", "rts-kit"): repair_tick()
    schedule_before("grow_scratch_born", "garrison", "rts-kit"): garrison_tick()
    schedule_before("grow_scratch_born", "walls", "rts-kit"): walls_tick()
    schedule_before("grow_scratch_born", "board", "rts-kit"): board_tick()
    schedule_before("grow_scratch_born", "animals", "rts-kit"): animals_tick()
    schedule_before("lua_unit_tick", "heal", "rts-kit"): heal_tick()
    schedule_before("lua_unit_tick", "combat", "rts-kit"): combat_tick()
    schedule_before("lua_unit_tick", "heroes", "rts-kit"): hero_tick()
    schedule_before("spatial_after_deaths", "match", "rts-kit"): match_tick()
    schedule_before("spatial_after_deaths", "trails", "rts-kit"): trails_tick()
    schedule_before("spatial_after_deaths", "grows", "rts-kit"): grows_tick()
    schedule_before("spatial_after_deaths", "abilities", "rts-kit"): abilities_tick()
    schedule_before("trace_start", "orders", "rts-kit"): next_orders()
