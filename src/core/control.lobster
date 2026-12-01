// ------------------------------------------------------------------ who commands what, and what rides on what (#264)
// Seats: which player's commands may move which entities, as sim state. By default a player commands what it owns. A
// grant lets player p command everything player o owns (two people crewing one ship; an AI taking an empty seat),
// and an entity's own controller overrides both (one turret handed to the gunner). Rules and commands change these
// at a known tick, so every machine agrees, and they're saved and hashed. Like Unreal's possession or Godot's
// multiplayer authority, but inside the lockstep sim.
//
// Attachment: an entity carried by another, at an offset (a turret on a hull, a crew on a cart, a pilot on a ship). The
// engine puts it where its carrier is each tick, after movement.
import core.bodies



def control_grant(p:int, owner:int):
    for(ctrl_by) q, k:
        if q == p and ctrl_owner[k] == owner: return
    ctrl_by.push(p)
    ctrl_owner.push(owner)

def control_revoke(p:int, owner:int) -> bool:
    for(ctrl_by) q, k:
        if q == p and ctrl_owner[k] == owner:
            ctrl_by.remove(k)
            ctrl_owner.remove(k)
            return true
    return false

// Entity id's own controller (-1: none, back to its owner and the grants).
def set_controller(id:int, p:int):
    let k = find(ctrl_ent): _ == id
    if k >= 0:
        ctrl_ent.remove(k)
        ctrl_player.remove(k)
    if p >= 0:
        ctrl_ent.push(id)
        ctrl_player.push(p)

def controller_of(id:int) -> int:
    let k = find(ctrl_ent): _ == id
    return if k >= 0: ctrl_player[k] else: -1

// Whether player p's commands may move entity id, owned by `owner`.
def may_command(p:int, id:int, owner:int) -> bool:
    if ctrl_ent.length:
        let c = controller_of(id)
        if c >= 0: return c == p
    if owner == p: return true
    for(ctrl_by) q, k:
        if q == p and ctrl_owner[k] == owner: return true
    return false

// Whether unit slot i takes player p's commands.
def commands_unit(p:int, i:int) -> bool:
    if ctrl_by.length == 0 and ctrl_ent.length == 0: return u_owner[i] == p
    return may_command(p, u_id[i], u_owner[i])

def attach(child:int, parent:int, dx:int, dy:int) -> bool:
    if child == parent or entity_xy_ok(child) == false or entity_xy_ok(parent) == false: return false
    detach(child)
    at_child.push(child)
    at_parent.push(parent)
    at_dx.push(dx)
    at_dy.push(dy)
    return true

def detach(child:int) -> bool:
    let k = find(at_child): _ == child
    if k < 0: return false
    for([ at_child, at_parent, at_dx, at_dy ]) col: col.remove(k)
    return true

def attached_to(child:int) -> int:
    let k = find(at_child): _ == child
    return if k >= 0: at_parent[k] else: 0

// ---- entities by id, whatever they are: units, buildings, bodies

let E_NONE = 0
let E_UNIT = 1
let E_BUILDING = 2
let E_BODY = 4

def entity_what(id:int) -> int:
    if id <= 0: return E_NONE
    if index_of(id) >= 0: return E_UNIT
    if b_index_of(id) >= 0: return E_BUILDING
    let j = body_index(id)
    if j >= 0 and bd_alive[j] != 0: return E_BODY
    return E_NONE

def entity_xy_ok(id:int) -> bool: return entity_what(id) != E_NONE

def entity_xy(id:int) -> int, int:
    let i = index_of(id)
    if i >= 0: return u_x[i], u_y[i]
    let b = b_index_of(id)
    if b >= 0:
        let x0, y0, x1, y1 = building_rect(b)
        return (x0 + x1) / 2, (y0 + y1) / 2
    let j = body_index(id)
    if j >= 0: return bd_x[j], bd_y[j]
    return 0, 0

def entity_owner(id:int) -> int:
    let i = index_of(id)
    if i >= 0: return u_owner[i]
    let b = b_index_of(id)
    if b >= 0: return b_owner[b]
    let j = body_index(id)
    return if j >= 0: bd_owner[j] else: -1

// Puts a unit or a body at x, y (a building stays on its cells: false).
def entity_move(id:int, x:int, y:int) -> bool:
    let i = index_of(id)
    if i >= 0:
        u_x[i] = x
        u_y[i] = y
        return true
    let j = body_index(id)
    if j >= 0:
        bd_x[j] = x
        bd_y[j] = y
        return true
    return false

// The attachments step (the schedule's "attachments", after movement): each rider to its carrier; a rider whose
// carrier is gone is let go where it is.
def attachments_tick():
    var k = 0
    while k < at_child.length:
        if not entity_xy_ok(at_parent[k]) or not entity_xy_ok(at_child[k]):
            for([ at_child, at_parent, at_dx, at_dy ]) col: col.remove(k)
        else:
            let px, py = entity_xy(at_parent[k])
            entity_move(at_child[k], px + at_dx[k], py + at_dy[k])
            k++

def control_hash(h:int) -> int:
    if ctrl_by.length == 0 and ctrl_ent.length == 0 and at_child.length == 0: return h
    var g = mix(h, -2)
    for([ ctrl_by, ctrl_owner, ctrl_ent, ctrl_player, at_child, at_parent, at_dx, at_dy ]) col:
        g = mix(g, col.length)
        for(col) v: g = mix(g, v)
    return g

// ---- the match


// Ends the match with team `team` the winner: every player on another team is out now. False if it had already ended.
def end_match(team:int) -> bool:
    if winner >= 0: return false
    winner = team
    for(num_players) p:
        if teams[p] != team and defeated[p] == 0: defeated[p] = tick + 1
    return true
