// A look at view/ui_shapes (#278): a lit key, a lit lamp and a recessed screen drawn from its calls alone, in a 600 x 260
// design space drawn at 2x. shapes.html draws the same three in CSS: they should match.
//   lobster demo_shapes.lobster [-- shot:<file.png>]   (with shot:, it draws a few frames, saves one and stops)
import from "../../../src"
import std
import vec
import color
import gl
import view.ui_shapes

let FONT = "data/fonts/Droid_Sans/DroidSans-Bold.ttf"

def hexc(h:int, a:float) -> float4: return float4 { float((h >> 16) & 255) / 255.0, float((h >> 8) & 255) / 255.0, float(h & 255) / 255.0, a }

// Text centred in a box (its line `size` high, as CSS's line-height: 1 sets it).
def centred(r:float4, s:string, size:float, col:float4, tracking:float):
    let w = ui_text_tracked_w(s, FONT, size, tracking)
    ui_text_tracked(float2 { r.x + (r.z - w) * 0.5, r.y + (r.w - size) * 0.5 }, s, FONT, size, col, tracking)

// box-shadow: inset 0 1px 0 #ffe3ad, inset 0 -5px 0 #b97a1d, 0 0 20px rgba(255,181,71,.5), 0 3px 0 #000
// background: linear-gradient(180deg, #ffc764, #f0a030), border-radius: 6px
def key(r:float4):
    ui_shadow(r, 6.0, float2 { 0.0, 3.0 }, 0.0, hexc(0x000000, 1.0))
    ui_glow(r, 6.0, 20.0, hexc(0xffb547, 0.5))
    ui_round_gradient(r, 6.0, hexc(0xffc764, 1.0), hexc(0xf0a030, 1.0))
    ui_inner_shadow(r, 6.0, 0.0, hexc(0xb97a1d, 1.0), float2 { 0.0, -5.0 })
    ui_inner_shadow(r, 6.0, 0.0, hexc(0xffe3ad, 1.0), float2 { 0.0, 1.0 })
    centred(r, "FIRE ▶ TUBE 1", 16.0, hexc(0x1c1304, 1.0), 0.1)

// box-shadow: 0 0 26px rgba(255,90,60,.8), inset 0 0 8px #ffd2c8; background: #ff5a3c; border-radius: 3px
def lamp(r:float4):
    ui_glow(r, 3.0, 26.0, hexc(0xff5a3c, 0.8))
    ui_round_fill(r, 3.0, hexc(0xff5a3c, 1.0))
    ui_inner_shadow(r, 3.0, 8.0, hexc(0xffd2c8, 1.0))
    centred(r, "MSL LAUNCH", 12.0, hexc(0x2a0703, 1.0), 0.1)

// box-shadow: 0 0 0 1px #2e393c, 0 3px 8px #000, inset 0 0 14px #000
// background: linear-gradient(180deg, #0e2a26, #07100f), border-radius: 12px; border: 2px solid #1d2628 (drawn inside)
def screen(r:float4):
    ui_shadow(r, 12.0, float2 { 0.0, 3.0 }, 8.0, hexc(0x000000, 1.0))
    ui_glow(r, 12.0, 0.0, hexc(0x2e393c, 1.0), 1.0)
    ui_round_gradient(r, 12.0, hexc(0x0e2a26, 1.0), hexc(0x07100f, 1.0))
    ui_inner_shadow(r, 12.0, 14.0, hexc(0x000000, 1.0))
    ui_round_line(r, 12.0, hexc(0x1d2628, 1.0), 2.0)
    ui_text_tracked(float2 { r.x + 18.0, r.y + 20.0 }, "TGT-2 CRUISER", FONT, 14.0, hexc(0x7fe3c8, 1.0), 0.12)
    ui_text_tracked(float2 { r.x + 18.0, r.y + 44.0 }, "RANGE 120k", FONT, 12.0, hexc(0x3f8c7a, 1.0), 0.16)

let shot = find_string(concat_string(command_line_arguments(), " "), "shot:") >= 0
var shot_path = ""
for(command_line_arguments()) a: if find_string(a, "shot:") == 0: shot_path = substring(a, 5, -1)
fatal(gl.window("shapes", 1200, 520, gl.window_init_no_vsync))
var frames = 0
while gl.frame() and gl.button("escape") != 1:
    frames++
    gl.clear(color { 0.043, 0.059, 0.063, 1.0 })  // #0b0f10
    gl.scale(float(gl.window_size().y) / 260.0)
    key(float4 { 30.0, 40.0, 180.0, 48.0 })
    lamp(float4 { 250.0, 42.0, 120.0, 44.0 })
    screen(float4 { 400.0, 30.0, 170.0, 110.0 })
    // the same calls small and large: falloff that doesn't band, edges that don't step
    ui_glow(float4 { 40.0, 180.0, 60.0, 30.0 }, 15.0, 30.0, hexc(0x6fe08f, 0.6))
    ui_round_fill(float4 { 40.0, 180.0, 60.0, 30.0 }, 15.0, hexc(0x6fe08f, 1.0))
    ui_round_line(float4 { 160.0, 175.0, 120.0, 40.0 }, 20.0, hexc(0xffb547, 1.0), 2.0)
    ui_shadow(float4 { 340.0, 172.0, 220.0, 46.0 }, 8.0, float2 { 0.0, 6.0 }, 30.0, hexc(0x5ae6c8, 0.3))
    ui_round_fill(float4 { 340.0, 172.0, 220.0, 46.0 }, 8.0, hexc(0x121819, 1.0))
    centred(float4 { 340.0, 172.0, 220.0, 46.0 }, "LETTER SPACING .2EM", 14.0, hexc(0xc9d4d2, 1.0), 0.2)
    if shot and frames == 3:
        gl.screenshot(shot_path)
        return
