// ------------------------------------------------------------------ bodies: entities that fly (#264)
// A body is the plainest entity: an owner, a kind (the game's number for what it is), a position, a velocity, a
// rotation, a radius and a life in ticks. The engine moves it each tick by its velocity, sweeping its circle along the
// way against the colliders its mask names (core/physics), and says when it touches one: a `contact` event, and Lua's
// on_contact(body, hit, x, y, normal). A body that stops on contact ends there and goes. A shot, a missile, a probe,
// a falling rock, a moon a script moves: what a body is, and what touching does, is the game's.
// Bodies share ids with units and buildings (next_id). They're saved and hashed with the sim; with none ever made, the
// hash is what it was without them.
import core.physics


def body_columns() -> [[int]]:
    return [ bd_id, bd_owner, bd_kind, bd_x, bd_y, bd_vx, bd_vy, bd_rot, bd_radius, bd_life, bd_mask, bd_stop, bd_skip, bd_last,
             bd_alive ]

def body_index(id:int) -> int: return find(bd_id): _ == id

def body_spawn(owner:int, kind:int, x:int, y:int, vx:int, vy:int, radius:int, life:int, mask:int, stop:int, skip:int) -> int:
    next_id++
    let id = next_id
    for(body_columns()) col, k:
        col.push([ id, owner, kind, x, y, vx, vy, 0, max(radius, 0), life, mask, stop, skip, 0, 1 ][k])
    bodies_made++
    return id

// Marks it gone (it leaves the lists at the end of the bodies step, so a loop over them isn't upset).
def body_destroy(id:int) -> bool:
    let j = body_index(id)
    if j < 0 or bd_alive[j] == 0: return false
    bd_alive[j] = 0
    return true

def bodies_sweep():
    var j = 0
    while j < bd_id.length:
        if bd_alive[j] == 0:
            for(body_columns()) col: col.remove(j)
        else: j++

let EV_CONTACT = 23  // a: the body, b: what it touched (a unit, building or body id), c: the normal's angle, n: Q_*; x, y where
let EV_EXPIRED = 24  // a: the body, whose life ran out; x, y where
let EV_SCENE = 25    // a: the scene the match changed to (lib/world's scene_new)

def body_event(kind:int, a:int, b:int, c:int, x:int, y:int, n:int):
    if events_on: events.push(Event { kind, a, b, c, x, y, n })

// The bodies step (the schedule's "bodies", after movement): each living body, in id order, swept along its velocity.
def bodies_tick():
    let now = []::int  // (this tick's touches, for the next)
    for(bd_id.length) j:
        if bd_alive[j] != 0:
            let x0 = bd_x[j]
            let y0 = bd_y[j]
            let x1 = x0 + bd_vx[j]
            let y1 = y0 + bd_vy[j]
            var touched = 0
            if bd_mask[j] != 0:
                for(shapecast_all(x0, y0, x1, y1, bd_radius[j], bd_mask[j], bd_skip[j])) h:
                    if h.id != bd_id[j] and bd_alive[j] != 0 and (touched == 0 or bd_stop[j] == 0):
                        if touched == 0: touched = h.id
                        let key = (bd_id[j] << 32) | h.id
                        let was, _at = binary_search(bd_touching, key)
                        let seen, at = binary_search(now, key)
                        if not seen: now.insert(at, key)
                        if not was and not seen:
                            let normal = angle_of(h.nx, h.ny)
                            body_event(EV_CONTACT, bd_id[j], h.id, normal, h.x, h.y, h.what)
                            lua_on_contact(bd_id[j], h.id, h.x, h.y, normal)
                        if bd_stop[j] != 0 and bd_alive[j] != 0:
                            bd_x[j] = h.x
                            bd_y[j] = h.y
                            bd_alive[j] = 0
            bd_last[j] = touched
            if bd_alive[j] != 0:
                bd_x[j] = x1
                bd_y[j] = y1
                if bd_life[j] > 0:
                    bd_life[j]--
                    if bd_life[j] == 0:
                        body_event(EV_EXPIRED, bd_id[j], 0, 0, bd_x[j], bd_y[j], 0)
                        bd_alive[j] = 0
    bd_touching = now
    bodies_sweep()

def bodies_hash(h:int) -> int:
    if bodies_made == 0: return h
    var g = mix(h, bodies_made)
    for(body_columns()) col:
        g = mix(g, col.length)
        for(col) v: g = mix(g, v)
    g = mix(g, bd_touching.length)
    for(bd_touching) v: g = mix(g, v)
    return g
