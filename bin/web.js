// creel build --target web (#359): the game for a browser, WebAssembly and WebGL 2, in dist/<name>-web. The program goes
// through `lobster --cpp` (the web runs no JIT) and Lobster's own Emscripten makefile (its dev/emscripten); the pak and
// what the game ships are packed where it looks for them, and web/index.html is the page round it.
'use strict'
const fs = require('fs')
const os = require('os')
const path = require('path')
const crypto = require('crypto')
const { spawn } = require('child_process')
const L = require('./lobster.js')

const HEAD = Buffer.from('creelweb')  // (what each part starts with: some hosts guess a file's kind from its first bytes, and one that starts with a picture is refused)
const PART = 24 * 1024 * 1024  // (hosts have a limit for one file; Cloudflare's, 25 MB, is the smallest met)

// Emscripten, { bin, env }: EMSDK's, then ~/emsdk, then one on the PATH; null when there's none.
function findEmscripten () {
  for (const sdk of [process.env.EMSDK, path.join(os.homedir(), 'emsdk')]) {
    if (!sdk) continue
    const bin = path.join(sdk, 'upstream', 'emscripten')
    if (fs.existsSync(path.join(bin, 'em++'))) return { bin, env: { ...process.env, EMSDK: sdk, EM_CONFIG: path.join(sdk, '.emscripten'), PATH: bin + path.delimiter + process.env.PATH } }
  }
  const own = L.onPath('em++')
  return own ? { bin: path.dirname(own), env: process.env } : null
}

// Where a file the game reads as `rel` from its cwd is in the browser, whose cwd is the root: ../data is /data.
const webPath = (rel) => path.posix.resolve('/', rel.split(path.sep).join('/'))

// creel.json's "web" with its defaults, checked; throws an Error saying what's wrong.
function webConfig (p) {
  const w = p.web || {}
  const shape = w.shape ? /^(\d+):(\d+)$/.exec(w.shape) : null
  if (w.shape && !shape) throw new Error(`creel.json web.shape: "${w.shape}" isn't a shape (like 16:9)`)
  return {
    title: w.title || p.name,
    sounds: w.sounds || 'ogg',
    page: w.page ? path.resolve(p.root, w.page) : path.join(__dirname, 'web', 'index.html'),
    game: { name: p.name, args: w.args || [], keep: (w.keep || []).map(webPath), pixels: w.pixels || 1.5, shape: shape ? [Number(shape[1]), Number(shape[2])] : null }
  }
}

const escapeHtml = (s) => String(s).replace(/[&<>"]/g, (c) => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;' }[c]))
const page = (template, title, game) => template
  .replaceAll('{{title}}', () => escapeHtml(title))
  .replaceAll('{{config}}', () => JSON.stringify(game).replace(/</g, '\\u003c'))

// A file cut into parts of at most PART bytes of it, HEAD before each (game.0.bin, game.1.bin, ...: a name every host serves), the whole one gone: [{ name, bytes }].
function split (file) {
  const data = fs.readFileSync(file)
  fs.rmSync(file)
  const parts = []
  for (let at = 0; at < data.length; at += PART) {
    const part = Buffer.concat([HEAD, data.subarray(at, at + PART)])
    const name = `${path.basename(file, path.extname(file))}.${parts.length}.bin`
    fs.writeFileSync(path.join(path.dirname(file), name), part)
    parts.push({ name, bytes: part.length })
  }
  return parts
}

// The .wav files under `dir` as Ogg Vorbis, about a tenth of the size, under the names they had (the mixer goes by what's
// in a file). Each is kept by its hash, so the next build only encodes what changed. Resolves to how many there were, or
// -1 with no ffmpeg.
async function shrinkSounds (dir) {
  const wavs = fs.readdirSync(dir, { recursive: true }).filter((f) => /\.wav$/i.test(f)).map((f) => path.join(dir, f))
  if (!wavs.length) return 0
  if (!L.onPath('ffmpeg')) return -1
  const cache = path.join(L.creelHome(), 'ogg')
  fs.mkdirSync(cache, { recursive: true })
  const same = new Map()  // (its hash: the files with that sound, since a game often has one under several names)
  for (const f of wavs) {
    const hash = crypto.createHash('sha256').update(fs.readFileSync(f)).digest('hex')
    same.set(hash, [...(same.get(hash) || []), f])
  }
  const queue = [...same]
  const work = async () => {
    for (let next = queue.pop(); next; next = queue.pop()) {
      const [hash, files] = next
      const ogg = path.join(cache, hash + '.ogg')
      if (!fs.existsSync(ogg)) {
        const part = ogg.replace(/ogg$/, 'part.ogg')
        const code = await new Promise((resolve) => spawn('ffmpeg', ['-v', 'error', '-y', '-i', files[0], '-map_metadata', '-1', '-c:a', 'libvorbis', '-q:a', '4', part], { stdio: 'ignore' }).on('close', resolve).on('error', () => resolve(127)))
        if (code !== 0) continue  // (one it can't read stays as it is)
        fs.renameSync(part, ogg)
      }
      for (const f of files) fs.copyFileSync(ogg, f)
    }
  }
  await Promise.all(os.cpus().map(work))
  return wavs.length
}

// Lobster and the program (dev/compiled_lobster) compiled and linked into <out>/game.js, .wasm and .data, with `files`
// packed at the root. What was compiled stays beside Lobster's sources for the next build; the makefile doesn't see a
// header change, so another Lobster or Emscripten starts over. quick: the program and the link
// at -O1, about half the time, for trying a change (a first build is always whole). Resolves to true, or false with the reason in the log.
async function compile (em, lsrc, files, out, log, quick) {
  const dir = path.join(lsrc, 'dev', 'emscripten')
  const stamp = path.join(dir, '.creel-web')
  const version = fs.existsSync(path.join(em.bin, 'emscripten-version.txt')) ? fs.readFileSync(path.join(em.bin, 'emscripten-version.txt'), 'utf8').trim() : ''
  const built = `${L.lobsterCommit(path.join(lsrc, 'bin', 'lobster'))} ${version}\n`
  const make = (args) => L.step('make', ['-C', dir, ...args], null, log, em.env)
  const whole = !fs.existsSync(stamp) || fs.readFileSync(stamp, 'utf8') !== built
  if (whole) {
    fs.rmSync(stamp, { force: true })
    if (await make(['clean'])) return false
  }
  // Lobster's own flags, but for the page, the debugging, the memory (a tab may use up to 4 GB) and how gl.frame waits:
  // the browser holds the program's stack (JSPI, in every browser since 2026), where Asyncify would rewrite every
  // function to do it, which takes a big game's build more than 15 GB.
  const flags = ['-sWASM=1', '-sUSE_WEBGL2=1', '-sFULL_ES3=1', '-sALLOW_MEMORY_GROWTH=1', '-sMAXIMUM_MEMORY=4GB', '-sSTACK_SIZE=8388608',
    '-sJSPI', '-sBINARYEN_IGNORE_IMPLICIT_TRAPS=1', '-sEXPORTED_RUNTIME_METHODS=FS,ENV,callMain',
    '--preload-file', `"${files}@/"`, '-o', `"${path.join(out, 'game.js')}"`]
  const args = ['-j' + os.cpus().length, 'cpp', 'EFLAGS=' + flags.join(' ')]
  if (await make(quick && !whole ? [...args, 'OPTLEVEL=-O1 -DNDEBUG'] : args)) return false
  fs.writeFileSync(stamp, built)
  return true
}

module.exports = { findEmscripten, webPath, webConfig, page, split, shrinkSounds, compile }
