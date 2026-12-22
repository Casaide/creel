// A web build opened in Chrome (#359): node bin/test/web.js <dist/game-web> <picture.png>. It has to draw more than one
// colour with no error, and a file under "keep" has to be there after a reload (checked with a "keep" put in the page).
// Needs playwright-core, or playwright, and CHROME naming a browser where playwright has none of its own.
'use strict'
const fs = require('fs')
const http = require('http')
const path = require('path')
let chromium
try { chromium = require('playwright-core').chromium } catch (e) { chromium = require('playwright').chromium }

const [dir, png] = process.argv.slice(2)
const TYPES = { '.html': 'text/html', '.js': 'text/javascript', '.wasm': 'application/wasm' }
let failed = 0
const check = (ok, what) => { console.log((ok ? 'ok   ' : 'FAIL ') + what); if (!ok) failed++ }

const server = http.createServer((req, res) => {
  const name = new URL(req.url, 'http://x').pathname.replace(/\/$/, '/index.html')
  const file = path.join(dir, name)
  if (!fs.existsSync(file)) { res.statusCode = 404; return res.end() }
  res.setHeader('content-type', TYPES[path.extname(file)] || 'application/octet-stream')
  if (name === '/index.html') return res.end(fs.readFileSync(file, 'utf8').replace(/"keep":\[[^\]]*\]/, '"keep":["/kept"]'))
  fs.createReadStream(file).pipe(res)
})

async function main () {
  await new Promise((resolve) => server.listen(0, resolve))
  const browser = await chromium.launch({ executablePath: process.env.CHROME, args: ['--use-angle=swiftshader', '--enable-unsafe-swiftshader', '--ignore-gpu-blocklist'] })
  const page = await browser.newPage({ viewport: { width: 1280, height: 800 } })
  const errors = []
  page.on('pageerror', (e) => errors.push(e.message))
  const open = async () => {
    await page.goto(`http://localhost:${server.address().port}/`)
    await page.click('#play', { timeout: 60000 })
    await page.waitForTimeout(3000)
  }
  await open()
  const shot = await page.screenshot({ path: png })
  const colours = await page.evaluate(async (b64) => {
    const img = await createImageBitmap(await (await fetch('data:image/png;base64,' + b64)).blob())
    const c = new OffscreenCanvas(img.width, img.height).getContext('2d')
    c.drawImage(img, 0, 0)
    return new Set(new Uint32Array(c.getImageData(0, 0, img.width, img.height).data.buffer)).size
  }, shot.toString('base64'))
  check(colours > 2, `it draws (${colours} colours)`)
  await page.evaluate(() => { Module.FS.mkdir('/kept'); Module.FS.writeFile('/kept/save.sav', new Uint8Array([1, 2, 254, 255])) })
  await page.waitForTimeout(3000)
  await open()
  const kept = await page.evaluate(() => Module.FS.analyzePath('/kept/save.sav').exists && [...Module.FS.readFile('/kept/save.sav')].join())
  check(kept === '1,2,254,255', `a file it's told to keep is there after a reload (${kept})`)
  await page.evaluate(() => Module.FS.unlink('/kept/save.sav'))
  await page.waitForTimeout(3000)
  await open()
  check(!await page.evaluate(() => Module.FS.analyzePath('/kept/save.sav').exists), 'and one the game deletes stays deleted')
  check(errors.length === 0, `no errors (${errors.join('; ')})`)
  await browser.close()
  server.close()
  process.exitCode = failed ? 1 : 0
}
main()
