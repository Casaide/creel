// ------------------------------------------------------------------ columns by name (#264)
// Every piece of per-entity and per-player state, by name, with its owner (core, an addon, the game or a pack), so a
// tool can show any game's state without knowing its words: creel_schema lists them, creel_entity gives an entity's, and
// creel_column gives one across the match. The engine's own unit and building columns are named here; an addon or game
// adds its own with column_add, and a pack's (hook_declare_unit ...) are in by their names.
//
// It's a view of the state, not where it lives: the columns stay plain arrays, saved and hashed as they are.

// Core's unit and building columns, in core_unit_columns() and core_building_columns() order. An addon's or game's own
// (unit_columns_add) follow, by the names they were added with.
let UNIT_COLUMN_NAMES = [ "id", "x", "y", "tx", "ty", "moving", "arrive", "wx", "wy", "group", "stuck", "prog", "fkey", "pace",
    "hp", "foe", "stance", "posture", "amx", "amy", "amc",
    "task", "home", "gspot", "work", "reach", "rx0", "ry0", "rx1", "ry1", "perch",
    "owner", "kind", "speed", "radius", "mclass", "block", "bx", "by", "vx", "vy" ]
let BUILDING_COLUMN_NAMES = [ "id", "owner", "kind", "cx", "cy", "sx", "sy", "hp", "progress", "done", "diag" ]

// Every unit's and building's column names, core's then the added ones: unit_columns() and building_columns() order.
def unit_column_names() -> [string]:
    let out = copy(UNIT_COLUMN_NAMES)
    for(unit_columns_added) a: append_into(out, a.names)
    return out

def building_column_names() -> [string]:
    let out = copy(BUILDING_COLUMN_NAMES)
    for(building_columns_added) a: append_into(out, a.names)
    return out

let BODY_COLUMN_NAMES = [ "id", "owner", "kind", "x", "y", "vx", "vy", "rot", "radius", "life", "mask", "stop", "skip", "last",
    "alive" ]

// Adds a column: its value for slot i (a unit's, building's or body's index, or a player) is get(i).
def column_add(name:string, owner:string, per:string, get:column_get_fn):
    assert per == "unit" or per == "building" or per == "body" or per == "player"
    let k = find(columns_added) c: c.name == name and c.per == per
    if k >= 0: columns_added.remove(k)
    columns_added.push(Column { name, owner, per, get })

class ColumnInfo:
    name:string
    owner:string
    per:string

// Every column: the engine's, the added ones, and the packs'.
def columns_all() -> [ColumnInfo]:
    let out = []::ColumnInfo
    for(UNIT_COLUMN_NAMES) n: out.push(ColumnInfo { n, "core", "unit" })
    for(unit_columns_added) a:
        for(a.names) n: out.push(ColumnInfo { n, a.owner, "unit" })
    for(BUILDING_COLUMN_NAMES) n: out.push(ColumnInfo { n, "core", "building" })
    for(building_columns_added) a:
        for(a.names) n: out.push(ColumnInfo { n, a.owner, "building" })
    for(BODY_COLUMN_NAMES) n: out.push(ColumnInfo { n, "core", "body" })
    for(columns_added) c: out.push(ColumnInfo { c.name, c.owner, c.per })
    for(hook_unit_names) n: out.push(ColumnInfo { n, "pack", "unit" })
    for(hook_building_names) n: out.push(ColumnInfo { n, "pack", "building" })
    for(hook_player_names) n: out.push(ColumnInfo { n, "pack", "player" })
    return out

// Column `name`'s value for slot i of `per`, and whether there's such a column.
def column_value(per:string, name:string, i:int) -> int, bool:
    if per == "unit":
        let k = find(unit_column_names()): _ == name
        if k >= 0: return unit_columns()[k][i], true
        let h = find(hook_unit_names): _ == name
        if h >= 0: return hook_unit_get(h, i), true
    elif per == "building":
        let k = find(building_column_names()): _ == name
        if k >= 0: return building_columns()[k][i], true
        let h = find(hook_building_names): _ == name
        if h >= 0: return hook_building_get(h, i), true
    elif per == "body":
        let k = find(BODY_COLUMN_NAMES): _ == name
        if k >= 0: return body_columns()[k][i], true
    elif per == "player":
        let h = find(hook_player_names): _ == name
        if h >= 0: return (if i < hook_player_cols[h].length: hook_player_cols[h][i] else: 0), true
    let c = find(columns_added): _.per == per and _.name == name
    if c >= 0:
        let f = columns_added[c].get
        return f(i), true
    return 0, false
