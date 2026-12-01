#!/usr/bin/env node
// The line between core and addons, checked (#264). Every .lobster module under src/ is core unless an addon's
// addon.json claims it (addons/<name>/addon.json "modules") or addons/leaving.json names it as on its way to a game.
// Core imports only core; an addon imports core, itself and the addons it requires. What crosses the line today is
// listed in tools/boundary-known.txt, one "from -> to" a line: a new crossing fails, and so does a listed one that's
// gone (take it off the list, so the list only shrinks).
//   node tools/boundary.js            the check
//   node tools/boundary.js --write    rewrite the known list from what crosses now (when moving modules, never to
//                                     let a new crossing in)
'use strict'
const fs = require('fs')
const path = require('path')

const root = path.join(__dirname, '..')
const rel = (p) => path.relative(root, p).split(path.sep).join('/')

function walk (dir, out = []) {
  if (!fs.existsSync(dir)) return out
  for (const e of fs.readdirSync(dir, { withFileTypes: true })) {
    const p = path.join(dir, e.name)
    if (e.isDirectory()) walk(p, out)
    else if (e.name.endsWith('.lobster')) out.push(rel(p))
  }
  return out
}

const addons = {}
for (const name of fs.readdirSync(path.join(root, 'addons'))) {
  const f = path.join(root, 'addons', name, 'addon.json')
  if (fs.existsSync(f)) addons[name] = JSON.parse(fs.readFileSync(f, 'utf8'))
}
const leaving = JSON.parse(fs.readFileSync(path.join(root, 'addons', 'leaving.json'), 'utf8'))

const owner = {}  // module path -> "core", "addon:<name>" or "leaving:<game>"
const problems = []
for (const f of walk(path.join(root, 'src'))) owner[f] = 'core'
for (const [n, a] of Object.entries(addons)) for (const f of walk(path.join(root, a.import_from || `addons/${n}/src`))) owner[f] = owner[f] || 'core'
for (const [name, a] of Object.entries(addons)) {
  if (a.name !== name) problems.push(`addons/${name}/addon.json: its name is "${a.name}"`)
  for (const r of a.requires || []) if (r !== 'core' && !addons[r]) problems.push(`${name} requires "${r}", which isn't an addon`)
  for (const m of a.modules || []) {
    if (!fs.existsSync(path.join(root, m))) problems.push(`${name} claims ${m}, which isn't there`)
    else if (owner[m] && owner[m] !== 'core') problems.push(`${m} is claimed by ${owner[m]} and ${name}`)
    owner[m] = 'addon:' + name
  }
}
for (const [game, mods] of Object.entries(leaving)) {
  if (game === '_') continue
  for (const m of mods) {
    if (!fs.existsSync(path.join(root, m))) problems.push(`leaving.json names ${m}, which isn't there`)
    owner[m] = 'leaving:' + game
  }
}

// What an addon may import: core, itself and what it requires, all the way down.
function allowed (name, seen = new Set()) {
  if (seen.has(name)) return seen
  seen.add(name)
  for (const r of addons[name].requires || []) if (r !== 'core' && addons[r]) allowed(r, seen)
  return seen
}

// Lobster modules mostly don't import each other: a program imports them all, in order, and each sees what came before.
// So the line is checked by name: a module that uses a name (a def, var, let, class or enum value) declared only by
// another layer leans on it.
function strip (text) {
  // (a """ string, a shader's or Lua's source, is text: its lines go blank)
  let inLong = false
  const lines = text.split('\n').map((line) => {
    const n = (line.match(/"""/g) || []).length
    if (inLong) { if (n % 2) inLong = false; return '' }
    if (n % 2) { inLong = true; return line.slice(0, line.indexOf('"""')) }
    return line
  })
  return lines.map((line) => {
    let out = ''
    let inStr = false
    for (let i = 0; i < line.length; i++) {
      const c = line[i]
      if (inStr) {
        if (c === '\\') i++
        else if (c === '"') inStr = false
        else if (c === '{') {  // an interpolation: its code counts
          const close = line.indexOf('}', i)
          if (close > i) { out += ' ' + line.slice(i + 1, close).replace(/"[^"]*"/g, ' ') + ' '; i = close }
        }
        continue
      }
      if (c === '"') { inStr = true; out += ' '; continue }
      if (c === "'" ) { const close = line.indexOf("'", i + 1); if (close > i) { i = close; out += ' '; continue } }
      if (c === '/' && line[i + 1] === '/') break
      out += c
    }
    return out
  })
}
const texts = {}
const declaredBy = {}  // name -> Set of files
for (const file of Object.keys(owner)) {
  texts[file] = strip(fs.readFileSync(path.join(root, file), 'utf8'))
  for (const line of texts[file]) {
    const m = /^(?:def|var|let|class|struct|enum|enum_flags)\s+([A-Za-z_]\w*)/.exec(line) || /^\s+([A-Z][A-Z0-9_]*)\s*(?:=\s*-?\d+)?\s*,?\s*$/.exec(line) && null
    if (m) (declaredBy[m[1]] = declaredBy[m[1]] || new Set()).add(file)
  }
}
// The names a module binds for itself anywhere: let and var (and their tuples), parameters, loop and block arguments.
function locals (lines) {
  const out = []
  let inClass = false
  for (const line of lines) {
    for (const m of line.matchAll(/\b(?:let|var)\s+([\w\s,]+?)\s*(?::[^=]*)?=/g)) out.push(...m[1].split(',').map((x) => x.trim()))
    for (const m of line.matchAll(/[(,]\s*([A-Za-z_]\w*)\s*[:=]/g)) out.push(m[1])
    const method = /^\s+def\s+([A-Za-z_]\w*)/.exec(line)  // (a method: its class's own)
    if (method) out.push(method[1])
    const field = /^\s+([A-Za-z_]\w*)\s*:\s*[\[\w]/.exec(line)  // (a class's field: its own name)
    if (field) out.push(field[1])
    if (/^(class|struct)\b/.test(line)) inClass = true
    else if (/^\S/.test(line)) inClass = false
    const dflt = inClass && /^\s+([A-Za-z_]\w*)\s*(?::[^=]*)?=/.exec(line)  // (a field with a default)
    if (dflt) out.push(dflt[1])
    const blk = /\)\s*([A-Za-z_][\w\s,]*):\s*$/.exec(line) || /\)\s*([A-Za-z_][\w\s,]*):\s/.exec(line)
    if (blk) out.push(...blk[1].split(',').map((x) => x.trim()))
  }
  return out.filter((x) => /^[A-Za-z_]\w*$/.test(x))
}
// Lobster's own functions an addon also overloads: a use of them is Lobster's, not the addon's.
const LOBSTER_BUILTINS = new Set(['normalize', 'abs', 'min', 'max', 'clamp', 'sign', 'length', 'lerp', 'dot', 'cross'])
const crossings = new Set()
let leftovers = 0
for (const [file, who] of Object.entries(owner).sort()) {
  if (who.startsWith('leaving:')) continue
  const may = who === 'core' ? null : allowed(who.slice('addon:'.length))
  const seen = new Set(locals(texts[file]))  // (a name the module binds itself is its own)
  for (const line of texts[file]) {
    for (const w of (line.replace(/\.\s*[A-Za-z_]\w*/g, ' ').match(/[A-Za-z_]\w*/g)) || []) {  // (a field, after a dot, is its object's)
      if (seen.has(w)) continue
      seen.add(w)
      const files = declaredBy[w]
      if (!files || files.has(file) || LOBSTER_BUILTINS.has(w)) continue
      const layers = new Set([...files].map((f) => owner[f]))
      if (layers.has('core') || layers.has(who)) continue  // (core has one too: an overload, or a hook it fills)
      if (may && [...layers].some((l) => l.startsWith('addon:') && may.has(l.slice(6)))) continue
      if ([...layers].every((l) => l.startsWith('leaving:'))) { leftovers++; if (process.argv.includes('--leaving')) console.log(`leaving: ${file} -> ${[...files].sort()[0]} (${w})`); continue }
      crossings.add(`${file} -> ${[...files].sort()[0]} (${w})`)
    }
  }
}

const knownFile = path.join(__dirname, 'boundary-known.txt')
if (process.argv.includes('--write')) {
  const head = '# Imports that cross the line today (tools/boundary.js). This list only shrinks: see #264.\n'
  fs.writeFileSync(knownFile, head + [...crossings].sort().join('\n') + '\n')
  console.log(`boundary: wrote ${crossings.size} known crossings`)
  process.exit(0)
}
const known = new Set(fs.existsSync(knownFile)
  ? fs.readFileSync(knownFile, 'utf8').split('\n').map((s) => s.trim()).filter((s) => s && !s.startsWith('#'))
  : [])
for (const c of crossings) if (!known.has(c)) problems.push(`new crossing: ${c}`)
for (const c of known) if (!crossings.has(c)) problems.push(`no longer crosses (take it off tools/boundary-known.txt): ${c}`)
for (const p of problems) console.log('boundary: ' + p)
const counts = {}
for (const w of Object.values(owner)) counts[w] = (counts[w] || 0) + 1
console.log(`boundary: ${Object.keys(owner).length} modules (${Object.entries(counts).sort().map(([k, v]) => `${k} ${v}`).join(', ')}); ` +
  `${crossings.size} known crossings, ${leftovers} uses of modules leaving; ${problems.length} problems`)
process.exit(problems.length ? 1 : 0)
