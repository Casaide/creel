// ------------------------------------------------------------------ which way a walking unit faces
// Shared by the game and test_formations. View only: floats, never read by the sim.

// The camera's elevation is a setting (30 degrees unless a game says otherwise): a game that wants another sets
// these before anything is baked or drawn, all from the one angle e: iso_k = 0.048 * sin(e) here, vx_ELEV = e
// (view/voxel), VM_VIEW.x = -e (view/voxel_mesh), LEVEL_PX = 20 * cos(e) / cos(30) (game/relief).
var iso_k = 0.024  // how far down the screen a milli-tile along x or y goes (0.048 across: a tile is 2:1 at 30 degrees)

def set_iso_k(k:float): iso_k = k  // a game's camera elevation, before anything is baked or drawn (above)

def iso(x:float, y:float) -> float2: return float2 { (x - y) * 0.048, (x + y) * iso_k }

def iso_inv(p:float2) -> float2:
    let a = p.x / 0.048
    let b = p.y / iso_k
    return float2 { (a + b) / 2.0, (b - a) / 2.0 }

def dir_of(v:float2) -> int:
    if v.x == 0.0 and v.y == 0.0: return -1
    let a = atan2(normalize(v))
    return (int(floor(a / 45.0 + 0.5)) % 8 + 8) % 8

// Facing d, now heading along v: d kept until v is clearly past the next direction's edge (so a heading along an edge doesn't flip).
def dir_settled(d:int, v:float2) -> int:
    let nd = dir_of(v)
    if nd < 0 or nd == d: return nd
    let off = abs((atan2(normalize(v)) - float(d) * 45.0 + 540.0) % 360.0 - 180.0)
    return if off > 32.0: nd else: d
