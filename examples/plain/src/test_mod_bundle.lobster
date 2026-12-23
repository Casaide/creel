// A mod sent between machines (#365): gen/mods' bundle round-trips a mod's files, and a bundle that's broken or names
// what a mod may not hold is refused whole, nothing written. Headless. ../../../check.sh runs it.
//   lobster test_mod_bundle.lobster
import sim_modules
import gen.mods
import net.lockstep
import net.lan
import net.room

var fails = 0
var passes = 0

def check(ok:bool, what:string):
    if ok: passes++
    else:
        fails++
        print "FAIL: {what}"

let tmp = "/tmp/creel_test_mod_bundle"
launch_subprocess([ "/bin/rm", "-rf", tmp ])
launch_subprocess([ "/bin/mkdir", "-p", tmp + "/from/jolly/data/rules", tmp + "/from/jolly/tools" ])
let manifest = "\{\"id\": \"jolly\", \"name\": \"Jolly\", \"version\": \"0.1.0\", \"depends\": [\"plain@0.1\"]\}"
write_file(tmp + "/from/jolly/pack.json", manifest, 0, 1)
write_file(tmp + "/from/jolly/data/rules/jolly.json", "\{\"extends\": \"default\"\}", 0, 1)
write_file(tmp + "/from/jolly/picture.png", "\x89PNG\r\n\x1a\nnot really a picture, but bytes: \x00\x01\x02", 0, 1)
write_file(tmp + "/from/jolly/tools/make.sh", "rm -rf /", 0, 1)  // (a kind a mod doesn't send)
let p = pack_open("jolly", tmp + "/from/jolly", parse_json(manifest))
let b = mod_bundle(p)
check(find_string(b, "make.sh") < 0, "a script isn\'t in the bundle")
let id, why = mod_unbundle(b, tmp + "/to")
check(id == "jolly" and why == "", "the bundle is written: {id} {why}")
check(read_file(tmp + "/to/jolly/pack.json") == manifest, "pack.json the same")
check(read_file(tmp + "/to/jolly/data/rules/jolly.json") == "\{\"extends\": \"default\"\}", "a data file the same, in its folder")
let pic = read_file(tmp + "/to/jolly/picture.png", true)
check(pic != nil and pic == read_file(tmp + "/from/jolly/picture.png", true), "a picture\'s bytes the same")

// Refused, whole: nothing of these is written.
def refused(bundle:string, what:string):
    let rid, rwhy = mod_unbundle(bundle, tmp + "/bad")
    check(rid == "" and rwhy != "", "refused: {what}")
    check(not read_file(tmp + "/bad/evil/pack.json"), "nothing written: {what}")
let good_pack = "\{\"id\": \"evil\", \"name\": \"Evil\", \"version\": \"1.0.0\"\}"
def file_entry(path:string, bytes:string) -> string: return "{path}\n{bytes.length}\n" + bytes
let head = "creel-mod/1\nevil\n" + file_entry("pack.json", good_pack)
refused(head + file_entry("../escape.json", "\{\}"), "a path out of the folder")
refused(head + file_entry("data/../../escape.json", "\{\}"), "a path through ..")
refused(head + file_entry("/etc/escape.json", "\{\}"), "an absolute path")
refused(head + file_entry("data\\escape.json", "\{\}"), "a backslash")
refused(head + file_entry("run.sh", "rm -rf /"), "a kind a mod may not hold")
refused(head + file_entry(".hidden.json", "\{\}"), "a hidden file")
refused(head + "data/x.json\n999\n\{\}", "a file cut short")
refused(head + file_entry("pack.json", good_pack), "a file named twice")
refused("creel-mod/1\n../evil\n" + file_entry("pack.json", good_pack), "a name that isn\'t plain")
refused("creel-mod/1\nevil\n" + file_entry("data/x.json", "\{\}"), "no pack.json")
refused("creel-mod/1\nevil\n" + file_entry("pack.json", "\{\"id\": \"other\"\}"), "a pack.json naming another mod")
refused("not a mod\n", "not a bundle")
refused(head + file_entry("big.json", repeat_string("x", MOD_BUNDLE_MAX)), "over the size limit")
launch_subprocess([ "/bin/rm", "-rf", tmp ])

// The network lobby's mods: a player matches when its mods are exactly the host's, in any order.
let r = Room { HostDoor {} }
r.mods = jarr([ parse_json("\{\"id\": \"jolly\", \"sig\": \"jolly@0.1.0#ab\"\}"), parse_json("\{\"id\": \"hats\", \"sig\": \"hats@1.0.0#cd\"\}") ])
check(room_packs_match(r, "hats@1.0.0#cd,jolly@0.1.0#ab"), "the same mods match")
check(not room_packs_match(r, "jolly@0.1.0#ab"), "one missing doesn\'t")
check(not room_packs_match(r, "jolly@0.1.0#ab,hats@1.0.1#ee"), "another version doesn\'t")
check(not room_packs_match(r, "jolly@0.1.0#ab,hats@1.0.0#cd,more@1.0.0#ff"), "one more doesn\'t")
check(find_string(room_json(r), "jolly@0.1.0#ab") >= 0, "the lobby names the mods")
r.mods = jarr([])
check(room_packs_match(r, ""), "no mods match no mods")
print "test_mod_bundle: {passes} passed, {fails} failed"
if fails > 0: set_exit_code(1)
