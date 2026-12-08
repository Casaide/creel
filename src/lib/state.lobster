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

// Unit types (World._make_type, Combat.type_vectors). Vectors are per armour class.
var t_gap = []::int     // form_gap
var t_form_r = []::int  // half its footprint with its crew, for its slot in a formation; 0: its radius (#253)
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
var u_mount = []::[int]   // per unit: its mounts' aim, target and cooldown, in threes (combat.lobster)
var u_inside = []::[int]  // per unit: units riding inside it (a siege tower, lib/board): REC_SIZE ints each, by id
var u_orders = []::[Cmd]  // per unit: shift-queued orders, oldest first (units.orders)

// Core's unit columns: its id, owner and kind, where it is, where it's going and how fast. An addon or game adds its own
// with unit_columns_add (the strategy addon's foe, task, carry ..., #272, #273); unit_columns() is core's, then theirs, in the
// order they were added.
def core_unit_columns() -> [[int]]:
    return [ u_id, u_x, u_y, u_tx, u_ty, u_moving, u_arrive, u_wx, u_wy, u_group, u_stuck, u_prog, u_fkey, u_pace, u_hp,
             u_owner, u_kind, u_speed, u_radius, u_mclass, u_block, u_bx, u_by, u_vx, u_vy ]

// What sight and fog read (core's, for the fog addon): its rules, and the unit and building types' fields it needs.
var r_high_sight_unit = 0  // rules.high_ground.sight_unit: tiles more sight a level up
var has_heights = 0        // the map has hills
var r_fog_every = 0
var r_fog_unit = 0
var r_fog_worker = 0
var t_worker = []::int
var t_sight = []::int  // the line's own sight plus research
var t_mclass = []::int
var bt_attacks = []::int  // 1 if it has an attack
var bt_arrows = []::int    // its own arrows (one more per unit inside)
var bt_over_trees = []::int  // sees over trees (fog)
var r_fog_tower = 0
var bt_sight = []::int
var bm_sight = []::[int]
var r_fog_building = 0
var r_high_sight_building = 0
var fog_seen = []::[[int]]   // per player: enemy buildings remembered as last seen (fog.lobster remember)
let REVEAL = 5              // reveals, flat: player, x, y, radius in tiles, ends (tick)

// Column `name` of every unit, by slot (an addon's, looked up once: unit_columns()), or [] if there's none.
def unit_column(name:string) -> [int]:
    let k = find(unit_column_names()): _ == name
    return if k >= 0: unit_columns()[k] else: []

// Columns an addon or a game adds to every unit or building (#272): their names and a function giving the arrays (a
// function, since loading a save puts new arrays in the globals). Kept in step with the units: removed, padded and
// cleared with core's. Whoever adds them makes a new unit's values. Not state: registered as the program loads.
def columns_fn() -> [[int]]
class AddedColumns:
    owner:string
    names:[string]
    cols:columns_fn
var unit_columns_added = []::AddedColumns  // not state: filled as an addon is imported (unit_columns_add)
var building_columns_added = []::AddedColumns  // not state: the same (building_columns_add)

def unit_columns_add(owner:string, names:[string], cols:columns_fn):
    assert names.length == cols().length
    unit_columns_added.push(AddedColumns { owner, names, cols })

def building_columns_add(owner:string, names:[string], cols:columns_fn):
    assert names.length == cols().length
    building_columns_added.push(AddedColumns { owner, names, cols })

def added_columns(added:[AddedColumns]) -> [[int]]:
    let out = []::[int]
    for(added) a:
        let f = a.cols
        append_into(out, f())
    return out

def unit_columns() -> [[int]]: return append(core_unit_columns(), added_columns(unit_columns_added))

// A unit's line for the trace (trace:<tick>): its core columns, space-separated, or the line an addon sets in its place.
def unit_line_fn(i:int) -> string
class UnitLine:
    owner:string
    run:unit_line_fn
var unit_lines = []::UnitLine  // not state
def unit_line_set(owner:string, run:unit_line_fn): unit_lines = [ UnitLine { owner, run } ]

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

// This tick's events (World.events), for the bots: hits, deaths, shots. Not state.
// Goods and work (#187), for tests, the MCP and the panel to follow one good or one carrier. a: the unit (0: none),
// b: the building (or the cell, for EV_GATHER), c: the resource, n: how many; x, y where.
let EV_GATHER = 12   // unit a took n of c from cell b
let EV_PACK = 100    // a pack's own (lua emit): EV_PACK + its code
// The kinds by name ("" for none); a pack's own are "pack:<code>". A game or addon adds its own with event_kind_add.
let EV_NAMES = [ "hit", "die", "shot", "miss", "heal", "splash", "", "", "", "", "pick", "drop", "gather", "made", "used", "built",
    "trained", "lost", "taken", "put", "sent", "stock_taken", "stock_put", "contact", "expired", "scene" ]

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

let REC_SIZE = 7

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
var b_diag = []::int      // 0: the whole rect; 1 or 2: a diagonal gate, the cells on one diagonal of its square
var b_queue = []::[int]   // unit type indexes, head first
var b_inside = []::[int]  // units sheltering inside (garrison.gd): REC_SIZE ints each, by id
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

// Core's building columns, then those an addon or game added (building_columns_add).
def core_building_columns() -> [[int]]: return [ b_id, b_owner, b_kind, b_cx, b_cy, b_sx, b_sy, b_hp, b_progress, b_done, b_diag ]

def building_columns() -> [[int]]: return append(core_building_columns(), added_columns(building_columns_added))

// Shooting buildings and garrisons, per building type (buildings.json attack, garrison).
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

// Heroes (heroes.gd) and the match (match.gd).
var winner = -1
var defeated = []::int

// Building types (Economy.load_btypes), and per player what research and the race make of them.
var bt_line = []::int
var bt_store = []::int    // 1: what it holds counts as its owner's stock (a storehouse); stocked economies only
var bt_road = []::int     // the road kind a road plan of this type lays when built (rules economy.roads), or -1 (#51)
var bt_ground = []::int   // the terrain a plan of this type becomes when built (buildings.json "becomes": {"terrain"}), or -1 (#123)
var bt_stages = []::[int]  // per type: buildings.json "stages", each its share of the build in percent then a flag per resource for the goods it uses; [] for one stage as before (#193)
var bt_foundation = []::int  // per type: buildings.json "foundation_pct", the share of its site built with no goods; -1: the rules' foundation_pct (#192)
var bt_drag = []::int     // 1: laid by dragging, a plan a cell, as a road is (buildings.json "drag", #123)
var bt_bridge = []::int   // a road plan that spans water: built, it stands as a bridge (lib/bridges) (#51)

var bt_name = []::string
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
var map_version = 0  // bumped on every cell change (SimMap.version; the bots' reach relabels)

// Players' economy.
var ages = []::int
var pop = []::int
var pop_cap = []::int
var stock = []::[int]  // [resource][player]; in a stocked economy the sum of what the owner's stores hold
var r_stocked = 0      // rules economy.model "stocked": goods sit in buildings (b_hold), not in one pool (#48)
var rd_pct = []::int  // and a walker's speed on it, per cent
var rd_cost = []::int  // and a path's cost to cross it, per cent of open ground's: how much paths keep to it (#129)
var rd_middle = []::int  // and 1 if walkers on it go tile centre to tile centre down its middle, never cutting off it
var road = []::int  // per cell: 0, or 1 + the road kind on it; empty until the first road is laid (#51)
var step_s = []::int  // per cell, with roads on the map: the flow field's cost to cross it straight (10, less on a road)
var step_d = []::int  // and diagonally (14, less on a road)
var gathered = []::[int]
var next_id = 0

// Whether unit i is inside a building now, out of the crowd and not drawn: one a pack's rule put inside (hc: inside_col()),
// or one an addon says is (inside_set: the strategy addon's carriers at a pick-up or drop, #273).
def inside_fn(i:int) -> bool
class Inside:
    owner:string
    run:inside_fn
var insides = []::Inside  // not state
def inside_set(owner:string, run:inside_fn): insides = [ Inside { owner, run } ]

def unit_inside(i:int, hc:int) -> bool:
    if hc >= 0 and hook_unit_get(hc, i) != 0: return true
    if insides.length:
        let f = insides[0].run
        return f(i)
    return false

def remove_unit(i:int):
    unit_changes++
    for(unit_columns()) col: col.remove(i)
    u_orders.remove(i)
    u_mount.remove(i)
    u_inside.remove(i)

var tick = 0

// Shots in flight (shots.gd): SHOT_STRIDE ints a shot, in loosing order.
var shots = []::int

// Fog (fog.gd): per player, a byte per cell (0 unseen, 1 explored, 2 visible), and the cells lit
// at its last update.
var fog = []::[int]
var fog_lit = []::[int]

// Spatial buckets (spatial.gd): bucket c holds sp_items[sp_start[c] .. sp_end[c] - 1], slots ascending.
var sp_start = []::int
var sp_end = []::int
var sp_items = []::int
var sp_cell = []::int
var sp_cursor = []::int
var sp_used = []::int  // the cells that hold units since the last build (spatial_build empties only these)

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

var fog_ground = []::[int]   // per player: the terrain per cell as they last saw it (Fog's fog_ground: the view draws it)
var fog_left = []::[int]     // per player: what was left per cell as they last saw it
var fog_watch = []::int      // 1 where a cell held a resource at the start or has changed since: only those can differ
var t_slot = []::string      // per unit type: its roster slot
var resource_names = []::string
var tr_names = []::string
var slot_names = []::string

def slot_index(slot:string) -> int:
    for(slot_names) s, k:
        if s == slot: return k
    return -1

// Animals (animals.gd) and the rest of the types' flags, declared here: combat reads them.
let B_NONE = 0

// Map bridges (bridges.gd): per bridge its id, deck cells, rect (milli-tiles, inclusive), state.
var br_id = []::int
var br_cells = []::[int]

// Walls you stand on, gates, ladders (walls.gd, buildings.json), per building type.
var bt_ladder = []::int
var rubble = dictionary<int, [int]>(64)  // cell -> [terrain it was, owner, kind, cx, cy, along]

// Packs' rules (lua/api, #239): units held still, sight lent for a while, and cells kept secret until found.
var frozen_ids = []::int    // unit id -> the tick it may move and strike again (ids ascending)
var frozen_until = []::int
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

// ---- buildings by id and the ground they cover (core: queries and attachment read them, not only the strategy addon)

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

// ---- where units stand by buildings and each other (#264: core geometry the strategy addon and movement share)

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

// (x, y) moved a body's width r off any unwalkable cell beside it, on lane ln.
def off_walls(ax:int, ay:int, r:int, ln:int) -> int, int:
    var x = ax
    var y = ay
    let cx = x / TILE
    let cy = y / TILE
    if x - cx * TILE < r and not cell_walkable(cx - 1, cy, ln):
        x = cx * TILE + min(r, TILE / 2)
    elif (cx + 1) * TILE - x < r and not cell_walkable(cx + 1, cy, ln):
        x = (cx + 1) * TILE - min(r, TILE / 2)
    if y - cy * TILE < r and not cell_walkable(cx, cy - 1, ln):
        y = cy * TILE + min(r, TILE / 2)
    elif (cy + 1) * TILE - y < r and not cell_walkable(cx, cy + 1, ln):
        y = (cy + 1) * TILE - min(r, TILE / 2)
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

// ---- units by id, their lane, and a sort (core: the strategy addon's movement and core's tile map share them)

def lane(i:int) -> int: return lane_base[u_owner[i]] + u_mclass[i]

def index_of(uid:int) -> int:
    let found, at = binary_search(u_id, uid)
    return if found: at else: -1

// Sorts ints ascending (bottom-up merge sort; the keys are unique, so any sort gives this order).
def sort_ints(xs:[int]):
    let n = xs.length
    var src = xs
    var dst = copy(xs)
    var width = 1
    var into_dst = true
    while width < n:
        var lo = 0
        while lo < n:
            let mid = min(lo + width, n)
            let hi = min(lo + 2 * width, n)
            var a = lo
            var b = mid
            var o = lo
            while o < hi:
                if a < mid and (b >= hi or src[a] <= src[b]):
                    dst[o] = src[a]
                    a++
                else:
                    dst[o] = src[b]
                    b++
                o++
            lo += 2 * width
        let t = src
        src = dst
        dst = t
        into_dst = not into_dst
        width *= 2
    if src != xs:
        for(n) k: xs[k] = src[k]

