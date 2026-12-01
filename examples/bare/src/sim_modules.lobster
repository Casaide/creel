// Core alone: every module of Creel's sim with no addon at all. A game that isn't an RTS starts here.
import from "../../../src"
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
import lib.map
import lib.world
import lua.lua
import lua.hooks
import hooks.active

let SIM_MODULES = true
