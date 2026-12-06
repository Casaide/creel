// Where Lobster is, and Creel's own copy of it when there's none: the fork at LOBSTER_VERSION, cloned and built into
// ~/.creel/lobster (CREEL_HOME moves it) the first time a command needs it, with lobsterfmt beside it for creel lint.
// npm can't install Lobster (it's C++, built with CMake), so this is what makes `npm install -g` enough.
//
// Which Lobster a command uses, the first that's there:
//   1. $LOBSTER (always, even when it isn't there: it's what was asked for)
//   2. creel.json "lobster"
//   3. Creel's own (~/.creel/lobster/bin/lobster)
//   4. ~/Dev/lobster/bin/lobster (where Creel's docs used to say to build it)
//   5. lobster on the PATH
'use strict'
const fs = require('fs')
const os = require('os')
const path = require('path')
const { spawn, spawnSync } = require('child_process')
const { CREEL } = require('./imports.js')

const REPO = 'https://github.com/Drache93/lobster.git'
const EXE = process.platform === 'win32' ? '.exe' : ''
const home = (p) => (p && (p === '~' || p.startsWith('~/')) ? path.join(os.homedir(), p.slice(2)) : p)

const want = () => fs.readFileSync(path.join(CREEL, 'LOBSTER_VERSION'), 'utf8').trim()
const creelHome = () => path.resolve(home(process.env.CREEL_HOME || '~/.creel'))
const ownDir = () => path.join(creelHome(), 'lobster')
const ownBin = () => path.join(ownDir(), 'bin', 'lobster' + EXE)
const STAMP = '.creel-built'  // (in ownDir: the commit it was built at, written once the build is whole)

function onPath (name) {
  for (const dir of (process.env.PATH || '').split(path.delimiter)) {
    if (!dir) continue
    const f = path.join(dir, name + EXE)
    if (fs.existsSync(f) && fs.statSync(f).isFile()) return f
  }
  return null
}

// { path, from, found, own, passed: [{ path, from }] }: from is 'LOBSTER', 'creel.json', 'creel', '~/Dev/lobster' or 'PATH'.
// passed: places named but empty (a creel.json "lobster" that isn't there is passed over, and doctor says so).
function findLobster (named) {
  const passed = []
  if (process.env.LOBSTER) {
    const p = path.resolve(home(process.env.LOBSTER))
    return { path: p, from: 'LOBSTER', found: fs.existsSync(p), own: p === ownBin(), passed }
  }
  const tries = []
  if (named) tries.push([path.resolve(home(named)), 'creel.json'])
  tries.push([ownBin(), 'creel'])
  tries.push([path.join(os.homedir(), 'Dev', 'lobster', 'bin', 'lobster' + EXE), '~/Dev/lobster'])
  for (const [p, from] of tries) {
    if (fs.existsSync(p)) return { path: p, from, found: true, own: p === ownBin(), passed }
    if (from === 'creel.json') passed.push({ path: p, from })
  }
  const p = onPath('lobster')
  if (p) return { path: p, from: 'PATH', found: true, own: false, passed }
  return { path: ownBin(), from: 'creel', found: false, own: true, passed }
}

// The commit a Lobster was built from: Creel's own records it; a clone (bin/ beside dev/) has it in git.
function lobsterCommit (bin) {
  const root = path.resolve(path.dirname(bin), '..')
  const stamp = path.join(root, STAMP)
  if (fs.existsSync(stamp)) return fs.readFileSync(stamp, 'utf8').trim()
  if (!fs.existsSync(path.join(root, '.git'))) return null
  const r = spawnSync('git', ['-C', root, 'rev-parse', 'HEAD'], { encoding: 'utf8' })
  return r.status === 0 ? r.stdout.trim() : null
}

// How a Lobster's commit stands to LOBSTER_VERSION: 'same', 'newer' (it has it), 'other' (it doesn't), or 'unknown'.
function versionOf (bin) {
  const commit = lobsterCommit(bin)
  const w = want()
  if (!commit) return { commit: null, want: w, status: 'unknown' }
  if (commit === w) return { commit, want: w, status: 'same' }
  const root = path.resolve(path.dirname(bin), '..')
  const r = spawnSync('git', ['-C', root, 'merge-base', '--is-ancestor', w, commit], { encoding: 'utf8' })
  return { commit, want: w, status: r.status === 0 ? 'newer' : 'other' }
}

// lobsterfmt, beside a Lobster (or $LOBSTERFMT).
function findFmt (bin) {
  if (process.env.LOBSTERFMT) return path.resolve(home(process.env.LOBSTERFMT))
  return path.join(path.dirname(bin), 'lobsterfmt' + EXE)
}

// What building Lobster needs, each { name, found, how }: git, CMake, a C++ compiler, and on Linux the X11 and OpenGL
// headers SDL builds against. how: the command that gets it here.
function tools () {
  const mac = process.platform === 'darwin'
  const linux = process.platform === 'linux'
  const apt = (pkgs) => `sudo apt-get install ${pkgs}`
  const out = [
    { name: 'git', found: !!onPath('git'), how: mac ? 'xcode-select --install' : linux ? apt('git') : 'https://git-scm.com/downloads' },
    { name: 'cmake', found: !!onPath('cmake'), how: mac ? 'brew install cmake' : linux ? apt('cmake') : 'https://cmake.org/download/' },
    { name: 'C++ compiler', found: !!(onPath('c++') || onPath('clang++') || onPath('g++') || onPath('cl')), how: mac ? 'xcode-select --install' : linux ? apt('build-essential') : 'Visual Studio with C++' }
  ]
  if (linux) {
    const inc = ['/usr/include', '/usr/local/include']
    const has = (f) => inc.some((d) => fs.existsSync(path.join(d, f)))
    out.push({ name: 'X11 and OpenGL headers', found: has('X11/Xlib.h') && has('GL/gl.h'), how: apt('libx11-dev libxext-dev libxrandr-dev libxcursor-dev libxi-dev libxss-dev libxinerama-dev libgl-dev') })
  }
  return out
}

// Whether this OS can build Lobster with CMake: Lobster's CMake build is for macOS and Linux; Windows has its own
// Visual Studio project (dev/lobster/lobster.sln).
const canBuild = () => process.platform !== 'win32'

// Run a step, its output to the log; resolves to its exit code.
function step (cmd, args, cwd, log) {
  return new Promise((resolve) => {
    fs.appendFileSync(log, `\n$ ${[cmd].concat(args).join(' ')}${cwd ? `   (in ${cwd})` : ''}\n`)
    const fd = fs.openSync(log, 'a')
    const child = spawn(cmd, args, { cwd, stdio: ['ignore', fd, fd] })
    child.on('error', (e) => { fs.appendFileSync(log, String(e.message) + '\n'); resolve(127) })
    child.on('close', (code) => { fs.closeSync(fd); resolve(code === null ? 1 : code) })
  })
}

// Creel's own Lobster at LOBSTER_VERSION: cloned (or fetched), checked out, built with lobsterfmt. Takes a few minutes
// the first time. on(stage, text) reports each stage. Resolves to { ok, bin, log, why }.
async function setupLobster (on = () => {}) {
  const missing = tools().filter((t) => !t.found)
  if (!canBuild()) return { ok: false, why: 'windows' }
  if (missing.length) return { ok: false, why: 'tools', missing }
  const dir = ownDir()
  const w = want()
  fs.mkdirSync(path.join(creelHome(), 'logs'), { recursive: true })
  const log = path.join(creelHome(), 'logs', `lobster-${w.slice(0, 8)}-${new Date().toISOString().replace(/[:.]/g, '-')}.log`)
  fs.writeFileSync(log, `Creel's own Lobster at ${w}, in ${dir}\n`)
  const fail = (what) => ({ ok: false, why: 'step', what, log })
  const git = (args) => step('git', ['-C', dir].concat(args), null, log)
  fs.rmSync(path.join(dir, STAMP), { force: true })  // (half a build is no build)
  if (!fs.existsSync(path.join(dir, '.git'))) {
    on('clone', `getting Lobster from ${REPO.replace(/\.git$/, '')}`)
    fs.rmSync(dir, { recursive: true, force: true })
    fs.mkdirSync(path.dirname(dir), { recursive: true })
    if (await step('git', ['clone', '--filter=blob:none', '--no-checkout', REPO, dir], null, log)) return fail('git clone')
  }
  if (await git(['cat-file', '-e', w + '^{commit}'])) {
    on('fetch', 'fetching the newest Lobster')
    if (await git(['fetch', '--quiet', 'origin'])) return fail('git fetch')
  }
  on('checkout', `checking out ${w.slice(0, 8)}`)
  if (await git(['checkout', '--quiet', '--force', '--detach', w])) return fail(`git checkout ${w}`)
  const build = path.join(dir, 'dev', 'build')
  on('configure', 'configuring the build')
  if (await step('cmake', ['-S', path.join(dir, 'dev'), '-B', build, '-DCMAKE_BUILD_TYPE=Release'], null, log)) return fail('cmake')
  on('build', `compiling Lobster and lobsterfmt (${os.cpus().length} cores; a few minutes)`)
  if (await step('cmake', ['--build', build, '--config', 'Release', '--parallel', String(os.cpus().length), '--target', 'lobster', 'lobsterfmt'], null, log)) return fail('the build')
  if (!fs.existsSync(ownBin())) return fail(`the build (no ${ownBin()} came of it)`)
  fs.writeFileSync(path.join(dir, STAMP), w + '\n')
  return { ok: true, bin: ownBin(), log }
}

module.exports = { REPO, EXE, want, creelHome, ownDir, ownBin, findLobster, lobsterCommit, versionOf, findFmt, tools, canBuild, setupLobster, onPath }
