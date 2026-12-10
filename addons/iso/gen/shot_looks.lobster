// ------------------------------------------------------------------ shot looks (data/shots.json, #348)
// How a shot looks in flight, at the gun and where it lands (game/fx draws them), read from each pack's shots.json:
// mod_shots keeps the looks with a tag, which a game chooses by a unit's tags. A mod's looks are checked here before
// they're used (pack_data_add, after core's checks). It was core's gen/datalib and gen/mods.

var mod_shots = jobj()  // shot looks chosen by tag (kind -> look)

lib_reset_add("shot looks"):
    mod_shots = jobj()

pack_reader_add("shot looks") p:
    let shot_file = pack_file(p, "shots.json")
    if shot_file:
        for(shot_file.keys) k:
            if has(at(shot_file, k), "tag"): set(mod_shots, k, at(shot_file, k))  // (only a look with a tag is chosen by it)

// What's wrong with a shot's muzzle or impact knobs, or "".
def mod_check_shot_look(k:string, name:string, o:JV, known:[string]) -> string:
    if o.kind != J_OBJ: return "shots.json {k}: \'{name}\' needs knobs"
    for(o.keys) key, n:
        if not has_s(known, key): return "shots.json {k}: {name} has no knob \'{key}\' (knobs: {concat_string(known, ", ")})"
        if key != "col" and (o.a[n].kind != J_INT and o.a[n].kind != J_FLOAT or as_float(o.a[n]) < 0.0): return "shots.json {k}: {name} \'{key}\' must be a number, 0 or more"
    return ""

// What's wrong with a shot look's knobs (see data/shots.json), or "".
def mod_check_shot(k:string, m:JV) -> string:
    let known = [ "_doc", "extends", "tag", "speed", "sound", "sticks", "arc", "form", "len", "w", "shaft", "head", "fletch", "hold", "pulses", "scatter", "wobble", "jag", "col", "glow", "fade", "hit", "trail", "muzzle", "impact", "bodies", "spin" ]
    for(m.keys) key:
        if not has_s(known, key): return "shots.json {k}: no knob \'{key}\' (knobs: {concat_string(known, ", ")})"
    for([ "arc", "len", "w", "hold", "wobble", "jag", "fade", "trail", "spin" ]) key:
        if has(m, key) and (at(m, key).kind != J_INT and at(m, key).kind != J_FLOAT or as_float(at(m, key)) < 0.0): return "shots.json {k}: \'{key}\' must be a number, 0 or more"
    if has(m, "fade") and as_float(at(m, "fade")) > 1.0: return "shots.json {k}: \'fade\' is a share of its life, 0 to 1"
    if has(m, "muzzle"):
        let e = mod_check_shot_look(k, "muzzle", at(m, "muzzle"), [ "flash", "col", "smoke", "ring", "dust", "recoil" ])
        if e != "": return e
    if has(m, "impact"):
        let e = mod_check_shot_look(k, "impact", at(m, "impact"), [ "blast", "col", "smoke", "scorch", "debris", "dust", "shake" ])
        if e != "": return e
    if has(m, "bodies"):
        let b = at(m, "bodies")
        if b.kind != J_ARR or not b.a.length or (exists(b.a) v: v.kind != J_STR or v.s == ""): return "shots.json {k}: \'bodies\' must be a list of voxel bodies"
    let form = gstr(m, "form", "bolt")
    if form != "bolt" and form != "beam": return "shots.json {k}: form \'{form}\' isn\'t bolt or beam"
    if form != "beam":
        for([ "hold", "wobble", "jag" ]) key:
            if has(m, key): return "shots.json {k}: \'{key}\' is for a beam, and this is a bolt"
    for([ [ "pulses", "gap" ], [ "scatter", "spread" ] ]) knob:
        if has(m, knob[0]):
            let o = at(m, knob[0])
            if o.kind != J_OBJ or gint(o, "count", 0) < 1: return "shots.json {k}: \'{knob[0]}\' needs a \'count\' of 1 or more"
            if not has(o, knob[1]) or as_float(at(o, knob[1])) < 0.0: return "shots.json {k}: \'{knob[0]}\' needs a \'{knob[1]}\' of 0 or more"
    for([ "col", "glow" ]) key:
        if has(m, key) and (at(m, key).kind != J_STR or at(m, key).s.length != 7 or at(m, key).s[0] != '#'): return "shots.json {k}: \'{key}\' must be \"#rrggbb\""
    return ""

// A mod's shot looks: each one's knobs, and its hit's sparks, colour and sound (one in audio.json).
def shot_check_mod(d:JV) -> string:
    let mshots = gobj(d, "shots.json")
    for(mshots.keys) k:
        if not starts_with(k, "_"):
            for(if has(at(mshots, k), "extends"): [ "tag" ] else: [ "tag", "speed", "col" ]) key:
                if not has(at(mshots, k), key): return "shots.json {k}: needs \'{key}\'"
            let bad = mod_check_shot(k, at(mshots, k))
            if bad != "": return bad
            let hit = get(at(mshots, k), "hit")
            if hit:
                if gint(hit, "sparks", 0) < 1: return "shots.json {k}: its hit needs \'sparks\'"
                if gstr(hit, "col", "").length != 7: return "shots.json {k}: its hit needs \'col\' as \"#rrggbb\""
                let sound = gstr(hit, "sound", "")
                if sound != "" and not has(gobj(data_merge(lib_data("audio.json"), gobj(d, "audio.json")), "sounds"), sound): return "shots.json {k}: its hit\'s sound \'{sound}\' isn\'t in audio.json"
    return ""

pack_data_add("shot looks", [ "shots.json" ]) d: shot_check_mod(d)
