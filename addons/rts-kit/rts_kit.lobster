// ------------------------------------------------------------------ the RTS kit's systems (#264)
// Training, research, work, trade, recipes, carrying, repair, garrisons, walls, boarding, animals, healing, combat,
// heroes, the match's win rules, trails, growing things, abilities and the order queue. A game takes it with
//   import from "<creel>/addons/rts-kit"
//   import rts_kit          (after lib.world and before the addons that sit by its systems, like visibility)
// Each system goes just before a core one, so the tick runs in the order it always has (World.step's).

addon_install("rts-kit"):
    schedule_before("grow_scratch", "train", "rts-kit"): train()
    schedule_before("lua_tick", "tech", "rts-kit"): tech_tick()
    schedule_before("lua_tick", "work", "rts-kit"): work()
    schedule_before("lua_tick", "trade", "rts-kit"): trade_tick()
    schedule_before("lua_tick", "recipes", "rts-kit"): recipes_tick()
    schedule_before("pack_tick", "carry", "rts-kit"): carry_tick()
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
