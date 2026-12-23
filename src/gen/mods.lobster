// ------------------------------------------------------------------ mods (src/mods.gd, docs/modding.md)
// A mod is a folder of more data (parts, creatures, cultures, palettes, words, rules, maps, shot looks)
// plus models for the bake and rules in Lua (hooks/*.lua, run by lua/), with a manifest (pack.json, as the game
// has in data/). Used only when asked for (mods_use, from the game's mods:a,b option). Merged over the base data in load order (the manifest's load_order, then
// id), each checked first: a mod that fails is refused with the reason and none of it is used. Each
// mod's signature ("id@version#hash" of its parsed data and its Lua) goes into the races made with it (the race
// key), as in GDScript. The models are the bake's (Godot's, until step 6c).

let mod_roots = [ "../mods", "../mods_private" ]  // (a later folder's copy of a mod wins)
let MOD_DATA_FILES = [ "parts.json", "creatures.json", "families.json", "palettes.json", "audio.json", "atmosphere.json", "resources.json", "heroes.json" ]
let MOD_DATA_DIRS = [ "rules", "maps", "voxel" ]

// Every data file a mod may have: core's, then the added ones.
def mod_data_files() -> [string]:
    let out = copy(MOD_DATA_FILES)
    for(pack_data_added) a:
        for(a.files) f: push_new(out, f)
    return out

var mods_refused = dictionary<string, string>(8)
let AUDIO_DIR = "../assets/audio"
let audio_found = dictionary<string, string>(63)

// A sound's file: the last mod in load order that has it (<mod>/audio/<rel>), else the game's.
def audio_file(rel:string) -> string:
    if not pack_mods().length: return AUDIO_DIR + "/" + rel
    let known = audio_found.get(rel, "")
    if known != "": return known
    var path = AUDIO_DIR + "/" + rel
    for(pack_mods()) rec:
        if read_file(rec.dir + "/audio/" + rel, true): path = rec.dir + "/audio/" + rel
    audio_found.set(rel, path)
    return path

// Every file under dir, relative, sorted (the bake's leftovers left out).
def mod_files(dir:string, rel:string) -> [string]:
    let out = []::string
    let here = if rel == "": dir else: dir + "/" + rel
    let names, sizes = scan_folder(here, true)
    if not names or not sizes: return out
    let files = []::string
    let dirs = []::string
    for(names) n, k:
        if sizes[k] < 0:
            if n != "." and n != "..": dirs.push(n)
        elif not ends_with(n, ".import") and not ends_with(n, ".uid") and n != ".DS_Store": files.push(n)
    for(sorted_strs(files)) f: out.push(if rel == "": f else: rel + "/" + f)
    for(sorted_strs(dirs)) d:
        for(mod_files(dir, if rel == "": d else: rel + "/" + d)) f: out.push(f)
    return out

// The options the mods in a mods: list start the game with (their manifests' `launch`: how a mod says what it is to play).
def mods_launch_args(ids:[string]) -> [string]:
    let out = []::string
    for(ids) id:
        for(mod_roots) root:
            let text = read_file(root + "/" + id + "/pack.json")
            if text:
                for(gstrs(parse_json(text), "launch")) a: out.push(a)
    return out

def mods_discover(roots:[string]) -> dictionary<string, Pack>:
    let out = dictionary<string, Pack>(8)
    for(roots) root:
        let names, sizes = scan_folder(root, true)
        if names and sizes:
            let dirs = []::string
            for(names) n, k:
                if sizes[k] < 0 and n != "." and n != "..": dirs.push(n)
            for(sorted_strs(dirs)) d:
                let dir = root + "/" + d
                let text = read_file(dir + "/pack.json")
                if text:
                    let m = parse_json(text)
                    let id = if m.kind == J_OBJ: gstr(m, "id", d) else: d
                    out.set(id, pack_open(id, dir, m))
    return out

// Whether a pack made for version `want` runs on `have`: the same major, and a minor no newer.
def version_ok(want:string, have:string) -> bool:
    let w = tokenize(want, ".", "")
    let h = tokenize(have, ".", "")
    return w[0] == h[0] and string_to_int(w[1]) <= string_to_int(h[1])

// A depends entry, "id" or "id@version": its id and version ("": any).
def dep_parts(dep:string) -> string, string:
    let n = find_string(dep, "@")
    return if n < 0: dep else: substring(dep, 0, n), if n < 0: "" else: substring(dep, n + 1, dep.length - n - 1)

def mod_check_manifest(id:string, m:JV) -> string:
    if m.kind != J_OBJ: return "pack.json isn\'t a JSON object"
    for([ "id", "name", "version" ]) key:
        if not has(m, key): return "pack.json has no \'{key}\'"
    if gstr(m, "id", "") != id: return "pack.json\'s id \'{gstr(m, "id", "")}\' isn\'t the folder\'s"
    let game = gstr(lib_pack, "id", "")
    let have = gstr(lib_pack, "version", "")
    for(gstrs(m, "depends")) dep:
        let dep_id, want = dep_parts(dep)
        if dep_id == game:
            if want == "": return "pack.json: depends names {game} with no version"
            if not version_ok(want, have): return "made for {game} {want}; this is {have}"
            return ""
    return "pack.json: depends doesn\'t name the game ({game}@<version>)"

// The mod's data files, parsed; "" or why it can't be read.
def mod_read(rec:Pack) -> string:
    let root = rec.root
    var models = ""  // (MagicaVoxel models, voxel/models/*.vox: their bytes, read by the voxel kit itself)
    for(mod_files(root, "")) f:
        let base = if has_char(f, '/'): substring(f, 0, find_string(f, "/")) else: ""
        let model = starts_with(f, "voxel/models/") and ends_with(f, ".vox")
        let code = base == "hooks" and ends_with(f, ".lua") and find_string(substring(f, 6, f.length - 6), "/") < 0
        let test = base == "tests" and ends_with(f, ".lua") and find_string(substring(f, 6, f.length - 6), "/") < 0
        let icon = base == "icons" and ends_with(f, ".png") and find_string(substring(f, 6, f.length - 6), "/") < 0
        if not (has_s(mod_data_files(), f) or (has_s(MOD_DATA_DIRS, base) and ends_with(f, ".json")) or model or code or test or icon):
            return "data/{f} can\'t be modded yet (moddable: {concat_string(mod_data_files(), ", ")}, rules/*.json, maps/*.json, voxel/**.json, voxel/models/*.vox, hooks/*.lua, tests/*.lua, icons/*.png)"
        if code or test or icon: continue  // (Lua: read below; an icon is only drawn (icon_file, #117), so not in the signature)
        let text = read_file(root + "/" + f)
        if not text: return "data/{f} can\'t be read"
        if model: models += f + sha256_text(text)
        else: set(rec.data, f, parse_json(text))
    // (a pack's rules, in Lua: they're in its signature, so a changed rule is a different pack; a file's line ends don't
    // count)
    pack_lua(rec)
    for(rec.lua_files) f, j:
        let why = lua_check_source("{rec.id}/hooks/{f}", rec.lua_sources[j])
        if why != "": return why
        models += "hooks/" + f + sha256_text(rec.lua_sources[j])
    for(rec.test_files) f, j:  // (checked, but a pack's tests don't change how it plays: not in its signature)
        let why = lua_check_source("{rec.id}/tests/{f}", rec.test_sources[j])
        if why != "": return why
    // (the hash is of the parsed data, not the files' bytes: line endings differ between checkouts)
    rec.sig = "{rec.id}@{gstr(rec.manifest, "version", "")}#{substring(sha256_text(stringify(jobj_without(jobj_without(rec.data, "audio.json"), "atmosphere.json")) + models), 0, 8)}"
    return ""

// What's wrong with a mod's data against the data before it (the base and earlier mods), or "".
// (A part's look is the voxel kit's: data/voxel/gear.json's rules, a mod's own first. No model files.)

// The mods a race was made with that aren't in use here ([]: it can be played; Mods.missing).
def mods_missing(race:JV) -> [string]: return filter(gstrs(race, "mods")) s: not has_s(lib_mods, s)

// A mod's sound, against what's there before it, then each added check (pack_data_add): "" or what's wrong.
def mod_check_match_data(d:JV) -> string:
    let snd = gobj(gobj(d, "audio.json"), "sounds")
    for(snd.keys) name:
        if not starts_with(name, "_") and gint(at(snd, name), "takes", 0) < 1: return "audio.json {name}: needs \'takes\'"
    for(pack_data_added) a:
        let f = a.check
        let why = f(d)
        if why != "": return why
    return ""

def mod_check_data(rec:Pack) -> string:
    let d = rec.data
    for(d.keys) f:
        if starts_with(f, "rules/"):
            let r = at(d, f)
            if not read_file(lib_root + "/" + f) and not has(r, "extends") and not has(r, "roster"):
                return "{f}: neither a game rule to change, nor \'extends\' one, nor a whole rule"
    let why = mod_check_match_data(d)
    return if why != "": why else: pack_check(rec)  // (then the game's own check of what its data contract has more: hooks/active)

// Use exactly these mods (after lib_load): checked against the data before them, in load order.
// Returns the ids in use; mods_refused says why the others weren't.
def mods_use(ids:[string], roots = mod_roots) -> [string]:
    audio_found.clear()
    lib_load(lib_root)  // (the game alone: what another mods_use put in goes)
    mods_refused = dictionary<string, string>(8)
    let found = mods_discover(roots)
    let picked = []::Pack
    for(ids) id:
        let rec = found.get(id)
        if not rec: mods_refused.set(id, "not found in {concat_string(roots, ", ")}")
        else:
            let why = mod_check_manifest(id, rec.manifest)
            if why != "": mods_refused.set(id, why)
            else: picked.push(rec)
    insertion_sort(picked) a, b: gint(a.manifest, "load_order", 100) < gint(b.manifest, "load_order", 100) or
        (gint(a.manifest, "load_order", 100) == gint(b.manifest, "load_order", 100) and a.id < b.id)
    for(picked) rec:
        var why = ""
        for(gstrs(rec.manifest, "depends")) dep:
            let dep_id, want = dep_parts(dep)
            if why == "" and dep_id != gstr(lib_pack, "id", ""):
                let there = find(pack_mods()) a: a.id == dep_id
                if there < 0: why = "needs the mod \'{dep_id}\' loaded before it"
                elif want != "" and not version_ok(want, gstr(pack_mods()[there].manifest, "version", "")): why = "needs {dep_id} {want}"
        if why == "": why = mod_read(rec)
        if why == "": why = mod_check_data(rec)
        if why != "": mods_refused.set(rec.id, why)
        else:
            lib_packs.push(rec)
            pack_apply(rec)
    packs_loaded(lib_root)  // (the game's turn: what it works out from the merged data)
    for(mods_refused.get_keys()) id: print "Mod \'{id}\' refused: {mods_refused.get(id, "")}"
    return map(pack_mods()) p: p.id

// ---- a mod sent from one machine to another (the network lobby, net/room): its files as one bundle, and the bundle
// written out on the other side. What comes in is someone else's: it's checked whole before anything is written.

let MOD_BUNDLE_HEAD = "creel-mod/1"
let MOD_BUNDLE_MAX = 32 * 1024 * 1024  // the most a bundle may be, in bytes
let MOD_BUNDLE_FILES = 2000
let MOD_BUNDLE_KINDS = [ "json", "lua", "png", "vox", "txt", "md" ]  // the files a mod sends (no programs, no other kinds)

// A plain name: letters, digits, _ and -, 1 to 64 of them.
def mod_plain_name(s:string) -> bool:
    if s.length < 1 or s.length > 64: return false
    for(s) c: if not ((c >= 'a' and c <= 'z') or (c >= 'A' and c <= 'Z') or (c >= '0' and c <= '9') or c == '_' or c == '-'): return false
    return true

// A path a bundle may name: relative, plain names joined by /, the last with one of the kinds' endings.
def mod_bundle_path_ok(path:string) -> bool:
    if path.length < 1 or path.length > 200: return false
    let parts = tokenize(path, "/", "")
    for(parts) p, i:
        let last = i == parts.length - 1
        let dot = if last: find_string_reverse(p, ".") else: -1
        if last and dot <= 0: return false
        let stem = if last: substring(p, 0, dot) else: p
        if not mod_plain_name(stem): return false
        if last and not has_s(MOD_BUNDLE_KINDS, lowercase(substring(p, dot + 1, p.length - dot - 1))): return false
    return true

// The files of a mod a bundle carries (its manifest and data; the kinds above only).
def mod_bundle_files(p:Pack) -> [string]: return filter(mod_files(p.dir, "")) f: mod_bundle_path_ok(f)

// A mod's files in one string: the head, the id, then each file as its path, its length and its bytes, a line each.
def mod_bundle(p:Pack) -> string:
    var out = MOD_BUNDLE_HEAD + "\n" + p.id + "\n"
    for(mod_bundle_files(p)) f:
        let bytes = read_file(p.dir + "/" + f, true) or ""
        out += "{f}\n{bytes.length}\n" + bytes
    return out

// A bundle's files, checked whole: its id and [path, bytes], or "" and why it's refused.
def mod_bundle_read(data:string) -> string, [[string]], string:
    let files = []::[string]
    if data.length > MOD_BUNDLE_MAX: return "", files, "the mod is bigger than {MOD_BUNDLE_MAX / (1024 * 1024)} MB"
    var at = 0
    def line() -> string:
        let nl = find_string(data, "\n", at)
        if nl < 0:
            at = data.length + 1
            return ""
        let s = substring(data, at, nl - at)
        at = nl + 1
        return s
    if line() != MOD_BUNDLE_HEAD: return "", files, "that isn\'t a mod"
    let id = line()
    if not mod_plain_name(id): return "", files, "the mod\'s name \'{id}\' isn\'t a plain name"
    while at < data.length:
        let path = line()
        let len_s = line()
        let n = string_to_int(len_s)
        if not mod_bundle_path_ok(path): return "", files, "the mod has a file it may not have: \'{path}\'"
        if len_s != string(n) or n < 0 or at + n > data.length: return "", files, "the mod\'s files are cut short"
        if (find(files) f: f[0] == path) >= 0: return "", files, "the mod names \'{path}\' twice"
        files.push([ path, substring(data, at, n) ])
        at += n
        if files.length > MOD_BUNDLE_FILES: return "", files, "the mod has more than {MOD_BUNDLE_FILES} files"
    let manifest = find(files) f: f[0] == "pack.json"
    if manifest < 0: return "", files, "the mod has no pack.json"
    let m = parse_json(files[manifest][1])
    if m.kind != J_OBJ or gstr(m, "id", "") != id: return "", files, "the mod\'s pack.json doesn\'t name it \'{id}\'"
    return id, files, ""

// A bundle written into <root>/<id>/ (a mod of that name there is replaced, file by file): its id, or "" and why.
def mod_unbundle(data:string, root:string) -> string, string:
    let id, files, why = mod_bundle_read(data)
    if why != "": return "", why
    let dirs = []::string
    for(files) f:
        let slash = find_string_reverse(f[0], "/")
        push_new(dirs, root + "/" + id + (if slash > 0: "/" + substring(f[0], 0, slash) else: ""))
    for(dirs) d:
        let code, _out = launch_subprocess([ "/bin/mkdir", "-p", d ])
        if code != 0: return "", "couldn\'t make the folder {d}"
    for(files) f:
        let path = root + "/" + id + "/" + f[0]
        if not write_file(path, f[1], 0, if starts_with(path, "/"): 1 else: 0): return "", "couldn\'t write {f[0]}"
    return id, ""
