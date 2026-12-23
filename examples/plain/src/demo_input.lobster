// A window that says what input it gets (#366): Creel's MCP plays it through Lobster's input feed in mcp/test/window.js.
// Each key, click, wheel notch, typed text and pad button it sees is a line in <folder>/demo_input.txt; the box under the
// mouse lights while mouse 1 or pad A is down.
//   lobster demo_input.lobster -- <folder>
import std
import vec
import color
import gl

let args = command_line_arguments()
let out = (if args.length: args[0] else: ".") + "/demo_input.txt"
var seen = []::string
def saw(s:string):
    seen.push(s)
    write_file(out, concat_string(seen, "\n") + "\n", 0, 1)

fatal(gl.window("input", 640, 400, gl.window_init_no_vsync))
gl.start_text_input(int2_0, int2_0)
saw("open")
let keys = [ "space", "escape", "return", "a", "left shift" ]
let pads = [ "controller_a", "controller_b", "controller_start", "controller_dpdown", "controller_dpup" ]
var stick = false
while gl.frame():
    for(keys) k: if gl.button(k) == 1: saw("key " + k)
    for(pads) p: if gl.button(p) == 1: saw("pad " + p)
    if gl.button("mouse1") == 1: saw("click {gl.mouse_pos(0).x} {gl.mouse_pos(0).y}")
    if gl.mousewheel_delta() != 0: saw("wheel {gl.mousewheel_delta()}")
    let t, _e, _c, _l = gl.text_input_state()
    if t != "":
        saw("text " + t)
        gl.set_text_input("")
    let x = gl.controller_axis(0)
    if (x > 0.5) != stick:
        stick = x > 0.5
        if stick: saw("stick right")
    let down = gl.button("mouse1") >= 1 or gl.button("controller_a") >= 1
    gl.clear(color { 0.05, 0.06, 0.07, 1.0 })
    gl.color(if down: color { 1.0, 0.7, 0.2, 1.0 } else: color { 0.3, 0.35, 0.4, 1.0 })
    gl.translate(float(gl.mouse_pos(0)) - float2 { 20.0, 20.0 }):
        gl.rect(float2 { 40.0, 40.0 })
