import * as esbuild from 'esbuild'
import { existsSync, mkdirSync, readdirSync, readFileSync, writeFileSync } from 'node:fs'

// Chart.js and the theme runtime are inlined into ```html preview iframes, and
// shipped as files for Swift to inject into opened .html documents.
// Chart.js comes wrapped in a function: the runtime runs it the first time a page uses
// window.Chart, so the many pages and frames that never do don't pay for it. It ends in `;`:
// PreviewRuntime joins it to the runtime, which starts with `(`, and would call it otherwise.
const web = '../Sources/likeit/Web'
mkdirSync(`${web}/vendor`, { recursive: true })
const chartSrc = `window.__mdChart = function () {\n${readFileSync('node_modules/chart.js/dist/chart.umd.min.js', 'utf8')}\n};\n`
writeFileSync(`${web}/vendor/chart.lazy.js`, chartSrc)
const runtimeSrc = readFileSync(`${web}/preview-runtime.js`, 'utf8')

// Geist as data: URL @font-face rules from the app's Fonts folder: preview iframes
// allow only data: fonts. PreviewRuntime builds the same rules for Swift.
const fontsDir = '../Sources/likeit/Fonts'
const fontFacesSrc = readdirSync(fontsDir).filter((f) => f.endsWith('.woff2')).sort().map((file) => {
  const [, weight] = file.match(/-latin-(\d+)-/)
  const family = file.startsWith('geist-mono') ? 'Geist Mono' : 'Geist'
  const data = readFileSync(`${fontsDir}/${file}`).toString('base64')
  return `@font-face{font-family:'${family}';font-weight:${weight};font-display:block;` +
    `src:url(data:font/woff2;base64,${data}) format('woff2')}`
}).join('')

// The packages' @font-face rules also list woff and ttf, which WKWebView never reads.
const woff2Only = { name: 'woff2-only', setup({ onLoad }) {
  onLoad({ filter: /node_modules.*\.css$/ }, ({ path }) => ({
    contents: readFileSync(path, 'utf8')
      .replace(/,\s*url\([^)]*\.(?:woff|ttf)\)\s*format\(['"](?:woff|truetype)['"]\)/g, ''),
    loader: 'css' }))
} }

// Every build keeps a metafile: its inputs are the packages THIRD_PARTY_NOTICES.md lists.
const inputs = []
async function build(options) {
  const { metafile } = await esbuild.build({ ...options, metafile: true })
  inputs.push(...Object.keys(metafile.inputs))
  // The pattern above fails silently if a package changes its syntax.
  for (const out of Object.keys(metafile.outputs).filter((f) => f.endsWith('.css'))) {
    if (/data:font\/(?:woff|ttf);/.test(readFileSync(out, 'utf8'))) throw new Error(`woff or ttf embedded in ${out}`)
  }
}

await build({
  entryPoints: ['src/main.js'],
  bundle: true,
  minify: true,
  format: 'iife',
  outfile: '../Sources/likeit/Web/editor.bundle.js',
  plugins: [woff2Only],
  define: {
    CHART_SRC: JSON.stringify(chartSrc),
    RUNTIME_SRC: JSON.stringify(runtimeSrc),
    FONT_FACES_SRC: JSON.stringify(fontFacesSrc),
  },
  loader: {
    '.woff': 'dataurl',
    '.woff2': 'dataurl',
    '.ttf': 'dataurl',
  },
})

// The .canvas page (CanvasController). Its tokens and Chart.js come from the
// injected runtime, so only its own code and fonts are bundled.
await build({
  entryPoints: ['src/canvas.js'],
  bundle: true,
  minify: true,
  format: 'iife',
  outfile: '../Sources/likeit/Web/canvas.bundle.js',
  plugins: [woff2Only],
  loader: { '.woff': 'dataurl', '.woff2': 'dataurl' },
})

// Mermaid, apart from the editor and canvas bundles: canvas.js (a card) and preview.js (the
// markdown tab) load it the first time there's a diagram.
await build({
  entryPoints: ['src/mermaid-cards.js'],
  bundle: true,
  minify: true,
  format: 'iife',
  outfile: '../Sources/likeit/Web/canvas-mermaid.js',
})

// Code files in their own tab (CodeEditorController): CodeMirror and Geist Mono.
await build({
  entryPoints: ['src/code.js'],
  bundle: true,
  minify: true,
  format: 'iife',
  outfile: '../Sources/likeit/Web/code.bundle.js',
  plugins: [woff2Only],
  loader: { '.woff': 'dataurl', '.woff2': 'dataurl' },
})

// The annotations panel beside a page in its own tab (HTMLViewerController, page-panel.html).
await build({
  entryPoints: ['src/page-panel.js'],
  bundle: true,
  minify: true,
  format: 'iife',
  outfile: '../Sources/likeit/Web/page-panel.bundle.js',
})

// Annotations on that page: injected into its own content world, with the CSS of the pins
// and the box as text for its shadow root.
await build({
  entryPoints: ['src/page-notes.js'],
  bundle: true,
  minify: true,
  format: 'iife',
  outfile: '../Sources/likeit/Web/preview-comments.js',
  loader: { '.css': 'text' },
})

// THIRD_PARTY_NOTICES.md (repo root, copied into the app by build.sh): each package in the
// bundles, plus Chart.js and the @kurkle/color it carries in chart.lazy.js, with its license text,
// and Sparkle.
const dirs = new Set(['node_modules/chart.js', 'node_modules/@kurkle/color'])
for (const input of inputs) {
  const dir = input.match(/^(?:\w+:)?(.*node_modules\/(?:@[^/]+\/)?[^/]+)\//)?.[1]
  if (dir) dirs.add(dir)
}
const notices = new Map() // one per name@version, though some sit in several node_modules
const missing = []
for (const dir of dirs) {
  const { name, version, license = 'not stated in its package.json' } =
    JSON.parse(readFileSync(`${dir}/package.json`, 'utf8'))
  if (notices.has(`${name}@${version}`)) continue
  const file = readdirSync(dir).sort().find((f) => /^(licen[cs]e|copying)(\.(md|txt))?$/i.test(f))
  if (!file) missing.push(name)
  const text = file ? '```text\n' + readFileSync(`${dir}/${file}`, 'utf8').trim() + '\n```'
    : `The package doesn't ship its license text; its package.json says ${license}.`
  // DOMPurify is MPL-2.0 OR Apache-2.0; its LICENSE file is the Apache one.
  const used = name === 'dompurify' ? `${license}, used under Apache-2.0` : license
  notices.set(`${name}@${version}`, `## ${name} ${version}\n\nLicense: ${used}\n\n${text}\n`)
}
// Sparkle, the app's updater, is a Swift package. Its LICENSE also covers the code it bundles
// (bsdiff, sais-lite, ed25519, SUSignatureVerifier). `swift build` checks it out.
const sparkle = JSON.parse(readFileSync('../Package.resolved', 'utf8')).pins.find((p) => p.identity === 'sparkle')
const sparkleFile = '../.build/checkouts/Sparkle/LICENSE'
if (!existsSync(sparkleFile)) throw new Error(`${sparkleFile} is missing: run \`swift build\` in the repo's root first`)
const sparkleLicense = readFileSync(sparkleFile, 'utf8').trim()
notices.set(`Sparkle@${sparkle.state.version}`,
  `## Sparkle ${sparkle.state.version}\n\nLicense: MIT, and those below\n\n\`\`\`text\n${sparkleLicense}\n\`\`\`\n`)
const sorted = [...notices].sort(([a], [b]) => a.localeCompare(b)).map(([, text]) => text)
writeFileSync('../THIRD_PARTY_NOTICES.md', '# Third-party notices\n\n' +
  'likeit includes the open source packages below. Generated by `editor/build.mjs`; ' +
  'don\'t edit by hand.\n\n' + sorted.join('\n'))

console.log('Built editor, canvas, canvas-mermaid, code, page-panel and page-notes bundles')
console.log(`Wrote THIRD_PARTY_NOTICES.md: ${notices.size} packages` +
  (missing.length ? `, no license text in ${missing.join(', ')}` : ''))
