// The creel command, run as a person would (#264): a new game, its check and tests, addons, the doctor. Run by
// check.sh: LOBSTER=<lobster> node bin/test/test.js
'use strict'
const fs = require('fs')
const os = require('os')
const path = require('path')
const { spawnSync } = require('child_process')

const creel = path.resolve(__dirname, '..', 'creel.js')
let passed = 0
let failed = 0
function check (ok, what) {
  if (ok) passed++
  else { failed++; console.log('FAIL: ' + what) }
}
const run = (args, cwd) => {
  const r = spawnSync(process.execPath, [creel].concat(args), { cwd, encoding: 'utf8', env: process.env })
  return { code: r.status, out: (r.stdout || '') + (r.stderr || '') }
}

const tmp = fs.mkdtempSync(path.join(os.tmpdir(), 'creel-cli-'))
let r = run(['new', 'Bad Name'], tmp)
check(r.code === 2, 'a game\'s name is checked')
r = run(['new', 'skiff'], tmp)
const game = path.join(tmp, 'skiff')
check(r.code === 0 && fs.existsSync(path.join(game, 'creel.json')) && fs.existsSync(path.join(game, '.mcp.json')) && fs.existsSync(path.join(game, 'src', 'hooks', 'active.lobster')), 'new makes a game (' + r.out + ')')
r = run(['new', 'skiff'], tmp)
check(r.code === 2 && /not empty/.test(r.out), 'and won\'t write over one')
const cfg = JSON.parse(fs.readFileSync(path.join(game, 'creel.json'), 'utf8'))
check(path.resolve(game, cfg.creel) === path.resolve(__dirname, '..', '..'), 'creel.json points at this Creel')
r = run(['check'], path.join(game, 'src'))
check(r.code === 0 && /mcp_server.lobster: compiles/.test(r.out) && /test_game: 1 passed, 0 failed/.test(r.out), 'check compiles the new game and runs its test, from a folder inside it (' + r.out.slice(-400) + ')')
check(Object.keys(cfg.addons).length === 0 && !/rts-kit|visibility/.test(fs.readFileSync(path.join(game, 'src', 'sim_modules.lobster'), 'utf8')), 'a new game is core alone: no addon in its sim')
r = run(['new', 'keep', '--template', 'rts'], tmp)
const rts = JSON.parse(fs.readFileSync(path.join(tmp, 'keep', 'creel.json'), 'utf8'))
check(r.code === 0 && rts.addons['rts-kit'] && rts.addons.visibility, '--template rts takes the RTS kit and fog (' + JSON.stringify(rts.addons) + ')')
r = run(['check'], path.join(tmp, 'keep'))
check(r.code === 0 && /test_game: 1 passed, 0 failed/.test(r.out), 'and compiles and passes its test (' + r.out.slice(-300) + ')')
r = run(['new', 'odd', '--template', 'nope'], tmp)
check(r.code === 2 && /no template "nope"/.test(r.out), 'a template that isn\'t there')
r = run(['test', 'nope'], game)
check(r.code === 1 && /no such suite/.test(r.out), 'a suite that isn\'t there')
r = run(['add', 'fog-look'], game)
const after = JSON.parse(fs.readFileSync(path.join(game, 'creel.json'), 'utf8'))
check(r.code === 0 && after.addons['fog-look'] && after.addons.visibility, 'add takes what an addon requires too (' + JSON.stringify(after.addons) + ')')
r = run(['add', 'synth'], game)
check(r.code === 0 && /import from ".*addons\/synth"/.test(r.out), 'and says the import line of one that lives in its folder')
r = run(['add', 'nope'], game)
check(r.code === 2, 'an addon that isn\'t there')
r = run(['addons'], game)
check(r.code === 0 && /synth 0\.1\.0 \(used\)/.test(r.out) && /rts-kit/.test(r.out), 'addons lists them, and which the game uses')
r = run(['doctor'], game)
check(r.code === 0 && /game: skiff/.test(r.out) && /lobster: /.test(r.out), 'doctor')
// a pack, zipped
const pk = path.join(game, 'mods', 'tiny')
fs.mkdirSync(path.join(pk, 'data'), { recursive: true })
fs.writeFileSync(path.join(pk, 'pack.json'), JSON.stringify({ id: 'tiny', name: 'Tiny', version: '0.1.0', data: 'data' }))
fs.writeFileSync(path.join(pk, 'data', 'rules.json'), '{"speed": 2}')
r = run(['pack', pk], game)
const zipFile = path.join(game, 'dist', 'packs', 'tiny-0.1.0.zip')
const zbytes = fs.existsSync(zipFile) ? fs.readFileSync(zipFile) : Buffer.alloc(0)
const eocd = zbytes.length >= 22 ? zbytes.readUInt16LE(zbytes.length - 12) : -1
check(r.code === 0 && /tiny@0\.1\.0: 2 files, content [0-9a-f]{16}/.test(r.out) && zbytes.readUInt32LE(0) === 0x04034b50 && eocd === 2, 'pack zips a pack with a content hash (' + r.out + ')')
const again = run(['pack', pk], game)
check(again.out.split('content ')[1] === r.out.split('content ')[1] && Buffer.compare(fs.readFileSync(zipFile), zbytes) === 0, 'the same files make the same zip')
fs.writeFileSync(path.join(pk, 'pack.json'), JSON.stringify({ id: 'Bad Id', version: 'one' }))
r = run(['pack', pk], game)
check(r.code === 1 && /"id"/.test(r.out) && /"version"/.test(r.out) && /"name"/.test(r.out), 'and says what pack.json needs')
// a build that runs on its own
r = run(['build', 'test_game.lobster'], game)
const dist = path.join(game, 'dist', 'skiff-' + ({ linux: 'linux', darwin: 'macos', win32: 'windows' })[process.platform])
check(r.code === 0 && fs.existsSync(path.join(dist, 'default.lpak')) && fs.existsSync(path.join(dist, 'run.sh')), 'build makes a pak beside Lobster (' + r.out.slice(-300) + ')')
const ran = spawnSync(path.join(dist, 'run.sh'), [], { encoding: 'utf8' })
check(/test_game: 1 passed, 0 failed/.test(ran.stdout + ran.stderr), 'and it runs from there (' + (ran.stdout + ran.stderr).slice(-200) + ')')
// signed packs: a key, a signature beside the zip, and what verify says
r = run(['keygen', 'mine'], game)
check(r.code === 0 && fs.existsSync(path.join(game, 'keys', 'mine.key')) && /\*\.key/.test(fs.readFileSync(path.join(game, 'keys', '.gitignore'), 'utf8')), 'keygen makes a key, kept out of git (' + r.out + ')')
check(run(['keygen', 'mine'], game).code === 2, 'and never writes over one')
run(['keygen', 'other'], game)
fs.writeFileSync(path.join(pk, 'pack.json'), JSON.stringify({ id: 'tiny', name: 'Tiny', version: '0.1.0', data: 'data' }))
r = run(['pack', pk, '--sign', path.join(game, 'keys', 'mine.key')], game)
check(r.code === 0 && /signed by [0-9a-f]{16}/.test(r.out) && fs.existsSync(zipFile + '.sig'), 'pack --sign signs it (' + r.out + ')')
r = run(['verify', zipFile, '--key', path.join(game, 'keys', 'mine.pub')], game)
check(r.code === 0 && /tiny@0\.1\.0: signed by [0-9a-f]{16} \(that key\), unchanged/.test(r.out), 'verify checks it (' + r.out + ')')
r = run(['verify', zipFile, '--key', path.join(game, 'keys', 'other.pub')], game)
check(r.code === 1 && /not that key/.test(r.out), 'and says when another key signed it')
const zb = fs.readFileSync(zipFile); zb[40] ^= 1; fs.writeFileSync(zipFile, zb)
r = run(['verify', zipFile], game)
check(r.code === 1 && /CHANGED/.test(r.out), 'and when the zip changed after (' + r.out + ')')
// a build for another OS: the same pak, that OS's Lobster
r = run(['build', 'test_game.lobster', '--target', 'windows'], game)
check(r.code === 2 && /lobster_for/.test(r.out), 'a build for another OS asks for its Lobster (' + r.out + ')')
const winDir = path.join(tmp, 'lobster-win')
fs.mkdirSync(winDir); fs.writeFileSync(path.join(winDir, 'lobster.exe'), 'MZ'); fs.writeFileSync(path.join(winDir, 'SDL2.dll'), 'MZ')
const cj = JSON.parse(fs.readFileSync(path.join(game, 'creel.json'), 'utf8'))
cj.lobster_for = { windows: path.join(winDir, 'lobster.exe') }
fs.writeFileSync(path.join(game, 'creel.json'), JSON.stringify(cj, null, 2))
r = run(['build', 'test_game.lobster', '--target', 'windows', '--zip'], game)
const wd = path.join(game, 'dist', 'skiff-windows')
check(r.code === 0 && ['default.lpak', 'lobster.exe', 'SDL2.dll', 'run.bat'].every((f) => fs.existsSync(path.join(wd, f))) && fs.existsSync(wd + '.zip'), 'with it, a Windows build and its zip (' + r.out + ')')
// Android: Lobster's project with the game in it, where Lobster's source is beside its binary (the APK needs an SDK)
const lobster = (process.env.LOBSTER || '~/Dev/lobster/bin/lobster').replace(/^~\//, os.homedir() + '/')
if (fs.existsSync(path.resolve(path.dirname(lobster), '..', 'dev', 'android-project'))) {
  delete process.env.ANDROID_HOME; delete process.env.ANDROID_SDK_ROOT
  r = run(['build', '--target', 'android'], game)
  const ad = path.join(game, 'dist', 'skiff-android')
  const mk = fs.existsSync(path.join(ad, 'app', 'jni', 'Android.mk')) ? fs.readFileSync(path.join(ad, 'app', 'jni', 'Android.mk'), 'utf8') : ''
  const lp = (/^LOBSTER_PATH := (.*)$/m.exec(mk) || [])[1] || ''
  check(r.code === 0 && fs.existsSync(path.join(ad, 'app', 'src', 'main', 'assets', 'default.lpak')) && fs.statSync(path.join(ad, 'app', 'jni', 'compiled_lobster.cpp')).size > 1000 &&
    fs.existsSync(path.join(ad, 'app', 'jni', lp, 'src', 'vm.cpp')) && /applicationId "org\.creel\.skiff"/.test(fs.readFileSync(path.join(ad, 'app', 'build.gradle'), 'utf8')),
    'an Android project: the pak in its assets, the game as C++, Lobster found from it, the game\'s id (' + r.out.slice(-300) + ')')
}
r = run(['fly'], game)
check(r.code === 2 && /creel new/.test(r.out), 'an unknown command shows the help')
fs.rmSync(tmp, { recursive: true, force: true })
console.log('test_cli: ' + passed + ' passed, ' + failed + ' failed')
process.exit(failed ? 1 : 0)
