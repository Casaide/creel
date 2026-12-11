// ------------------------------------------------------------------ DataLib (src/data_lib.gd)
// The data contract, read once: parts, creatures, cultures, heroes, palettes, resources, shot looks, and what a game reads of
// its own (pack_reader_add). It comes from packs: the game's first, then the mods gen/mods.lobster checks (mods_use).

var lib_root = "data"
var su_rules = jobj()  // the match's rules: the game's, its packs' merged over (an addon fills it as a match starts)
var lib_pack = jobj()  // the game's manifest (data/pack.json)
var lib_parts = jobj()  // parts by id (parts.json): what a recipe is made of, each with its tags
var lib_creatures = jobj()
var lib_families = jobj()
var lib_heroes = jobj()
var lib_palettes = jobj()
var lib_resources:[string] = []
var lib_mods:[string] = []
var mod_shots = jobj()  // shot looks chosen by tag (kind -> look)

def any_in(xs:[string], ys:[string]) -> bool: return exists(xs) x: has_s(ys, x)

// Whether a bonus reaches a unit with these tags (Identity.reaches).
def reaches(fx:JV, tags:[string]) -> bool:
    if not has(fx, "tag"): return false
    let t = as_str(at(fx, "tag"))
    if not (t == "all" or has_s(tags, t)): return false
    for(gstrs(fx, "and")) x:
        if not has_s(tags, x): return false
    for(gstrs(fx, "not")) x:
        if has_s(tags, x): return false
    return true

def push_new(xs:[string], s:string):
    if not has_s(xs, s): xs.push(s)

def has_s(xs:[string], s:string) -> bool:
    for(xs) x:
        if x == s: return true
    return false

def sorted_strs(xs:[string]) -> [string]:
    let out = copy(xs)
    insertion_sort(out) a, b: a < b
    return out

// Saves: the format this build writes, and what stops one loading. A save names the packs it was made with, and a
// match only makes sense with those. A save from before formats reads as format 0 with no packs: the base game.
let SAVE_FORMAT = 4

def sig_id(sig:string) -> string:
    let n = find_string(sig, "@")
    return if n < 0: sig else: substring(sig, 0, n)

// Why a save can't load here, or "".
def save_refusal(format:int, packs:[string]) -> string:
    if format > SAVE_FORMAT: return "This save is from a newer build of the game."
    for(packs) sig:
        if not has_s(lib_mods, sig): return "This save needs the mod {sig_id(sig)} ({sig})."
    for(lib_mods) sig:
        if not has_s(packs, sig): return "This save was made without the mod {sig_id(sig)}."
    return ""

// A pack: the game (data/pack.json, always first) or a mod. Everything in lib_* comes from packs, through pack_apply.
class Pack:
    id:string
    dir:string   // its folder
    root:string  // its data folder
    manifest:JV
    data:JV  // relative path (parts.json, rules/<id>.json, maps/<id>.json) -> parsed, as far as read
    sig = ""
    lua_read = false           // its Lua (data/hooks/*.lua) read: gen/mods' pack_lua
    lua_files = []::string     // by name
    lua_sources = []::string   // their text, line ends as \n: the files checked are the files run
    test_files = []::string    // its tests (data/tests/*.lua, testkit/pack_tests): never run in play, not in its signature
    test_sources = []::string

var lib_packs = []::Pack  // in load order, the game first

// A game's own data contract (#336): what it reads from each pack (pack_reader_add: run as each pack is applied, after
// the files above), and what it clears when the game's data loads again (lib_reset_add). Filled at import.
def pack_reader_fn(p:Pack) -> void
def lib_reset_fn() -> void

class PackReader:
    name:string
    apply:pack_reader_fn

class LibReset:
    name:string
    reset:lib_reset_fn

var pack_readers = []::PackReader  // not state: filled at import
var lib_resets = []::LibReset      // not state: the same

def pack_reader_add(name:string, apply:pack_reader_fn):
    if (find(pack_readers): _.name == name) < 0: pack_readers.push(PackReader { name, apply })

def lib_reset_add(name:string, reset:lib_reset_fn):
    if (find(lib_resets): _.name == name) < 0: lib_resets.push(LibReset { name, reset })

// An addon's or game's own moddable files, and its check of a mod's data against the data before it ("" or what's
// wrong), run by gen/mods after core's (pack_data_add, #346): the strategy addon's buildings, tech and AI, a game's words.
def pack_data_check_fn(d:JV) -> string
class PackData:
    owner:string
    files:[string]
    check:pack_data_check_fn
var pack_data_added = []::PackData  // not state: filled at import (pack_data_add)
def pack_data_add(owner:string, files:[string], check:pack_data_check_fn):
    if (find(pack_data_added): _.owner == owner) < 0: pack_data_added.push(PackData { owner, files, check })

def lx_no_cr(text:string) -> string:
    if find_string(text, "\r") < 0: return text
    var out = ""
    var k = 0
    for(text) c, j:
        if c == '\r':
            out += substring(text, k, j - k)
            k = j + 1
    return out + substring(text, k, text.length - k)

// A pack's Lua, data/hooks/*.lua by name, read once and kept on it (with \r\n read as \n): what's checked is what runs.
// Its tests, data/tests/*.lua, the same way.
def pack_lua(p:Pack):
    if p.lua_read: return
    p.lua_read = true
    pack_lua_dir(p.root + "/hooks", p.lua_files, p.lua_sources)
    pack_lua_dir(p.root + "/tests", p.test_files, p.test_sources)

def pack_lua_dir(dir:string, files_out:[string], sources_out:[string]):
    let names, sizes = scan_folder(dir, true)
    if not names or not sizes: return
    let files = []::string
    for(names) n, k:
        if sizes[k] >= 0 and ends_with(n, ".lua"): files.push(n)
    for(sorted_strs(files)) f:
        let text = read_file(dir + "/" + f)
        files_out.push(f)
        sources_out.push(if text: lx_no_cr(text) else: "")

def pack_open(id:string, dir:string, manifest:JV) -> Pack:
    let d = gstr(manifest, "data", "data")
    return Pack { id, dir, if d == ".": dir else: dir + "/" + d, manifest, jobj() }

def pack_mods() -> [Pack]: return lib_packs.slice(1, -1)

// One of a pack's data files, or nil if it hasn't that file. (A mod's were all read and checked before this.)
def pack_file(p:Pack, file:string) -> JV?:
    let known = get(p.data, file)
    if known: return known
    let text = read_file(p.root + "/" + file)
    if not text: return nil
    let parsed = parse_json(text)
    set(p.data, file, parsed)
    return parsed

def extended(all:JV, e:JV) -> JV:
    if not has(e, "extends"): return e
    return jobj_without(mod_merge(at(all, gstr(e, "extends", "")), e), "extends")

// A pack's data over what's there: the one way anything gets in, for the game and for mods.
def pack_apply(p:Pack):
    let parts = pack_file(p, "parts.json")
    if parts:
        for(parts.a) part: set(lib_parts, gstr(part, "id", ""), deep_copy(part))
    let cs = pack_file(p, "creatures.json")
    if cs:
        for(cs.keys) id:
            if not starts_with(id, "_"): set(lib_creatures, id, extended(lib_creatures, at(cs, id)))
    let fs = pack_file(p, "families.json")
    if fs:
        for(fs.keys) id:
            if not starts_with(id, "_"): set(lib_families, id, extended(lib_families, at(fs, id)))
    let pal = pack_file(p, "palettes.json")
    if pal: lib_palettes = mod_merge(lib_palettes, pal)
    let hr = pack_file(p, "heroes.json")
    if hr: lib_heroes = mod_merge(lib_heroes, hr)
    let res = pack_file(p, "resources.json")
    if res:  // (added to what the packs before it have: #90)
        for(at(res, "resources").a) r: push_new(lib_resources, as_str(at(r, "id")))
    let looks = pack_file(p, "shots.json")
    if looks:
        for(looks.keys) k:
            if has(at(looks, k), "tag"): set(mod_shots, k, at(looks, k))  // (only a look with a tag is chosen by it)
    for(pack_readers) r:  // (then the game's own files: pack_reader_add)
        let f = r.apply
        f(p)
    if p.sig != "": lib_mods.push(p.sig)

// The game alone, as its pack says.
def lib_load(root:string):
    lib_root = root
    let manifest = load_json(root + "/pack.json")
    lib_pack = manifest
    lib_parts = jobj()
    lib_creatures = jobj()
    lib_families = jobj()
    lib_heroes = jobj()
    lib_palettes = jobj()
    lib_resources = []
    mod_shots = jobj()
    lib_mods = []
    for(lib_resets) r:  // (the game's own data too: lib_reset_add)
        let f = r.reset
        f()
    let game = pack_open(gstr(manifest, "id", ""), root, manifest)
    lib_packs = [ game ]
    pack_apply(game)

// Deep merge: b's keys over a's; objects merge; "+key": [...] appends to a's list at key.
def mod_merge(a:JV, b:JV) -> JV:
    let out = deep_copy(a)
    for(b.keys) key, n:
        let v = b.a[n]
        if starts_with(key, "+"):
            let k = substring(key, 1, key.length - 1)
            let list = copy(glist(out, k))
            for(v.a) x:
                var seen = false
                for(list) y:
                    if stringify(y) == stringify(x): seen = true
                if not seen: list.push(x)
            set(out, k, jarr(list))
        elif starts_with(key, "-"):
            let k = substring(key, 1, key.length - 1)
            let gone = map(v.a) x: stringify(x)
            set(out, k, jarr(filter(glist(out, k)) x: not has_s(gone, stringify(x)) and not has_s(gone, stringify(jstr(item_key(x))))))
        elif has(out, key) and at(out, key).kind == J_OBJ and v.kind == J_OBJ: set(out, key, mod_merge(at(out, key), v))
        else: set(out, key, deep_copy(v))
    return out

def jobj_without(o:JV, key:string) -> JV:
    let out = jobj()
    for(o.keys) k, n:
        if k != key: set(out, k, o.a[n])
    return out

// A data file with every mod's change to it, in load order: same id replaces (objects merge), "remove": true takes an entry
// out, "extends": id copies a sibling, "+key" appends to a list, "-key" takes items out, and a list whose items have
// an id (or an age) merges item by item.
def lib_data(file:string) -> JV:
    var out = load_json(lib_root + "/" + file)
    for(pack_mods()) p:
        let m = get(p.data, file)
        if m: out = data_merge(out, m)
    return out

def item_key(x:JV) -> string:
    if x.kind != J_OBJ: return ""
    if has(x, "id"): return gstr(x, "id", "")
    if has(x, "slot"): return gstr(x, "slot", "")
    return if has(x, "age"): "age " + string(as_int(at(x, "age"))) else: ""

def data_merge(a:JV, b:JV) -> JV:
    var out = deep_copy(a)
    for(b.keys) key, n:
        let v = b.a[n]
        let old = get(out, key)
        if starts_with(key, "+") or starts_with(key, "-"): out = mod_merge(out, jobj_with(key, v))
        elif v.kind == J_OBJ and gbool(v, "remove", false): out = jobj_without(out, key)
        elif v.kind == J_OBJ and has(v, "extends"): set(out, key, data_merge(at(out, gstr(v, "extends", "")), v))  // (it keeps "extends": what it was made from, #76)
        elif old and old.kind == J_OBJ and v.kind == J_OBJ: set(out, key, data_merge(old, v))
        elif old and old.kind == J_ARR and v.kind == J_ARR and v.a.length and item_key(v.a[0]) != "": set(out, key, jarr(list_merge(old.a, v.a)))
        else: set(out, key, deep_copy(v))
    return out

// A list with ids: the same id merges where it stands or goes, a new one goes at the end.
def list_merge(a:[JV], b:[JV]) -> [JV]:
    var out = map(a) x: x
    for(b) m:
        let k = item_key(m)
        let at_ = find(out) x: item_key(x) == k
        if gbool(m, "remove", false): out = filter(out) x: item_key(x) != k
        elif at_ >= 0: out[at_] = data_merge(out[at_], m)
        else: out.push(deep_copy(m))
    return out

def jobj_with(key:string, v:JV) -> JV:
    let o = jobj()
    set(o, key, v)
    return o

// A host rule with every mod's change to it, in load order (Mods.rules): a mod's rules/<id>.json
// deep-merges into a game rule ("+key" appends), or adds a rule of its own ("extends" another, or whole).
def load_rules(id:string) -> JV:
    let text = read_file(lib_root + "/rules/" + id + ".json")
    var out = if text: parse_json(text) else: jobj()
    for(pack_mods()) p:
        let r = get(p.data, "rules/{id}.json")
        if r:
            if not out.keys.length and has(r, "extends"):
                out = load_rules(gstr(r, "extends", ""))
                set(out, "id", jstr(id))
            out = mod_merge(out, jobj_without(r, "extends"))
    if not out.keys.length: print "No rule \'{id}\' in {lib_root}/rules or the mods in use ({lib_mods})"
    assert out.keys.length
    return out

// Where a data file comes from: the last mod in load order that has it, else the game's (Mods.data_path).
def data_path(rel:string) -> string:
    var k = lib_packs.length - 1
    while k >= 1:
        if has(lib_packs[k].data, rel): return lib_packs[k].root + "/" + rel
        k--
    return lib_root + "/" + rel

def part(id:string) -> JV:
    let p = get(lib_parts, id)
    if not p:
        print "Unknown part: " + id
        assert false
    return p or jobj()

def creature(id:string) -> JV: return at(lib_creatures, id)
def family(id:string) -> JV: return at(lib_families, id)

def architecture(race:JV) -> string:
    let c = creature(as_str(at(race, "creature")))
    let f = family(as_str(at(race, "family")))
    return gstr(c, "architecture", gstr(f, "architecture", "thatch"))

// How loud a unit's loop is with this many units making it, 0 to 1: the first is clearly heard, more add less and less,
// and past a dozen they add nothing (#182).
def loop_share(count:int) -> float:
    if count <= 0: return 0.0
    return sqrt(float(min(count, 12))) / sqrt(12.0)
