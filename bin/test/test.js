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
// #289: a new game uses the installed Creel: no "creel" in creel.json, no import from of Creel's folders, creel mcp in .mcp.json
check(cfg.creel === undefined && !/import from/.test(fs.readFileSync(path.join(game, 'src', 'sim_modules.lobster'), 'utf8')), 'a new game names no Creel of its own and imports Creel\'s modules by name')
check(JSON.parse(fs.readFileSync(path.join(game, '.mcp.json'), 'utf8')).mcpServers.skiff.command === 'creel', 'and its .mcp.json runs the installed creel')
r = run(['check'], path.join(game, 'src'))
check(r.code === 0 && /mcp_server.lobster +compiles/.test(r.out) && /test_game: 1 passed, 0 failed/.test(r.out), 'check compiles the new game and runs its test, from a folder inside it (' + r.out.slice(-400) + ')')
// #352: check says what it's doing as it goes (on stderr; a line as each starts when that isn't a terminal), and --json says nothing but JSON
r = spawnSync(process.execPath, [creel, 'check'], { cwd: game, encoding: 'utf8', env: process.env })
check(/compiling mcp_server\.lobster \(\d\/\d\)/.test(r.stderr) && /testing game \(1\/1\)/.test(r.stderr) && !/compiling|testing/.test(r.stdout), 'check shows its progress on stderr (' + r.stderr + ')')
r = spawnSync(process.execPath, [creel, 'check', '--json'], { cwd: game, encoding: 'utf8', env: process.env })
check(r.status === 0 && JSON.parse(r.stdout).ok && !/compiling|testing/.test(r.stderr), 'and --json has none (' + r.stderr + ')')
check(Object.keys(cfg.addons).length === 0 && !/import strategy|import visibility/.test(fs.readFileSync(path.join(game, 'src', 'sim_modules.lobster'), 'utf8')), 'a new game is core alone: no addon in its sim')
r = run(['new', 'keep', '--template', 'rts'], tmp)
const rts = JSON.parse(fs.readFileSync(path.join(tmp, 'keep', 'creel.json'), 'utf8'))
check(r.code === 0 && rts.addons.strategy && rts.addons.fog, '--template rts takes the strategy addon and fog (' + JSON.stringify(rts.addons) + ')')
r = run(['check'], path.join(tmp, 'keep'))
check(r.code === 0 && /test_game: 1 passed, 0 failed/.test(r.out), 'and compiles and passes its test (' + r.out.slice(-300) + ')')
r = run(['new', 'odd', '--template', 'nope'], tmp)
check(r.code === 2 && /no template "nope"/.test(r.out), 'a template that isn\'t there')
r = run(['test', 'nope'], game)
check(r.code === 1 && /no such suite/.test(r.out), 'a suite that isn\'t there')
r = run(['add', 'iso'], game)
const after = JSON.parse(fs.readFileSync(path.join(game, 'creel.json'), 'utf8'))
check(r.code === 0 && after.addons.iso && after.addons.strategy && after.addons.fog, 'add takes what an addon requires too (' + JSON.stringify(after.addons) + ')')
r = run(['add', 'audio-synth'], game)
check(r.code === 0 && /audio-synth in creel\.json/.test(r.out) && !/import from/.test(r.out), 'and needs no import line for one that lives in its folder')
fs.writeFileSync(path.join(game, 'src', 'tone.lobster'), 'import std\nimport audio.synth\nprint "synth reached"\n')
r = run(['lobster', 'tone.lobster'], game)
check(r.code === 0 && /synth reached/.test(r.out), 'creel lobster runs any program with Creel and the game\'s addons on the import path (' + r.out.slice(-300) + ')')
r = run(['lobster', '--compile-only', 'tone.lobster'], path.join(tmp))
check(r.code === 2 && /no creel\.json/.test(r.out), 'and needs a game')
r = run(['add', 'nope'], game)
check(r.code === 2, 'an addon that isn\'t there')
r = run(['addons'], game)
check(r.code === 0 && /audio-synth +0\.1\.0 \(used\)/.test(r.out) && /strategy/.test(r.out), 'addons lists them, and which the game uses')
// #293: a creel.json that still names an addon by its old name gets the new one, and check says so
const named = fs.readFileSync(path.join(game, 'creel.json'), 'utf8')
fs.writeFileSync(path.join(game, 'creel.json'), named.replace('"audio-synth"', '"synth"'))
r = run(['lobster', 'tone.lobster'], game)
check(r.code === 0 && /synth reached/.test(r.out), 'an addon by its old name is still on the import path (' + r.out.slice(-300) + ')')
r = run(['check'], game)
check(r.code === 0 && /addon synth is called audio-synth now/.test(r.out), 'and check says what it is called now (' + r.out.slice(-300) + ')')
fs.writeFileSync(path.join(game, 'creel.json'), named)
r = run(['doctor'], game)
check(r.code === 0 && /✔ skiff/.test(r.out) && /lobster +\S+ \((Creel's own|yours, from LOBSTER)\)/.test(r.out) && /✔ ready/.test(r.out), 'doctor (' + r.out + ')')
r = spawnSync(process.execPath, [creel, 'doctor'], { cwd: game, encoding: 'utf8', env: { ...process.env, LOBSTER: path.join(tmp, 'no-lobster') } })
check(r.status === 1 && /LOBSTER is .*no-lobster, which isn't there/.test(r.stdout) && /unset LOBSTER/.test(r.stdout), 'doctor says when $LOBSTER names nothing (' + r.stdout + ')')
r = spawnSync(process.execPath, [creel, 'doctor', '--json'], { cwd: game, encoding: 'utf8', env: { ...process.env, LOBSTER: path.join(tmp, 'no-lobster') } })
check(r.status === 1 && JSON.parse(r.stdout).ok === false && JSON.parse(r.stdout).game.name === 'skiff', 'and says it as JSON (' + r.stdout.slice(0, 300) + ')')
const git = (args, cwd) => spawnSync('git', ['-c', 'user.name=t', '-c', 'user.email=t@t', '-c', 'protocol.file.allow=always', '-c', 'init.defaultBranch=main'].concat(args), { cwd, encoding: 'utf8' })
// Lobster is Creel's own, never one a creel.json names (older games named one): doctor says so, --fix takes it
// out. A Lobster of your own is LOBSTER's alone, and doctor says plainly when it isn't the one Creel needs, with no git.
const yours = path.join(tmp, 'yours')
fs.mkdirSync(path.join(yours, 'bin'), { recursive: true })
fs.writeFileSync(path.join(yours, 'bin', 'lobster'), '#!/bin/sh\nexit 1\n', { mode: 0o755 })
git(['init', '-q'], yours); git(['add', '.'], yours); git(['-c', 'user.name=t', '-c', 'user.email=t@t', 'commit', '-qm', 'old'], yours)
const plain = fs.readFileSync(path.join(game, 'creel.json'), 'utf8')
fs.writeFileSync(path.join(game, 'creel.json'), JSON.stringify({ ...JSON.parse(plain), lobster: path.join(yours, 'bin', 'lobster') }, null, 2) + '\n')
r = run(['doctor'], game)
// (the Lobster used is Creel's own, or LOBSTER's when it's set, as when check.sh is run with one: never creel.json's)
const used = /✔ lobster +(\S+) \((?:Creel's own|yours, from LOBSTER)\)/.exec(r.out)
check(r.code === 1 && used && !used[1].endsWith(path.join('yours', 'bin', 'lobster')) && /no longer uses/.test(r.out) && /creel doctor --fix +takes the old "lobster" out of creel.json/.test(r.out), 'a creel.json "lobster" is ignored, and doctor says --fix takes it out (' + r.out + ')')
r = run(['doctor', '--fix'], game)
check(r.code === 0 && JSON.parse(fs.readFileSync(path.join(game, 'creel.json'), 'utf8')).lobster === undefined && /✔ ready/.test(r.out), 'doctor --fix takes it out (' + r.out + ')')
fs.writeFileSync(path.join(game, 'creel.json'), plain)
r = spawnSync(process.execPath, [creel, 'doctor'], { cwd: game, encoding: 'utf8', env: { ...process.env, LOBSTER: path.join(yours, 'bin', 'lobster') } })
check(/yours, from LOBSTER/.test(r.stdout) && /not the one Creel needs \(\w{8}\)/.test(r.stdout) && /unset LOBSTER +and Creel uses its own/.test(r.stdout) && !/git -C|checkout|cmake --build|rebuild/.test(r.stdout), 'your own Lobster that isn\'t the one Creel needs: said plainly, no git or build commands (' + r.stdout + ')')

// Lobster not set up (a fresh machine: no $LOBSTER, nothing in ~/Dev or Creel's home, no git or CMake on the PATH):
// doctor names what's missing and the fix, and a command that needs Lobster says what building it needs
const bare = { ...process.env, HOME: path.join(tmp, 'home'), CREEL_HOME: path.join(tmp, 'creel-home'), PATH: path.dirname(process.execPath), CREEL_NO_UPDATE_CHECK: '1' }
delete bare.LOBSTER
fs.mkdirSync(bare.HOME)
r = spawnSync(process.execPath, [creel, 'doctor'], { cwd: game, encoding: 'utf8', env: bare })
check(r.status === 1 && /lobster +not built yet/.test(r.stdout) && /git +not installed/.test(r.stdout) && /cmake +not installed/.test(r.stdout) && /creel doctor --fix/.test(r.stdout), 'doctor on a fresh machine: what\'s missing, and the fix (' + r.stdout + ')')
r = spawnSync(process.execPath, [creel, 'test'], { cwd: game, encoding: 'utf8', env: bare })
check(r.status === 2 && /building Lobster needs git and cmake/.test(r.stderr), 'a command that needs Lobster sets it up, or says what that needs (' + r.stderr + ')')
r = spawnSync(process.execPath, [creel, 'mcp'], { cwd: game, encoding: 'utf8', env: bare })
check(r.status === 2 && /creel doctor --fix/.test(r.stderr), 'creel mcp never builds (its client waits): it says how (' + r.stderr + ')')
r = spawnSync(process.execPath, [creel, 'test'], { cwd: game, encoding: 'utf8', env: { ...bare, CREEL_NO_SETUP: '1' } })
check(r.status === 2 && /CREEL_NO_SETUP/.test(r.stderr), 'CREEL_NO_SETUP: never builds (' + r.stderr + ')')

// #266: a bare game gets a capture by replay, and its MCP's tools from the command line
check(cfg.mcp.capture && cfg.mcp.capture.includes('replay:{replay}') && fs.existsSync(path.join(game, 'src', 'game_match.lobster')), 'a bare game captures by replay')
check(/gl\.window\("skiff"/.test(fs.readFileSync(path.join(game, 'src', 'main.lobster'), 'utf8')), 'its window has its name')
const scratch = fs.mkdtempSync(path.join(os.tmpdir(), 'creel-call-'))
const call = (args) => {
  const c = spawnSync(process.execPath, [creel, 'call'].concat(args), { cwd: game, encoding: 'utf8', env: { ...process.env, CREEL_SCRATCH: scratch } })
  return { code: c.status, out: (c.stdout || '') + (c.stderr || '') }
}
r = call(['start', '{"args":{"bodies":[[0,1,5000,5000,100,0,500]]}}', 'step', '{"ticks":20}', 'creel_bodies', 'viewer', '{"save":"run"}'])
check(r.code === 0 && /creel_step: \{"defeated":\[[0-9,]*\],"hash":\d+,"over":false,"started":true,"tick":20,"winner":-1\}/.test(r.out) && /"x":7000/.test(r.out) && fs.existsSync(path.join(scratch, 'run.html')),
  'call runs tools in turn on one sim, creel_ optional (' + r.out.slice(-400) + ')')
r = call(['step', '{"ticks":5}'])
check(r.code === 1 && /creel_step \(error\)/.test(r.out), 'a tool that fails makes call fail')
r = call(['start', '{oops'])
check(r.code === 2 && /aren't JSON/.test(r.out), 'args that aren\'t JSON are refused')
r = call(['list'])
check(r.code === 0 && /^capture: /m.test(r.out) && /^viewer: /m.test(r.out), 'call list names the tools')

// #289: a folder with only git's files in it takes a game; anything else is refused
fs.mkdirSync(path.join(tmp, 'gitted', '.git'), { recursive: true })
r = run(['new', 'gitted'], tmp)
check(r.code === 0 && fs.existsSync(path.join(tmp, 'gitted', 'creel.json')), 'new makes a game in a fresh git folder (' + r.out + ')')
fs.mkdirSync(path.join(tmp, 'busy'))
fs.writeFileSync(path.join(tmp, 'busy', 'notes.txt'), 'x')
r = run(['new', 'busy'], tmp)
check(r.code === 2 && /not empty \(notes\.txt\)/.test(r.out), 'a folder with other things in it is refused, naming them')
const origin = path.join(tmp, 'origin')
fs.mkdirSync(origin)
git(['init', '-q'], origin)
fs.writeFileSync(path.join(origin, 'a'), '1')
git(['add', 'a'], origin)
git(['commit', '-qm', 'one'], origin)
const follow = path.join(tmp, 'follow')
fs.mkdirSync(follow)
git(['init', '-q'], follow)
git(['submodule', 'add', '-q', '-b', 'main', origin, 'creel'], follow)
fs.writeFileSync(path.join(follow, 'creel.json'), JSON.stringify({ name: 'follow', creel: 'creel' }))
const was = git(['rev-parse', '--short=8', 'HEAD'], path.join(follow, 'creel')).stdout.trim()
fs.writeFileSync(path.join(origin, 'a'), '2')
git(['commit', '-qam', 'two'], origin)
const now = git(['rev-parse', '--short=8', 'HEAD'], origin).stdout.trim()
r = spawnSync(process.execPath, [creel, 'update'], { cwd: follow, encoding: 'utf8', env: { ...process.env, GIT_CONFIG_COUNT: '1', GIT_CONFIG_KEY_0: 'protocol.file.allow', GIT_CONFIG_VALUE_0: 'always' } })
check(r.status === 0 && r.stdout.includes(`updated Creel ${was}`) && r.stdout.includes(now) && /commit it in the game/.test(r.stdout), 'update takes a submodule to its main (' + r.stdout + r.stderr + ')')
r = spawnSync(process.execPath, [creel, 'update'], { cwd: follow, encoding: 'utf8', env: { ...process.env, GIT_CONFIG_COUNT: '1', GIT_CONFIG_KEY_0: 'protocol.file.allow', GIT_CONFIG_VALUE_0: 'always' } })
check(r.status === 0 && /up to date: Creel [\d.]+ at \w{8}/.test(r.stdout), 'and says when there\'s nothing new')

// #318: Creel installed by npm somewhere inside another git repo (nvm keeps npm's global folder inside its own clone):
// update reinstalls with npm and never runs git there
const nvm = path.join(tmp, 'nvm')
const npmCreel = path.join(nvm, 'versions', 'node', 'v1', 'lib', 'node_modules', 'creel')
fs.mkdirSync(path.dirname(npmCreel), { recursive: true })
fs.cpSync(path.join(__dirname, '..', '..'), npmCreel, { recursive: true, filter: (x) => !/[\\/]\.git$|[\\/]docs$|[\\/]examples$|[\\/]test-data$/.test(x) })
git(['init', '-q'], nvm); fs.writeFileSync(path.join(nvm, 'nvm.sh'), 'nvm\n'); git(['add', 'nvm.sh'], nvm); git(['-c', 'user.name=t', '-c', 'user.email=t@t', 'commit', '-qm', 'nvm'], nvm)
const nvmHead = git(['rev-parse', 'HEAD'], nvm).stdout.trim()
const fakeBin = path.join(tmp, 'fake-npm')
fs.mkdirSync(fakeBin)
fs.writeFileSync(path.join(fakeBin, 'npm'), `#!/bin/sh\necho "$@" > ${path.join(tmp, 'npm-args')}\n`, { mode: 0o755 })
const mainSha = 'abcdef0123456789abcdef0123456789abcdef01'
fs.writeFileSync(path.join(fakeBin, 'git'), `#!/bin/sh\ncase "$*" in *ls-remote*) echo "${mainSha}	refs/heads/main"; exit 0;; *pull*|*fetch*|*submodule*) echo "$@" >> ${path.join(tmp, 'git-writes')}; exit 1;; esac\nexec ${git(['--exec-path'], tmp).stdout.trim()}/git "$@"\n`, { mode: 0o755 })
r = spawnSync(process.execPath, [path.join(npmCreel, 'bin', 'creel.js'), 'update'], { cwd: tmp, encoding: 'utf8', env: { ...process.env, PATH: fakeBin + path.delimiter + process.env.PATH, CREEL_NO_UPDATE_CHECK: '1' } })
const npmArgs = fs.existsSync(path.join(tmp, 'npm-args')) ? fs.readFileSync(path.join(tmp, 'npm-args'), 'utf8') : ''
check(r.status === 0 && new RegExp(`install -g .*github:Casaide/creel#${mainSha} --prefix .*v1`).test(npmArgs) && !fs.existsSync(path.join(tmp, 'git-writes')) && git(['rev-parse', 'HEAD'], nvm).stdout.trim() === nvmHead,
  'update of an npm install inside another git repo runs npm, never git there (' + r.stdout + r.stderr + npmArgs + ')')
check(/installed the newest Creel: main at abcdef01/.test(r.stdout), 'and says what it installed, with no "unknown" (' + r.stdout + ')')
fs.rmSync(path.join(tmp, 'npm-args'))
r = spawnSync(process.execPath, [path.join(npmCreel, 'bin', 'creel.js'), 'update'], { cwd: tmp, encoding: 'utf8', env: { ...process.env, PATH: fakeBin + path.delimiter + process.env.PATH, CREEL_NO_UPDATE_CHECK: '1' } })
check(r.status === 0 && /up to date: Creel [\d.]+, main at abcdef01/.test(r.stdout) && !fs.existsSync(path.join(tmp, 'npm-args')), 'and once it has, it knows its commit: up to date, no reinstall (' + r.stdout + ')')

// #289: a vendored Creel, by choice: at a ref, as plain files, named in creel.json; the installed creel hands it the game
const upstream = path.join(tmp, 'upstream')
fs.mkdirSync(path.join(upstream, 'bin'), { recursive: true })
git(['init', '-q'], upstream)
const fake = (n) => fs.writeFileSync(path.join(upstream, 'bin', 'creel.js'), `process.stdout.write('vendored creel ${n}: ' + process.argv.slice(2).join(' ') + '\\n')\n`)
fake(1)
git(['add', '.'], upstream)
git(['commit', '-qm', 'one'], upstream)
git(['tag', 'v1'], upstream)
const v1 = git(['rev-parse', 'HEAD'], upstream).stdout.trim()
fake(2)
git(['commit', '-qam', 'two'], upstream)
const v2 = git(['rev-parse', 'HEAD'], upstream).stdout.trim()
const vg = path.join(tmp, 'vgame')
fs.mkdirSync(vg)
fs.writeFileSync(path.join(vg, 'creel.json'), JSON.stringify({ name: 'vgame', tests: {} }))
r = run(['vendor', 'v1', '--from', upstream], vg)
let vcfg = JSON.parse(fs.readFileSync(path.join(vg, 'creel.json'), 'utf8'))
check(r.code === 0 && vcfg.creel === 'vendor/creel' && vcfg.creel_vendored.commit === v1 && vcfg.creel_vendored.ref === 'v1' &&
  fs.existsSync(path.join(vg, 'vendor', 'creel', 'bin', 'creel.js')) && !fs.existsSync(path.join(vg, 'vendor', 'creel', '.git')), 'vendor keeps Creel at a tag in the game, as plain files (' + r.out + ')')
r = run(['test', 'game'], vg)
check(/vendored creel 1: test game/.test(r.out), 'and the installed creel hands the game\'s commands to it (' + r.out + ')')
r = run(['doctor'], vg)
check(/uses its own Creel at .*vendor.creel \(vendored: v1 at [0-9a-f]{12}\)/.test(r.out), 'doctor says which Creel the game uses (' + r.out + ')')
r = run(['update'], vg)
check(r.code === 0 && /already at/.test(r.out), 'update of a copy vendored at a tag: nothing new')
r = run(['vendor', 'main'], vg)
vcfg = JSON.parse(fs.readFileSync(path.join(vg, 'creel.json'), 'utf8'))
check(r.code === 0 && vcfg.creel_vendored.commit === v2 && vcfg.creel_vendored.from === upstream && new RegExp(`from ${v1.slice(0, 12)} to ${v2.slice(0, 12)}`).test(r.out), 'vendor moves it to another ref, from where it came (' + r.out + ')')
check(/vendored creel 2/.test(run(['run'], vg).out), 'and that copy runs the game from then on')
r = run(['vendor', 'nope'], vg)
check(r.code === 2 && /no nope in/.test(r.out) && JSON.parse(fs.readFileSync(path.join(vg, 'creel.json'), 'utf8')).creel_vendored.commit === v2, 'a ref that isn\'t there changes nothing')
fs.rmSync(path.join(vg, 'vendor'), { recursive: true })
r = run(['test'], vg)
check(r.code === 2 && /isn't there: creel vendor fetches it/.test(r.out), 'a vendored Creel that\'s missing is named, not passed over (' + r.out + ')')
r = run(['vendor', '--remove'], vg)
vcfg = JSON.parse(fs.readFileSync(path.join(vg, 'creel.json'), 'utf8'))
r = run(['test'], vg)
check(vcfg.creel === undefined && vcfg.creel_vendored === undefined && /no tests in creel\.json/.test(r.out), 'vendor --remove goes back to the installed Creel (' + r.out + ')')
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
check(r.code === 0 && fs.existsSync(path.join(dist, 'src', 'default.lpak')) && fs.existsSync(path.join(dist, 'src', 'lobster')) && fs.existsSync(path.join(dist, 'src', 'data', 'fonts')) && fs.existsSync(path.join(dist, 'run.sh')), 'build makes a pak beside Lobster, in the program\'s folder as in the game (' + r.out.slice(-300) + ')')
const ran = spawnSync(path.join(dist, 'run.sh'), [], { encoding: 'utf8' })
check(/test_game: 1 passed, 0 failed/.test(ran.stdout + ran.stderr), 'and it runs from there (' + (ran.stdout + ran.stderr).slice(-200) + ')')
// #369: a build keeps stack traces, so a crash on a player's machine names where
fs.writeFileSync(path.join(game, 'src', 'crash.lobster'), 'let xs = [1, 2]\nprint xs[5]\n')
r = run(['build', 'crash.lobster'], game)
const crashed = spawnSync(path.join(dist, 'run.sh'), [], { encoding: 'utf8' })
check(r.code === 0 && /VM error \(crash\.lobster:2\)/.test(crashed.stdout + crashed.stderr), 'a build\'s crash names its file and line (' + (crashed.stdout + crashed.stderr).slice(-200) + ')')
fs.rmSync(path.join(game, 'src', 'crash.lobster'))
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
check(r.code === 0 && ['src/default.lpak', 'src/lobster.exe', 'src/SDL2.dll', 'run.bat'].every((f) => fs.existsSync(path.join(wd, f))) && fs.existsSync(wd + '.zip'), 'with it, a Windows build and its zip (' + r.out + ')')
// #361: what ships beside the program's folder, launch arguments, and a macOS app that runs from a writable home
fs.mkdirSync(path.join(game, 'data'), { recursive: true }); fs.writeFileSync(path.join(game, 'data', 'map.json'), '{}')
fs.mkdirSync(path.join(game, 'src', 'baked'), { recursive: true }); fs.writeFileSync(path.join(game, 'src', 'baked', 'a.png'), 'png')
const macDir = path.join(tmp, 'lobster-mac')
fs.mkdirSync(macDir)
fs.writeFileSync(path.join(macDir, 'lobster'), '#!/bin/sh\necho "cwd $(pwd)"; echo "args $*"; ls ../data/map.json baked/a.png default.lpak && mkdir -p saves && echo hi > saves/one.txt\n')
cj.lobster_for.macos = path.join(macDir, 'lobster')
cj.ship = ['../data', 'baked']
cj.app = { title: 'Skiff & Sail', id: 'com.example.skiff', args: ['lobby', "it's"] }
fs.writeFileSync(path.join(game, 'creel.json'), JSON.stringify(cj, null, 2))
r = run(['build', 'test_game.lobster', '--target', 'windows'], game)
check(r.code === 0 && fs.existsSync(path.join(wd, 'data', 'map.json')) && fs.existsSync(path.join(wd, 'src', 'baked', 'a.png')) && /lobster\.exe -- "lobby" "it's" %\*/.test(fs.readFileSync(path.join(wd, 'run.bat'), 'utf8')), 'ship takes what\'s beside the program\'s folder, where the game reads it, and the launcher passes app.args (' + r.out + ')')
cj.ship = ['../../elsewhere']
fs.writeFileSync(path.join(game, 'creel.json'), JSON.stringify(cj, null, 2))
r = run(['build', 'test_game.lobster', '--target', 'windows'], game)
check(r.code === 2 && /outside the game's folder/.test(r.out), 'but nothing outside the game (' + r.out + ')')
cj.ship = ['../data', 'baked']
fs.writeFileSync(path.join(game, 'creel.json'), JSON.stringify(cj, null, 2))
r = run(['build', 'test_game.lobster', '--target', 'macos', '--zip'], game)
const appDir = path.join(game, 'dist', 'skiff-macos', 'Skiff & Sail.app')
const res = path.join(appDir, 'Contents', 'Resources', 'skiff')
const plist = fs.existsSync(path.join(appDir, 'Contents', 'Info.plist')) ? fs.readFileSync(path.join(appDir, 'Contents', 'Info.plist'), 'utf8') : ''
check(r.code === 0 && /<key>CFBundleExecutable<\/key><string>skiff<\/string>/.test(plist) && /<string>com\.example\.skiff<\/string>/.test(plist) && /<string>Skiff &amp; Sail<\/string>/.test(plist) &&
  ['src/default.lpak', 'src/lobster', 'src/baked/a.png', 'data/map.json'].every((f) => fs.existsSync(path.join(res, f))) && fs.existsSync(path.join(game, 'dist', 'skiff-macos.zip')), 'a macOS build is an app with the game inside, and its zip (' + r.out + ')')
const fakeHome = path.join(tmp, 'mac-home')
fs.mkdirSync(fakeHome)
const launch = (n) => spawnSync(path.join(appDir, 'Contents', 'MacOS', 'skiff'), [n], { encoding: 'utf8', env: Object.assign({}, process.env, { HOME: fakeHome }) })
launch('first')
const where = path.join(fakeHome, 'Library', 'Application Support', 'com.example.skiff')
const log = () => fs.existsSync(path.join(where, 'last_run.log')) ? fs.readFileSync(path.join(where, 'last_run.log'), 'utf8') : ''
check(/cwd .*com\.example\.skiff\/src\n/.test(log()) && /args -- lobby it's first\n/.test(log()) && !/No such file/.test(log()) && fs.readFileSync(path.join(where, 'src', 'saves', 'one.txt'), 'utf8') === 'hi\n' &&
  !fs.existsSync(path.join(res, 'src', 'saves')) && fs.lstatSync(path.join(where, 'data')).isSymbolicLink(), 'the app runs the game from a writable home: what it ships read through links, what it writes kept there (' + log() + ')')
fs.rmSync(path.join(res, 'src', 'baked'), { recursive: true })
launch('again')
check(/args -- lobby it's again\n/.test(log()) && !fs.existsSync(path.join(where, 'src', 'baked')) && fs.existsSync(path.join(where, 'src', 'saves', 'one.txt')), 'and the next start drops links to what\'s gone, and keeps what it wrote (' + log() + ')')
delete cj.app; delete cj.ship
fs.writeFileSync(path.join(game, 'creel.json'), JSON.stringify(cj, null, 2))
// Android: Lobster's project with the game in it, where Lobster's source is beside its binary (the APK needs an SDK)
const lobster = require('../lobster.js').findLobster().path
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
// the web: what it needs is named, and the page's own parts (the build itself is .github/workflows/web.yml's)
if (fs.existsSync(path.resolve(path.dirname(lobster), '..', 'dev', 'emscripten'))) {
  const was = { ...process.env }
  Object.assign(process.env, { HOME: tmp, EMSDK: '', LOBSTER: lobster })
  process.env.PATH = was.PATH.split(path.delimiter).filter((d) => !fs.existsSync(path.join(d, 'em++'))).join(path.delimiter)
  r = run(['build', '--target', 'web'], game)
  check(r.code === 2 && /no Emscripten/.test(r.out) && /emsdk/.test(r.out), 'a web build without Emscripten says how to get it (' + r.out + ')')
  for (const k of Object.keys(process.env)) if (!(k in was)) delete process.env[k]
  Object.assign(process.env, was)
}
const web = require('../web.js')
check(web.webPath('../data') === '/data' && web.webPath('sounds') === '/sounds', 'a file is where the program looks for it from the browser\'s root')
const wc = web.webConfig({ root: game, name: 'skiff', web: { shape: '16:9', keep: ['save.sav', '../settings'] } })
check(wc.title === 'skiff' && wc.game.shape.join() === '16,9' && wc.game.keep.join() === '/save.sav,/settings' && fs.existsSync(wc.page), 'creel.json\'s "web", its defaults filled in')
let shapeWhy = ''
try { web.webConfig({ root: game, name: 'skiff', web: { shape: 'wide' } }) } catch (e) { shapeWhy = e.message }
check(/isn't a shape/.test(shapeWhy), 'and a shape that isn\'t one is refused')
check(web.page('<title>{{title}}</title>{{config}}', 'A & B', { name: '</script>$&' }) === '<title>A &amp; B</title>{"name":"\\u003c/script>$&"}', 'the page\'s title and settings can\'t break out of it')
const big = path.join(tmp, 'game.data')
fs.writeFileSync(big, Buffer.alloc(24 * 1024 * 1024 + 5, 7))
const parts = web.split(big)
check(parts.map((q) => q.name + ' ' + q.bytes).join() === 'game.0.bin 25165832,game.1.bin 13' && !fs.existsSync(big) && fs.readFileSync(path.join(tmp, 'game.1.bin')).toString('latin1') === 'creelweb' + '\x07'.repeat(5), 'its files are cut into parts a host takes')
if (spawnSync('ffmpeg', ['-version']).status === 0) {
  const snd = path.join(tmp, 'sounds')
  fs.mkdirSync(snd)
  const pcm = Buffer.alloc(44 + 8820)
  pcm.write('RIFF', 0); pcm.writeUInt32LE(36 + 8820, 4); pcm.write('WAVEfmt ', 8); pcm.writeUInt32LE(16, 16); pcm.writeUInt16LE(1, 20); pcm.writeUInt16LE(1, 22)
  pcm.writeUInt32LE(44100, 24); pcm.writeUInt32LE(88200, 28); pcm.writeUInt16LE(2, 32); pcm.writeUInt16LE(16, 34); pcm.write('data', 36); pcm.writeUInt32LE(8820, 40)
  for (let i = 0; i < 4; i++) fs.writeFileSync(path.join(snd, `shot_${i}.wav`), pcm)
  const shrink = spawnSync(process.execPath, ['-e', `require(${JSON.stringify(path.join(__dirname, '..', 'web.js'))}).shrinkSounds(${JSON.stringify(snd)}).then((n) => console.log(n))`], { encoding: 'utf8', env: { ...process.env, HOME: tmp } })
  check(shrink.stdout.trim() === '4' && fs.readdirSync(snd).every((f) => fs.readFileSync(path.join(snd, f)).toString('latin1', 0, 4) === 'OggS'), 'one sound under several names is shrunk under each (' + shrink.stderr.slice(0, 300) + ')')
}
r = run(['fly'], game)
check(r.code === 2 && /no command "fly"/.test(r.out) && /creel --help/.test(r.out), 'an unknown command says so, and where the list is')
r = run(['chek'], game)
check(r.code === 2 && /creel check +did you mean this\?/.test(r.out), 'and what was meant, when it\'s close (' + r.out + ')')
r = run(['--help'], game)
check(r.code === 0 && /new +Make a new game/.test(r.out), 'help lists the commands')
r = run(['check', '--nope'], game)
check(r.code === 2 && /no --nope flag/.test(r.out) && /creel check --help/.test(r.out), 'a flag that isn\'t there (' + r.out + ')')
r = run(['--version'], game)
check(r.code === 0 && /^creel \d+\.\d+\.\d+/.test(r.out) && /Lobster [0-9a-f]{8}/.test(r.out), '--version (' + r.out + ')')
r = run(['lint'], game)
check(r.code === 0 && /every file is in lobsterfmt's layout/.test(r.out) && /✔ clean/.test(r.out), 'lint: a new game is in lobsterfmt\'s layout with no warnings (' + r.out + ')')
fs.appendFileSync(path.join(game, 'src', 'test_game.lobster'), 'var  spare  =  1\n')
r = run(['lint', '--json'], game)
const lint = r.code === 1 ? JSON.parse(r.out) : {}
check(r.code === 1 && lint.unformatted.includes('test_game.lobster') && lint.warnings.some((w) => /spare/.test(w.warning) && w.file === 'test_game.lobster'), 'lint finds a file out of layout and a warning in the game\'s own file (' + r.out + ')')
r = run(['lint', '--fix'], game)
check(/var spare = 1/.test(fs.readFileSync(path.join(game, 'src', 'test_game.lobster'), 'utf8')), 'lint --fix writes the layout (' + r.out + ')')
fs.rmSync(tmp, { recursive: true, force: true })
console.log('test_cli: ' + passed + ' passed, ' + failed + ' failed')
process.exit(failed ? 1 : 0)
