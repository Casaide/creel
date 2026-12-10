// ------------------------------------------------------------------ text and HUD sizes, before any drawing
// How big the HUD is drawn for a player's size in a window, and about how wide a text comes out, with no window or
// font: pure, so a game's layout can be worked out and tested headless. Imported before game/ui, which uses them.

// The HUD's scale for a player's size (hud_size) in a window this big: smaller only where the HUD wouldn't fit
// (HUD_NEEDS: 1480 x 760).
def hud_scale(size:int, ws:float2) -> float:
    return min(float(size) / 100.0, min(ws.x / 1480.0, ws.y / 760.0))  // (the player's size, as far as the window fits it)

def ui_caps_gap(size:int) -> float: return float(size) * 0.14  // a caption's room between letters (Godot's 2 px at 14)

// About the room text takes (gl.text_size doesn't match what's drawn at every scale).
def tb_text_w(s:string, size:int, font:int) -> float:
    let gaps = if font == 3: ui_caps_gap(size) * float(max(0, s.length - 1)) else: 0.0
    return (if font == 2: 0.72 elif font >= 1: 0.58 else: 0.52) * float(size) * float(s.length) + gaps
