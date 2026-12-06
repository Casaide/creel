#!/usr/bin/env node
// Records the README's terminal demos (docs/cli/*.svg) as animated SVGs, from the creel command's real output.
// No recorder and no packages: everything runs for real through /bin/sh in a scratch home (HOME and CREEL_HOME in a
// temporary folder, games in ~/games there), and the coloured output is replayed a line at a time with CSS keyframes,
// in Creel's colours. Each scene has a caption saying what to look for, and may end in a callout. The setup demo
// builds Lobster from nothing (a few minutes), and the rest use that build, so record them together. Rerun after a
// change to the command:
//
//   node tools/demo.js            every demo
//   node tools/demo.js lint       just docs/cli/lint.svg (and setup's build, which it needs, unrecorded)
'use strict'
const fs = require('fs')
const os = require('os')
const path = require('path')
const { execFileSync } = require('child_process')

const ROOT = path.join(__dirname, '..')
const OUT = path.join(ROOT, 'docs', 'cli')

// Each demo: a title, an optional hidden setup (commands whose output isn't shown), and scenes. A scene's cmd is what
// runs, in its cwd (relative to ~/games); hidden runs first and isn't shown.
const DEMOS = {
  setup: {
    title: 'set up from nothing',
    scenes: [
      {
        caption: ['npm installs the creel command, but it can\'t install Lobster (C++, built with CMake).', 'creel doctor says what\'s found where, what\'s missing, and what fixes it.'],
        note: 'a machine with Creel installed and nothing else',
        cmd: 'creel doctor',
        callout: 'No Lobster yet. The tools to build it are here, so --fix can.'
      },
      {
        caption: ['--fix builds Creel\'s own Lobster: the fork at LOBSTER_VERSION, with lobsterfmt, into ~/.creel.', 'Any command that needs Lobster does the same by itself the first time (creel new, check, run, ...).'],
        note: 'build what\'s missing (a few minutes, once; shown fast here)',
        cmd: 'creel doctor --fix',
        callout: 'Once. When Creel moves to a newer Lobster, the next command builds that one.'
      }
    ]
  },

  start: {
    title: 'start a game',
    scenes: [
      {
        caption: ['creel new makes a game that compiles and passes its first test: creel.json, a headless sim,', 'its MCP wired up for an agent, hooks, and a window on its bodies. With no folder, it asks.'],
        note: 'a new game on core alone (--template rts: the strategy addon, fog, the isometric look)',
        cmd: 'creel new skiff',
        callout: 'It says what to do next.'
      },
      {
        caption: ['creel check compiles the game\'s programs (creel.json "check") and runs its test suites.', 'Run it from anywhere inside the game.'],
        note: 'compile it and run its tests',
        cmd: 'cd skiff && creel check',
        callout: 'creel test runs only the tests; both take --json for agents and CI.'
      }
    ]
  },

  lint: {
    title: 'lint',
    setup: [['creel new skiff', ''], ["printf 'var  spare  =  1\\n' >> src/test_game.lobster", 'skiff']],
    scenes: [
      {
        caption: ['creel lint holds the game to Lobster\'s style guide, as lobsterfmt lays it out, and to no', 'compiler warnings in its own files. Creel\'s and Lobster\'s files are theirs, so they\'re left out.'],
        note: 'a line out of layout, and a global that\'s never assigned again',
        cmd: 'creel lint',
        cwd: 'skiff',
        callout: 'Two problems, and the command that fixes the first.'
      },
      {
        caption: ['--fix writes the layout. A warning is the game\'s to fix, so it stays.'],
        note: 'write the layout',
        cmd: 'creel lint --fix',
        cwd: 'skiff',
        callout: 'Laid out. One warning left: a global never assigned again is a let.'
      },
      {
        caption: ['Fix the warning, and lint is clean.'],
        note: 'var spare becomes let spare',
        cmd: "sed -i.bak 's/^var spare/let spare/' src/test_game.lobster && creel lint",
        cwd: 'skiff',
        callout: 'Clean.'
      }
    ]
  },

  help: {
    title: 'help',
    setup: [['creel new skiff', '']],
    scenes: [
      {
        caption: ['creel --help lists the commands; creel <command> --help explains one.'],
        note: 'every command',
        cmd: 'creel --help'
      },
      {
        caption: ['A mistyped command or addon gets what was meant. Every error says what to do next.'],
        note: 'a typo',
        cmd: 'creel chek',
        cwd: 'skiff'
      },
      {
        caption: ['Each command\'s help has its arguments and flags.'],
        note: 'one command\'s help',
        cmd: 'creel doctor --help'
      }
    ]
  },

  packs: {
    title: 'addons and packs',
    setup: [['creel new skiff', ''], ['mkdir -p mods/tiny/data && printf \'{ "id": "tiny", "name": "Tiny", "version": "0.1.0", "data": "data" }\\n\' > mods/tiny/pack.json && printf \'{ "speed": 2 }\\n\' > mods/tiny/data/rules.json', 'skiff']],
    scenes: [
      {
        caption: ['Addons are off-the-shelf systems on core\'s public API: fog of war, the strategy addon, the', 'isometric look, an offline synth, online play. creel add takes one, and what it requires.'],
        note: 'the addons, and taking one',
        cmd: 'creel addons && creel add fog',
        cwd: 'skiff'
      },
      {
        caption: ['A mod is a folder of data with a pack.json. creel keygen makes a key to sign packs with.'],
        note: 'a key to sign with',
        cmd: 'creel keygen',
        cwd: 'skiff'
      },
      {
        caption: ['creel pack checks a mod and zips it with a content hash; --sign signs it.'],
        note: 'a signed pack',
        cmd: 'creel pack mods/tiny --sign keys/packs.key',
        cwd: 'skiff'
      },
      {
        caption: ['creel verify checks who signed a pack and that it\'s unchanged.'],
        note: 'check it',
        cmd: 'creel verify dist/packs/tiny-0.1.0.zip --key keys/packs.pub',
        cwd: 'skiff'
      }
    ]
  },

  build: {
    title: 'build',
    setup: [['creel new skiff', '']],
    scenes: [
      {
        caption: ['creel build compiles a program to a pak beside Lobster, with what creel.json "ship" lists and a', 'launcher. --target builds for another OS (or android), --zip makes one file to hand out.'],
        note: 'a build that runs on its own (here its test, as there\'s no screen)',
        cmd: 'creel build test_game.lobster --zip',
        cwd: 'skiff'
      },
      {
        caption: ['The launcher runs it from anywhere, no creel and no Lobster install needed.'],
        note: 'run it',
        cmd: 'dist/skiff-*/run.sh',
        cwd: 'skiff',
        callout: 'creel run runs the game\'s window the same way while you work, and keeps a crash\'s log.'
      }
    ]
  }
}

// Creel's colours (the brand's dark theme: mcp/models.js BRAND_DARK).
const BG = '#0e1b25'
const PANEL = '#13232f'
const LINE_C = '#253846'
const FG = '#dfe3e2'
const BLUE = '#8fbfdf'
const MUTED = '#a3b1bb'
const FONT = "ui-monospace,SFMono-Regular,Menlo,Consolas,'DejaVu Sans Mono','Liberation Mono',monospace"
const COLS = 104
const CHAR_W = 8.43
const LINE_H = 19
const PAD = 16
const BAR = 30
const CAP_LINE = 21
const W = Math.ceil(COLS * CHAR_W + PAD * 2)

// Pace: readable, not rushed
const TYPE = 0.07 // per character typed
const TYPE_MAX = 3.5 // a long command types no slower than this in all
const TYPE_FRAMES = 30 // at most this many frames to type one command
const THINK = 0.8 // after typing, before the output
const LINE = 0.12 // between output lines
const CALLOUT = 0.8 // after the output, before the callout
const HOLD = 5 // a finished scene stays this long

const esc = (s) => String(s).replace(/&/g, '&amp;').replace(/</g, '&lt;').replace(/>/g, '&gt;')
const rgb = (r, g, b) => '#' + [r, g, b].map((x) => x.toString(16).padStart(2, '0')).join('')

// ANSI text to lines of styled runs (truecolor, bold, dim: what bin/ui.js writes)
function parse (text) {
  const lines = []
  let runs = []
  let style = { fg: null, bold: false, dim: false }
  const re = /\x1b\[([0-9;]*)m|\n|[^\x1b\n]+/g
  let m
  while ((m = re.exec(text))) {
    if (m[0] === '\n') { lines.push(runs); runs = [] } else if (m[1] !== undefined) {
      const codes = m[1] === '' ? [0] : m[1].split(';').map(Number)
      style = Object.assign({}, style)
      for (let i = 0; i < codes.length; i++) {
        const c = codes[i]
        if (c === 0) style = { fg: null, bold: false, dim: false }
        else if (c === 1) style.bold = true
        else if (c === 2) style.dim = true
        else if (c === 22) style.bold = style.dim = false
        else if (c === 39) style.fg = null
        else if (c === 38 && codes[i + 1] === 2) { style.fg = rgb(codes[i + 2], codes[i + 3], codes[i + 4]); i += 4 }
      }
    } else if (!m[0].startsWith('\x1b')) runs.push({ text: m[0].replace(/\r/g, ''), style })
  }
  if (runs.length) lines.push(runs)
  while (lines.length && !lines[lines.length - 1].some((r) => r.text.trim())) lines.pop()
  return lines
}

// Wrap a line of runs at cols, at a space where there is one, continuing under its own indent
function wrap (runs, cols) {
  const chars = []
  for (const r of runs) for (const ch of r.text) chars.push({ ch, style: r.style })
  const indent = Math.min(runs.map((r) => r.text).join('').match(/^ */)[0].length, 40)
  const spans = []
  let start = 0
  while (start < chars.length) {
    const room = spans.length ? cols - indent : cols
    let end = Math.min(chars.length, start + room)
    if (end < chars.length) for (let i = end; i > start + room / 2; i--) if (chars[i].ch === ' ') { end = i; break }
    spans.push([start, end])
    start = end
    while (start < chars.length && chars[start].ch === ' ') start++
  }
  if (!spans.length) return [[]]
  return spans.map(([a, b], n) => {
    const line = n ? [{ text: ' '.repeat(indent), style: {} }] : []
    for (let i = a; i < b; i++) {
      const last = line[line.length - 1]
      if (last && last.style === chars[i].style) last.text += chars[i].ch
      else line.push({ text: chars[i].ch, style: chars[i].style })
    }
    return line
  })
}

const tspans = (runs) => runs.map(({ text, style }) => {
  const a = []
  if (style.fg) a.push(`fill="${style.fg}"`)
  if (style.bold) a.push('font-weight="bold"')
  if (style.dim) a.push('opacity="0.6"')
  return `<tspan${a.length ? ' ' + a.join(' ') : ''}>${esc(text)}</tspan>`
}).join('')

// The scratch home every demo runs in: `creel` on the PATH (this checkout's), HOME and CREEL_HOME inside it.
function scratch () {
  const tmp = fs.realpathSync(fs.mkdtempSync(path.join(os.tmpdir(), 'creel-demo-')))
  const home = path.join(tmp, 'home')
  const bin = path.join(tmp, 'bin')
  fs.mkdirSync(path.join(home, 'games'), { recursive: true })
  fs.mkdirSync(bin)
  fs.writeFileSync(path.join(bin, 'creel'), `#!/bin/sh\nexec "${process.execPath}" "${path.join(ROOT, 'bin', 'creel.js')}" "$@"\n`, { mode: 0o755 })
  const env = Object.assign({}, process.env, { HOME: home, CREEL_HOME: path.join(home, '.creel'), PATH: bin + path.delimiter + process.env.PATH, FORCE_COLOR: '1', COLORTERM: 'truecolor', CREEL_NO_UPDATE_CHECK: '1' })
  delete env.LOBSTER
  delete env.NO_COLOR
  // Paths as a reader would have them: the scratch home is ~, this checkout of Creel ~/creel (npm link)
  const scrub = (out) => out.split(path.join(home, 'games') + path.sep).join('~/games/').split(home).join('~').split(ROOT).join('~/creel').split(tmp).join('/tmp')
  const sh = (cmd, cwd = '') => {
    const dir = path.join(home, 'games', cwd)
    try {
      return scrub(execFileSync('/bin/sh', ['-c', cmd], { cwd: dir, env, encoding: 'utf8', stdio: ['ignore', 'pipe', 'pipe'], maxBuffer: 1 << 26 }))
    } catch (err) { return scrub((err.stdout || '') + (err.stderr || '')) }
  }
  const reset = () => { fs.rmSync(path.join(home, 'games'), { recursive: true, force: true }); fs.mkdirSync(path.join(home, 'games')) }
  return { tmp, home, sh, reset, done: () => fs.rmSync(tmp, { recursive: true, force: true }) }
}

function record (name, demo, s) {
  s.reset()
  for (const [cmd, cwd] of demo.setup || []) s.sh(cmd, cwd)
  const scenes = []
  for (const sc of demo.scenes) {
    const out = s.sh(sc.cmd + ' 2>&1', sc.cwd || '')
    scenes.push(Object.assign({}, sc, { lines: parse(out).flatMap((l) => wrap(l, COLS)) }))
  }
  const text = JSON.stringify(scenes)
  for (const p of [os.homedir(), s.tmp]) if (p.length > 1 && text.includes(p)) throw new Error(`${name}: the output still has ${p} in it`)
  return scenes
}

// Timeline: each scene shows its caption, types its command, prints its output a line at a time, shows its
// callout, then holds
function render (demo, scenes) {
  const capLines = Math.max(...scenes.map((s) => s.caption.length))
  const CAP = capLines * CAP_LINE + 18
  const rows = Math.max(...scenes.map((s) => 2 + s.lines.length + (s.callout ? 2 : 0)))
  const TOP = BAR + CAP
  const H = TOP + PAD * 2 + rows * LINE_H - 4
  const y = (row) => TOP + PAD + (row + 1) * LINE_H - 5
  const items = []
  let t = 0
  scenes.forEach((s, n) => {
    const els = []
    const off = BAR + 9 + ((capLines - s.caption.length) * CAP_LINE) / 2
    els.push({ at: t, svg: s.caption.map((l, i) => `<text class="cap" x="${PAD + 10}" y="${off + (i + 1) * CAP_LINE - 5}">${esc(l)}</text>`).join('') })
    els.push({ at: t, svg: `<text class="ctr" x="${W - PAD}" y="20" text-anchor="end">${n + 1} / ${scenes.length}</text>` })
    els.push({ at: t, svg: `<text x="${PAD}" y="${y(0)}"><tspan fill="${MUTED}" opacity="0.7">${esc('# ' + s.note)}</tspan></text>` })
    t += 0.6
    const chars = [...s.cmd]
    const step = Math.ceil(chars.length / TYPE_FRAMES)
    const per = Math.min(TYPE, TYPE_MAX / chars.length) * step
    const where = s.cwd ? `~/games/${s.cwd.split('/')[0]}` : '~/games'
    for (let i = step; i < chars.length + step; i += step) {
      const last = i >= chars.length
      const typed = esc(chars.slice(0, i).join('')) + (last ? '' : `<tspan fill="${BLUE}">▌</tspan>`)
      els.push({ at: t, until: last ? null : t + per, svg: `<text x="${PAD}" y="${y(1)}"><tspan fill="${MUTED}">${esc(where)} </tspan><tspan fill="${BLUE}" font-weight="bold">$ </tspan>${typed}</text>` })
      t += per
    }
    t += THINK
    s.lines.forEach((runs, i) => { els.push({ at: t, svg: `<text x="${PAD}" y="${y(i + 2)}">${tspans(runs)}</text>` }); t += LINE })
    if (s.callout) {
      t += CALLOUT
      const row = s.lines.length + 3
      const top = y(row) - LINE_H + 5
      els.push({ at: t, svg: `<rect x="${PAD - 6}" y="${top - 3}" width="${W - PAD * 2 + 12}" height="${LINE_H + 6}" rx="4" fill="${BLUE}" fill-opacity="0.13"/><rect x="${PAD - 6}" y="${top - 3}" width="3" height="${LINE_H + 6}" fill="${BLUE}"/><text class="call" x="${PAD + 6}" y="${y(row)}">→ ${esc(s.callout)}</text>` })
    }
    t += HOLD
    for (const e of els) e.until = e.until || t
    items.push(...els)
  })
  const total = t
  const pct = (x) => ((x / total) * 100).toFixed(3)
  const css = []
  const body = []
  items.forEach((e, i) => {
    const a = pct(e.at)
    const b = pct(e.until)
    const frames = a === '0.000' ? `0%{opacity:1}${b}%{opacity:0}` : `0%{opacity:0}${a}%{opacity:1}${b}%{opacity:0}`
    css.push(`@keyframes k${i}{${frames}}.l${i}{animation:k${i} ${total.toFixed(2)}s step-end infinite}`)
    body.push(`<g class="l${i}" opacity="0">${e.svg}</g>`)
  })
  const label = `A terminal session, ${demo.title}: ` + scenes.map((s) => s.cmd).join('; ')
  const mark = `<g transform="translate(${PAD + 64} 6) scale(0.31)" fill="none" stroke="${BLUE}" stroke-width="2.6" stroke-linejoin="round" stroke-linecap="round"><path d="M32 6L58 19V39L32 52L6 39V19ZM6 19L32 32L58 19M32 32V52"/><path d="M12.5 22.25v20M19 25.5v20M25.5 28.75v20M38.5 28.75v20M45 25.5v20M51.5 22.25v20M6 30L32 43L58 30"/></g>`
  return {
    seconds: total,
    svg: `<svg xmlns="http://www.w3.org/2000/svg" width="${W}" height="${H}" viewBox="0 0 ${W} ${H}" role="img" aria-label="${esc(label).replace(/"/g, '&quot;')}">
<style>
text{font-family:${FONT};font-size:14px;fill:${FG};white-space:pre;font-variant-ligatures:none}
.cap{font-family:system-ui,-apple-system,'Segoe UI',Roboto,'Helvetica Neue',Arial,sans-serif;font-size:15px;font-weight:600;fill:${BLUE};white-space:normal}
.ctr{font-size:12px;fill:${MUTED}}
.call{fill:${BLUE};font-weight:bold}
${css.join('\n')}
</style>
<rect width="${W}" height="${H}" rx="10" fill="${BG}"/>
<rect width="${W}" height="${BAR}" rx="10" fill="${PANEL}"/><rect y="${BAR - 10}" width="${W}" height="10" fill="${PANEL}"/>
<rect y="${BAR}" width="${W}" height="${CAP}" fill="#0a151d"/><rect x="${PAD}" y="${BAR + 10}" width="3" height="${CAP - 20}" fill="${BLUE}"/><rect y="${TOP - 1}" width="${W}" height="1" fill="${LINE_C}"/>
<circle cx="20" cy="15" r="5" fill="${LINE_C}"/><circle cx="36" cy="15" r="5" fill="${LINE_C}"/><circle cx="52" cy="15" r="5" fill="${LINE_C}"/>${mark}
<text x="${W / 2}" y="20" text-anchor="middle" fill="${MUTED}" style="font-size:12px">creel · ${esc(demo.title)}</text>
${body.join('\n')}
</svg>
`
  }
}

const only = process.argv[2]
if (only && !DEMOS[only]) {
  console.error(`no demo "${only}": one of ${Object.keys(DEMOS).join(', ')}`)
  process.exit(2)
}
fs.mkdirSync(OUT, { recursive: true })
const s = scratch()
try {
  // (setup builds the Lobster every other demo uses: run it even when only another is asked for)
  const names = only ? [...new Set(['setup', only])] : Object.keys(DEMOS)
  for (const name of names) {
    const scenes = record(name, DEMOS[name], s)
    if (only && name !== only) continue
    const { svg, seconds } = render(DEMOS[name], scenes)
    const out = path.join(OUT, `${name}.svg`)
    fs.writeFileSync(out, svg)
    console.log(`wrote ${path.relative(process.cwd(), out)} (${(svg.length / 1024).toFixed(0)} KB, ${seconds.toFixed(0)} s)`)
  }
} finally { s.done() }
