// ------------------------------------------------------------------ the map changing (sim_map.gd)
// Terrain, building cells, and _refresh: a cell's walk grids, the roomy grids and sight blockers follow its terrain and
// what stands on it, and the change is recorded (fresh) for World._sync_map to patch the cached flow fields. What's
// left of a resource on a cell is the strategy addon's (lib/kit_map, #342).

var terrain = []::int
var occupied = []::int   // building id standing on the cell, or 0
var walk_over = []::int  // 1 where a building may be walked across
var cliff = []::int
var ramp = []::int
var deck = []::int
var high = []::int            // 1 under a building flyers can't cross
var pass_team = []::int       // on a blocker one team walks through (its own lanes): that team + 1, else 0
var lane_teams = [ -2 ]       // per lane group: the team its pass cells open for (group 0: nobody's)
let NUM_CLASSES = 3           // ground, amphibious, flying (SimMap.CLASSES)

// Terrain tables, by terrain index.
var tr_walk = []::int
var tr_move = []::int  // bitmask of the movement classes that cross it
var tr_opaque = []::int
var tr_grows = []::int       // what it grows into in time (terrain.json "grows": a sapling into a tree, #109), or -1
var tr_grow_ticks = []::int  // and after how long
var grow_cells = []::int     // the cells growing, in cell order (plant), and the tick each is due
var grow_due = []::int

// Cells changed this tick, each with its walk value per lane before the tick's first change.
var fresh = []::int
var fresh_was = []::[int]
var fresh_at = []::int  // per cell: its index in fresh + 1, or 0

let FLYING = 2
let PATCH_BUDGET = 3000

// Cell c starts growing, from now, if its terrain grows (terrain.json "grows") and it isn't already: planted, laid as a
// plan that becomes ground, or used up into a terrain that grows back (vines picked bare, creel #123).
def start_growing(c:int):
    if terrain[c] >= tr_grows.length or tr_grows[terrain[c]] < 0: return
    let found, at = binary_search(grow_cells, c)
    if found: return
    grow_cells.insert(at, c)
    grow_due.insert(at, tick + tr_grow_ticks[terrain[c]])

// Mark a building's footprint (id) or clear it (0). With pass >= 0 it blocks like any building but not in team pass's
// own lanes (made here the first time the team has one): a door only its side opens. blocks_flyers: nothing flies over.
def occupy(cells:[int], building_id:int, pass:int = -1, blocks_flyers:bool = false):
    if pass >= 0 and lane_group(pass) == 0:
        lane_teams.push(pass)
        for(NUM_CLASSES) k:
            walks.push(copy(walks[k]))  // the shared grids as they stand; refresh opens the team's pass cells
            add_room(walks.length - 1)
    for(cells) c:
        occupied[c] = building_id
        pass_team[c] = if building_id != 0 and pass >= 0: pass + 1 else: 0
        high[c] = if blocks_flyers and building_id != 0: 1 else: 0
        refresh(c)

// The lane group a team walks in: its own if it has ever had a pass cell, else 0 (everyone's).
def lane_group(team:int) -> int:
    for(lane_teams) t, g:
        if g >= 1 and t == team: return g
    return 0

def roomy_cell(k:int, c:int):
    let g = walks[k]
    let cx = c % W
    let cy = c / W
    var ok = cx > 0 and cy > 0 and cx < W - 1 and cy < H - 1
    if ok:
        for(3) dy:
            for(3) dx:
                if g[(cy - 1 + dy) * W + cx - 1 + dx] == 0: ok = false
    let v = if ok: 1 else: 0
    let was = roomy[k][c]
    if was == v: return
    roomy[k][c] = v
    let b = (cy / ROOM_CHUNK) * room_cw + cx / ROOM_CHUNK
    if v == 0: tight[k][b]++
    elif was == 0: tight[k][b]--

def roomy_round(k:int, cell:int):
    let cx = cell % W
    let cy = cell / W
    var y = max(cy - 1, 0)
    while y < min(cy + 2, H):
        var x = max(cx - 1, 0)
        while x < min(cx + 2, W):
            roomy_cell(k, y * W + x)
            x++
        y++

// A cell's terrain or what stands on it changed (SimMap._refresh).
def refresh(cell:int):
    let was = map(walks) g: g[cell]
    if not fresh_at[cell]:
        fresh.push(cell)
        fresh_was.push(was)
        fresh_at[cell] = fresh.length
    let clear = (occupied[cell] == 0 or walk_over[cell] == 1) and cliff[cell] == 0
    let ground = tr_walk[terrain[cell]] or deck[cell] == 1
    let mask = tr_move[terrain[cell]] | (if deck[cell] == 1: 7 else: 0)
    let op = tr_opaque[terrain[cell]]
    if op != opaque[cell]:
        opaque_chunks[(cell / W / CHUNK) * chunk_w + (cell % W) / CHUNK] += op - opaque[cell]
        opaque[cell] = op
        sight_cache_version++
    for(NUM_CLASSES) k:
        walks[k][cell] = if (mask & (1 << k)) != 0 and ((k == FLYING and high[cell] == 0) or clear): 1 else: 0
    walks[0][cell] = if ground and clear: 1 else: 0
    for(lane_teams) team, g:  // a team's own pass cells are open to it
        if g >= 1:
            let open = clear or (pass_team[cell] == team + 1 and cliff[cell] == 0)  // (never a way up a cliff)
            for(NUM_CLASSES) k:
                walks[g * NUM_CLASSES + k][cell] = if (mask & (1 << k)) != 0 and ((k == FLYING and high[cell] == 0) or open): 1 else: 0
            walks[g * NUM_CLASSES][cell] = if ground and open: 1 else: 0
    for(roomy.length) k:
        if was[k] != walks[k][cell]: roomy_round(k, cell)
    map_version++

def clear_fresh():
    for(fresh) c: fresh_at[c] = 0
    fresh.remove_range(0, fresh.length)
    fresh_was.remove_range(0, fresh_was.length)

// The map changed this tick: patch the cached fields the change touches, newest first while the
// tick's patch budget lasts; past it, or where a source cell itself changed, the field is dropped
// (World._sync_map).
def sync_map():
    if not fresh.length: return
    let order = []::int
    for(fresh) c, n: order.push(c * (1 << 20) + n)  // the cells ascending (with where their old values are)
    sort_ints(order)
    let lanes = walks.length
    let opened = map(lanes): []::int
    let closed = map(lanes): []::int
    for(order) o:
        let c = o >> 20
        let was = fresh_was[o & ((1 << 20) - 1)]
        for(min(was.length, lanes)) k:
            let now = walks[k][c]
            if now != was[k]:
                if now == 1: opened[k].push(c)
                else: closed[k].push(c)
    var budget = PATCH_BUDGET
    let keep_keys = []::int
    let keep_vals = []::Flow
    var n = field_keys.length - 1
    while n >= 0:
        let key = field_keys[n]
        let f = field_vals[n]
        n--
        let ln = key % LANES
        let op = []::int
        let cl = []::int
        var stale = nav_area.length > 0  // (with areas on the map a field solves again: the patches count every step the same)
        if ln < lanes:
            for(opened[ln]) c:
                if touches(f, c):
                    stale = stale or contains(f.sources, c)
                    op.push(c)
            for(closed[ln]) c:
                if touches(f, c):
                    stale = stale or contains(f.sources, c)
                    cl.push(c)
        if not stale and not (not op.length and not cl.length):
            var limit = min(budget, W * H / 4)
            stale = limit <= 0
            if not stale and cl.length:
                let spent = patch_closed(f, cl, ln, limit)
                stale = spent < 0
                budget -= if stale: limit else: spent
                limit = min(budget, limit - max(spent, 0))
            if not stale and op.length:
                stale = limit <= 0
                if not stale:
                    let spent = patch_opened(f, op, ln, limit)
                    stale = spent < 0
                    budget -= if stale: limit else: spent
        if not stale:
            keep_keys.push(key)
            keep_vals.push(f)
    field_keys = reverse_list(keep_keys)
    field_vals = reverse_list(keep_vals)
    clear_fresh()

// ------------------------------------------------------------------ navigation areas (#51, #268)
// An area on a cell makes a walker faster or slower there (area_speed), and flow fields count it cheaper or dearer to
// cross (area_cost), so paths keep to cheap areas: an area can be no quicker and still be the way everyone walks
// (#129). Walkers look ahead only along the area they're on, so they keep to it, and down an area_centre one's middle.
// Nothing is allocated until the first area is set: a map with none solves and patches its fields as before.

// Movement class c's speed on the cell, per cent: its terrain's, times its area's (flyers ignore areas).
def set_cell_speed(cell:int, c:int):
    var pct = speed_row[c][terrain[cell]]
    if nav_area.length and nav_area[cell] > 0 and c != FLYING: pct = pct * area_speed[nav_area[cell] - 1] / 100
    speed_pct[c][cell] = pct

// Area k on the cell (-1 takes it off). Every cached field is dropped: they solve again with the area in them.
def set_area(cell:int, k:int):
    if not nav_area.length:
        nav_area = zeros(W * H)
        step_s = map(W * H): STRAIGHT
        step_d = map(W * H): DIAGONAL
    nav_area[cell] = k + 1
    let cost = if k >= 0: area_cost[k] else: 100
    step_s[cell] = max(STRAIGHT * cost / 100, 1)
    step_d[cell] = max(DIAGONAL * cost / 100, 1)
    for(speed_pct.length) c: set_cell_speed(cell, c)
    field_keys = []
    field_vals = []

// The navigation area at world point (x, y), or -1 for none (for a body that moves freely over the map, #343).
def area_at(x:int, y:int) -> int:
    if not nav_area.length or x < 0 or y < 0 or x >= W * TILE or y >= H * TILE: return -1
    return nav_area[cell_of(x, y)] - 1

// A cell's terrain changed: its speed for each movement class follows (GDScript looks it up from the terrain each time;
// a carcass left in a swamp no longer kept the swamp's speed).
def set_cell_terrain(cell:int, k:int):
    terrain[cell] = k
    if fog_watch.length: fog_watch[cell] = 1  // (watched by the fog's memory from now on)
    for(speed_pct.length) c: set_cell_speed(cell, c)

// The map as each player remembers it (Fog's fog_ground): the map as made, following the truth only where they see now,
// so a field sown in the dark stays grass to them until they look. Only cells that are watched (fog_watch: an addon's
// cells that can change, and every cell whose terrain has changed) are compared. An addon remembers more of a cell
// with cell_memory_add (the strategy addon: what was left there). Nothing in the sim reads it; the view draws it.
def cell_memory_fn() -> void
def cell_remember_fn(p:int, cell:int) -> void
def cell_share_fn(giver:int, taker:int) -> void
class CellMemory:
    owner:string
    setup:cell_memory_fn           // make its per-player arrays, and watch (fog_watch[c] = 1) the cells it keeps
    remember:cell_remember_fn      // player p sees cell (a watched one) now
    share:cell_share_fn            // player taker's memory becomes player giver's (a teammate's)
var cell_memories = []::CellMemory  // not state: filled at import (cell_memory_add)
def cell_memory_add(owner:string, setup:cell_memory_fn, remember:cell_remember_fn, share:cell_share_fn):
    cell_memories.push(CellMemory { owner, setup, remember, share })

def fog_memory_setup():
    fog_watch = zeros(W * H)
    fog_ground = map(fog.length): copy(terrain)
    for(cell_memories) m:
        let f = m.setup
        f()

// What player p sees now overwrites the ground it remembers (Fog._remember).
def remember_ground(p:int):
    if fog_ground.length <= p: return
    let ground = fog_ground[p]
    for(fog_lit[p]) c:
        if fog_watch[c] != 0:
            ground[c] = terrain[c]
            for(cell_memories) m:
                let f = m.remember
                f(p, c)

// Player taker's remembered ground becomes player giver's (a teammate's).
def share_ground(giver:int, taker:int):
    fog_ground[taker] = copy(fog_ground[giver])
    for(cell_memories) m:
        let f = m.share
        f(giver, taker)
