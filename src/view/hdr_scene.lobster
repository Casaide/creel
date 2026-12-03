// A 3D mesh pass in high dynamic range (#299): the game's meshes drawn on the GPU into an offscreen float target with a
// real depth buffer, through its own shaders; the bright parts blurred into a bloom (at a half and an eighth of the
// size); and the two laid over the 2D view, tone-mapped (an ACES fit), clear where nothing was drawn.
//
// It runs in two steps, because gl.perspective and gl.ortho reset Lobster's transform stack (push and pop included),
// so the pass can't run in a view that is mid-transform:
//   in the view:              hdr_compose(scene, cam, vsize)    keeps the camera, lays the last picture over the view
//   at the top of the frame:  hdr_render(scene) vp: ...         outside any transform; the block draws the meshes
// The picture is a frame late: a screenshot waits until hdr_drawn(scene).
//
// In the block, set the game's shader, then gl.set_uniform_matrix("vp", vp) and ("model", model_matrix(...)), and
// gl.render_mesh. A shader writes linear colour (above 1 glows) and alpha 1 where it draws.
import std
import vec
import color
import gl
import texture
import view.wire

let HDR_SHADERS = """
SHADER hdr_bright
    VERTEX
        INPUTS apos:4
        UNIFORMS mvp
        gl_Position = mvp * apos;
    PIXEL
        UNIFORMS tex0
        UNIFORM vec2 size
        UNIFORM vec2 knee
        vec2 uv = gl_FragCoord.xy / size;
        vec3 c = vec3(0.0);
        for (int y = 0; y < 2; y++) for (int x = 0; x < 2; x++)
            c += texture(tex0, uv + (vec2(x, y) - 0.5) / size).rgb;
        c *= 0.25;
        float l = max(c.r, max(c.g, c.b));
        frag_color = vec4(c * smoothstep(knee.x, knee.y, l), 1.0);
SHADER hdr_blur
    VERTEX
        INPUTS apos:4
        UNIFORMS mvp
        gl_Position = mvp * apos;
    PIXEL
        UNIFORMS tex0
        UNIFORM vec2 size
        UNIFORM vec2 dir
        vec2 uv = gl_FragCoord.xy / size;
        vec2 o1 = dir * 1.3846 / size;
        vec2 o2 = dir * 3.2308 / size;
        vec3 c = texture(tex0, uv).rgb * 0.2270;
        c += (texture(tex0, uv + o1).rgb + texture(tex0, uv - o1).rgb) * 0.3162;
        c += (texture(tex0, uv + o2).rgb + texture(tex0, uv - o2).rgb) * 0.0703;
        frag_color = vec4(c, 1.0);
SHADER hdr_compose
    VERTEX
        INPUTS apos:4 atc:2
        UNIFORMS mvp
        gl_Position = mvp * apos;
        itc = atc;
    PIXEL
        INPUTS itc:2
        UNIFORMS tex0 tex1 tex2
        UNIFORM float bloom
        UNIFORM vec3 shadow_tint
        vec4 s = texture(tex0, itc);
        vec3 b = texture(tex1, itc).rgb * 0.6 + texture(tex2, itc).rgb * 0.8;
        vec3 c = s.rgb + b * bloom;
        c = (c * (2.51 * c + 0.03)) / (c * (2.43 * c + 0.59) + 0.14);
        c = clamp(c, 0.0, 1.0);
        c = mix(c, c * shadow_tint, 1.0 - c.r);
        float a = max(s.a, clamp(max(b.r, max(b.g, b.b)) * bloom * 1.5, 0.0, 1.0));
        frag_color = vec4(c, a);
"""

class HdrScene:
    near = 0.05
    far = 600.0
    bloom = 1.0                       // how strongly the glow is added
    knee = float2 { 0.85, 1.6 }       // brightness where the glow starts, and where it is full
    shadow_tint = float3_1            // multiplies the dark end after tone mapping (1, 1, 1: none)
    failed = ""                       // why the shaders didn't load, if they didn't: nothing is drawn
    cam = Cam3 { float3_0, float3_0, float3_0, float3_0, 90.0, 0.1 }
    want = int2_0
    size = int2_0
    drawn = false
    scene:resource<texture>? = nil
    half_a:resource<texture>? = nil
    half_b:resource<texture>? = nil
    eighth_a:resource<texture>? = nil
    eighth_b:resource<texture>? = nil

var hdr_loaded = false
var hdr_load_error = ""

// Loads the pass's shaders, once. Empty if they loaded, else why not.
def hdr_load() -> string:
    if not hdr_loaded:
        hdr_loaded = true
        let err = gl.load_materials(HDR_SHADERS, true)
        if err: hdr_load_error = err
    return hdr_load_error

def hdr_drawn(s:HdrScene) -> bool: return s.drawn and s.failed == ""

// The camera's view and projection as one matrix, column-major: x right, y up, looking along fwd.
def cam_view_proj(c:Cam3, aspect:float, near:float, far:float) -> [float]:
    let f = 1.0 / tan(c.fov * 0.5)
    let a = (far + near) / (far - near)
    let bb = -2.0 * far * near / (far - near)
    let r0 = [ c.right.x * f / aspect, c.right.y * f / aspect, c.right.z * f / aspect, -v3dot(c.right, c.pos) * f / aspect ]
    let r1 = [ c.up.x * f, c.up.y * f, c.up.z * f, -v3dot(c.up, c.pos) * f ]
    let r3 = [ c.fwd.x, c.fwd.y, c.fwd.z, -v3dot(c.fwd, c.pos) ]
    let r2 = [ r3[0] * a, r3[1] * a, r3[2] * a, r3[3] * a + bb ]
    return [ r0[0], r1[0], r2[0], r3[0], r0[1], r1[1], r2[1], r3[1], r0[2], r1[2], r2[2], r3[2], r0[3], r1[3], r2[3], r3[3] ]

// A body's model matrix, column-major: its axes and where it is.
def model_matrix(pos:float3, ax:float3, ay:float3, az:float3) -> [float]:
    return [ ax.x, ax.y, ax.z, 0.0, ay.x, ay.y, ay.z, 0.0, az.x, az.y, az.z, 0.0, pos.x, pos.y, pos.z, 1.0 ]

// Multiplies a column-major matrix by a point (w 1): clip coordinates.
def mat_apply(m:[float], p:float3) -> float4:
    return float4 { m[0] * p.x + m[4] * p.y + m[8] * p.z + m[12], m[1] * p.x + m[5] * p.y + m[9] * p.z + m[13],
                    m[2] * p.x + m[6] * p.y + m[10] * p.z + m[14], m[3] * p.x + m[7] * p.y + m[11] * p.z + m[15] }

// A flat-shaded mesh ("PNC": position, normal, colour) from polygon faces: each face its own vertices with its normal
// and colour, fanned into triangles, both windings, so nothing depends on which way a face's loop runs.
def flat_mesh(verts:[float3], faces:[[int]], normals:[float3], cols:[float4]) -> resource<mesh>:
    let pos = []::float3
    let nrm = []::float3
    let cs = []::float4
    let idx = []::int
    for(faces) f, k:
        let b = pos.length
        for(f) i:
            pos.push(verts[i])
            nrm.push(normals[k])
            cs.push(cols[k])
        for(f.length - 2) t:
            idx.push(b)
            idx.push(b + t + 1)
            idx.push(b + t + 2)
            idx.push(b)
            idx.push(b + t + 2)
            idx.push(b + t + 1)
    return gl.new_mesh("PNC", pos, cs, nrm, [], [], idx)

def hdr_target(size:int2, hdr:bool) -> resource<texture>:
    let tf = texture_format_nomipmap | texture_format_clamp | (if hdr: texture_format_float | texture_format_16bit else: texture_format_none)
    return gl.create_blank_texture(int3 { size.x, size.y, 0 }, tf)

def hdr_quad(size:int2):
    let s = float(size)
    gl.draw_mesh("P", [ float3 { 0.0, 0.0, 0.0 }, float3 { s.x, 0.0, 0.0 }, float3 { s.x, s.y, 0.0 }, float3 { 0.0, s.y, 0.0 } ], []::float4, []::float3,
                 []::float2, []::float2, [ 0, 2, 1, 0, 3, 2 ])

// In the view: keeps the camera and the view's size in pixels for the next hdr_render, and lays the last picture over
// the view (0, 0 to vsize in the current transform).
def hdr_compose(s:HdrScene, c:Cam3, vsize:float2):
    let err = hdr_load()
    if err != "": s.failed = err
    let sc = gl.scaling()
    s.want = int2 { max(1, int(vsize.x * sc.x + 0.5)), max(1, int(vsize.y * sc.y + 0.5)) }
    s.cam = c
    if not hdr_drawn(s): return
    let was = gl.blend(blend_alpha)
    gl.set_shader("hdr_compose")
    gl.set_uniform("bloom", s.bloom)
    gl.set_uniform("shadow_tint", s.shadow_tint)
    gl.set_primitive_texture(0, assert s.scene)
    gl.set_primitive_texture(1, assert s.half_a)
    gl.set_primitive_texture(2, assert s.eighth_a)
    let v = vsize
    gl.draw_mesh("PT", [ float3 { 0.0, 0.0, 0.0 }, float3 { v.x, 0.0, 0.0 }, float3 { v.x, v.y, 0.0 }, float3 { 0.0, v.y, 0.0 } ], []::float4, []::float3,
                 [ float2 { 0.0, 1.0 }, float2 { 1.0, 1.0 }, float2 { 1.0, 0.0 }, float2 { 0.0, 0.0 } ], []::float2, [ 0, 2, 1, 0, 3, 2 ])
    gl.blend(was)
    gl.set_shader("color")

// At the top of a frame, outside any transform: clears the scene and hands the block the camera's view-projection
// (for the size the last hdr_compose asked for) to draw the meshes, then blurs the bright parts. Nothing before the
// first hdr_compose, or if the shaders failed.
def hdr_render(s:HdrScene, draw):
    if s.failed != "" or s.want == int2_0: return
    let px = s.want
    if px != s.size:
        s.size = px
        s.scene = hdr_target(px, true)
        let h = int2 { max(1, px.x / 2), max(1, px.y / 2) }
        let q = int2 { max(1, px.x / 8), max(1, px.y / 8) }
        s.half_a = hdr_target(h, true)
        s.half_b = hdr_target(h, true)
        s.eighth_a = hdr_target(q, true)
        s.eighth_b = hdr_target(q, true)
    let was = gl.blend(blend_none)
    gl.switch_to_framebuffer(s.scene, true)
    gl.perspective(s.cam.fov, s.near, s.far, px)
    gl.clear(color { 0.0, 0.0, 0.0, 0.0 })
    draw(cam_view_proj(s.cam, float(px.x) / float(px.y), s.near, s.far))
    let h = gl.texture_size(assert s.half_a)
    let q = gl.texture_size(assert s.eighth_a)
    def bpass(dst:resource<texture>, src:resource<texture>, shader:string, size:int2, dir:float2):
        gl.switch_to_framebuffer(dst)
        gl.ortho()
        gl.set_shader(shader)
        gl.set_uniform("size", float(size))
        if shader == "hdr_blur": gl.set_uniform("dir", dir)
        else: gl.set_uniform("knee", s.knee)
        gl.set_primitive_texture(0, src)
        hdr_quad(size)
    bpass(assert s.half_a, assert s.scene, "hdr_bright", h, float2_0)
    for(2):
        bpass(assert s.half_b, assert s.half_a, "hdr_blur", h, float2 { 1.5, 0.0 })
        bpass(assert s.half_a, assert s.half_b, "hdr_blur", h, float2 { 0.0, 1.5 })
    bpass(assert s.eighth_a, assert s.half_a, "hdr_blur", q, float2 { 1.0, 0.0 })
    for(3):
        bpass(assert s.eighth_b, assert s.eighth_a, "hdr_blur", q, float2 { 2.5, 0.0 })
        bpass(assert s.eighth_a, assert s.eighth_b, "hdr_blur", q, float2 { 0.0, 2.5 })
    gl.switch_to_framebuffer(nil)
    gl.ortho()
    gl.blend(was)
    gl.set_shader("color")
    s.drawn = true
