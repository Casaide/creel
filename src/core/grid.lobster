// ------------------------------------------------------------------ grids: paths and sight on any tile grid (#291)
// A grid of cells a game owns, as many as it likes, beside (or instead of) the world's own map (lib/map, lib/flow): a
// step cost a cell (0, blocked), the ground's height a cell and the top of what stands on it (the same where nothing
// does). A* finds a path over it, a line of cells joins two, and sight asks whether anything between two points stands
// above the line between them. Integers only, the same on every machine; ties break by cell index, so a path is the
// same path everywhere. A grid is built from data and changed by rules: a game keeps what changed (a door cut open) as
// its own state and puts it back on the grid.
import std

let GRID_DIAG = 1414  // (a diagonal step, thousandths of a straight one)
let GRID_DX = [ 1, -1, 0, 0, 1, 1, -1, -1 ]
let GRID_DY = [ 0, 0, 1, -1, 1, -1, 1, -1 ]

class Grid:
    w:int
    h:int
    cost:[int]
    ground:[int]
    top:[int]

// A w by h grid, every cell costing `cost` a step, flat, nothing standing.
def grid_new(w:int, h:int, cost:int) -> Grid:
    return Grid { w, h, map(w * h) _c: cost, map(w * h) _c: 0, map(w * h) _c: 0 }

def grid_cell(g:Grid, x:int, y:int) -> int: return y * g.w + x
def grid_x(g:Grid, c:int) -> int: return c % g.w
def grid_y(g:Grid, c:int) -> int: return c / g.w
def grid_in(g:Grid, x:int, y:int) -> bool: return x >= 0 and y >= 0 and x < g.w and y < g.h
def grid_open(g:Grid, c:int) -> bool: return g.cost[c] > 0

// The octile distance between two cells, in thousandths of a straight step.
def grid_dist(g:Grid, a:int, b:int) -> int:
    let dx = abs(grid_x(g, a) - grid_x(g, b))
    let dy = abs(grid_y(g, a) - grid_y(g, b))
    return max(dx, dy) * 1000 + min(dx, dy) * (GRID_DIAG - 1000)

// (a small binary heap of keys, least first)
def grid_heap_push(hp:[int], k:int):
    hp.push(k)
    var i = hp.length - 1
    while i > 0:
        let p = (i - 1) / 2
        if hp[p] <= hp[i]: break
        let t = hp[p]
        hp[p] = hp[i]
        hp[i] = t
        i = p

def grid_heap_pop(hp:[int]) -> int:
    let top = hp[0]
    let last = hp.pop()
    if hp.length > 0:
        hp[0] = last
        var i = 0
        while true:
            let l = i * 2 + 1
            let r = l + 1
            var m = i
            if l < hp.length and hp[l] < hp[m]: m = l
            if r < hp.length and hp[r] < hp[m]: m = r
            if m == i: break
            let t = hp[m]
            hp[m] = hp[i]
            hp[i] = t
            i = m
    return top

// The cheapest path from cell `src` to cell `dst` over the 8 neighbours, never cutting a blocked corner: the cells after
// `src`, up to and with `dst`; empty when `dst` can't be reached (or is `src`). A step into a cell costs its cost (times
// GRID_DIAG/1000 on a diagonal) plus `extra`'s for it, when `extra` has one a cell (a game's own leaning: keep to
// cover, keep off the open). `limit` caps the cells looked at (0, no cap), so a hopeless search stops.
def grid_path(g:Grid, src:int, dst:int, extra:[int], limit:int) -> [int]:
    let n = g.w * g.h
    if src == dst or src < 0 or dst < 0 or src >= n or dst >= n or not grid_open(g, dst): return []
    var least = 1 << 30
    for(g.cost) c: if c > 0 and c < least: least = c
    let best = map(n) _c: -1
    let came = map(n) _c: -1
    let shut = map(n) _c: false
    let hp = []
    best[src] = 0
    grid_heap_push(hp, grid_dist(g, src, dst) * least / 1000 * n + src)
    var looked = 0
    while hp.length > 0:
        let c = grid_heap_pop(hp) % n
        if shut[c]: continue
        if c == dst: break
        shut[c] = true
        looked++
        if limit > 0 and looked > limit: return []
        let cx = grid_x(g, c)
        let cy = grid_y(g, c)
        for(8) k:
            let dx = GRID_DX[k]
            let dy = GRID_DY[k]
            let x = cx + dx
            let y = cy + dy
            if not grid_in(g, x, y): continue
            let d = grid_cell(g, x, y)
            if shut[d] or not grid_open(g, d): continue
            if k >= 4 and (not grid_open(g, grid_cell(g, cx + dx, cy)) or not grid_open(g, grid_cell(g, cx, cy + dy))): continue
            var step = if k >= 4: g.cost[d] * GRID_DIAG / 1000 else: g.cost[d]
            if extra.length == n: step += extra[d]
            let s = best[c] + step
            if best[d] < 0 or s < best[d]:
                best[d] = s
                came[d] = c
                grid_heap_push(hp, (s + grid_dist(g, d, dst) * least / 1000) * n + d)
    if came[dst] < 0: return []
    let way = []
    var c = dst
    while c != src:
        way.push(c)
        c = came[c]
    return map(way.length) i: way[way.length - 1 - i]

// The cells a straight line from cell a to cell b crosses, a and b with them (Bresenham's).
def grid_line(g:Grid, a:int, b:int) -> [int]:
    var x = grid_x(g, a)
    var y = grid_y(g, a)
    let x1 = grid_x(g, b)
    let y1 = grid_y(g, b)
    let dx = abs(x1 - x)
    let dy = -abs(y1 - y)
    let sx = if x < x1: 1 else: -1
    let sy = if y < y1: 1 else: -1
    var e = dx + dy
    let cells = [ a ]
    while x != x1 or y != y1:
        let e2 = e * 2
        if e2 >= dy:
            e += dy
            x += sx
        if e2 <= dx:
            e += dx
            y += sy
        cells.push(grid_cell(g, x, y))
    return cells

// Whether an eye `eye` above cell a's ground sees a point `aim` above cell b's ground: nothing on a cell between them
// stands higher than the straight line between the two at that cell. A cell next door is always seen.
def grid_sight(g:Grid, a:int, eye:int, b:int, aim:int) -> bool:
    let cells = grid_line(g, a, b)
    let n = cells.length - 1
    if n <= 1: return true
    let h0 = g.ground[a] + eye
    let h1 = g.ground[b] + aim
    for(n - 1) i:
        let c = cells[i + 1]
        let h = h0 + (h1 - h0) * (i + 1) / n
        if g.top[c] > h: return false
    return true
