// A window on a game on core alone: the sim stepping at its own rate, its bodies drawn as wireframes (view/wire) from a
// camera above and behind. Somewhere to start a game's look from.
//   lobster main.lobster [-- shot:<file.png>] [replay:<file.json>]
// With shot:, it draws a few frames, saves one and stops. With replay:, the match is the agent's, rebuilt from the file
// creel_capture writes (its start, its orders and the tick it's at), and held at that tick.
import sim_modules
import game_match
import mcp.serve

// The hooks Creel's MCP side calls (../../../mcp/README.md): the match, and no saves yet.
def mcp_start(args:JV) -> string: return match_start(args)
def mcp_step(): match_step()
def mcp_save(path:string) -> string: return "no saves yet (creel_capture rebuilds the match from a replay instead)"
def mcp_load(path:string) -> string: return "no saves yet"
import color
import gl
import view.wire

let shot = find_string(concat_string(command_line_arguments(), " "), "shot:") >= 0
var shot_path = ""
var replay_path = ""
for(command_line_arguments()) a:
    if find_string(a, "shot:") == 0: shot_path = substring(a, 5, -1)
    if find_string(a, "replay:") == 0: replay_path = substring(a, 7, -1)

def start():
    world_new(64, 48, 2)
    body_spawn(0, 1, 4000, 20000, 140, 10, 600, -1, Q_BODIES, 0, 0)
    body_spawn(1, 2, 60000, 28000, -140, -10, 600, -1, Q_BODIES, 0, 0)
    body_spawn(0, 1, 30000, 2000, 10, 150, 400, -1, Q_BODIES, 0, 0)

fatal(gl.window("bare", 960, 540, gl.window_init_no_vsync))
if replay_path != "":
    let why = mcp_replay(replay_path)
    if why != "": fatal(why)
else: start()
let hull = wire_box(1.0, 0.4, 1.6)
var t = 0.0
var since = 0.0
var frames = 0
while gl.frame() and gl.button("escape") != 1:
    let dt = if shot: 1.0 / 30.0 else: gl.delta_time()
    t += dt
    since += dt
    while replay_path == "" and since >= 1.0 / TICK_HZ:  // (the sim at its own rate, whatever the frame rate)
        since -= 1.0 / TICK_HZ
        step()
    if replay_path == "" and tick > 420: start()
    frames++
    gl.clear(color_black)
    let size = float(gl.window_size())
    let cam = cam3_look(float3 { W * 0.5, 22.0, -14.0 }, 0.0, -45.0, 0.0, 60.0)
    gl.color(color { 0.15, 0.4, 0.2, 1.0 })  // (the world's edge)
    let edge = WireBody { wire_box(W * 0.5, 0.01, H * 0.5), float3 { W * 0.5, 0.0, H * 0.5 }, float3 { 1.0, 0.0, 0.0 },
                          float3 { 0.0, 1.0, 0.0 }, float3 { 0.0, 0.0, 1.0 } }
    wire_draw(wire_segments(cam, edge, size), 1.0)
    for(bd_id.length) i:
        gl.color(if bd_owner[i] == 0: color { 0.3, 1.0, 0.4, 1.0 } else: color { 1.0, 0.85, 0.3, 1.0 })
        let a = atan2(float2 { float(bd_vy[i]), float(bd_vx[i]) })  // (heading: along its velocity)
        let s = bd_radius[i] / 600.0
        let b = WireBody { hull, float3 { bd_x[i] / 1000.0, 0.5, bd_y[i] / 1000.0 }, float3 { sin(a) * s, 0.0, -cos(a) * s },
                           float3 { 0.0, s, 0.0 }, float3 { cos(a) * s, 0.0, sin(a) * s } }
        wire_draw(wire_segments(cam, b, size), 2.0)
    if shot and frames == 40:
        gl.screenshot(shot_path)
        return
