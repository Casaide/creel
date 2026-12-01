// Every module of the sim, the bots, the match start and Lua for mods: what a headless program imports.
import from "../../../src"
import from "../../../addons/rts-kit"
import from "../../../addons/visibility"
import from "../../../addons/fog-look"
import std
import vec
import dictionary
import gen.json
import gen.sha256
import gen.rng
import gen.datalib
import lib.consts
import lib.fixed
import lib.tokens
import lib.state
import lib.flow
import lib.spatial
import lib.orders
import lib.movement
import lib.steering
import lib.fog
import lib.map
import lib.economy
import lib.tech
import lib.combat
import lib.siege
import lib.eco_bot
import lib.garrison
import lib.heal
import lib.heroes
import lib.match
import lib.trade
import lib.recipes
import lib.carry
import lib.animals
import lib.bridges
import lib.walls
import lib.abilities
import lib.trails
import lib.commands
import lib.ai_cfg
import lib.scout
import lib.land
import lib.expand
import lib.bot
import lib.walls_ai
import lib.world
import lib.scenario
import gen.setup
import gen.modes
import gen.start
import lua.lua
import lua.api
import hooks.active
import rts_kit  // (the addons install themselves: after every module their systems reach)
import visibility

let SIM_MODULES = true  // (a file of imports alone doesn't compile)
