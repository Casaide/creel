#!/usr/bin/env node
// npm's prepare step: records the commit Creel was installed from in .creel-commit, since npm keeps no record of it for
// a global install from GitHub (creel update and creel doctor read it). Only in a clone that is Creel's own.
'use strict'
const fs = require('fs')
const path = require('path')
const { spawnSync } = require('child_process')
const root = path.resolve(__dirname, '..')
const top = spawnSync('git', ['-C', root, 'rev-parse', '--show-toplevel'], { encoding: 'utf8' })
if (top.status === 0 && fs.realpathSync(top.stdout.trim()) === fs.realpathSync(root)) {
  const r = spawnSync('git', ['-C', root, 'rev-parse', 'HEAD'], { encoding: 'utf8' })
  if (r.status === 0) fs.writeFileSync(path.join(root, '.creel-commit'), r.stdout.trim() + '\n')
}
