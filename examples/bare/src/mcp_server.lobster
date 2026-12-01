// examples/bare's side of Creel's MCP (../../../mcp/README.md): a match on core alone, an empty world and bodies in it.
//   start args: {"w": 64, "h": 48, "players": 2, "bodies": [[owner, kind, x, y, vx, vy, radius], ...]}
import sim_modules
import mcp.serve

def mcp_start(args:JV) -> string:
    world_new(gint(args, "w", 64), gint(args, "h", 48), gint(args, "players", 2))
    for(glist(args, "bodies")) b:
        let v = map(b.a) n: as_int(n)
        if v.length < 7: return "a body is [owner, kind, x, y, vx, vy, radius]"
        body_spawn(v[0], v[1], v[2], v[3], v[4], v[5], v[6], -1, Q_BODIES, 0, 0)
    return ""

def mcp_step(): step()

def mcp_save(path:string) -> string: return "examples/bare has no saves"

def mcp_load(path:string) -> string: return "examples/bare has no saves"

mcp_serve()
