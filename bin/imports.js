// Creel's folders on Lobster's import path (#289): core's src, then each addon a game names, in the order it names them.
// Every Lobster run the creel command and the MCP make passes these, so a game's sources import Creel's modules
// (import lib.world, import audio.synth) with no import from "../creel/..." of their own, whichever Creel runs them.
'use strict'
const fs = require('fs')
const path = require('path')

const CREEL = path.resolve(__dirname, '..')

// The net-p2p addon's sidecar (#297): every Lobster run the creel command and the MCP make can find this Creel's, so a
// game's net/swarm starts it with no path of its own. A built game has its own copy beside it instead (creel build).
process.env.CREEL_SIDECAR = path.join(CREEL, 'sidecar')

// Addons by their old names (#293): a creel.json that still names one gets the new one, and creel check says so.
const RENAMED = { 'rts-kit': 'strategy', 'iso-world': 'iso', visibility: 'fog', 'fog-look': 'fog', synth: 'audio-synth', 'transport-swarm': 'net-p2p' }

// The addons a game names (a list, or creel.json's { name: version }), by their names now, each once, in its order.
function addonNames (addons) {
  const names = Array.isArray(addons) ? addons : Object.keys(addons || {})
  return [...new Set(names.map((n) => RENAMED[n] || n))]
}

// The --import arguments for this Creel and those addons (names, or creel.json's { name: version }). An addon that
// still lives in src/ ("mapped") needs nothing more; one this Creel doesn't have is left to creel check to report.
function lobsterImports (addons) {
  const names = addonNames(addons)
  const dirs = [path.join(CREEL, 'src')]
  for (const n of names) {
    const f = path.join(CREEL, 'addons', n, 'addon.json')
    if (!fs.existsSync(f)) continue
    const a = JSON.parse(fs.readFileSync(f, 'utf8'))
    if (a.status === 'moved') dirs.push(path.join(CREEL, a.import_from || path.join('addons', n, 'src')))
  }
  return dirs.flatMap((d) => ['--import', d])
}

// A command from creel.json with {lobster} as its own argument: Lobster, then the import path.
const withImports = (args, lobster, imports) => args.flatMap((a) => (a === '{lobster}' ? [lobster].concat(imports) : [a.split('{lobster}').join(lobster)]))

module.exports = { CREEL, RENAMED, addonNames, lobsterImports, withImports }
