// Input actions (#264), headless: bindings, buttons and axes through a stand-in device, rebinding, saved bindings.
// ../../../check.sh runs it.
//   lobster test_actions.lobster
import from "../../../src"
import std
import vec
import dictionary
import gen.json
import game.actions

var fails = 0
var passes = 0

def check(ok:bool, what:string):
    if ok: passes++
    else:
        fails++
        print "FAIL: {what}"

// the stand-in device: buttons down for some frames, released this frame, and the stick
let held = dictionary<string, int>(16)
let ups = dictionary<string, int>(16)
var stick_x = 0.0
action_device() name: held.get(name, 0)
fn name: ups.get(name, 0)
fn i: if i == 0: stick_x else: 0.0

action_bind("fire", [ "space", "controller_a" ])
action_bind("left", [ "a", "axis:0-" ])
action_bind("right", [ "d", "axis:0+" ])
check(not action_down("fire") and not action_pressed("fire"), "nothing held")
held.set("controller_a", 1)
check(action_down("fire") and action_pressed("fire"), "the pad\'s button fires, the frame it goes down")
held.set("controller_a", 5)
check(action_down("fire") and not action_pressed("fire"), "held after")
held.set("controller_a", 0)
ups.set("controller_a", 1)
check(not action_down("fire") and action_released("fire"), "and let go")
ups.set("controller_a", 0)
stick_x = 0.2
check(action_axis_of("left", "right") == 0.0, "inside the dead zone")
stick_x = -0.8
check(action_axis_of("left", "right") < -0.7 and not action_pressed("left"), "the stick turns left, and an axis doesn\'t press")
stick_x = 0.0
held.set("d", 3)
check(action_axis_of("left", "right") == 1.0, "a key is a full axis")
held.set("d", 0)
action_add_input("fire", "mouse1")
check(action_inputs("fire").length == 3, "another input for an action")
let saved = actions_to_json()
action_bind("fire", [ "f" ])
check(actions_from_json(saved) == "" and action_inputs("fire").length == 3 and action_inputs("fire")[2] == "mouse1", "bindings saved and loaded: {saved}")
check(actions_from_json("[1]") != "" and actions_from_json("\{\"x\": [1]\}") != "", "bad bindings are refused")

print "test_actions: {passes} passed, {fails} failed"
