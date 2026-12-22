// ------------------------------------------------------------------ core's state (#264)
// The globals of core's own modules (core/bodies, core/control), declared before any module that reads them: lib/state
// imports this first. Saved and hashed with the sim.

// The sim's rate: ticks a second. Every duration in data (seconds) becomes ticks by it; the view draws between ticks by
// it. Fixed for a build, since replays and network matches count ticks.
let TICK_HZ = 20

// Bodies (core/bodies)
var bd_id = []::int
var bd_owner = []::int
var bd_kind = []::int
var bd_x = []::int
var bd_y = []::int
var bd_vx = []::int    // sim units a tick
var bd_vy = []::int
var bd_rot = []::int   // tenths of a degree (a script's to set; the engine never turns a body)
var bd_radius = []::int
var bd_life = []::int  // ticks left (-1: until it's destroyed)
var bd_mask = []::int  // what it touches (Q_UNITS, Q_BUILDINGS, Q_BODIES; 0: nothing)
var bd_stop = []::int  // 1: it ends at its first contact
var bd_skip = []::int  // an id it never touches (its shooter), or 0
var bd_last = []::int  // the nearest id it touched last tick (0: none)
var bd_alive = []::int // 0 once destroyed: it goes at the end of the tick's bodies step
var lg_id = []::int     // timed legs (body_leg): body lg_id[k] goes in a straight line from (lg_x0, lg_y0) at tick lg_t0 to
var lg_x0 = []::int     // (lg_x1, lg_y1) at tick lg_t1, its position worked out from the tick alone
var lg_y0 = []::int
var lg_t0 = []::int
var lg_x1 = []::int
var lg_y1 = []::int
var lg_t1 = []::int
var bd_touching = []::int  // what each body touched last tick, as body id << 32 | touched id, sorted: a contact is said
                          // once, as it starts, however many a body touches at once (#267). Saved with the bodies.
var bodies_made = 0    // bodies ever made this match (the hash leaves bodies out while it's 0)
var scene_index = 0    // scene changes this match (lib/world's scene_new; the hash leaves it out while it's 0)
var scene_now = 0      // the key of the scene in the globals, of those live (lib/world's scene_open): this machine's, never hashed
var scene_lag = 0  // the ticks this scene has still to run (lib/world's scenes_rough; 0: it's up to date)

// Seats and attachment (core/control)
var ctrl_by = []::int     // grants: player ctrl_by[k] may command what ctrl_owner[k] owns
var ctrl_owner = []::int
var ctrl_ent = []::int    // per-entity controllers: entity ctrl_ent[k] is commanded by ctrl_player[k] alone
var ctrl_player = []::int
var at_child = []::int    // attachments: at_child[k] rides at_parent[k], at (at_dx, at_dy) from it
var at_parent = []::int
var at_dx = []::int
var at_dy = []::int
// Input state (core/input, #303): per player, INPUT_AXES axes and a button mask, as the sim sees them this tick
var in_axes = []::int
var in_buttons = []::int
var sim_seed = 0  // the match's seed (gen/start's setup_world): scripts' random streams start from it

// Columns by name (core/columns): the ones core, an addon or a game registers beyond the engine's own. Not state: the
// program registers them as it loads.
def column_get_fn(i:int) -> int

class Column:
    name:string
    owner:string
    per:string    // "unit", "building", "body" or "player"
    get:column_get_fn  // its value for the unit, building or body slot, or the player

var columns_added = []::Column  // not state

// Lists of ints an addon keeps per building or player, by name, for the MCP to show (#268): a building's goods held,
// a player's stock. by_resource: one a resource, shown by the resource's name. Not state.
def list_get_fn(i:int) -> [int]

class ListField:
    name:string
    owner:string
    per:string  // "building" or "player"
    by_resource:bool
    get:list_get_fn

var list_fields = []::ListField  // not state
def list_field_add(per:string, name:string, owner:string, by_resource:bool, get:list_get_fn):
    list_fields.push(ListField { name, owner, per, by_resource, get })

// Invariants an addon adds (testkit/invariants runs them by name in INV_NAMES order, #273; one with a name of core's runs after core's): "" while it holds, else what
// broke and where. And where every unit was before the tick (inv_before), for those that compare. Not state.
def invariant_fn() -> string
class Invariant:
    name:string
    owner:string
    run:invariant_fn
var invariants_added = []::Invariant  // not state: filled as an addon is imported (invariant_add)
def invariant_add(name:string, owner:string, run:invariant_fn): invariants_added.push(Invariant { name, owner, run })

var inv_px = []::int      // inv_before: each unit's place, by slot, and its id
var inv_py = []::int
var inv_pid = []::int
var inv_pin = []::int     // and 1 if it was inside then

def int_find(xs:[int], v:int) -> int:  // (xs rising)
    let found, at = binary_search(xs, v)
    return if found: at else: -1
