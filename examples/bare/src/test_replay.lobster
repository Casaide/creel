// A match rebuilt from a replay (mcp_replay, #266), headless: the start args, then held at the replay's tick, the same
// match as one stepped there directly. creel_capture's windows rebuild the agent's match this way.
//   lobster test_replay.lobster
import sim_modules
import game_match
import mcp.serve

// The hooks Creel's MCP side calls (../../../mcp/README.md): the match, and no saves yet.
def mcp_start(args:JV) -> string: return match_start(args)
def mcp_step(): match_step()
def mcp_save(path:string) -> string: return "no saves yet (creel_capture rebuilds the match from a replay instead)"
def mcp_load(path:string) -> string: return "no saves yet"

var fails = 0
var passes = 0

def check(ok:bool, what:string):
    if ok: passes++
    else:
        fails++
        print "FAIL: {what}"

let args = "\{\"w\": 40, \"h\": 30, \"bodies\": [[0, 1, 5000, 5000, 100, 0, 500], [1, 2, 30000, 5000, -100, 0, 500]]\}"
check(match_start(parse_json(args)) == "", "the match starts directly")
for(50): match_step()
let want = state_hash()
let at = bd_x[0]

let file = "test_replay.tmp.json"
check(write_file(file, "\{\"args\": {args}, \"orders\": [], \"tick\": 50\}"), "the replay is written")
check(mcp_replay(file) == "", "the match is rebuilt from it")
check(tick == 50 and state_hash() == want and bd_x[0] == at, "at the same tick, the same match: tick {tick}, x {bd_x[0]} for {at}")
check(mcp_replay("no-such-replay.json") != "", "a replay that isn\'t there is refused")
check(write_file(file, "[1, 2]") and mcp_replay(file) != "", "a replay that isn\'t an object is refused")
check(write_file(file, "\{\"args\": \{\"bodies\": [[0, 1]]\}\}") and find_string(mcp_replay(file), "a body is") >= 0, "the game\'s own start refuses bad args")
check(write_file(file, "\{\"args\": {args}, \"orders\": [\{\"tick\": 5, \"order\": \{\"player\": 9, \"command\": 0\}\}], \"tick\": 9\}") and
      find_string(mcp_replay(file), "the order at tick 5") >= 0, "an order that can\'t be given says which")
delete_file(file)

print "test_replay: {passes} passed, {fails} failed"
