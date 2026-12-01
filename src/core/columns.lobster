// ------------------------------------------------------------------ columns by name (#264)
// Every piece of per-entity and per-player state, by name, with its owner (core, an addon, the game or a pack), so a
// tool can show any game's state without knowing its words: creel_schema lists them, creel_entity gives an entity's, and
// creel_column gives one across the match. The engine's own unit and building columns are named here; an addon or game
// adds its own with column_add, and a pack's (hook_declare_unit ...) are in by their names.
//
// It's a view of the state, not where it lives: the columns stay plain arrays, saved and hashed as they are.

// The engine's unit columns, in unit_columns() order, and who they're for.
let UNIT_COLUMN_NAMES = [ "id", "x", "y", "tx", "ty", "moving", "arrive", "wx", "wy", "group", "stuck", "prog", "fkey", "pace",
    "hp", "foe", "cooldown", "stance", "posture", "gx", "gy", "amx", "amy", "amc",
    "task", "target", "home", "gspot", "carry_kind", "carry", "work", "reach", "rx0", "ry0", "rx1", "ry1", "patient",
    "route", "ready", "perch", "wgoal", "wnext", "wexit", "wtime", "hull", "lx", "ly",
    "owner", "kind", "speed", "radius", "mclass", "block", "bx", "by", "vx", "vy" ]
let UNIT_CORE_COLUMNS = [ "id", "x", "y", "tx", "ty", "moving", "arrive", "wx", "wy", "group", "stuck", "prog", "fkey", "pace",
    "owner", "kind", "speed", "radius", "mclass", "block", "bx", "by", "vx", "vy", "hp" ]
let BUILDING_COLUMN_NAMES = [ "id", "owner", "kind", "cx", "cy", "sx", "sy", "hp", "progress", "done", "train", "rally_x",
    "rally_y", "cooldown", "diag" ]
let BUILDING_CORE_COLUMNS = [ "id", "owner", "kind", "cx", "cy", "sx", "sy", "hp", "diag" ]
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
    // (the RTS kit's columns are listed only when it's installed: a game on core alone keeps them, but never sees them, #268)
    let kit = schedule_has_owner("rts-kit")
    for(UNIT_COLUMN_NAMES) n:
        let core = (find(UNIT_CORE_COLUMNS): _ == n) >= 0
        if core or kit: out.push(ColumnInfo { n, if core: "core" else: "rts-kit", "unit" })
    for(BUILDING_COLUMN_NAMES) n:
        let core = (find(BUILDING_CORE_COLUMNS): _ == n) >= 0
        if core or kit: out.push(ColumnInfo { n, if core: "core" else: "rts-kit", "building" })
    for(BODY_COLUMN_NAMES) n: out.push(ColumnInfo { n, "core", "body" })
    for(columns_added) c: out.push(ColumnInfo { c.name, c.owner, c.per })
    for(hook_unit_names) n: out.push(ColumnInfo { n, "pack", "unit" })
    for(hook_building_names) n: out.push(ColumnInfo { n, "pack", "building" })
    for(hook_player_names) n: out.push(ColumnInfo { n, "pack", "player" })
    return out

// Column `name`'s value for slot i of `per`, and whether there's such a column.
def column_value(per:string, name:string, i:int) -> int, bool:
    if per == "unit":
        let k = find(UNIT_COLUMN_NAMES): _ == name
        if k >= 0: return unit_columns()[k][i], true
        let h = find(hook_unit_names): _ == name
        if h >= 0: return hook_unit_get(h, i), true
    elif per == "building":
        let k = find(BUILDING_COLUMN_NAMES): _ == name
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
