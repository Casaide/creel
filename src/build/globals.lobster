// ------------------------------------------------------------------ the sim's globals, for reset and save code (#264)
// A game writes its reset_world / stash_world / unstash_world and its save record from the sim's globals: every
// `var name[:type] = init` at the start of a line, and every `let name = dictionary<...>(n)`, in core/, lib/ and the
// files the game adds. This module finds them and writes the parts every game needs; a game's own generator (a few
// lines: see examples/plain/src/gen_reset.lobster) adds what's its own (its bots, its save format's upgrades).
// A global the scan can't type needs its type written where it's declared. A var whose line says `// not state` is left
// out (the schedule's systems: set up at load, not part of a match).
import std

def gl_is_word(c:int) -> bool:
    return (c >= '0' and c <= '9') or (c >= 'a' and c <= 'z') or (c >= 'A' and c <= 'Z') or c == '_'

def gl_word_end(s:string, start:int) -> int:
    var i = start
    while i < s.length and gl_is_word(s[i]): i++
    return i

def gl_is_int(s:string) -> bool:
    let t = if s.length > 0 and s[0] == '-': substring(s, 1, -1) else: s
    for(t) c:
        if c < '0' or c > '9': return false
    return t.length > 0

def gl_strip_end(s:string) -> string:
    var n = s.length
    while n > 0 and (s[n - 1] == ' ' or s[n - 1] == '\t'): n--
    return substring(s, 0, n)

def gl_starts(s:string, p:string) -> bool: return find_string(s, p) == 0

def gl_ends(s:string, p:string) -> bool:
    return s.length >= p.length and substring(s, s.length - p.length, -1) == p

// `dictionary<k, v>` of a `dictionary<k, v>(64)`, or "" if it's not one.
def gl_dictionary_of(init:string) -> string:
    guard gl_starts(init, "dictionary<") and gl_ends(init, ")"):
        return ""
    let open = find_string_reverse(init, "(")
    guard open > 0 and init[open - 1] == '>' and gl_is_int(substring(init, open + 1, init.length - open - 2)):
        return ""
    return substring(init, 0, open)

def gl_is_int_list(s:string) -> bool:
    guard gl_starts(s, "[") and gl_ends(s, "]"):
        return false
    let inner = substring(s, 1, s.length - 2)
    for(tokenize(inner, ",", " ")) t:
        if not gl_is_int(t): return false
    return inner.length > 0

class SimGlobal:
    name:string
    ty:string    // as written (":[int]"), "" if it has none
    init:string
    full:string  // its type, written or worked out from init ("" for a let dictionary: see dict)
    dict:bool    // a `let name = dictionary<...>(n)`: cleared on reset, refilled on load
    file:string

// Its type from its initial value; "" if it can't be told.
def gl_type_of(ty:string, init:string) -> string:
    if ty.length > 0: return ty
    if gl_is_int(init): return "int"
    if init == "true" or init == "false": return "bool"
    if init == "\"\"": return "string"
    if init == "jobj()": return "JV"
    if init == "new_rng(1)": return "Rng"
    if gl_starts(init, "[]::"): return "[{substring(init, 4, -1)}]"
    if gl_is_int_list(init): return "[int]"
    return gl_dictionary_of(init)

// `var name[:type] = init [// comment]` at the start of a line, or nil.
def gl_parse_var(line:string, file:string) -> SimGlobal?:
    guard gl_starts(line, "var ") and find_string(line, "// not state") < 0:
        return nil
    let e = gl_word_end(line, 4)
    let eq = find_string(line, " = ", e)
    guard e > 4 and eq >= 0 and (eq == e or line[e] == ':'):
        return nil
    let comment = find_string(line, "//", eq + 3)
    let init = gl_strip_end(if comment >= 0: substring(line, eq + 3, comment - eq - 3) else: substring(line, eq + 3, -1))
    let ty = if eq > e: substring(line, e, eq - e) else: ""
    let full = gl_type_of(gl_strip_end(substring(ty, min(1, ty.length), -1)), init)
    return SimGlobal { substring(line, 4, e - 4), ty, init, full, false, file }

// `let name = dictionary<...>(n)` at the start of a line, or nil.
def gl_parse_let(line:string, file:string) -> SimGlobal?:
    guard gl_starts(line, "let "):
        return nil
    let e = gl_word_end(line, 4)
    guard find_string(line, " = dictionary<", e) == e:
        return nil
    let init = substring(line, e + 3, -1)
    let close = find_string(init, ">(")
    guard close > 0:
        return nil
    let shut = find_string(init, ")", close)
    guard shut > 0 and gl_is_int(substring(init, close + 2, shut - close - 2)):
        return nil
    return SimGlobal { substring(line, 4, e - 4), "", gl_strip_end(init), substring(init, 0, close + 1), true, file }

// The .lobster files of a folder (as `prefix/name`), sorted.
def gl_folder(dir:string, prefix:string) -> [string]:
    let names, _sizes = scan_folder(dir, true)
    if not names: return []
    let out = map(filter(names) n: gl_ends(n, ".lobster")) n: "{prefix}/{n}"
    insertion_sort(out) a, b: a < b
    return out

// The files the engine's sim globals are in: core/ then lib/, sorted ("core/..." and "lib/..." as Lobster finds them
// from a game's `import from "<creel>/src"`).
// The sim modules of addons that moved out of src/, as Lobster finds them once the game imports from the addon's
// folder (left out when it doesn't).
let ADDON_SIM_MODULES = [ "lib/fog.lobster", "lib/kit_state.lobster", "lib/orders.lobster", "lib/movement.lobster", "lib/steering.lobster", "lib/combat.lobster", "lib/economy.lobster", "lib/carry.lobster", "lib/recipes.lobster",
                          "lib/tech.lobster", "lib/garrison.lobster", "lib/match.lobster", "lib/bot.lobster", "lib/eco_bot.lobster",
                          "lib/expand.lobster", "lib/scout.lobster", "lib/land.lobster", "lib/ai_cfg.lobster",
                          "lib/heal.lobster", "lib/heroes.lobster", "lib/abilities.lobster", "lib/siege.lobster", "lib/walls.lobster", "lib/walls_ai.lobster", "lib/bridges.lobster", "lib/trails.lobster", "lib/trade.lobster", "lib/animals.lobster" ]

def creel_sim_files() -> [string]:
    let lib = gl_folder("lib", "lib")
    for(ADDON_SIM_MODULES) m:
        if (find(lib): _ == m) < 0 and read_file(m, 1): lib.push(m)
    insertion_sort(lib) a, b: a < b  // (lib/ in one order, wherever its files are, so the saves keep theirs)
    return append(gl_folder("core", "core"), lib)

// Every global in `files`, in order. A var whose type can't be told stops the build: give it a type where it's
// declared (the error names it).
def sim_globals(files:[string]) -> [SimGlobal]:
    let out = []::SimGlobal
    for(files) f:
        let text = read_file(f, 1)
        assert text  // (a file named that isn't there)
        for(tokenize(text, "\n", "\r")) line:
            var g = gl_parse_var(line, f)
            if not g: g = gl_parse_let(line, f)
            if g:
                if g.full == "": print "{f}: no type for global {g.name}: give it one where it\'s declared"
                assert g.full != ""
                out.push(g)
    return out

// reset_world(), stash_world() and unstash_world(), as Lobster source.
def reset_source(globals:[SimGlobal], header:string) -> string:
    var decl = ""
    var reset = "def reset_world():\n"
    var stash = "def stash_world():\n"
    var unstash = "def unstash_world():\n"
    var file = ""
    for(globals) g:
        if g.file != file:
            reset += "    // {g.file}\n"
            file = g.file
        if g.dict:
            reset += "    {g.name}.clear()\n"
        else:
            reset += "    {g.name} = {g.init}\n"
            decl += "var stashed_{g.name}{g.ty} = {g.init}\n"
            stash += "    stashed_{g.name} = {g.name}\n"
            unstash += "    {g.name} = stashed_{g.name}\n"
    return "{header}\n\n{decl}\n{reset}\n{stash}\n{unstash}"

// A save record's fields, one line each ("    name:type\n"): the vars first, then the dictionaries.
def save_fields_source(globals:[SimGlobal]) -> string:
    var s = ""
    for(globals) g:
        if not g.dict: s += "    {g.name}:{g.full}\n"
    for(globals) g:
        if g.dict: s += "    {g.name}:{g.full}\n"
    return s

// The record's constructor arguments, in the same order ("        name,\n").
def save_args_source(globals:[SimGlobal]) -> string:
    var s = ""
    for(globals) g:
        if not g.dict: s += "        {g.name},\n"
    for(globals) g:
        if g.dict: s += "        {g.name},\n"
    return s

// Every global set from the loaded record `rec` ("    name = rec.name"; a dictionary cleared and refilled).
def load_source(globals:[SimGlobal], rec:string) -> string:
    var s = ""
    for(globals) g:
        if not g.dict: s += "    {g.name} = {rec}.{g.name}\n"
    for(globals) g:
        if g.dict: s += "    {g.name}.clear()\n"
    for(globals) g:
        if g.dict: s += "    {rec}.{g.name}.forkv() k, v: {g.name}.set(k, v)\n"
    return s

// ---- live scenes (#357)

// The globals that are the match's, not any one scene's (lib/world's live scenes): every scene shares them. The rest are
// a scene's own.
let MATCH_GLOBALS = [ "bodies_made", "scene_index", "scene_now", "ctrl_by", "ctrl_owner", "in_axes", "in_buttons", "sim_seed",
    "num_players", "teams", "lane_base", "lost", "winner", "defeated", "next_id", "tick", "events", "events_on", "tokens",
    "tp", "scenario_mode", "cmds", "next_cmd", "pending", "next_seq" ]

// The module that holds a match's scenes, as Lobster source: a record of every global in `globals` but the match's own
// (MATCH_GLOBALS, and the game's in `shared`), the scenes held, and the functions lib/world's scenes_set takes. `header`:
// its first lines (the comment and the imports). A name in `shared` that's no global stops the build.
//
// Holding a scene keeps its arrays themselves, not copies, so going from one to another costs an assignment a global.
def scenes_source(globals:[SimGlobal], shared:[string], header:string) -> string:
    let match_own = append(MATCH_GLOBALS, shared)
    for(match_own) n:
        let at = find(globals): _.name == n
        if at < 0: print "live scenes: no global named {n}"
        assert at >= 0
    let own = filter(globals) g: (find(match_own): _ == g.name) < 0
    let vars = filter(own) g: not g.dict
    let dicts = filter(own) g: g.dict
    var s = "{header}\n// A scene that\'s live but not in the globals.\nclass SceneState:\n    scene_key:int\n"
    s += save_fields_source(own)
    s += "\nvar scenes_held = []::SceneState  // (saved and hashed with the match: the save record has them beside the globals)\n"
    s += "\n// A new match: none held (call it before world_new).\ndef scenes_clear():\n    scenes_held = []\n    scene_now = 0\n"
    s += "\ndef scenes_held_keys() -> [int]: return map(scenes_held) r: r.scene_key\n"
    s += "\ndef scene_hold(key:int):\n"
    for(dicts) g: s += "    let held_{g.name} = {g.init}\n    {g.name}.forkv() k, v: held_{g.name}.set(k, v)\n"
    s += "    scenes_held.push(SceneState \{\n        key,\n"
    for(vars) g: s += "        {g.name},\n"
    for(dicts) g: s += "        held_{g.name},\n"
    s += "    \})\n"
    s += "\ndef scene_bring(key:int):\n    let at = find(scenes_held) r: r.scene_key == key\n    let rec = scenes_held[at]\n    scenes_held.remove(at)\n"
    s += load_source(own, "rec")
    s += "\ndef scene_part(_key:int):\n"
    for(vars) g: if gl_starts(g.full, "["): s += "    {g.name} = copy({g.name})\n"
    return s
