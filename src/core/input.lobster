// ------------------------------------------------------------------ input state: what each player holds, a tick (#303)
// Continuous control, the way any engine with a fixed game loop has it: per player, INPUT_AXES axes (whole numbers; a game
// picks what each means and its scale, a stick's x as -1000 to 1000, say) and a bitmask of buttons, as the sim sees them
// this tick. Orders are for intent ("go there", "fire at that"); input is what's held. The sim reads input_axis and
// input_buttons; frame code calls input_set, and only a change travels: an input record that applies on a tick like an
// order (lib/world's order_run_tick: the next tick alone, two turns on with a peer), carried by lockstep beside the
// orders, recorded and replayed with them, saved and hashed as sim state.
import core.state

let INPUT_AXES = 4      // axes a player has
let CMD_INPUT = -1      // the input record's command code (no game's: a game's codes are 0 and up)

var in_sent = []::int   // not state: per player, the axes and buttons last sent from this machine (INPUT_AXES + 1 each)

def input_row(p:int):
    while in_axes.length < (p + 1) * INPUT_AXES: in_axes.push(0)
    while in_buttons.length < p + 1: in_buttons.push(0)

// Player p's axis n this tick (0 for one never set).
def input_axis(p:int, n:int) -> int:
    let k = p * INPUT_AXES + n
    return if n >= 0 and n < INPUT_AXES and p >= 0 and k < in_axes.length: in_axes[k] else: 0
// Player p's buttons this tick.
def input_buttons(p:int) -> int: return if p >= 0 and p < in_buttons.length: in_buttons[p] else: 0
def input_held(p:int, bit:int) -> bool: return (input_buttons(p) & bit) != 0

// Whether what player p holds now, from this machine's frame code, differs from what it last sent (and if so, it's
// what was sent now). Axes past INPUT_AXES are dropped, missing ones are 0. lib/world's input_set sends the record.
def input_changed(p:int, axes:[int], buttons:int) -> bool:
    let at = p * (INPUT_AXES + 1)
    while in_sent.length < at + INPUT_AXES + 1: in_sent.push(if (in_sent.length % (INPUT_AXES + 1)) == INPUT_AXES: -1 else: 0)
    var changed = in_sent[at + INPUT_AXES] != buttons
    for(INPUT_AXES) n:
        let v = if n < axes.length: axes[n] else: 0
        if in_sent[at + n] != v: changed = true
    if not changed: return false
    for(INPUT_AXES) n: in_sent[at + n] = if n < axes.length: axes[n] else: 0
    in_sent[at + INPUT_AXES] = buttons
    return true

// An input record runs: player p holds `axes` and `buttons` from this tick on.
def input_apply(p:int, axes:[int], buttons:int):
    if p < 0: return
    input_row(p)
    for(INPUT_AXES) n: in_axes[p * INPUT_AXES + n] = if n < axes.length: axes[n] else: 0
    in_buttons[p] = buttons

// Forget what this machine last sent (a new match, a load): the next input_set goes out whatever it holds.
def input_resend(): in_sent = []

def input_hash(h:int) -> int:
    if in_axes.length == 0 and in_buttons.length == 0: return h
    var g = mix(h, -3)
    for([ in_axes, in_buttons ]) col:
        g = mix(g, col.length)
        for(col) v: g = mix(g, v)
    return g
