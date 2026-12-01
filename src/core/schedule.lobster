// ------------------------------------------------------------------ the tick's schedule (#264)
// What a tick runs, in order: systems, each a name, the one that added it (core, an addon or a game) and a function.
// lib/world's step() runs the commands due this tick, then the schedule, then counts the tick. Whoever adds a system
// says where it goes: at the end, or just before or after one already there, by name, as Bevy's systems are ordered.
// The order is part of the sim: the same schedule on every machine, set up before the match's first tick.
import std

def system_fn() -> void

class System:
    name:string
    owner:string  // "core", an addon's name, or the game's
    run:system_fn

var systems = []::System  // not state: the game sets them up at load
var schedule_set = false  // not state: the default systems are in (lib/world's sim_schedule)

// Whether any system in the schedule is this owner's (an addon is installed when its systems are).
def schedule_has_owner(owner:string) -> bool: return (find(systems): _.owner == owner) >= 0

// The system's place in the schedule, or -1.
def system_at(name:string) -> int: return find(systems): _.name == name

def schedule_add(name:string, owner:string, run:system_fn):
    assert system_at(name) < 0  // (a name is added once)
    systems.push(System { name, owner, run })

// Just before (or after) the system named `anchor`, which must be there.
def schedule_before(anchor:string, name:string, owner:string, run:system_fn):
    let at = system_at(anchor)
    assert at >= 0 and system_at(name) < 0
    systems.insert(at, System { name, owner, run })

def schedule_after(anchor:string, name:string, owner:string, run:system_fn):
    let at = system_at(anchor)
    assert at >= 0 and system_at(name) < 0
    systems.insert(at + 1, System { name, owner, run })

// Takes a system out (a game that replaces an addon's), and says whether it was there.
def schedule_remove(name:string) -> bool:
    let at = system_at(name)
    if at < 0: return false
    systems.remove(at)
    return true

def schedule_clear():
    systems = []
    schedule_set = false

def schedule_run():
    for(systems) s:
        let f = s.run
        f()

// The schedule as text, one system a line: "<name> (<owner>)" (the MCP's creel_schema, docs).
def schedule_lines() -> [string]: return map(systems) s: "{s.name} ({s.owner})"

// ---- addons install themselves (#264)
// An addon's module calls addon_install at its top level, so importing it is taking it: the default schedule runs each
// installer, in import order, once core's and the kit's systems are in, and the installer puts its systems where it
// wants them (schedule_after "match", say). start_add adds a step to the match's start, after the world is set up.

class Install:
    name:string
    run:system_fn

var installs = []::Install  // not state: what the program imported
var start_steps = []::System  // not state: the same

def addon_install(name:string, run:system_fn):
    if (find(installs): _.name == name) < 0: installs.push(Install { name, run })

def installs_run():
    for(installs) a:
        let f = a.run
        f()

def addon_installed(name:string) -> bool: return (find(installs): _.name == name) >= 0

def start_add(name:string, owner:string, run:system_fn):
    if (find(start_steps): _.name == name) < 0: start_steps.push(System { name, owner, run })

def starts_run():
    for(start_steps) s:
        let f = s.run
        f()
