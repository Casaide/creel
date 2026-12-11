// ------------------------------------------------------------------ the strategy addon's data in a mod (#346)
// The files a mod may change that only the kit reads (its buildings, tech, AI and terrain), and its check of a mod's
// data against what's there before it: a match needs a hub and housing, a building trains a slot some roster has, and
// the ages run 1, 2, 3, each at a building. gen/mods runs it after core's own checks (pack_data_add, gen/datalib). It
// registers itself when imported: strategy imports it, and so may a program that loads mods but runs no match.

def kit_check_mod(d:JV) -> string:
    let bfile = gobj(d, "buildings.json")
    let before = at(lib_data("buildings.json"), "buildings")
    let mine = gobj(bfile, "buildings")
    for(mine.keys) id:
        let b = at(mine, id)
        if b.kind != J_OBJ: return "buildings.json {id}: isn\'t an object"
        if not has(before, id) and not has(b, "extends"): return "buildings.json {id}: a new building needs \'extends\' (it takes that one\'s model)"
        if has(b, "extends") and not has(before, gstr(b, "extends", "")): return "buildings.json {id}: extends unknown building \'{gstr(b, "extends", "")}\'"
    let after = data_merge(before, mine)
    let roles = []::string
    for(after.keys) id:
        if gstr(at(after, id), "status", "") != "planned":
            for(gstrs(at(after, id), "roles")) r: push_new(roles, r)
    for([ "hub", "housing" ]) r:
        if not has_s(roles, r): return "buildings.json: leaves no \'{r}\' building, and a match needs one"
    let slots = []::string
    for(d.keys) f:
        if starts_with(f, "rules/"):
            for([ "roster", "+roster" ]) key:
                for(glist(at(d, f), key)) e: push_new(slots, gstr(e, "slot", ""))
    for(glist(load_rules("default"), "roster")) e: push_new(slots, gstr(e, "slot", ""))
    for(after.keys) id:
        for(append(gstrs(at(after, id), "trains"), gstrs(at(after, id), "+trains"))) s:
            if has(mine, id) and not has_s(slots, s) and not has_s(gstrs(gobj(before, id), "trains"), s):
                return "buildings.json {id}: trains \'{s}\', which no roster has"
    let there = filter(after.keys) id: not starts_with(id, "_")
    let tech = data_merge(lib_data("tech.json"), gobj(d, "tech.json"))
    if has(d, "tech.json") or has(d, "buildings.json"):
        for(glist(tech, "ages")) a, k:
            if as_int(at(a, "age")) != k + 1: return "tech.json: the ages must run 1, 2, 3 with none missing"
            if not has_s(there, gstr(a, "building", "")): return "tech.json age {k + 1}: at \'{gstr(a, "building", "")}\', which isn\'t a building"
        for(glist(gobj(d, "tech.json"), "research")) r:
            if not gbool(r, "remove", false) and has(r, "building") and gstr(r, "building", "") != "all" and not has_s(there, gstr(r, "building", "")):
                return "tech.json {gstr(r, "id", "")}: at \'{gstr(r, "building", "")}\', which isn\'t a building"
    return ""

pack_data_add("strategy", [ "buildings.json", "tech.json", "ai.json", "terrain.json" ]) d: kit_check_mod(d)
