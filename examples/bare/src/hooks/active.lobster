// What a game on core alone must define: the hook points core's sim calls. These pass each one on to the packs' Lua
// (lua/hooks.lobster), which is a valid game. A real game puts its own rules here too (integers and the sim's rng only).

// The packs are merged (gen/mods.lobster): the game's turn to work out what it derives from the data.
def packs_loaded(root:string): return

// A pack's data, once Creel's own checks of it pass: "" or why the pack is refused.
def pack_check(p:Pack) -> string: return ""

// The state the rules keep, declared at the match start.
def hook_declare(): lua_declare()

// Once a tick: the game's own rules.
def hook_tick(): lua_tick()

// Each tick, for each unit whose type asks ("tick": true in its row of the table).
def hook_unit_tick(i:int): lua_unit_tick(i)

// An order with a code from HOOK_ORDER_BASE up. ids: the unit ids it was given to; x, y: its two arguments.
def hook_on_order(code:int, p:int, ids:[int], x:int, y:int): lua_on_order(code, p, ids, x, y)
