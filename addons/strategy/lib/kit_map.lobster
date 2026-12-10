// ------------------------------------------------------------------ resources on the map (sim_map.gd, #342)
// What's left of each resource on a cell, farms pooling cells on one anchor, and where a building may go. It was core's
// lib/map; core keeps the terrain, the walk grids and what stands on a cell. The state is in lib/kit_state.

def anchor(cell:int) -> int: return if pool[cell] >= 0: pool[cell] else: cell

// The resource kind at a cell (index + 1), or 0 for a cell that has (or had) none left.
def res_at(cell:int) -> int:
    if amount[anchor(cell)] <= 0: return 0
    return tr_res[terrain[cell]]

def left_at(cell:int) -> int: return amount[anchor(cell)]

// Every cell pooled on this anchor, ascending.
def pool_cells(a:int) -> [int]:
    let out = []::int
    for(pool) p, c:
        if p == a: out.push(c)
    return out

// Take one unit of resource. When the last one goes, the tile turns into its depleted terrain (which may grow back).
def take(cell:int):
    let a = anchor(cell)
    assert amount[a] > 0
    amount[a]--
    if amount[a] > 0: return
    let cells = if pool[cell] < 0: [ cell ] else: pool_cells(a)
    for(cells) c:
        let dep = tr_depleted[terrain[c]]
        if dep >= 0:
            set_cell_terrain(c, dep)
            start_growing(c)
        refresh(c)

// Pool some cells into one resource (a farm), held on the first cell.
def make_pool(cells:[int], k:int, total:int):
    let a = cells[0]
    for(cells) c:
        set_cell_terrain(c, k)
        amount[c] = 0
        pool[c] = a
        walk_over[c] = 1
        refresh(c)
    amount[a] = total
    let found, at = binary_search(resource_cells, a)
    if not found: resource_cells.insert(at, a)

// Can a building of this size go here (SimMap.can_build)?
def can_build(cx:int, cy:int, size:int, mc:int, water_ok:bool, slope_ok:bool) -> bool:
    var y = cy
    while y < cy + size:
        var x = cx
        while x < cx + size:
            if x < 0 or y < 0 or x >= W or y >= H: return false
            let c = y * W + x
            if occupied[c] != 0 or amount[c] > 0 or deck[c] == 1: return false
            if ((cliff[c] == 1 or ramp[c] == 1) and not slope_ok) or level[c] != level[cy * W + cx]: return false
            let t = terrain[c]
            if not tr_walk[t] and not (water_ok and mc != FLYING and (tr_move[t] & (1 << mc)) != 0): return false
            x++
        y++
    return true

// A new map: no resources on it, and terrain 0's (core's "ground") none either.
def kit_map_new():
    let cells = W * H
    amount = zeros(cells)
    pool = map(cells): -1
    tr_res = [ 0 ]
    tr_amount = [ 0 ]
    tr_reseed = [ 0 ]
    tr_cleared = [ 0 ]
    tr_depleted = [ -1 ]

// What a player remembers of the resources (the fog's memory): what was left, on every cell that held some at the start.
def kit_map_memory():
    for(W * H) c:
        if amount[c] > 0 or pool[c] >= 0: fog_watch[c] = 1
    fog_left = map(fog.length): map(W * H) c: left_at(c)
