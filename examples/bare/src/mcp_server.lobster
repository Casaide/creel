// examples/bare's side of Creel's MCP (../../../mcp/README.md): its match (game_match.lobster), served.
import sim_modules
import game_match
import mcp.serve

// The hooks Creel's MCP side calls (../../../mcp/README.md): the match, and no saves yet.
def mcp_start(args:JV) -> string: return match_start(args)
def mcp_step(): match_step()
def mcp_save(path:string) -> string: return "no saves yet (creel_capture rebuilds the match from a replay instead)"
def mcp_load(path:string) -> string: return "no saves yet"

mcp_serve()
