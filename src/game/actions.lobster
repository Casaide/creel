// ------------------------------------------------------------------ input actions (#264)
// A game names what the player does ("fire", "thrust", "pause") and binds each to inputs: keys, mouse buttons, pad
// buttons (Lobster's gl.button names: "space", "mouse1", "controller_a") and pad axes ("axis:0+", "axis:1-": a
// stick's direction past the dead zone). Code asks about the action, never the key, so the player can rebind and the
// pad works wherever the keyboard does. Like Godot's InputMap or Unity's Input System actions. The view's, never the
// sim's: what an action does reaches the sim as a command.

class Action:
    name:string
    inputs:[string]

var actions = []::Action
var action_dead_zone = 0.35

// How the actions read the device: gl.button's frames down (1: it went down this frame, 0: it's up) and frames up (1:
// it went up this frame), and gl.controller_axis; or a stand-in a test or a replay sets with action_device.
def action_int_fn(name:string) -> int
def action_axis_fn(i:int) -> float

class ActionDevice:
    down:action_int_fn
    up:action_int_fn
    axis:action_axis_fn

var action_devices = []::ActionDevice  // (none: the real one)

def action_device(down:action_int_fn, up:action_int_fn, axis:action_axis_fn):
    action_devices = [ ActionDevice { down, up, axis } ]

def action_device_real(): action_devices = []

def action_frames_down(input:string) -> int:
    if action_devices.length:
        let f = action_devices[0].down
        return f(input)
    let down, _up = gl.button(input)
    return down

def action_frames_up(input:string) -> int:
    if action_devices.length:
        let f = action_devices[0].up
        return f(input)
    let _down, up = gl.button(input)
    return up

def action_axis_raw(i:int) -> float:
    if action_devices.length:
        let f = action_devices[0].axis
        return f(i)
    return gl.controller_axis(i)

def action_input_is_axis(input:string) -> bool: return find_string(input, "axis:") == 0

def action_at(name:string) -> int: return find(actions): _.name == name

// Binds `name` to these inputs (in place of any it had).
def action_bind(name:string, inputs:[string]):
    let k = action_at(name)
    if k >= 0: actions[k].inputs = inputs
    else: actions.push(Action { name, inputs })

// One more input for `name` (a player's rebinding adds or replaces through action_bind).
def action_add_input(name:string, input:string):
    let k = action_at(name)
    if k < 0: action_bind(name, [ input ])
    elif (find(actions[k].inputs): _ == input) < 0: actions[k].inputs.push(input)

def action_inputs(name:string) -> [string]:
    let k = action_at(name)
    return if k >= 0: actions[k].inputs else: []

// An axis input's value, 0 inside the dead zone; and whether it's one.
def action_axis_value(input:string) -> float, bool:
    if not action_input_is_axis(input) or input.length < 7: return 0.0, false
    let i = string_to_int(substring(input, 5, input.length - 6))
    let sign = if input[input.length - 1] == '-': -1.0 else: 1.0
    let v = action_axis_raw(i) * sign
    return (if v > action_dead_zone: v else: 0.0), true

// How far the action is held: 1 for a button down, an axis's value past its dead zone, the most of its inputs.
def action_strength(name:string) -> float:
    var best = 0.0
    for(action_inputs(name)) input:
        let v, is_axis = action_axis_value(input)
        if is_axis: best = max(best, v)
        elif action_frames_down(input) >= 1: best = 1.0
    return best

def action_down(name:string) -> bool: return action_strength(name) > 0.0

// Pressed this frame (a button that went down; an axis doesn't press).
def action_pressed(name:string) -> bool:
    return exists(action_inputs(name)) input: not action_input_is_axis(input) and action_frames_down(input) == 1

def action_released(name:string) -> bool:
    return exists(action_inputs(name)) input: not action_input_is_axis(input) and action_frames_up(input) == 1

// One axis from two actions: positive minus negative, -1 to 1 (turn = action_axis_of("left", "right")).
def action_axis_of(negative:string, positive:string) -> float:
    return clamp(action_strength(positive) - action_strength(negative), -1.0, 1.0)

// The bindings as JSON text, and back (a settings file): { "fire": ["space", "controller_a"], ... }.
def actions_to_json() -> string:
    let parts = map(actions) a: "\"{a.name}\": [" + concat_string(map(a.inputs) i: "\"{i}\"", ", ") + "]"
    return "\{" + concat_string(parts, ", ") + "\}"

// Bindings from that JSON (a player's saved ones over the game's): "" or why not. Actions it doesn't name keep theirs.
def actions_from_json(text:string) -> string:
    let j = parse_json(text)
    if j.kind != J_OBJ: return "the bindings should be an object of action names"
    for(j.keys) name, k:
        let v = j.a[k]
        if v.kind != J_ARR: return "{name}: should be a list of inputs"
        let inputs = []::string
        for(v.a) x:
            if x.kind != J_STR: return "{name}: an input should be a name"
            inputs.push(x.s)
        action_bind(name, inputs)
    return ""
