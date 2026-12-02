// ------------------------------------------------------------------ rounded boxes, shadows, glows and tracked text (#278)
// What a CSS mock-up takes for granted, as calls: a rounded box filled, outlined or with a vertical gradient
// (border-radius, border, linear-gradient), a soft drop shadow or glow outside it and a shadow inside it (box-shadow
// and box-shadow: inset, with offset, blur and spread as CSS has them), and lettering with spacing between its letters
// (letter-spacing). Each box is one quad through one small shader that works out the rounded box's distance per pixel,
// so edges are antialiased and a blur falls off as a true Gaussian (CSS's: sigma is half the blur) at any size and zoom,
// rather than in a few colour bands.
//
// Everything is in the current transform's units (gl.translate and gl.scale apply): a UI laid out in a design space
// and drawn scaled stays exact, and blur, radius and spread are in that space as CSS's are in its px. A rect is a
// float4 { x, y, w, h } from its top left. Colours are float4 RGBA, alpha not premultiplied. Drawn at once, in order.
import vec
import gl

let UI_SHAPE_SHADERS = """
PIXELFUNCTIONS
    // a rounded box's signed distance (negative inside), its centre at 0
    float uisd_box(vec2 p, vec2 hs, float r) {
        vec2 q = abs(p) - hs + r;
        return min(max(q.x, q.y), 0.0) + length(max(q, 0.0)) - r;
    }
    float uisd_cover(float d) {   // how much of this pixel the shape covers, antialiased over a pixel
        float aa = max(fwidth(d), 0.0001);
        return clamp(0.5 - d / aa, 0.0, 1.0);
    }
    vec2 uisd_erf(vec2 x) {
        vec2 s = sign(x);
        vec2 a = abs(x);
        x = 1.0 + (0.278393 + (0.230389 + 0.078108 * (a * a)) * a) * a;
        x *= x;
        return s - s / (x * x);
    }
    float uisd_gauss(float x, float sigma) { return exp(-(x * x) / (2.0 * sigma * sigma)) / (2.50662827 * sigma); }
    // a rounded box blurred by a Gaussian: exact across, integrated down in a few steps (Evan Wallace's method)
    float uisd_blur_x(float x, float y, float sigma, float r, vec2 hs) {
        float delta = min(hs.y - r - abs(y), 0.0);
        float curved = hs.x - r + sqrt(max(0.0, r * r - delta * delta));
        vec2 integral = 0.5 + 0.5 * uisd_erf((x + vec2(-curved, curved)) * (0.70710678 / sigma));
        return integral.y - integral.x;
    }
    float uisd_blurred(vec2 p, vec2 hs, float r, float sigma) {
        if (sigma < 0.01) return uisd_cover(uisd_box(p, hs, r));
        float lo = p.y - hs.y;
        float hi = p.y + hs.y;
        float start = clamp(-3.0 * sigma, lo, hi);
        float end = clamp(3.0 * sigma, lo, hi);
        float step = (end - start) / 4.0;
        float y = start + step * 0.5;
        float v = 0.0;
        for (int i = 0; i < 4; i++) {
            v += uisd_blur_x(p.x, p.y - y, sigma, r, hs) * uisd_gauss(y, sigma) * step;
            y += step;
        }
        return v;
    }

SHADER uishape
    VERTEX
        INPUTS apos:4
        UNIFORMS mvp
        gl_Position = mvp * apos;
        ipos = apos.xy;
    PIXEL
        INPUTS ipos:2
        UNIFORM vec4 box      // the box: x, y, w, h
        UNIFORM vec4 shape    // a shadow's own box (offset, spread)
        UNIFORM vec4 radii    // the box's radius, the shadow box's, sigma, a line's width
        UNIFORM vec4 fill1
        UNIFORM vec4 fill2
        UNIFORM float mode    // 0 fill, 1 gradient down, 2 line, 3 shadow outside, 4 shadow inside
        vec2 bh = box.zw * 0.5;
        float d = uisd_box(ipos - box.xy - bh, bh, min(radii.x, min(bh.x, bh.y)));
        float inside = uisd_cover(d);
        vec4 c = fill1;
        float a = inside;
        int m = int(mode + 0.5);
        if (m == 1) {
            c = mix(fill1, fill2, clamp((ipos.y - box.y) / max(box.w, 0.0001), 0.0, 1.0));
        } else if (m == 2) {
            a = inside - uisd_cover(d + radii.w);
        } else if (m >= 3) {
            vec2 sh = max(shape.zw * 0.5, vec2(0.0));
            float s = uisd_blurred(ipos - shape.xy - shape.zw * 0.5, sh, min(radii.y, min(sh.x, sh.y)), radii.z);
            a = m == 3 ? s * (1.0 - inside) : (1.0 - s) * inside;
        }
        frag_color = vec4(c.rgb, c.a * a);
"""

var ui_shapes_ready = false

def ui_shapes_setup():
    if ui_shapes_ready: return
    let err = gl.load_materials(UI_SHAPE_SHADERS, true)
    if err: fatal("ui_shapes: " + err)
    ui_shapes_ready = true

def ui_rect_grow(r:float4, by:float) -> float4: return float4 { r.x - by, r.y - by, r.z + by * 2.0, r.w + by * 2.0 }

// One quad over `area`, shaded for box `r` (and shadow box `s`) in the given mode.
def ui_shape_draw(area:float4, r:float4, rad:float, s:float4, srad:float, sigma:float, width:float, c1:float4, c2:float4, mode:int):
    if r.z <= 0.0 or r.w <= 0.0: return
    ui_shapes_setup()
    gl.set_shader("uishape")
    gl.set_uniform("box", r)
    gl.set_uniform("shape", s)
    gl.set_uniform("radii", float4 { max(0.0, rad), max(0.0, srad), max(0.0, sigma), width })
    gl.set_uniform("fill1", c1)
    gl.set_uniform("fill2", c2)
    gl.set_uniform("mode", float(mode))
    let a = area.xy
    let b = area.xy + area.zw
    gl.draw_mesh("P", [ float3 { a.x, a.y, 0.0 }, float3 { b.x, a.y, 0.0 }, float3 { b.x, b.y, 0.0 }, float3 { a.x, b.y, 0.0 } ],
                 []::float4, []::float3, []::float2, []::float2, [ 0, 2, 1, 0, 3, 2 ])
    gl.set_shader("color")

// A rounded box, filled (border-radius; 0 is square, past hs the shorter side is a pill).
def ui_round_fill(r:float4, radius:float, col:float4):
    ui_shape_draw(ui_rect_grow(r, 1.0), r, radius, r, radius, 0.0, 0.0, col, col, 0)

// A rounded box's outline `width` thick, inside its edge (as a CSS border is).
def ui_round_line(r:float4, radius:float, col:float4, width:float):
    ui_shape_draw(ui_rect_grow(r, 1.0), r, radius, r, radius, 0.0, width, col, col, 2)

// A rounded box filled from `top` at its top edge to `bottom` at its bottom one (linear-gradient(180deg, top, bottom)).
def ui_round_gradient(r:float4, radius:float, top:float4, bottom:float4):
    ui_shape_draw(ui_rect_grow(r, 1.0), r, radius, r, radius, 0.0, 0.0, top, bottom, 1)

// A drop shadow outside a rounded box (box-shadow: x y blur spread col): the box moved by `offset`, grown by `spread`,
// blurred by `blur`, and drawn only where the box isn't, so a box drawn over it (or not) shows through as in CSS.
def ui_shadow(r:float4, radius:float, offset:float2, blur:float, col:float4, spread:float = 0.0):
    let s = ui_rect_grow(float4 { r.x + offset.x, r.y + offset.y, r.z, r.w }, spread)
    let srad = if radius > 0.0: max(0.0, radius + spread) else: 0.0
    ui_shape_draw(ui_rect_grow(s, blur * 1.5 + 1.0), r, radius, s, srad, blur * 0.5, 0.0, col, col, 3)

// A glow round a rounded box: its shadow with no offset (box-shadow: 0 0 blur spread col).
def ui_glow(r:float4, radius:float, blur:float, col:float4, spread:float = 0.0):
    ui_shadow(r, radius, float2_0, blur, col, spread)

// A shadow inside a rounded box's edge (box-shadow: inset x y blur spread col): dark (or lit) at the edge, gone
// `blur` in. With no blur it's a hard line, as inset 0 2px 0 draws a lip along the top.
def ui_inner_shadow(r:float4, radius:float, blur:float, col:float4, offset:float2 = float2_0, spread:float = 0.0):
    let s = ui_rect_grow(float4 { r.x + offset.x, r.y + offset.y, r.z, r.w }, -spread)
    let srad = max(0.0, radius - spread)
    ui_shape_draw(ui_rect_grow(r, 1.0), r, radius, s, srad, blur * 0.5, 0.0, col, col, 4)

// ---- lettering with spacing (letter-spacing)

// The geometric triangles ▲ ▶ ▼ ◀ (U+25B2..U+25C0), which many display faces lack, are drawn as shapes in the text's
// colour, 0.8 em wide.
def ui_tri_glyph(ch:int) -> bool: return ch == 0x25b2 or ch == 0x25b6 or ch == 0x25bc or ch == 0x25c0

// The font set for drawing at `size` in the current transform, crisp: the face at the size it lands on screen.
def ui_font_at(font:string, size:float) -> float:
    let k = max(0.0001, gl.scaling().y)
    gl.set_font_name(font)
    gl.set_font_size(max(1, int(size * k + 0.5)))
    return k

// The width of `text` set at `size` with `tracking` ems between letters (none after the last).
def ui_text_tracked_w(text:string, font:string, size:float, tracking:float) -> float:
    let cs = string_to_unicode(text)
    let k = ui_font_at(font, size)
    var w = 0.0
    for(cs) ch, i:
        w += if ui_tri_glyph(ch): size * 0.8 else: float(gl.text_size(unicode_to_string([ ch ])).x) / k
        if i < cs.length - 1: w += size * tracking
    return w

// Text from its top left at `size`, `tracking` ems between letters; returns its width (ui_text_tracked_w).
def ui_text_tracked(at:float2, text:string, font:string, size:float, col:float4, tracking:float) -> float:
    let cs = string_to_unicode(text)
    let k = ui_font_at(font, size)
    var x = at.x
    gl.set_shader("color")
    for(cs) ch, i:
        if ui_tri_glyph(ch):
            let m = float2 { x + size * 0.4, at.y + size * 0.64 }
            let e = size * 0.36
            let d = if ch == 0x25b2: float2 { 0.0, -1.0 } elif ch == 0x25bc: float2 { 0.0, 1.0 } elif ch == 0x25b6: float2 { 1.0, 0.0 } else: float2 { -1.0, 0.0 }
            let n = float2 { -d.y, d.x }
            gl.color(col): gl.polygon([ m + d * e, m - d * e + n * e, m - d * e - n * e ])
            x += size * 0.8
        else:
            let s = unicode_to_string([ ch ])
            gl.color(col): gl.translate(float2 { x, at.y }): gl.scale(1.0 / k): gl.text(s)
            x += float(gl.text_size(s).x) / k
        if i < cs.length - 1: x += size * tracking
    return x - at.x
