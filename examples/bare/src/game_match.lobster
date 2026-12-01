// examples/bare's match: an empty world and bodies in it, from the start args. Creel's MCP starts it (mcp_server.lobster),
// and the window rebuilds the agent's match with it (main.lobster, for creel_capture). Make it the game's own: what a
// match starts with, from its data.
//   start args: {"w": 64, "h": 48, "players": 2, "bodies": [[owner, kind, x, y, vx, vy, radius], ...]}
import sim_modules

def match_start(args:JV) -> string:
    world_new(gint(args, "w", 64), gint(args, "h", 48), gint(args, "players", 2))
    for(glist(args, "bodies")) b:
        let v = map(b.a) n: as_int(n)
        if v.length < 7: return "a body is [owner, kind, x, y, vx, vy, radius]"
        body_spawn(v[0], v[1], v[2], v[3], v[4], v[5], v[6], -1, Q_BODIES, 0, 0)
    return ""

// One tick, the game's way.
def match_step(): step()
