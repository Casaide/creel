// The game's real window, played with keys, mouse and a gamepad (#366). It runs with Lobster's input feed: the steps go
// into a file the window reads once a frame (LOBSTER_INPUT_FEED) and come back in its log (LOBSTER_INPUT_LOG) with the
// frame each ran in, so the game sees them as it sees real devices and the machine's own mouse and keyboard are never
// touched. On a machine with Xvfb the window is on a virtual display of its own; otherwise it opens on the screen.

'use strict'
const fs = require('fs')
const path = require('path')
const { spawn, spawnSync } = require('child_process')

const KEY_RE = /^[a-z0-9 ]{1,24}$|^[\x21-\x7e]$/  // (an SDL key name: a, space, escape, left shift, f1, or one sign)
const PAD_RE = /^[a-z0-9_]{1,16}$/
const NAME_RE = /^[A-Za-z0-9_-]{1,64}$/

function hasXvfb () { return process.platform === 'linux' && spawnSync('sh', ['-c', 'command -v xvfb-run'], { stdio: 'ignore' }).status === 0 }

// The feed's lines for the steps, and the pictures they take (their files, in order); or why not.
function feedLines (steps, scratch) {
  const lines = []
  const shots = []
  const num = (v) => typeof v === 'number' && isFinite(v)
  const press = (down, up) => { lines.push(down, 'frames 2', up, 'frames 2') }
  for (const [k, s] of (steps || []).entries()) {
    const bad = (why) => 'step ' + k + ': ' + why
    if (!s || typeof s !== 'object') return { error: bad('a step is an object') }
    const ud = s.down === undefined ? null : s.down ? 'down' : 'up'
    if (s.key !== undefined) {
      const key = String(s.key).toLowerCase()
      if (!KEY_RE.test(key)) return { error: bad('no key called ' + JSON.stringify(s.key)) }
      if (ud) lines.push('key ' + key + ' ' + ud)
      else press('key ' + key + ' down', 'key ' + key + ' up')
    } else if (s.text !== undefined) {
      const t = String(s.text)
      if (/[\r\n]/.test(t)) return { error: bad('text is one line') }
      lines.push('text ' + t, 'frames 1')
    } else if (s.move !== undefined || s.click !== undefined) {
      const at = s.move !== undefined ? s.move : s.click
      if (!Array.isArray(at) || at.length !== 2 || !at.every(num)) return { error: bad('a spot is [x, y] in the picture\'s pixels') }
      lines.push('move ' + Math.round(at[0]) + ' ' + Math.round(at[1]), 'frames 1')
      if (s.click !== undefined) {
        const b = s.button === undefined ? 1 : s.button
        if (![1, 2, 3].includes(b)) return { error: bad('button is 1 (left), 2 (middle) or 3 (right)') }
        if (ud) lines.push('button ' + b + ' ' + ud)
        else press('button ' + b + ' down', 'button ' + b + ' up')
      }
    } else if (s.wheel !== undefined) {
      if (!num(s.wheel)) return { error: bad('wheel is notches, up positive') }
      lines.push('wheel ' + s.wheel, 'frames 1')
    } else if (s.pad !== undefined) {
      const b = String(s.pad).toLowerCase()
      if (b === 'on' || b === 'off') lines.push('pad ' + b, 'frames 2')
      else if (!PAD_RE.test(b)) return { error: bad('no pad button called ' + JSON.stringify(s.pad)) }
      else if (ud) lines.push('pad ' + b + ' ' + ud)
      else press('pad ' + b + ' down', 'pad ' + b + ' up')
    } else if (s.axis !== undefined) {
      if (![0, 1, 2, 3, 4, 5].includes(s.axis) || !num(s.value)) return { error: bad('axis is 0 to 5 (leftx lefty rightx righty, the triggers), with a value') }
      lines.push('axis ' + s.axis + ' ' + s.value)
    } else if (s.frames !== undefined) {
      if (!Number.isInteger(s.frames) || s.frames < 0 || s.frames > 3600) return { error: bad('frames is 0 to 3600') }
      lines.push('frames ' + s.frames)
    } else if (s.shot !== undefined) {
      const name = s.shot === true ? 'shot' + shots.length : String(s.shot)
      if (!NAME_RE.test(name)) return { error: bad('a shot\'s name is letters, digits, - and _') }
      const file = path.join(scratch, 'window-' + name + '.png')
      shots.push(file)
      lines.push('shot ' + file, 'frames 1')
    } else return { error: bad('a step is one of key, text, move, click, wheel, pad, axis, frames, shot') }
  }
  return { lines, shots }
}

class GameWindow {
  constructor (cfg, log) {
    this.cfg = cfg
    this.log = log
    this.proc = null
    this.out = ''
    this.serial = 0
  }

  command (extra) {
    if (this.cfg.window) return this.cfg.window.concat(extra)
    if (!this.cfg.main) return null
    const rest = ((this.cfg.app && this.cfg.app.args) || []).concat(extra)  // (after --, so Lobster takes none of them as its own)
    return ['{lobster}', this.cfg.main].concat(rest.length ? ['--'].concat(rest) : [])
  }

  // Opens it and waits for its first frames (a game that bakes art first takes a while).
  async open (extra, size, timeoutS) {
    if (this.proc) this.close()
    const { fill } = require('./creel-mcp.js')
    const cmd = this.command(extra)
    if (!cmd) return 'the config has no "window" command and no "main"'
    const args = fill(cmd, { lobster: this.cfg.lobster, imports: this.cfg.imports, scratch: this.cfg.scratch }, {})
    this.feed = path.join(this.cfg.scratch, 'window.feed')
    this.logFile = path.join(this.cfg.scratch, 'window.log')
    fs.writeFileSync(this.feed, '')
    fs.writeFileSync(this.logFile, '')
    this.read = 0
    const env = { ...process.env, LOBSTER_INPUT_FEED: this.feed, LOBSTER_INPUT_LOG: this.logFile }
    this.virtual = hasXvfb()
    const run = this.virtual ? ['xvfb-run', '-a', '-s', '-screen 0 ' + size[0] + 'x' + size[1] + 'x24'].concat(args) : args
    this.out = ''
    const proc = spawn(run[0], run.slice(1), { cwd: this.cfg.cwd, env, stdio: ['ignore', 'pipe', 'pipe'], detached: process.platform !== 'win32' })
    this.proc = proc
    const keep = (d) => { this.out = (this.out + d).slice(-20000) }
    proc.stdout.on('data', keep)
    proc.stderr.on('data', keep)
    proc.on('exit', (code) => { if (this.proc === proc) { this.proc = null; this.exit = code } })
    if (!this.onExit) { this.onExit = () => this.close(); process.on('exit', this.onExit) }  // (never left running after the server)
    proc.on('error', (e) => { this.out += String(e); if (this.proc === proc) this.proc = null })
    const r = await this.send(['say open'], timeoutS)
    if (r.error) { this.close(); return r.error }
    return ''
  }

  // Appends the lines and a mark after them, then waits for the mark in the log: what the window said about them.
  async send (lines, timeoutS) {
    if (!this.proc) return { error: 'no window: creel_window first' + (this.exit !== undefined ? ' (it ended, exit ' + this.exit + '): ' + this.tail() : '') }
    const mark = 'say done ' + (++this.serial)
    fs.appendFileSync(this.feed, lines.concat([mark]).map((l) => l + '\n').join(''))
    const until = Date.now() + timeoutS * 1000
    const said = []
    let frame = 0
    for (;;) {
      const all = fs.readFileSync(this.logFile, 'utf8')
      const fresh = all.slice(this.read)
      const end = fresh.lastIndexOf('\n')
      if (end >= 0) {
        this.read += Buffer.byteLength(fresh.slice(0, end + 1))
        for (const l of fresh.slice(0, end + 1).split('\n')) {
          const m = /^frame (\d+): (.*)$/.exec(l)
          if (!m) continue
          frame = +m[1]
          if (m[2] === mark) return { said, frame }
          if (m[2].startsWith('error: ')) said.push(m[2])
        }
      }
      if (!this.proc) return { error: 'the window ended (exit ' + this.exit + '): ' + this.tail() }
      if (Date.now() > until) return { error: 'the window didn\'t get there in ' + timeoutS + ' s (frame ' + frame + ')' + (frame ? '' : ': ' + this.tail()) }
      await new Promise((resolve) => setTimeout(resolve, 50))
    }
  }

  tail () { return this.out.split('\n').filter((l) => !/warning: use `let`/.test(l)).slice(-30).join('\n') }

  close () {
    const p = this.proc
    this.proc = null
    if (!p) return false
    // (its own process group, so the game and the display under xvfb-run end with it)
    try { if (process.platform === 'win32') p.kill(); else process.kill(-p.pid, 'SIGTERM') } catch (e) {}
    return true
  }
}

module.exports = { GameWindow, feedLines, hasXvfb }
