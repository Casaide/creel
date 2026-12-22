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

// Takes body `id` out at once, with no word of it (it's gone to another scene, lib/world's scene_carry), and the seats and attachments it had.
def body_drop(id:int):
    let j = body_index(id)
    if j < 0: return
    for(body_columns()) col: col.remove(j)
    leg_drop(id)
    let left = filter(bd_touching) t: (t >> 32) != id and (t & 0xFFFFFFFF) != id
    bd_touching.remove_range(0, bd_touching.length)
    for(left) t: bd_touching.push(t)
    var k = 0
    while k < ctrl_ent.length:
        if ctrl_ent[k] == id:
            ctrl_ent.remove(k)
            ctrl_player.remove(k)
        else: k++
    var r = 0
    while r < at_child.length:
        if at_child[r] == id or at_parent[r] == id:
            for([ at_child, at_parent, at_dx, at_dy ]) col: col.remove(r)
        else: r++

let EV_CONTACT = 23  // a: the body, b: what it touched (a unit, building or body id), c: the normal's angle, n: Q_*; x, y where
let EV_EXPIRED = 24  // a: the body, whose life ran out; x, y where
let EV_SCENE = 25    // a: the scene the match changed to (lib/world's scene_new)
let EV_ARRIVED = 26  // a: the body, at the end of its timed leg (body_leg); x, y where

def body_event(kind:int, a:int, b:int, c:int, x:int, y:int, n:int):
    if events_on: events.push(Event { kind, a, b, c, x, y, n })

// ---- timed legs (#357): travel worked out, not stepped

def leg_columns() -> [[int]]: return [ lg_id, lg_x0, lg_y0, lg_t0, lg_x1, lg_y1, lg_t1 ]
def leg_of(id:int) -> int: return find(lg_id): _ == id
def leg_drop(id:int):
    let k = leg_of(id)
    if k >= 0: for(leg_columns()) col: col.remove(k)

// Body `id` goes in a straight line to (x, y), there in `ticks` from now, in place of any leg it had. Where it is on the way
// comes from the tick alone, so n steps of one tick and one step of n leave it in the same place. It ends there, still,
// with an EV_ARRIVED event. A body the game steers itself has no leg.
def body_leg(id:int, x:int, y:int, ticks:int):
    let j = body_index(id)
    if j < 0: return
    leg_drop(id)
    for(leg_columns()) col, c: col.push([ id, bd_x[j], bd_y[j], tick, x, y, tick + max(ticks, 1) ][c])

// Where leg k has its body at tick t.
def leg_at(k:int, t:int) -> int, int:
    let whole = lg_t1[k] - lg_t0[k]
    let gone = clamp(t - lg_t0[k], 0, whole)
    return lg_x0[k] + (lg_x1[k] - lg_x0[k]) * gone / whole, lg_y0[k] + (lg_y1[k] - lg_y0[k]) * gone / whole

// The legs done by tick t: their bodies stop.
def legs_done(t:int):
    var k = 0
    while k < lg_id.length:
        let j = body_index(lg_id[k])
        if j < 0 or bd_alive[j] == 0: for(leg_columns()) col: col.remove(k)
        elif lg_t1[k] <= t:
            bd_vx[j] = 0
            bd_vy[j] = 0
            body_event(EV_ARRIVED, bd_id[j], 0, 0, bd_x[j], bd_y[j], 0)
            for(leg_columns()) col: col.remove(k)
        else: k++

// The bodies step n ticks at once from tick t (a scene run roughly, lib/world's scenes_rough): each goes along its leg, or
// straight on by its velocity, touching nothing, and its life runs down. With nothing to touch, it's exactly where n
// steps of one tick would leave it.
def bodies_coast(t:int, n:int):
    for(bd_id.length) j:
        if bd_alive[j] != 0:
            let m = if bd_life[j] > 0: min(n, bd_life[j]) else: n  // (it goes no further than its life takes it)
            let k = leg_of(bd_id[j])
            if k >= 0:
                let x, y = leg_at(k, t + m)
                let px, py = leg_at(k, t + m - 1)
                bd_x[j] = x
                bd_y[j] = y
                bd_vx[j] = x - px
                bd_vy[j] = y - py
            else:
                bd_x[j] += bd_vx[j] * m
                bd_y[j] += bd_vy[j] * m
            bd_last[j] = 0
            if bd_life[j] > 0:
                bd_life[j] -= m
                if bd_life[j] == 0:
                    body_event(EV_EXPIRED, bd_id[j], 0, 0, bd_x[j], bd_y[j], 0)
                    bd_alive[j] = 0
    bd_touching = []
    legs_done(t + n)
    bodies_sweep()

// The next tick after t something of the bodies' own is due (a leg's end, a life's), or -1.
def bodies_due(t:int) -> int:
    var due = -1
    def at(when:int): if due < 0 or when < due: due = when
    for(lg_t1) end: at(max(end, t + 1))
    for(bd_life) life: if life > 0: at(t + life)
    return due

def bodies_sweep():
    var j = 0
    while j < bd_id.length:
        if bd_alive[j] == 0:
            for(body_columns()) col: col.remove(j)
        else: j++

// The bodies step (the schedule's "bodies", after movement): each living body, in id order, swept along its velocity.
def bodies_tick():
    let now = []::int  // (this tick's touches, for the next)
    for(lg_id) id, k:  // (#357: a body on a timed leg: this tick's stretch of it)
        let j = body_index(id)
        if j >= 0:
            let x, y = leg_at(k, tick + 1)
            bd_vx[j] = x - bd_x[j]
            bd_vy[j] = y - bd_y[j]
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
    legs_done(tick + 1)
    bodies_sweep()

def bodies_hash(h:int) -> int:
    if bodies_made == 0: return h
    var g = mix(h, bodies_made)
    for(body_columns()) col:
        g = mix(g, col.length)
        for(col) v: g = mix(g, v)
    g = mix(g, bd_touching.length)
    for(bd_touching) v: g = mix(g, v)
    if lg_id.length: for(leg_columns()) col: for(col) v: g = mix(g, v)
    return g
