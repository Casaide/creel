// How the creel command looks to a person: Creel's blue (the brand's accent, #8fbfdf), marks that read without colour,
// next steps to take, and a live line for long steps. No packages.
//
// Colour is on for a terminal and off otherwise; NO_COLOR (any value) turns it off and FORCE_COLOR on (FORCE_COLOR=0
// off). The marks stay either way, so piped output and logs still read. --json output never comes through here.
'use strict'
const os = require('os')

// The brand's dark theme (mcp/models.js BRAND_DARK): accent, good, warn, muted; and a red of the same weight.
const RGB = { blue: [143, 191, 223], good: [143, 199, 154], warn: [224, 178, 92], bad: [230, 120, 104], muted: [163, 177, 187] }
const ANSI256 = { blue: 110, good: 108, warn: 179, bad: 167, muted: 248 }

function colorOn (stream, env = process.env) {
  if (env.NO_COLOR !== undefined && env.NO_COLOR !== '') return false
  if (env.FORCE_COLOR !== undefined) return !['0', 'false'].includes(env.FORCE_COLOR)
  return !!(stream && stream.isTTY) && env.TERM !== 'dumb'
}

function create (stream = process.stdout, env = process.env) {
  const color = colorOn(stream, env)
  const truecolor = /^(truecolor|24bit)$/i.test(env.COLORTERM || '') || env.TERM_PROGRAM === 'iTerm.app' || env.TERM_PROGRAM === 'vscode'
  const fg = (name) => (truecolor ? `\x1b[38;2;${RGB[name].join(';')}m` : `\x1b[38;5;${ANSI256[name]}m`)
  const wrap = (open, close = '\x1b[39m') => (s) => (color && s !== '' ? open + s + close : String(s))
  const u = {
    color,
    stream,
    columns: stream && stream.isTTY ? stream.columns || 80 : Infinity,
    blue: wrap(fg('blue')),
    good: wrap(fg('good')),
    warn: wrap(fg('warn')),
    bad: wrap(fg('bad')),
    muted: wrap(fg('muted')),
    bold: wrap('\x1b[1m', '\x1b[22m'),
    dim: wrap('\x1b[2m', '\x1b[22m')
  }
  // A path as a person reads it: the home folder as ~.
  u.path = (p) => {
    const h = os.homedir()
    return String(p).startsWith(h + '/') || String(p) === h ? '~' + String(p).slice(h.length) : String(p)
  }
  // "creel doctor  this · that": the command's own line at the top of what it prints.
  u.title = (cmd, ...rest) => u.bold(u.blue('creel' + (cmd ? ' ' + cmd : ''))) + (rest.filter(Boolean).length ? '  ' + rest.filter(Boolean).join(u.dim(' · ')) : '')
  // A heading inside a command's output.
  u.head = (text) => '\n' + u.bold(text)
  // One finding, with its mark: ok ✔, bad ✘, warn !, info •, skip –.
  const MARK = { ok: ['✔', 'good'], bad: ['✘', 'bad'], warn: ['!', 'warn'], info: ['•', 'blue'], skip: ['–', 'muted'] }
  u.mark = (kind) => u[MARK[kind][1]](MARK[kind][0])
  u.row = (kind, label, detail, width = 0) => `  ${u.mark(kind)} ${label}${detail ? ' '.repeat(Math.max(1, width - label.length + 2)) + u.dim(detail) : ''}`
  // A command to type, in the brand blue.
  u.cmd = (text) => u.blue(text)
  // "→ creel test  runs its tests": what to do next.
  u.next = (cmd, why) => `  ${u.blue('→')} ${u.cmd(cmd)}${why ? '  ' + u.dim(why) : ''}`
  // An indented block of someone else's output (a compiler's, a test's), muted.
  u.quote = (text, indent = 4) => String(text).split('\n').filter((l) => l.trim()).map((l) => ' '.repeat(indent) + u.muted(l)).join('\n')
  return u
}

// One updating line on a terminal while a long step runs: a spinner, what it's doing, the time so far. Elsewhere (a log,
// CI) each stage is a plain line once, so nothing is lost.
function progress (u) {
  const started = Date.now()
  const secs = () => {
    const s = Math.round((Date.now() - started) / 1000)
    return s < 60 ? `${s}s` : `${Math.floor(s / 60)}m ${String(s % 60).padStart(2, '0')}s`
  }
  if (!u.stream.isTTY) {
    return { update (text) { u.stream.write(`  ${u.mark('info')} ${text}\n`) }, note (line) { u.stream.write(line + '\n') }, stop () {}, elapsed: secs }
  }
  const frames = '⠋⠙⠹⠸⠼⠴⠦⠧⠇⠏'
  let text = ''
  let i = 0
  const draw = () => {
    if (!text) return
    const room = (u.stream.columns || 80) - 12  // (a line that wraps can't be drawn over)
    const shown = text.length > room ? text.slice(0, Math.max(0, room - 1)) + '…' : text
    const line = `  ${u.blue(frames[i++ % frames.length])} ${shown} ${u.dim(secs())}`
    u.stream.write('\r\x1b[2K' + line)
  }
  const timer = setInterval(draw, 100)
  timer.unref()
  return {
    update (t) { text = t; draw() },
    // A line kept above the live one.
    note (line) { u.stream.write('\r\x1b[2K' + line + '\n'); draw() },
    stop () { clearInterval(timer); u.stream.write('\r\x1b[2K') },
    elapsed: secs
  }
}

// The closest of names to a mistyped one, when it's close enough to be what was meant.
function closest (word, names) {
  const dist = (a, b) => {
    const d = Array.from({ length: a.length + 1 }, (_, k) => [k])
    for (let j = 1; j <= b.length; j++) d[0][j] = j
    for (let k = 1; k <= a.length; k++) {
      for (let j = 1; j <= b.length; j++) {
        d[k][j] = Math.min(d[k - 1][j] + 1, d[k][j - 1] + 1, d[k - 1][j - 1] + (a[k - 1] === b[j - 1] ? 0 : 1))
        if (k > 1 && j > 1 && a[k - 1] === b[j - 2] && a[k - 2] === b[j - 1]) d[k][j] = Math.min(d[k][j], d[k - 2][j - 2] + 1)  // (two letters swapped)
      }
    }
    return d[a.length][b.length]
  }
  let best = null
  let bestD = Infinity
  for (const n of names) {
    const dd = n.startsWith(word) ? 0.5 : dist(word, n)
    if (dd < bestD) { best = n; bestD = dd }
  }
  return bestD <= Math.max(1, Math.floor(word.length / 3)) ? best : null
}

module.exports = { create, progress, closest, colorOn }
