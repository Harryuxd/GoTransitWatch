// Run from this folder with three@0.180.0, esbuild and playwright (Chromium).
const { chromium } = require('playwright')
const { buildSync } = require('esbuild')
const fs = require('node:fs')

async function render() {
  const bundle = buildSync({
    entryPoints: ['model.js'], bundle: true, write: false, loader: { '.png': 'dataurl' }
  })
  const browser = await chromium.launch({args: ['--enable-unsafe-swiftshader']})
  try {
    const page = await browser.newPage()
    await page.addScriptTag({content: bundle.outputFiles[0].text})
    for (const name of ['DoubleDecker', 'Coach']) {
      for (const kind of ['top', 'angle', 'front', 'marker', 'glb']) {
        const url = await page.evaluate(([name, kind]) => window.make(name === 'DoubleDecker', kind), [name, kind])
        const suffix = kind === 'glb' ? '.glb' : '-' + kind + '.png'
        fs.writeFileSync('GO' + name + suffix, Buffer.from(url.split(',')[1], 'base64'))
      }
    }
  } finally {
    await browser.close()
  }
}
render().catch(error => { console.error(error); process.exitCode = 1 })
