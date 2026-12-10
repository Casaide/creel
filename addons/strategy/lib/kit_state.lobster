// ------------------------------------------------------------------ the strategy addon's own state (#268)
// What only the strategy addon reads and writes: combat's and the economy's rules, unit and building types' kit-only fields,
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

// What moved out of core with the kit's movement (#273): unit and building types' fields, fog's and sight's rules,
// marching blocks, formation and separation scratch, the tick's start, the kit's event codes.
var t_radius = []::int
var t_role = []::int    // formation band (World._form_role)
var t_harmless = []::int
var t_ranged = []::int
var t_reach = []::int
var t_reload = []::int
var t_shot_speed = []::int
var t_air = []::int       // per unit type: 1 for an aircraft (winged creatures aren't: melee can reach them)
var t_mounts = []::[Mount]  // per unit type: its mounts; none: the body is its one weapon
let EV_HIT = 0     // a: by, b: to, c: damage
let EV_DIE = 1     // a: id, b: 1 for a building
let EV_SHOT = 2    // a: by, b: to
let EV_MISS = 3    // a: by (a shot in the ground at x, y); the view's (the bots don't read these three)
let EV_HEAL = 4    // a: by, b: to
let EV_SPLASH = 5  // c: radius (a stone or a charge comes down at x, y)
var t_hp = []::int
var t_player = []::int
var t_age = []::int
var bt_gate = []::int
var bt_wall = []::int        // a wall piece (`line`)
var hero_types = []::int  // the unit types that are heroes, in order
var bt_size = []::int
var bt_build_ticks = []::int
var bt_special = []::int  // pens, gates, ladders, walls you stand on: not in the spike
var bt_drop = []::[int]   // per resource: 1 if it takes it in
var bt_make_ticks = []::int  // one round's time (makes.time); 0: no recipe
var bm_hp = []::[int]  // [player][type]
var bm_trains = []::[[int]]  // [player][type]: the unit types it trains
var r_inside_ticks = 0  // how long a carrier is inside a building at each pick-up and drop (rules economy "inside_ticks", #120)
var r_solid = 0  // rules economy "solid_bodies": units never walk through each other; one that would waits or steps to its right (#165)
var r_workers_pass = 0  // rules economy "workers_pass": a side's workers on the move slip past each other (#102; a rule since #104: by default on in a stocked economy without solid bodies)
var next_group = 1
var o_x = []::int
var o_y = []::int
var o_moving = []::int
var o_stuck = []::int
var o_wx = []::int
var o_wy = []::int
var slot_x = []::int
var slot_block = []::int  // a formation's block for each unit (+1), and its place in it
var slot_bx = []::int
var slot_by = []::int
var fb_state = []::int  // 0 free, then BLOCK_FORMING, BLOCK_MARCHING, BLOCK_THERE
var fb_x = []::int      // the centre, milli-tiles
var fb_y = []::int
var fb_gx = []::int  // the order's target: told the same again, it marches on
var fb_gy = []::int
var fb_tx = []::int  // where it's making for
var fb_ty = []::int
var fb_wx = []::int  // its next waypoint
var fb_wy = []::int
var fb_dx = []::int  // its heading (the units face it)
var fb_dy = []::int
var fb_pace = []::int
var fb_key = []::int  // the flow field it follows
var fb_r = []::int    // half its depth
var fb_owner = []::int
var fb_army = []::int  // the order it's of: an army's blocks march together, once all are formed
var fb_t = []::int     // ticks forming
var fb_held = []::int  // 1: it's fighting, the blocks behind wait
var slot_y = []::int
var f_ahead = []::int
var f_side = []::int
var s_pushx = []::int
var s_pushy = []::int
var s_planted = []::int
let s_inside = []::int  // 1: inside a building at a pick-up or drop (#120), out of the crowd
var t_hero = []::int         // per unit type: 1 for a hero
var t_trader = []::int
var start_x = []::int  // the map starts, milli-tiles
var start_y = []::int
let B_HERD = 3
var gaia = -1
var t_behave = []::int        // per unit type: B_NONE / FLEE / FIGHT / HERD
var t_animal = []::int
var br_up = []::int
var slow_ids = []::int  // this tick: unit id -> its speed pct (webs, sticky hits)
var slow_pcts = []::int
var t_wade = []::int  // per unit type: the swamp folk's bonus (no terrain slows it)

// The kit's own unit and building columns (#272, #273), added to core's: kept in step with the units, saved, listed by name.
var u_foe = []::int
var u_stance = []::int   // Combat NONE / ORDERED / AUTO / ATTACK_MOVE / RETURN
var u_posture = []::int  // Combat AGGRESSIVE / DEFENSIVE / STAND / PASSIVE
var u_amx = []::int
var u_amy = []::int
var u_amc = []::int
var u_task = []::int        // Economy NONE / GATHER / RETURN / BUILD
var u_home = []::int        // resource cell to go back to after a drop-off, or -1
var u_gspot = []::int       // its standing spot round `home`, or -1
var u_work = []::int   // ticks into the current gather (or build, or wait)
var u_reach = []::int  // 0: arrive at (tx, ty); 1: next to the rect below; 2: (tx, ty), its place beside the rect
var u_rx0 = []::int
var u_ry0 = []::int
var u_rx1 = []::int
var u_ry1 = []::int
var u_perch = []::int    // walls you stand on (walls.gd), cells + 1: the walkway cell it stands on (0: the ground)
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

let KIT_UNIT_COLUMNS = [ "foe", "stance", "posture", "amx", "amy", "amc", "task", "home", "gspot", "work", "reach", "rx0", "ry0",
    "rx1", "ry1", "perch", "cooldown", "gx", "gy", "target", "carry_kind", "carry", "patient", "route", "ready", "wgoal", "wnext",
    "wexit", "wtime", "hull", "lx", "ly" ]
unit_columns_add("strategy", KIT_UNIT_COLUMNS): [ u_foe, u_stance, u_posture, u_amx, u_amy, u_amc, u_task, u_home, u_gspot, u_work,
    u_reach, u_rx0, u_ry0, u_rx1, u_ry1, u_perch, u_cooldown, u_gx, u_gy, u_target, u_carry_kind, u_carry, u_patient, u_route,
    u_ready, u_wgoal, u_wnext, u_wexit, u_wtime, u_hull, u_lx, u_ly ]
let KIT_BUILDING_COLUMNS = [ "train", "rally_x", "rally_y", "cooldown" ]
building_columns_add("strategy", KIT_BUILDING_COLUMNS): [ b_train, b_rally_x, b_rally_y, b_cooldown ]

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
unit_line_set("strategy") i: kit_unit_line(i)

// ---- the economy, moved from core's lib/state (#268): building types' economy fields and roles, players' stock,
// population and ages, what buildings hold and the carriers' jobs, the market's rules, docking.
var bt_store = []::int    // 1: what it holds counts as its owner's stock (a storehouse); stocked economies only
var bt_road = []::int     // the road kind a road plan of this type lays when built (rules economy.roads), or -1 (#51)
var bt_ground = []::int   // the terrain a plan of this type becomes when built (buildings.json "becomes": {"terrain"}), or -1 (#123)
var bt_stages = []::[int]  // per type: buildings.json "stages", each its share of the build in percent then a flag per resource for the goods it uses; [] for one stage as before (#193)
var bt_foundation = []::int  // per type: buildings.json "foundation_pct", the share of its site built with no goods; -1: the rules' foundation_pct (#192)
var bt_drag = []::int     // 1: laid by dragging, a plan a cell, as a road is (buildings.json "drag", #123)
var bt_bridge = []::int   // a road plan that spans water: built, it stands as a bridge (lib/bridges) (#51)

var bt_roles = []::int   // per type: a bit per ROLE_NAMES entry it plays (buildings.json "roles", D-192)

// Building roles: what the sim and the bots look a building type up by, never its id. A farm, a pen
// and a drop-off are known by their own fields (becomes, pen, drop_off) and need no role.
let ROLE_NAMES = [ "hub", "housing", "trade", "barracks", "tower", "defence", "wonder" ]

def role_bits(names:[string]) -> int:
    var bits = 0
    for(names) name:
        let n = find(ROLE_NAMES): _ == name
        assert n >= 0
        bits |= 1 << n
    return bits

def has_role(k:int, role:int) -> bool: return (bt_roles[k] & role) != 0

// The first building type with that role, or -1.
def btype_with(role:int) -> int: return find(bt_roles): (_ & role) != 0

// Players' economy.
var ages = []::int
var pop = []::int
var pop_cap = []::int
var stock = []::[int]  // [resource][player]; in a stocked economy the sum of what the owner's stores hold
var r_stocked = 0      // rules economy.model "stocked": goods sit in buildings (b_hold), not in one pool (#48)

var gathered = []::[int]

// Walls you stand on, gates, ladders (walls.gd, buildings.json), per building type.
var bt_ladder = []::int

// The market (rules economy.trade, #189): the good it's paid in (bounties too), how many make a lot, a price's step on
// each trade and its bounds, and the share of the price a seller gets. Today's numbers are the defaults.
let TRADE_LOT = 100
let TRADE_STEP = 5
let TRADE_LOW = 20
let TRADE_HIGH = 500
let TRADE_SELL_PCT = 75
var r_currency = 0         // the good trade and bounties pay in (economy.trade.currency, "gold" by default; a resource)
var r_trade_lot:int = TRADE_LOT
var r_trade_step:int = TRADE_STEP
var r_trade_low:int = TRADE_LOW
var r_trade_high:int = TRADE_HIGH
var r_trade_sell_pct:int = TRADE_SELL_PCT

let DOCK_HOLDS = 8
var r_dock_holds:int = DOCK_HOLDS  // how many a docking engine (a siege tower) carries (buildings.json garrison.dock_holds; lib/walls' riders)

// The market's rules as they were before they were rules (a save from before #189 has none).
def trade_rules_default():
    r_currency = max(0, find(resource_names) n: n == "gold")
    r_trade_lot = TRADE_LOT
    r_trade_step = TRADE_STEP
    r_trade_low = TRADE_LOW
    r_trade_high = TRADE_HIGH
    r_trade_sell_pct = TRADE_SELL_PCT


// Per building: what it holds, wants, keeps and has coming, its recipe's round and its site's goods; the carriers' jobs.
var b_hold = []::[int]    // per resource: what the building holds now (stocked economies; empty in a pool one)
var b_want = []::[int]    // per resource: still to be brought to it, not yet a carrier's job (lib/carry, #49)
var b_resv = []::[int]    // per resource: of what it holds, how much carriers are on their way to fetch
var b_coming = []::[int]  // per resource: on its way to it in a carrier's job
var b_make = []::int      // ticks left of the round its recipe is making (0: idle; lib/recipes, #50)
var b_site = []::[int]    // per resource: a stocked economy's site, what it costs (empty once built, and in a pool economy; #59)
var jb_id = []::int       // carriers' jobs (lib/carry), by id: the carrier's id, from and to (building ids), what, how many, phase
var jb_unit = []::int
var jb_from = []::int
var jb_to = []::int
var jb_res = []::int
var jb_n = []::int
var jb_phase = []::int
var jb_want = []::int    // 1: the job answers a want (0: a workshop's goods on their way to a store)

// Roads as a save from before #268 holds them, before road kinds became core's navigation areas (nav_area, area_*):
// saved_pad moves them over, so they're only ever filled by loading such a save.
var road = []::int
var rd_pct = []::int
var rd_cost = []::int
var rd_middle = []::int

// Team pass cells as a save from before #342 holds them (a gate's team + 1): saved_pad moves them to core's pass_team.
var gate = []::int

// ---- resources on the map (#342: from core's lib/map)
// What's left on each cell, farms (cells pooled on one anchor), and what a cell turns into when used up, reseeded or
// cleared. lib/kit_map has what reads and changes them.
var amount = []::int          // resource left (a pooled cell's is on its anchor)
var pool = []::int            // a farm's cells: the anchor cell holding the shared amount, or -1
var resource_cells = []::int  // every cell that started with a resource, ascending (and farms' anchors)
var tr_res = []::int          // per terrain: resource kind (index + 1), or 0
var tr_amount = []::int
var tr_depleted = []::int  // what it turns into when used up, or -1
var tr_reseed = []::int
var tr_cleared = []::int
var fog_left = []::[int]   // per player: what was left per cell as they last saw it (the fog's memory, cell_memory_add)

