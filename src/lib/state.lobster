import core.state
import core.schedule

// ------------------------------------------------------------------ state
// The World's arrays (world.gd, units.gd, sim_map.gd), as globals. Units are parallel int columns
// in slot order (ascending id); unit_columns() lists them for removal.

// A command (commands.gd): the tick it runs, its code (CMD_* in consts), the player, four ints and the
// unit ids. Shift-queued copies in a unit's queue (units.orders) keep their formation slot.
class Cmd:
    run_tick:int
    code:int
    player:int
    a:int
    b:int
    c:int
    d:int
    ids:[int]
    seq:int
    queue = 0    // 1: shift-queued
    slotted = 0  // 1: a queued MOVE / ATTACK_MOVE's copy, with its own slot and the group's
    sx = 0
    sy = 0
    group = 0
    fx = 0
    fy = 0
    pace = 0

var extras = dictionary<string, [int]>(64)  // the scenario's EXTRA section

// Map (sim_map.gd): walk grids per lane, terrain speed percent per movement class and cell.
var W = 0
var H = 0
var walks = []::[int]
var roomy = []::[int]  // per lane: 1 where the cell and its 8 neighbours are on the map and walkable
var tight = []::[int]  // per lane: cells not roomy per ROOM_CHUNK block
var room_cw = 0
var speed_pct = []::[int]
var speed_row = []::[int]  // per movement class: its speed (per cent) on each terrain (rules movement.terrain_speed)
var opaque = []::int       // 1 where a cell blocks sight (trees)
var level = []::int        // ground level per cell
var num_players = 0
var lane_base = []::int  // per player
var teams = []::int      // per player
var lost = []::int       // per player: units killed so far

// Host rules the port reads (rules.combat, rules.high_ground, rules.fog).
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
var r_high_sight_unit = 0  // rules.high_ground.sight_unit: tiles more sight a level up
var has_heights = 0        // the map has hills
var r_fog_every = 0
var r_fog_unit = 0
var r_fog_worker = 0

// Unit types (World._make_type, Combat.type_vectors). Vectors are per armour class.
var num_classes = 0
var t_speed = []::int
var t_radius = []::int
var t_role = []::int    // formation band (World._form_role)
var t_gap = []::int     // form_gap
var t_form_r = []::int  // half its footprint with its crew, for its slot in a formation; 0: its radius (#253)
var t_worker = []::int
var t_harmless = []::int
var t_healer = []::int
var t_ranged = []::int
var t_reach = []::int
var t_reload = []::int
var t_shot_speed = []::int
var t_min_damage = []::int
var t_sight = []::int  // the line's own sight plus research
var t_mclass = []::int
var t_air = []::int       // per unit type: 1 for an aircraft (winged creatures aren't: melee can reach them)
var t_hits_air = []::int  // per unit type: 1 if its weapon can hit an aircraft
// A gun on a unit that turns on its own (a part's stats.mounts): tenths of a degree, ticks, milli-tiles. Its weapon falls
// back on the unit's where it says nothing.
class Mount:
    part:string             // the voxel part it turns, or "" for a gun fixed to the hull
    rest:int                // its rest facing, off the hull
    arc:int                 // how far it goes either side of that (1800: all the way round)
    turn:int                // a tick
    tolerance:int           // how far off its target it can fire
    range:int               // 0: the unit's
    reload:int              // 0: the unit's
    attack:int              // -1: the unit's
    damage:int              // its attack's class
    shot:string             // its look in shots.json, or "" for the unit's
    atk:[int]               // the attack by class, with the unit's bonuses; empty: the unit's
var t_mounts = []::[Mount]  // per unit type: its mounts; none: the body is its one weapon
var t_atk = []::[int]
var t_arm = []::[int]
var t_cls = []::[int]
var t_counters = []::[int]  // classes past the base three it has a bonus against

// Units (units.gd), slots sorted by id. reach, task, perch, patient, gspot are constant here.
var unit_changes = 0  // bumped on every unit added, put back or removed (units.changes)
var u_id = []::int
var u_owner = []::int
var u_kind = []::int
var u_x = []::int
var u_y = []::int
var u_tx = []::int
var u_ty = []::int
var u_moving = []::int
var u_arrive = []::int
var u_wx = []::int
var u_wy = []::int
var u_group = []::int
var u_stuck = []::int
var u_prog = []::int
var u_fkey = []::int
var u_speed = []::int
var u_radius = []::int
var u_mclass = []::int
var u_pace = []::int
var u_block = []::int  // the marching block it keeps its place in (+1; 0: none), and that place from the block's centre
var u_bx = []::int
var u_by = []::int
var u_vx = []::int  // its velocity: milli-tiles a tick (#346)
var u_vy = []::int
var u_hp = []::int
var u_foe = []::int
var u_cooldown = []::int
var u_stance = []::int   // Combat NONE / ORDERED / AUTO / ATTACK_MOVE / RETURN
var u_posture = []::int  // Combat AGGRESSIVE / DEFENSIVE / STAND / PASSIVE
var u_gx = []::int
var u_gy = []::int
var u_amx = []::int
var u_amy = []::int
var u_amc = []::int
var u_task = []::int        // Economy NONE / GATHER / RETURN / BUILD
var u_target = []::int      // resource cell (GATHER) or building id (RETURN, BUILD)
var u_home = []::int        // resource cell to go back to after a drop-off, or -1
var u_gspot = []::int       // its standing spot round `home`, or -1
var u_carry_kind = []::int  // resource index + 1, or 0
var u_carry = []::int
var u_work = []::int   // ticks into the current gather (or build, or wait)
var u_reach = []::int  // 0: arrive at (tx, ty); 1: next to the rect below; 2: (tx, ty), its place beside the rect
var u_rx0 = []::int
var u_ry0 = []::int
var u_rx1 = []::int
var u_ry1 = []::int
var u_patient = []::int  // healers: the unit id being healed (or walked to), or 0
var u_route = []::int    // trade carts: the home market's id (target: the far one), or 0
var u_ready = []::int    // packing engines: ticks stood unpacking, or below 0 while packing up (World._pack)
var u_perch = []::int    // walls you stand on (walls.gd), cells + 1: the walkway cell it stands on (0: the ground)
var u_wgoal = []::int    // on a wall: the cell it walks to + 1; climbing: where it goes once up
var u_wnext = []::int    // on a wall: the next cell on its way + 1
var u_wexit = []::int    // on a wall: the way down it is leaving by (a building or siege tower id), or 0
var u_wtime = []::int    // on a wall: ticks left climbing down, or 0
var u_hull = []::int     // a turret: the way its hull last moved (tenths of a degree)
var u_lx = []::int       // a turret: where the hull was when that was worked out
var u_ly = []::int
var u_mount = []::[int]   // per unit: its mounts' aim, target and cooldown, in threes (combat.lobster)
var u_inside = []::[int]  // per unit: units riding inside it (a siege tower, lib/board): REC_SIZE ints each, by id
var u_orders = []::[Cmd]  // per unit: shift-queued orders, oldest first (units.orders)

// The columns in unit_fields order (the hash, the scenario file), then the rest.
def unit_columns() -> [[int]]:
    return [ u_id, u_x, u_y, u_tx, u_ty, u_moving, u_arrive, u_wx, u_wy, u_group, u_stuck, u_prog, u_fkey, u_pace,
             u_hp, u_foe, u_cooldown, u_stance, u_posture, u_gx, u_gy, u_amx, u_amy, u_amc,
             u_task, u_target, u_home, u_gspot, u_carry_kind, u_carry, u_work, u_reach, u_rx0, u_ry0, u_rx1, u_ry1, u_patient,
             u_route, u_ready, u_perch, u_wgoal, u_wnext, u_wexit, u_wtime, u_hull, u_lx, u_ly,
             u_owner, u_kind, u_speed, u_radius, u_mclass, u_block, u_bx, u_by, u_vx, u_vy ]

// What hooks keep (hooks/active.lobster's hook_declare): saved and hashed like the sim's own. A column per name; a unit's
// by its id, so it stays with the unit through a garrison and needn't change when units come and go.
var hook_unit_names = []::string
var hook_unit_cols = []::[int]
var hook_player_names = []::string
var hook_player_cols = []::[int]
var hook_building_names = []::string
var hook_building_cols = []::[int]
var hook_tick_types = []::int  // the unit types that asked for hook_unit_tick
var hook_stopped = []::string      // the packs whose rules (their Lua) stopped this match, by id: they stay stopped
var hook_stopped_why = []::string  // and why

def hook_declare_unit(name:string) -> int:
    hook_unit_names.push(name)
    hook_unit_cols.push([]::int)
    return hook_unit_names.length - 1

// The hook column "inside", or -1: a pack's rule sets it 1 while a unit is inside a building (seated at an inn), and then
// the view doesn't draw it and the crowd at the door leaves it out, as a carrier inside (#120).
def inside_col() -> int: return find(hook_unit_names) n: n == "inside"

def hook_unit_get(col:int, i:int) -> int:
    let id = u_id[i]
    return if id < hook_unit_cols[col].length: hook_unit_cols[col][id] else: 0

def hook_unit_set(col:int, i:int, v:int):
    let id = u_id[i]
    while hook_unit_cols[col].length <= id: hook_unit_cols[col].push(0)
    hook_unit_cols[col][id] = v

def hook_declare_player(name:string, players:int) -> int:
    hook_player_names.push(name)
    hook_player_cols.push(map(players): 0)
    return hook_player_names.length - 1

let UNIT_HASHED = 47    // the columns hashed (unit_fields)
var t_tags = []::[int]  // per unit type: its eval's tags (class indexes), as its line stands
var t_damage = []::int  // per unit type: its attack's class (0 melee, 1 pierce, ...)

// This tick's events (World.events), for the bots: hits, deaths, shots. Not state.
let EV_HIT = 0     // a: by, b: to, c: damage
let EV_DIE = 1     // a: id, b: 1 for a building
let EV_SHOT = 2    // a: by, b: to
let EV_MISS = 3    // a: by (a shot in the ground at x, y); the view's (the bots don't read these three)
let EV_HEAL = 4    // a: by, b: to
let EV_SPLASH = 5  // c: radius (a stone or a charge comes down at x, y)
// Goods and work (#187), for tests, the MCP and the panel to follow one good or one carrier. a: the unit (0: none),
// b: the building (or the cell, for EV_GATHER), c: the resource, n: how many; x, y where.
let EV_PICK = 10     // a carrier took n of c out of building b
let EV_DROP = 11     // a unit put n of c into building b (a carrier's delivery, a gatherer's drop-off)
let EV_GATHER = 12   // unit a took n of c from cell b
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
let EV_PACK = 100    // a pack's own (lua emit): EV_PACK + its code
// The kinds by name ("" for none); a pack's own are "pack:<code>". A game or addon adds its own with event_kind_add.
let EV_NAMES = [ "hit", "die", "shot", "miss", "heal", "splash", "", "", "", "", "pick", "drop", "gather", "made", "used", "built",
    "trained", "lost", "taken", "put", "sent", "stock_taken", "stock_put", "contact", "expired" ]

// A new kind of event named `name` (or the one it already is), below EV_PACK. Games and addons call it once at load, in a
// fixed order, so every machine numbers them alike. Events aren't state: the number only has to agree within a build.
def event_kind_add(name:string) -> int:
    let k = find(EV_NAMES): _ == name
    if k >= 0: return k
    assert EV_NAMES.length < EV_PACK
    EV_NAMES.push(name)
    return EV_NAMES.length - 1

def ev_name(k:int) -> string: return if k >= EV_PACK: "pack:{k - EV_PACK}" else: if k < EV_NAMES.length: EV_NAMES[k] else: string(k)

def ev_kind(name:string) -> int:  // (-1: no such kind)
    if starts_with(name, "pack:"): return EV_PACK + string_to_int(substring(name, 5, name.length - 5))
    if name == "": return -1
    return find(EV_NAMES): _ == name
class Event:
    kind:int
    a:int
    b:int
    c:int
    x:int
    y:int
    n:int
var events = []::Event   // this tick's (step empties it first); not state: never saved or hashed
var events_on = false  // the bots, the tests and the MCP read them

let REC_ID = 0  // a sheltering unit's record (garrison.gd)
let REC_KIND = 1
let REC_HP = 2
let REC_POSTURE = 3
let REC_CARRY_KIND = 4
let REC_CARRY = 5
let REC_HOME = 6
let REC_SIZE = 7

// Unit types' economy (World._make_type): pop, train time, cost vector, research and bonuses.
var t_pop = []::int
var t_train_ticks = []::int
var t_hp = []::int
var t_posture = []::int
var t_carry_add = []::int
var t_build_pct = []::int
var t_player = []::int
var t_age = []::int
var t_cost = []::[int]

// Buildings (buildings.gd), slots sorted by id; ids shared with units.
var b_id = []::int
var b_owner = []::int
var b_kind = []::int
var b_cx = []::int
var b_cy = []::int
var b_sx = []::int
var b_sy = []::int
var b_hp = []::int
var b_progress = []::int
var b_done = []::int
var b_train = []::int
var b_rally_x = []::int
var b_rally_y = []::int
var b_cooldown = []::int  // shooting buildings: ticks until the next volley
var b_diag = []::int      // 0: the whole rect; 1 or 2: a diagonal gate, the cells on one diagonal of its square
var b_queue = []::[int]   // unit type indexes, head first
var b_inside = []::[int]  // units sheltering inside (garrison.gd): REC_SIZE ints each, by id
var b_hold = []::[int]    // per resource: what the building holds now (stocked economies; empty in a pool one)
var b_want = []::[int]    // per resource: still to be brought to it, not yet a carrier's job (lib/carry, #49)
var b_resv = []::[int]    // per resource: of what it holds, how much carriers are on their way to fetch
var b_coming = []::[int]  // per resource: on its way to it in a carrier's job
var b_make = []::int      // ticks left of the round its recipe is making (0: idle; lib/recipes, #50)
var b_site = []::[int]    // per resource: a stocked economy's site, what it costs (empty once built, and in a pool economy; #59)
var produced = []::[int]      // [resource][player]: what recipes made, for the record (like gathered)
var jb_id = []::int       // carriers' jobs (lib/carry), by id: the carrier's id, from and to (building ids), what, how many, phase
var jb_unit = []::int
var jb_from = []::int
var jb_to = []::int
var jb_res = []::int
var jb_n = []::int
var jb_phase = []::int
var jb_want = []::int    // 1: the job answers a want (0: a workshop's goods on their way to a store)
var next_job = 1
var carry_dirty = []::int  // per player: 1 when its wants, stores or carriers changed since it was last matched

// A building's column, by its id like a unit's hook column (#78).
def hook_declare_building(name:string) -> int:
    hook_building_names.push(name)
    hook_building_cols.push([]::int)
    return hook_building_names.length - 1

def hook_building_get(col:int, b:int) -> int:
    let id = b_id[b]
    return if id < hook_building_cols[col].length: hook_building_cols[col][id] else: 0

def hook_building_set(col:int, b:int, v:int):
    let id = b_id[b]
    while hook_building_cols[col].length <= id: hook_building_cols[col].push(0)
    hook_building_cols[col][id] = v

def building_columns() -> [[int]]:
    return [ b_id, b_owner, b_kind, b_cx, b_cy, b_sx, b_sy, b_hp, b_progress, b_done, b_train, b_rally_x, b_rally_y, b_cooldown, b_diag ]

// Shooting buildings and garrisons, per building type (buildings.json attack, garrison).
var bt_attacks = []::int  // 1 if it has an attack
var bt_atk_class = []::int
var bt_atk = []::int
var bt_range = []::int  // tiles
var bt_reload = []::int
var bt_arrows = []::int    // its own arrows (one more per unit inside)
var bt_garrison = []::int  // how many it holds
var bt_gate = []::int
var bt_wall = []::int        // a wall piece (`line`)
var bt_over_trees = []::int  // sees over trees (fog)
var r_fog_tower = 0
var r_garrison_heal_every = 0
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
var r_call_range = 0
var garrison_not = []::int  // tags (classes) that don't fit in a building (workers always do)

// Heroes (heroes.gd) and the match (match.gd).
var hero_types = []::int  // the unit types that are heroes, in order
var hero_id = []::int     // per hero type (alongside hero_types): its living hero's id, 0 with none
var hero_fell = []::int   // ... the tick + 1 it last fell, 0 if never
var r_aura = 0            // milli-tiles
var r_regen = 0
var r_revive = 0
var r_revive_pct = 0
var winner = -1
var defeated = []::int
var started_with_town = []::int

// Building types (Economy.load_btypes), and per player what research and the race make of them.
var bt_size = []::int
var bt_build_ticks = []::int
var bt_pop = []::int
var bt_sight = []::int
var bt_age = []::int
var bt_more_from_age = []::int
var bt_water = []::int
var bt_line = []::int
var bt_tower = []::int
var bt_farm = []::int
var bt_land = []::int  // a farm: the terrain it becomes on land, in water
var bt_wet = []::int
var bt_workers = []::int  // a farm: how many work it at once
var bt_special = []::int  // pens, gates, ladders, walls you stand on: not in the spike
var bt_drop = []::[int]   // per resource: 1 if it takes it in
var bt_hold = []::[int]   // per resource: how much of it a building of this type holds (buildings.json holds; 0: none)
var bt_store = []::int    // 1: what it holds counts as its owner's stock (a storehouse); stocked economies only
var bt_after = []::[int]  // building types a player needs one finished of before it may lay this one (buildings.json "after", #105)
var bt_road = []::int     // the road kind a road plan of this type lays when built (rules economy.roads), or -1 (#51)
var bt_ground = []::int   // the terrain a plan of this type becomes when built (buildings.json "becomes": {"terrain"}), or -1 (#123)
var bt_stages = []::[int]  // per type: buildings.json "stages", each its share of the build in percent then a flag per resource for the goods it uses; [] for one stage as before (#193)
var bt_foundation = []::int  // per type: buildings.json "foundation_pct", the share of its site built with no goods; -1: the rules' foundation_pct (#192)
var bt_drag = []::int     // 1: laid by dragging, a plan a cell, as a road is (buildings.json "drag", #123)
var bt_bridge = []::int   // a road plan that spans water: built, it stands as a bridge (lib/bridges) (#51)
var bt_in = []::[int]     // per resource: what one round of its recipe takes (buildings.json makes.in; lib/recipes, #50)
var bt_out = []::[int]    // per resource: what one round makes (makes.out)
var bt_offer = []::[int]  // per resource: 1 if carriers may take it from here to whoever asks (makes.out, and "offers")
var bt_make_ticks = []::int  // one round's time (makes.time); 0: no recipe
var bt_reseed = []::[int]
var bm_hp = []::[int]  // [player][type]
var bm_pop = []::[int]
var bm_sight = []::[int]
var bm_food = []::[int]  // a farm's food when sown (Economy.farm_food)
var bm_lacks = []::[int]
var bm_trains = []::[[int]]  // [player][type]: the unit types it trains
var bm_cost = []::[[int]]    // [player][type]: Economy.bcost

var bt_name = []::string
var bt_cost = []::[int]  // the price as listed (the bots check it for farms)
var bt_roles = []::int   // per type: a bit per ROLE_NAMES entry it plays (buildings.json "roles", D-192)

// Building roles: what the sim and the bots look a building type up by, never its id. A farm, a pen
// and a drop-off are known by their own fields (becomes, pen, drop_off) and need no role.
let ROLE_NAMES = [ "hub", "housing", "trade", "barracks", "tower", "defence", "wonder" ]
let ROLE_HUB = 1       // the town's heart: a player without one is out; herds and the bots' home
let ROLE_HOUSING = 2   // what the bots build for room
let ROLE_TRADE = 4     // a market: buying, selling and trade carts
let ROLE_BARRACKS = 8  // the bots' first army building, before the first age
let ROLE_TOWER = 16    // the tower the bots put up where they were raided
let ROLE_DEFENCE = 32  // a strong point guarding a crossing
let ROLE_WONDER = 64   // stood long enough, it wins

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
var map_version = 0  // bumped on every cell change (SimMap.version; the bots' reach relabels)

// Players' economy.
var num_resources = 0
var gather_spots = []::int  // per resource: 1 spots all round, 2 the four sides, 0 anywhere in reach
var ages = []::int
var auto_reseed = []::int
var pop = []::int
var pop_cap = []::int
var stock = []::[int]  // [resource][player]; in a stocked economy the sum of what the owner's stores hold
var r_stocked = 0      // rules economy.model "stocked": goods sit in buildings (b_hold), not in one pool (#48)
var r_foundation_pct = 0  // rules economy.foundation_pct: the share of a stocked site built with no goods brought, its foundation (#105)
var r_stages_ahead = 0  // rules economy.stages_ahead: how many stages past the one a site is at may have their goods fetched already (#193)
var r_goods_after_foundation = 0  // rules economy.goods_after_foundation: a site's goods are fetched only once its foundation is built (#138)
var r_inside_ticks = 0  // how long a carrier is inside a building at each pick-up and drop (rules economy "inside_ticks", #120)
var r_door_step = 0  // rules economy "door_step": ticks a carrier takes stepping through a door, in and again out, seen (#164)
var r_idle_aside = 0  // rules economy "idle_aside": an idle carrier steps off a doorway, or another's spot, to an open cell beside it (#164)
var r_solid = 0  // rules economy "solid_bodies": units never walk through each other; one that would waits or steps to its right (#165)
var r_workers_pass = 0  // rules economy "workers_pass": a side's workers on the move slip past each other (#102; a rule since #104: by default on in a stocked economy without solid bodies)
var r_doors = 0  // rules economy "doors": units go in and out of a finished building by the tile in front of its door (#133)
var r_carrier_load = 1  // rules economy.carrier_load: what a carrier takes on one trip (#49)
var r_carrier_slots = []::string  // rules economy.carriers: the roster slots whose units carry (#61)
var rd_names = []::string  // rules economy.roads: each road kind's name (#51)
var rd_pct = []::int  // and a walker's speed on it, per cent
var rd_cost = []::int  // and a path's cost to cross it, per cent of open ground's: how much paths keep to it (#129)
var rd_middle = []::int  // and 1 if walkers on it go tile centre to tile centre down its middle, never cutting off it
var road = []::int  // per cell: 0, or 1 + the road kind on it; empty until the first road is laid (#51)
var step_s = []::int  // per cell, with roads on the map: the flow field's cost to cross it straight (10, less on a road)
var step_d = []::int  // and diagonally (14, less on a road)
var gathered = []::[int]
var gather_ticks = []::[int]  // [player][resource]
var next_id = 0
var r_carry = 0
var r_carry_of = []::int  // per resource, the most a gatherer carries home at once (rules economy "carry_of": a felled tree is one trunk, #109), or 0
var r_queue_max = 0
var r_pop_max = 0
var r_fog_building = 0
var r_high_sight_building = 0

// Whether unit i is inside a building now: a carrier at a pick-up or drop, a gatherer at its drop-off, for
// r_inside_ticks (counted in u_work), or one a pack's rule put inside (hc: inside_col()). The view doesn't draw it.
def is_inside(i:int, hc:int) -> bool:
    return (r_inside_ticks > 0 and (u_task[i] == T_CARRY or u_task[i] == T_RETURN) and u_work[i] > 0) or (hc >= 0 and hook_unit_get(hc, i) != 0)

def remove_unit(i:int):
    unit_changes++
    for(unit_columns()) col: col.remove(i)
    u_orders.remove(i)
    u_mount.remove(i)
    u_inside.remove(i)

var tick = 0
var next_group = 1

// Shots in flight (shots.gd): SHOT_STRIDE ints a shot, in loosing order.
var shots = []::int

// Fog (fog.gd): per player, a byte per cell (0 unseen, 1 explored, 2 visible), and the cells lit
// at its last update.
var fog = []::[int]
var fog_lit = []::[int]

// The tick's start, for _sidestep / _queued / _passed (World._move's _ox ...: in GDScript the live arrays).
var o_x = []::int
var o_y = []::int
var o_moving = []::int
var o_stuck = []::int
var o_wx = []::int
var o_wy = []::int

// Spatial buckets (spatial.gd): bucket c holds sp_items[sp_start[c] .. sp_end[c] - 1], slots ascending.
var sp_start = []::int
var sp_end = []::int
var sp_items = []::int
var sp_cell = []::int
var sp_cursor = []::int
var sp_used = []::int  // the cells that hold units since the last build (spatial_build empties only these)

// Formation scratch: each unit's slot, how far ahead / aside it stands.
var slot_x = []::int
var slot_block = []::int  // a formation's block for each unit (+1), and its place in it
var slot_bx = []::int
var slot_by = []::int

// Marching blocks (lib/orders.lobster): a big order's blocks, each a moving centre its units keep their places round.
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

// Separation scratch.
var s_pushx = []::int
var s_pushy = []::int
var s_planted = []::int
let s_inside = []::int  // 1: inside a building at a pick-up or drop (#120), out of the crowd
def remove_building(b:int):
    if r_stocked and bt_store[b_kind[b]]:  // what a store held goes with it
        for(b_hold[b]) n, r: stock[r][b_owner[b]] -= n
    for(building_columns()) col: col.remove(b)
    b_queue.remove(b)
    b_inside.remove(b)
    b_hold.remove(b)
    b_want.remove(b)
    b_resv.remove(b)
    b_coming.remove(b)
    b_make.remove(b)
    b_site.remove(b)

// A unit back in the arrays under an id it had before (out of a building), in its place by id
// (Units.insert, with units.gd _put's defaults). Its slot.
def insert_unit(uid:int, owner:int, k:int, x:int, y:int, speed:int, radius:int, hp:int) -> int:
    let found, at = binary_search(u_id, uid)
    assert not found
    let v = [ uid, x, y, x, y, 0, 0, x, y, 0, 0, -1, -1, 0,
              hp, 0, 0, 0, 0, x, y, 0, 0, -1,
              0, -1, -1, -1, 0, 0, 0, 0, 0, 0, 0, 0, 0,
              0, 0, 0, 0, 0, 0, 0, 0, x, y,
              owner, k, speed, radius, 0, 0, 0, 0, 0, 0 ]
    unit_changes++
    for(unit_columns()) col, n: col.insert(at, v[n])
    u_orders.insert(at, [])
    u_mount.insert(at, [])
    u_inside.insert(at, [])
    return at

var t_hero = []::int         // per unit type: 1 for a hero
var t_heal = []::int         // per unit type: its eval's heal (0: not a healer's)
var fog_seen = []::[[int]]   // per player: enemy buildings remembered as last seen (fog.lobster remember)
var fog_ground = []::[int]   // per player: the terrain per cell as they last saw it (Fog's fog_ground: the view draws it)
var fog_left = []::[int]     // per player: what was left per cell as they last saw it
var fog_watch = []::int      // 1 where a cell held a resource at the start or has changed since: only those can differ
var t_eval_attack = []::int  // per unit type: its eval attack with research (the counter-pick)
var t_bonus = []::[int]      // per unit type: its eval bonus vector with research
var t_slot = []::string      // per unit type: its roster slot
var t_trader = []::int
var t_carrier = []::int  // per unit type: 1 for a carrier (tags "carrier"): it takes jobs from lib/carry (#49)
var resource_names = []::string
var staple_resources = []::int  // the resources bots buy when short (resources.json "staple")
var tr_names = []::string
var start_x = []::int  // the map starts, milli-tiles
var start_y = []::int
var slot_names = []::string
var slots_lacked = []::[int]  // per player: slot indexes (slot_names) its race lacks
var trade_lacked = []::int

def slot_index(slot:string) -> int:
    for(slot_names) s, k:
        if s == slot: return k
    return -1

// Animals (animals.gd) and the rest of the types' flags, declared here: combat reads them.
let B_NONE = 0
let B_FLEE = 1
let B_FIGHT = 2
let B_HERD = 3
var gaia = -1
var claim_tiles = 4
var t_behave = []::int        // per unit type: B_NONE / FLEE / FIGHT / HERD
var t_flee = []::int          // per unit type: milli-tiles it bolts
var t_food = []::int          // per unit type: the carcass's food
var bt_pen_animals = []::int  // per building type (0: not a pen)
var bt_pen_food = []::int
var bt_pen_food_ticks = []::int
var bt_pen_breed_ticks = []::int
var herd_spots = dictionary<int, [int]>(16)  // Town Center id -> [x, y], chosen once
var t_no_heal = []::int
var t_animal = []::int

// Map bridges (bridges.gd): per bridge its id, deck cells, rect (milli-tiles, inclusive), state.
var br_id = []::int
var br_cells = []::[int]
var br_x0 = []::int
var br_y0 = []::int
var br_x1 = []::int
var br_y1 = []::int
var br_hp = []::int
var br_up = []::int
var br_work = []::int
var br_payer = []::int
var br_full_hp = 0
var br_ticks = 1
var br_cost = []::int
var br_arm = []::int

// Walls you stand on, gates, ladders (walls.gd, buildings.json), per building type.
var bt_length = []::int
var bt_stairs = []::int
var bt_ladder = []::int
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
var rubble = dictionary<int, [int]>(64)  // cell -> [terrain it was, owner, kind, cx, cy, along]
var rubble_cells = []::int               // its keys, ascending

// Slowing this tick (abilities.gd slow_now), read by the moves.
var slow_ids = []::int  // this tick: unit id -> its speed pct (webs, sticky hits)
var slow_pcts = []::int
var t_wade = []::int  // per unit type: the swamp folk's bonus (no terrain slows it)

// Packs' rules (lua/api, #239): units held still, sight lent for a while, and cells kept secret until found.
var frozen_ids = []::int    // unit id -> the tick it may move and strike again (ids ascending)
var frozen_until = []::int
let REVEAL = 5              // reveals, flat: player, x, y, radius in tiles, ends (tick)
var reveals = []::int
var secret_cells = []::int  // hidden cells, ascending, each with the players who know it (a bit each)
var secret_known = []::int

// Whether unit i is held still this tick (a pack's freeze): it neither moves nor strikes.
def is_frozen(i:int) -> bool:
    if not frozen_ids.length: return false
    let found, at = binary_search(frozen_ids, u_id[i])
    return found and frozen_until[at] > tick

// Whether player p knows cell c: every cell but a secret one, and a secret one its team has found.
def cell_known(p:int, c:int) -> bool:
    if not secret_cells.length or p < 0: return true
    let found, at = binary_search(secret_cells, c)
    if not found: return true
    let mask = secret_known[at]
    for(num_players) q:
        if teams[q] == teams[p] and (mask >> q) & 1: return true
    return false

// Worn trails (trails.gd), read by the moves.
var wear = []::int
var tr_every = 10
var tr_add = 1
var tr_max = 120
var tr_decay_every = 100
var tr_decay = 1
var tr_trail = 30
var tr_speed_pct = 0

// The market's rules as they were before they were rules (a save from before #189 has none).
def trade_rules_default():
    r_currency = max(0, find(resource_names) n: n == "gold")
    r_trade_lot = TRADE_LOT
    r_trade_step = TRADE_STEP
    r_trade_low = TRADE_LOW
    r_trade_high = TRADE_HIGH
    r_trade_sell_pct = TRADE_SELL_PCT

// Saves outlive builds (D-141): a per-unit or per-building variable added since a save was made comes back from it
// empty (flexbuffers give a missing field its empty value), so it's padded here with 0 for every unit and building.
// Anything else whose empty value is wrong mid-match needs its own fix after loading.
def pad_saved_columns():
    while t_form_r.length < t_gap.length: t_form_r.push(0)
    while u_mount.length < u_id.length: u_mount.push([])
    while u_inside.length < u_id.length: u_inside.push([])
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
    for(unit_columns()) col:
        while col.length < u_id.length: col.push(0)
    for(building_columns()) col:
        while col.length < b_id.length: col.push(0)

// ---- buildings by id and the ground they cover (core: queries and attachment read them, not only the RTS kit)

def b_index_of(bid:int) -> int:
    let found, at = binary_search(b_id, bid)
    return if found: at else: -1

// A cell's box in sim units (inclusive).
def cell_rect(cell:int) -> int, int, int, int:
    let x = (cell % W) * TILE
    let y = (cell / W) * TILE
    return x, y, x + TILE - 1, y + TILE - 1

def building_rect(b:int) -> int, int, int, int:
    if b_diag[b] != 0: return cell_rect((b_cy[b] + b_sy[b] / 2) * W + b_cx[b] + b_sx[b] / 2)
    let x = b_cx[b] * TILE
    let y = b_cy[b] * TILE
    return x, y, x + b_sx[b] * TILE - 1, y + b_sy[b] * TILE - 1

// ---- the tile map's sight index: what blocks sight, per CHUNK x CHUNK block (core: line of sight over the map is the
// tile map's, whoever asks; lib/map keeps it up to date)
var opaque_chunks = []::int  // sight-blocking cells per CHUNK x CHUNK block
var level_chunks = []::int   // the highest level per block
var chunk_w = 0

def make_chunks():
    chunk_w = (W + CHUNK - 1) / CHUNK
    let ch = (H + CHUNK - 1) / CHUNK
    opaque_chunks = map(chunk_w * ch): 0
    level_chunks = map(chunk_w * ch): 0
    for(W * H) c:
        let b = (c / W / CHUNK) * chunk_w + (c % W) / CHUNK
        opaque_chunks[b] += opaque[c]
        level_chunks[b] = max(level_chunks[b], level[c])
var sight_cache_version = 0  // bumped when a cell starts or stops blocking sight (map.lobster refresh)

// ---- where units stand by buildings and each other (#264: core geometry the RTS kit and movement share)

def is_enemy(a:int, b:int) -> bool: return teams[a] != teams[b]

def gap_b(i:int, b:int) -> int:
    if b_diag[b] != 0:  // to the nearest cell of a diagonal gate (Buildings.gap)
        var best = 1 << 30
        for(b_sy[b]) k:
            let gx0 = (b_cx[b] + (if b_diag[b] == 1: k else: b_sx[b] - 1 - k)) * TILE
            let gy0 = (b_cy[b] + k) * TILE
            let dx = max(max(gx0 - u_x[i], 0), u_x[i] - (gx0 + TILE))
            let dy = max(max(gy0 - u_y[i], 0), u_y[i] - (gy0 + TILE))
            best = min(best, isqrt(dx * dx + dy * dy))
        return best - u_radius[i]
    let x0 = b_cx[b] * TILE
    let y0 = b_cy[b] * TILE
    let dx = max(max(x0 - u_x[i], 0), u_x[i] - (x0 + b_sx[b] * TILE))
    let dy = max(max(y0 - u_y[i], 0), u_y[i] - (y0 + b_sy[b] * TILE))
    return isqrt(dx * dx + dy * dy) - u_radius[i]

// The cells under building b, row by row (a diagonal gate's: its diagonal).
def footprint(b:int) -> [int]: return cells_of(b_cx[b], b_cy[b], b_sx[b], b_sy[b], b_diag[b])

// Where a unit of kind k (radius r) coming out at (x, y) for side p stands: there if no one's body is in the way, or else
// the nearest point round it clear of everyone, rings a body apart (#394: on top of the last one out, the two were
// shoved apart and every new one pushed the crowd at the rally point further out). For unit `skip` itself, retargeting
// beside a spot taken (#396), also clear of where its side's others on their way are going.
def clear_point(p:int, k:int, x:int, y:int, skip:int = -1) -> int, int:
    let r = t_radius[k]
    let ln = lane_base[p] + t_mclass[k]
    let air = t_air[k]
    def free(px:int, py:int) -> bool:
        if not walkable(px, py, ln): return false
        for(u_x.length) j:
            if j != skip and t_air[u_kind[j]] == air:
                let rr = r + u_radius[j]
                if dist2(px, py, u_x[j], u_y[j]) < rr * rr: return false
                if skip >= 0 and u_moving[j] == 1 and u_owner[j] == p and u_reach[j] == 0 and dist2(px, py, u_tx[j], u_ty[j]) < rr * rr: return false  // (nor where another on its way is going)
        return true
    if free(x, y): return x, y
    for(CLEAR_RINGS) rg:
        let d = (rg + 1) * r * 2
        let n = (rg + 1) * 8
        var bx = -1
        var by = -1
        var bd = -1
        for(n) a:
            let ang = a * 256 / n
            let px, py = off_walls(x + cos_a(ang) * d / ONE, y + sin_a(ang) * d / ONE, r, ln)
            if free(px, py) and clear_path(x, y, px, py, r, ln):  // (on its own side of a wall or the water)
                if skip < 0: return px, py
                let dd = dist2(px, py, u_x[skip], u_y[skip])  // (the one beside the spot nearest where it is)
                if bd < 0 or dd < bd:
                    bd = dd
                    bx = px
                    by = py
        if bd >= 0: return bx, by
    return x, y

// The cells of a footprint with its top-left on (x0, y0), row by row: the rect, or a diagonal's (Buildings.cells).
def cells_of(x0:int, y0:int, w:int, h:int, d:int) -> [int]:
    let out = []::int
    for(h) dy:
        let y = y0 + dy
        if d != 0: out.push(y * W + (if d == 1: x0 + dy else: x0 + w - 1 - dy))
        else:
            for(w) dx: out.push(y * W + x0 + dx)
    return out
