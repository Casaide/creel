// Every Creel module, in the order a game imports them (the window, drawing, sound and network included).
// Compiled by ../../../check.sh: a module that names something only a game has fails here.
import from "../../../src"
import from "../../../addons/transport-swarm"
import from "../../../addons/iso-world"
import from "../../../addons/rts-kit"
import from "../../../addons/visibility"
import from "../../../addons/fog-look"
import std
import vec
import color
import gl
import texture
import dictionary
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
import gen.json
import gen.sha256
import gen.rng
import gen.datalib
import lua.parse
import gen.mods
import gen.setup
import gen.modes
import gen.start
import lua.lua
import lua.api
import hooks.active
import view.facing
import view.shot_look
import view.node
import view.art
import view.png
import view.bake_cache
import view.atmosphere
import net.lockstep
import net.lan
import net.swarm
import net.room
import game.audio
import view.wire
import view.model_board
import game.actions
import game.pack
import game.relief
import game.fog_look
import game.ground
import game.doodads
import game.fx
import game.topbar_fit
import game.edge_scroll
import game.ui
import game.view_state
import game.text_cache
import game.levels
import game.perf
import game.pace
import game.window_mode
import game.window_switch
import game.world_view
import model.kit
import model.grng
import model.base
import model.flat
import view.voxel_mesh
import view.voxel_grid
import view.vox
import model.vox_mesh
import view.voxel
import game.voxel_units
import hooks.view
import game.world_draw
import game.match_loop
import game.controls
import game.order_marks
import game.hud_kit
import game.cursor_images
import loop
import rts_kit  // (the addons install themselves: after every module their systems reach)
import visibility

// (Never true: it makes Lobster type-check the loop and everything it calls, drawing included.)
if command_line_arguments().length > 99: plain_loop()
print "all modules: ok"
