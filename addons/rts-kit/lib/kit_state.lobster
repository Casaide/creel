// ------------------------------------------------------------------ the RTS kit's own state (#268)
// What only the RTS kit reads and writes: combat's and the economy's rules, unit and building types' kit-only fields,
// heroes, trade, garrisons, walls and bridges, animals, trails, the kit's event kinds and its own per-unit and per-building
// columns (#272). It moved here from core's lib/state so a game on core alone doesn't carry it.
// The kit's modules import it first, so it's declared before they use it; build/globals saves it with the rest.

var extras = dictionary<string, [int]>(64)  // the scenario's EXTRA section

var r_min_damage = 0
var r_acquire_every = 0
var r_defend_sight = 0
var r_counter_pull = 0
var r_leash = 0
var r_sight = 0
var r_shot_lead_pct = 0
var r_shot_strays = 0
var r_shot_slack = 0
var r_high_reach = 0
var r_uphill_pct = 0

var num_classes = 0
var t_speed = []::int

var t_healer = []::int

var t_min_damage = []::int

var t_hits_air = []::int  // per unit type: 1 if its weapon can hit an aircraft

var t_atk = []::[int]
var t_arm = []::[int]
var t_cls = []::[int]
var t_counters = []::[int]  // classes past the base three it has a bonus against

var t_tags = []::[int]  // per unit type: its eval's tags (class indexes), as its line stands
var t_damage = []::int  // per unit type: its attack's class (0 melee, 1 pierce, ...)

let EV_PICK = 10     // a carrier took n of c out of building b
let EV_DROP = 11     // a unit put n of c into building b (a carrier's delivery, a gatherer's drop-off)

let EV_MADE = 13     // building b made n of c
let EV_USED = 14     // building b used up n of c (a recipe's input, a site's goods once it stands)
let EV_BUILT = 15    // building b stands
let EV_TRAINED = 16  // unit a came out of building b (c: its type)
let EV_LOST = 17     // carrier a had nowhere to put n of c: they're gone
let EV_TAKEN = 18    // a pack's rules took n of c out of building b (lua hold_take)
let EV_PUT = 19      // a pack's rules put n of c into building b (lua hold_put)
let EV_SENT = 20     // carrier a was sent with a delivery: n of c to building b (x, y: where it fetches them, #191)
let EV_STOCK_TAKEN = 21  // a pack's rules took n of c from player a's pooled goods (lua stock_take, #222)
let EV_STOCK_PUT = 22    // a pack's rules put n of c into player a's pooled goods (lua stock_put)

let REC_ID = 0  // a sheltering unit's record (garrison.gd)
let REC_KIND = 1
let REC_HP = 2
let REC_POSTURE = 3
let REC_CARRY_KIND = 4
let REC_CARRY = 5
let REC_HOME = 6

var t_pop = []::int
var t_train_ticks = []::int

var t_posture = []::int
var t_carry_add = []::int
var t_build_pct = []::int

var t_cost = []::[int]

var produced = []::[int]      // [resource][player]: what recipes made, for the record (like gathered)

var next_job = 1
var carry_dirty = []::int  // per player: 1 when its wants, stores or carriers changed since it was last matched

var bt_atk_class = []::int
var bt_atk = []::int
var bt_range = []::int  // tiles
var bt_reload = []::int

var bt_garrison = []::int  // how many it holds

var r_garrison_heal_every = 0

var r_call_range = 0
var garrison_not = []::int  // tags (classes) that don't fit in a building (workers always do)

var hero_id = []::int     // per hero type (alongside hero_types): its living hero's id, 0 with none
var hero_fell = []::int   // ... the tick + 1 it last fell, 0 if never
var r_aura = 0            // milli-tiles
var r_regen = 0
var r_revive = 0
var r_revive_pct = 0

var started_with_town = []::int

var bt_pop = []::int

var bt_age = []::int
var bt_more_from_age = []::int
var bt_water = []::int

var bt_tower = []::int
var bt_farm = []::int
var bt_land = []::int  // a farm: the terrain it becomes on land, in water
var bt_wet = []::int
var bt_workers = []::int  // a farm: how many work it at once

var bt_hold = []::[int]   // per resource: how much of it a building of this type holds (buildings.json holds; 0: none)

var bt_after = []::[int]  // building types a player needs one finished of before it may lay this one (buildings.json "after", #105)

var bt_in = []::[int]     // per resource: what one round of its recipe takes (buildings.json makes.in; lib/recipes, #50)
var bt_out = []::[int]    // per resource: what one round makes (makes.out)
var bt_offer = []::[int]  // per resource: 1 if carriers may take it from here to whoever asks (makes.out, and "offers")

var bt_reseed = []::[int]

var bm_pop = []::[int]

var bm_food = []::[int]  // a farm's food when sown (Economy.farm_food)
var bm_lacks = []::[int]

var bm_cost = []::[[int]]    // [player][type]: Economy.bcost

var bt_cost = []::[int]  // the price as listed (the bots check it for farms)

let ROLE_HUB = 1       // the town's heart: a player without one is out; herds and the bots' home
let ROLE_HOUSING = 2   // what the bots build for room
let ROLE_TRADE = 4     // a market: buying, selling and trade carts
let ROLE_BARRACKS = 8  // the bots' first army building, before the first age
let ROLE_TOWER = 16    // the tower the bots put up where they were raided
let ROLE_DEFENCE = 32  // a strong point guarding a crossing
let ROLE_WONDER = 64   // stood long enough, it wins

var num_resources = 0
var gather_spots = []::int  // per resource: 1 spots all round, 2 the four sides, 0 anywhere in reach

var auto_reseed = []::int

var r_foundation_pct = 0  // rules economy.foundation_pct: the share of a stocked site built with no goods brought, its foundation (#105)
var r_stages_ahead = 0  // rules economy.stages_ahead: how many stages past the one a site is at may have their goods fetched already (#193)
var r_goods_after_foundation = 0  // rules economy.goods_after_foundation: a site's goods are fetched only once its foundation is built (#138)

var r_door_step = 0  // rules economy "door_step": ticks a carrier takes stepping through a door, in and again out, seen (#164)
var r_idle_aside = 0  // rules economy "idle_aside": an idle carrier steps off a doorway, or another's spot, to an open cell beside it (#164)

var r_doors = 0  // rules economy "doors": units go in and out of a finished building by the tile in front of its door (#133)
var r_carrier_load = 1  // rules economy.carrier_load: what a carrier takes on one trip (#49)
var r_carrier_slots = []::string  // rules economy.carriers: the roster slots whose units carry (#61)
var rd_names = []::string  // rules economy.roads: each road kind's name (#51)

var gather_ticks = []::[int]  // [player][resource]

var r_carry = 0
var r_carry_of = []::int  // per resource, the most a gatherer carries home at once (rules economy "carry_of": a felled tree is one trunk, #109), or 0
var r_queue_max = 0
var r_pop_max = 0

var t_heal = []::int         // per unit type: its eval's heal (0: not a healer's)

var t_eval_attack = []::int  // per unit type: its eval attack with research (the counter-pick)
var t_bonus = []::[int]      // per unit type: its eval bonus vector with research

var t_carrier = []::int  // per unit type: 1 for a carrier (tags "carrier"): it takes jobs from lib/carry (#49)

var staple_resources = []::int  // the resources bots buy when short (resources.json "staple")

var slots_lacked = []::[int]  // per player: slot indexes (slot_names) its race lacks
var trade_lacked = []::int

let B_FLEE = 1
let B_FIGHT = 2

var claim_tiles = 4

var t_flee = []::int          // per unit type: milli-tiles it bolts
var t_food = []::int          // per unit type: the carcass's food
var bt_pen_animals = []::int  // per building type (0: not a pen)
var bt_pen_food = []::int
var bt_pen_food_ticks = []::int
var bt_pen_breed_ticks = []::int
var herd_spots = dictionary<int, [int]>(16)  // Town Center id -> [x, y], chosen once
var t_no_heal = []::int

var br_x0 = []::int
var br_y0 = []::int
var br_x1 = []::int
var br_y1 = []::int
var br_hp = []::int

var br_work = []::int
var br_payer = []::int
var br_full_hp = 0
var br_ticks = 1
var br_cost = []::int
var br_arm = []::int

var bt_length = []::int
var bt_stairs = []::int

var bt_walkway = []::int  // standing places a cell on its top (0: none)
var bt_blocks_flyers = []::int
var bt_replaces = []::[int]  // building types it may be laid over (a gate into a wall)
var bt_pour = []::[int]      // a walkway tower's pour: reach, reload, damage (empty: none)
var walk_climb = 40
var walk_fall = 10
var walk_speed_pct = 80
var walk_push = 2
var walk_not = []::int  // classes that can't climb
var rubble_terrain = -1
var rubble_from = []::int  // building types that leave rubble
var rubble_repair_pct = 100

var rubble_cells = []::int               // its keys, ascending

var tr_every = 10
var tr_add = 1
var tr_max = 120
var tr_decay_every = 100
var tr_decay = 1
var tr_trail = 30
var tr_speed_pct = 0

// The kit's own unit and building columns (#272), added to core's: kept in step with the units, saved, listed by name.
var u_cooldown = []::int
var u_gx = []::int
var u_gy = []::int
var u_target = []::int      // resource cell (GATHER) or building id (RETURN, BUILD)
var u_carry_kind = []::int  // resource index + 1, or 0
var u_carry = []::int
var u_patient = []::int  // healers: the unit id being healed (or walked to), or 0
var u_route = []::int    // trade carts: the home market's id (target: the far one), or 0
var u_ready = []::int    // packing engines: ticks stood unpacking, or below 0 while packing up (World._pack)
var u_wgoal = []::int    // on a wall: the cell it walks to + 1; climbing: where it goes once up
var u_wnext = []::int    // on a wall: the next cell on its way + 1
var u_wexit = []::int    // on a wall: the way down it is leaving by (a building or siege tower id), or 0
var u_wtime = []::int    // on a wall: ticks left climbing down, or 0
var u_hull = []::int     // a turret: the way its hull last moved (tenths of a degree)
var u_lx = []::int       // a turret: where the hull was when that was worked out
var u_ly = []::int
var b_train = []::int
var b_rally_x = []::int
var b_rally_y = []::int
var b_cooldown = []::int  // shooting buildings: ticks until the next volley

let KIT_UNIT_COLUMNS = [ "cooldown", "gx", "gy", "target", "carry_kind", "carry", "patient", "route", "ready", "wgoal", "wnext",
    "wexit", "wtime", "hull", "lx", "ly" ]
unit_columns_add("rts-kit", KIT_UNIT_COLUMNS): [ u_cooldown, u_gx, u_gy, u_target, u_carry_kind, u_carry, u_patient, u_route,
    u_ready, u_wgoal, u_wnext, u_wexit, u_wtime, u_hull, u_lx, u_ly ]
let KIT_BUILDING_COLUMNS = [ "train", "rally_x", "rally_y", "cooldown" ]
building_columns_add("rts-kit", KIT_BUILDING_COLUMNS): [ b_train, b_rally_x, b_rally_y, b_cooldown ]

// The kit's layout of a unit's and a building's columns, core's and its own: unit_fields order, as the scenario file, the
// state hash, a new unit's values and the dump for diffing against GDScript have them (the first UNIT_HASHED are hashed).
def kit_unit_layout() -> [[int]]:
    return [ u_id, u_x, u_y, u_tx, u_ty, u_moving, u_arrive, u_wx, u_wy, u_group, u_stuck, u_prog, u_fkey, u_pace,
             u_hp, u_foe, u_cooldown, u_stance, u_posture, u_gx, u_gy, u_amx, u_amy, u_amc,
             u_task, u_target, u_home, u_gspot, u_carry_kind, u_carry, u_work, u_reach, u_rx0, u_ry0, u_rx1, u_ry1, u_patient,
             u_route, u_ready, u_perch, u_wgoal, u_wnext, u_wexit, u_wtime, u_hull, u_lx, u_ly,
             u_owner, u_kind, u_speed, u_radius, u_mclass, u_block, u_bx, u_by, u_vx, u_vy ]
let UNIT_HASHED = 47    // the columns hashed (unit_fields)

def kit_building_layout() -> [[int]]:
    return [ b_id, b_owner, b_kind, b_cx, b_cy, b_sx, b_sy, b_hp, b_progress, b_done, b_train, b_rally_x, b_rally_y, b_cooldown, b_diag ]

// A unit's fields in the kit's layout, the hashed ones (the dump's and trace's line, export.gd's).
def kit_unit_line(i:int) -> string:
    var s = ""
    for(kit_unit_layout()) col, k:
        if k < UNIT_HASHED:
            if k: s += " "
            s += string(col[i])
    return s
unit_line_set("rts-kit") i: kit_unit_line(i)
