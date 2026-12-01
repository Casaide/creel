// ------------------------------------------------------------------ colliders and queries (#264)
// What any engine's physics answers, in integers: raycasts (the first hit and all hits), shape casts (a circle swept
// along a segment) and overlap queries (what's in a circle or a box). The colliders are the entities themselves: a
// unit is a circle of its radius, a building is its box, a body (core/bodies) is a circle of its radius. A mask says
// which of the three a query looks at. Line of sight is a raycast; "is anything in the way" is a raycast that hits.
//
// Units are found through the spatial buckets (lib/spatial), as of their last build in the tick; buildings through the
// cells they stand on; bodies one by one. Results come in a fixed order (distance, then id), the same on every
// machine. Coordinates up to about 3,000,000,000 sim units keep every product inside 64 bits.
import core.maths

let Q_UNITS = 1
let Q_BUILDINGS = 2
let Q_BODIES = 4
let Q_ALL = 7

class Hit:
    id:int      // the unit, building or body id
    what:int    // Q_UNITS, Q_BUILDINGS or Q_BODIES
    dist:int    // how far along the ray it was hit (0: the ray starts inside it)
    x:int       // where
    y:int
    nx:int      // the surface's outward normal there, a unit vector in 1/65536ths
    ny:int

// The distance along a ray (from px, py, direction dx, dy of length l) at which it enters the circle at cx, cy of radius
// r, or -1 if it misses within the ray's length. 0 when it starts inside.
def ray_circle(px:int, py:int, dx:int, dy:int, l:int, cx:int, cy:int, r:int) -> int:
    let fx = cx - px
    let fy = cy - py
    if l == 0: return if fx * fx + fy * fy <= r * r: 0 else: -1
    let proj = vdot(fx, fy, dx, dy) / l  // along the ray to the point nearest the centre
    let qx = px + dx * proj / l - cx
    let qy = py + dy * proj / l - cy
    let perp2 = qx * qx + qy * qy
    if perp2 > r * r: return -1
    let h = isqrt_any(r * r - perp2)
    var s = proj - h
    if s < 0:
        if fx * fx + fy * fy <= r * r: s = 0
        else: return -1
    return if s <= l: s else: -1

// The distance along a ray at which it enters the box x0..x1, y0..y1 (inclusive), and the side's normal; -1 if it
// misses within the ray's length. 0 when it starts inside (the normal then faces back along the ray).
def ray_box(px:int, py:int, dx:int, dy:int, l:int, x0:int, y0:int, x1:int, y1:int) -> int, int, int:
    let inside = px >= x0 and px <= x1 and py >= y0 and py <= y1
    if inside:
        let nx, ny = vscale_to(-dx, -dy, Q16)
        return 0, nx, ny
    if l == 0: return -1, 0, 0
    var tmin = 0
    var tmax = l
    var nx = 0
    var ny = 0
    if dx == 0:
        if px < x0 or px > x1: return -1, 0, 0
    else:
        var a = (x0 - px) * l / dx
        var b = (x1 - px) * l / dx
        var side = -Q16
        if a > b:
            let t = a
            a = b
            b = t
            side = Q16
        if a > tmin:
            tmin = a
            nx = side
            ny = 0
        tmax = min(tmax, b)
    if dy == 0:
        if py < y0 or py > y1: return -1, 0, 0
    else:
        var a = (y0 - py) * l / dy
        var b = (y1 - py) * l / dy
        var side = -Q16
        if a > b:
            let t = a
            a = b
            b = t
            side = Q16
        if a > tmin:
            tmin = a
            nx = 0
            ny = side
        tmax = min(tmax, b)
    if tmin > tmax: return -1, 0, 0
    return tmin, nx, ny

// The biggest unit radius on the field (the reach of a cell's bucket).
def max_unit_radius() -> int:
    var r = 0
    for(u_radius) v: r = max(r, v)
    return r

// The cells within `pad` of the segment, each once, in the order first met.
def cells_along(x0:int, y0:int, x1:int, y1:int, pad:int) -> [int]:
    let out = []::int
    if W == 0 or H == 0: return out
    let rings = (pad + TILE - 1) / TILE
    let l = vdist(x0, y0, x1, y1)
    let steps = l / (TILE / 2) + 1
    let seen = dictionary<int, bool>(64)
    for(steps + 1) k:
        let x = x0 + (x1 - x0) * k / steps
        let y = y0 + (y1 - y0) * k / steps
        let cx = x / TILE
        let cy = y / TILE
        for(2 * rings + 1) oy:
            for(2 * rings + 1) ox:
                let gx = cx + ox - rings
                let gy = cy + oy - rings
                if gx >= 0 and gy >= 0 and gx < W and gy < H:
                    let c = gy * W + gx
                    if not seen.get(c, false):
                        seen.set(c, true)
                        out.push(c)
    return out

// Every collider a circle of radius `rad` swept from x0, y0 to x1, y1 touches, nearest first (rad 0: a raycast), but
// not the entity `skip` (0 for none: a shot's shooter, say).
def shapecast_all(x0:int, y0:int, x1:int, y1:int, rad:int, mask:int, skip:int) -> [Hit]:
    let hits = []::Hit
    let dx = x1 - x0
    let dy = y1 - y0
    let l = vlen(dx, dy)
    if mask & Q_UNITS and u_x.length:
        let got = dictionary<int, bool>(64)
        for(cells_along(x0, y0, x1, y1, max_unit_radius() + rad)) c:
            if c < sp_start.length:
                for(sp_end[c] - sp_start[c]) k:
                    let i = sp_items[sp_start[c] + k]
                    if i < u_x.length and u_id[i] != skip and not got.get(i, false):
                        got.set(i, true)
                        let s = ray_circle(x0, y0, dx, dy, l, u_x[i], u_y[i], u_radius[i] + rad)
                        if s >= 0: hits.push(circle_hit(u_id[i], Q_UNITS, x0, y0, dx, dy, l, s, u_x[i], u_y[i]))
    if mask & Q_BUILDINGS and b_id.length:
        let got = dictionary<int, bool>(64)
        for(cells_along(x0, y0, x1, y1, rad)) c:
            let id = if c < occupied.length: occupied[c] else: 0
            if id != 0 and id != skip and not got.get(id, false):
                got.set(id, true)
                let b = b_index_of(id)
                if b >= 0:
                    let bx0, by0, bx1, by1 = building_rect(b)
                    let s, nx, ny = ray_box(x0, y0, dx, dy, l, bx0 - rad, by0 - rad, bx1 + rad, by1 + rad)
                    if s >= 0:
                        let hx, hy = along(x0, y0, dx, dy, l, s)
                        hits.push(Hit { id, Q_BUILDINGS, s, hx - nx * rad / Q16, hy - ny * rad / Q16, nx, ny })
    if mask & Q_BODIES:
        for(bd_id) id, j:
            if id != skip and bd_alive[j] != 0:
                let s = ray_circle(x0, y0, dx, dy, l, bd_x[j], bd_y[j], bd_radius[j] + rad)
                if s >= 0: hits.push(circle_hit(id, Q_BODIES, x0, y0, dx, dy, l, s, bd_x[j], bd_y[j]))
    insertion_sort(hits) a, b: a.dist < b.dist or (a.dist == b.dist and a.id < b.id)
    return hits

// The point s along a ray.
def along(x0:int, y0:int, dx:int, dy:int, l:int, s:int) -> int, int:
    if l == 0: return x0, y0
    return x0 + dx * s / l, y0 + dy * s / l

// A hit on a circle at cx, cy: the ray's point there, and the normal from the centre (back along the ray if it's on the
// centre).
def circle_hit(id:int, what:int, x0:int, y0:int, dx:int, dy:int, l:int, s:int, cx:int, cy:int) -> Hit:
    let hx, hy = along(x0, y0, dx, dy, l, s)
    let nx, ny = vscale_to(hx - cx, hy - cy, Q16)
    if nx == 0 and ny == 0:
        let bx, by = vscale_to(-dx, -dy, Q16)
        return Hit { id, what, s, hx, hy, bx, by }
    return Hit { id, what, s, hx, hy, nx, ny }

def raycast_all(x0:int, y0:int, x1:int, y1:int, mask:int, skip:int) -> [Hit]: return shapecast_all(x0, y0, x1, y1, 0, mask, skip)

// The first hit, or nil.
def raycast(x0:int, y0:int, x1:int, y1:int, mask:int, skip:int) -> Hit?:
    let hits = raycast_all(x0, y0, x1, y1, mask, skip)
    return if hits.length: hits[0] else: nil

def shapecast(x0:int, y0:int, x1:int, y1:int, rad:int, mask:int, skip:int) -> Hit?:
    let hits = shapecast_all(x0, y0, x1, y1, rad, mask, skip)
    return if hits.length: hits[0] else: nil

// Whether nothing the mask names is between two points (but `skip`, and the entity at the far end, `target`).
def clear_line(x0:int, y0:int, x1:int, y1:int, mask:int, skip:int, target:int) -> bool:
    for(raycast_all(x0, y0, x1, y1, mask, skip)) h:
        if h.id != target: return false
    return true

// The ids of every collider the mask names that overlaps the box x0..x1, y0..y1 (inclusive), in id order.
def overlap_box(x0:int, y0:int, x1:int, y1:int, mask:int) -> [int]:
    let out = []::int
    if mask & Q_UNITS:
        for(u_x.length) i:
            let r = u_radius[i]
            if u_x[i] + r >= x0 and u_x[i] - r <= x1 and u_y[i] + r >= y0 and u_y[i] - r <= y1:
                let qx = clamp(u_x[i], x0, x1) - u_x[i]
                let qy = clamp(u_y[i], y0, y1) - u_y[i]
                if qx * qx + qy * qy <= r * r: out.push(u_id[i])
    if mask & Q_BUILDINGS:
        for(b_id.length) b:
            let bx0, by0, bx1, by1 = building_rect(b)
            if bx1 >= x0 and bx0 <= x1 and by1 >= y0 and by0 <= y1: out.push(b_id[b])
    if mask & Q_BODIES:
        for(bd_id) id, j:
            let r = bd_radius[j]
            if bd_alive[j] != 0:
                let qx = clamp(bd_x[j], x0, x1) - bd_x[j]
                let qy = clamp(bd_y[j], y0, y1) - bd_y[j]
                if qx * qx + qy * qy <= r * r: out.push(id)
    insertion_sort(out) a, b: a < b
    return out

// The ids of every collider the mask names that overlaps the circle at x, y of radius r, in id order.
def overlap_circle(x:int, y:int, r:int, mask:int) -> [int]:
    let out = []::int
    if mask & Q_UNITS:
        for(u_x.length) i:
            let reach = r + u_radius[i]
            if dist2(x, y, u_x[i], u_y[i]) <= reach * reach: out.push(u_id[i])
    if mask & Q_BUILDINGS:
        for(b_id.length) b:
            let bx0, by0, bx1, by1 = building_rect(b)
            let qx = clamp(x, bx0, bx1) - x
            let qy = clamp(y, by0, by1) - y
            if qx * qx + qy * qy <= r * r: out.push(b_id[b])
    if mask & Q_BODIES:
        for(bd_id) id, j:
            let reach = r + bd_radius[j]
            if bd_alive[j] != 0 and dist2(x, y, bd_x[j], bd_y[j]) <= reach * reach: out.push(id)
    insertion_sort(out) a, b: a < b
    return out
