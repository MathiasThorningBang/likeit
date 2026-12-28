import { Crepe } from '@milkdown/crepe'
import { replaceAll } from '@milkdown/utils'
import { EditorView } from '@codemirror/view'
import { HighlightStyle, syntaxHighlighting } from '@codemirror/language'
import { tags } from '@lezer/highlight'
import { renderPreview, startPreviews, preloadMermaid } from './preview.js'
import { commentsPlugin } from './comments.js'
import { contentsPlugin } from './toc.js'
import '@milkdown/crepe/theme/common/style.css'
import '@milkdown/crepe/theme/frame.css'

// likeit design tokens: fonts, bundled offline via esbuild dataurl loader
import '@fontsource/geist/400.css'
import '@fontsource/geist/500.css'
import '@fontsource/geist/600.css'
import '@fontsource/geist/700.css'
import '@fontsource/geist-mono/400.css'
import '@fontsource/geist-mono/600.css'

// Grayscale code block theme on likeit tokens — replaces Crepe's default oneDark,
// which is a dark palette rendered on our light surface.
const codeTheme = [
  EditorView.theme({
    '&': { color: 'var(--color-foreground)', backgroundColor: 'transparent' },
    '.cm-content': { caretColor: 'var(--color-foreground)' },
    '.cm-cursor': { borderLeftColor: 'var(--color-foreground)' },
    '.cm-gutters': { color: 'var(--color-muted-foreground)', backgroundColor: 'transparent', border: 'none' },
    '.cm-activeLine, .cm-activeLineGutter': { backgroundColor: 'transparent' },
    '&.cm-focused .cm-selectionBackground, .cm-selectionBackground, ::selection': {
      backgroundColor: 'color-mix(in srgb, var(--color-primary) 22%, transparent)',
    },
  }),
  syntaxHighlighting(HighlightStyle.define([
    { tag: [tags.keyword, tags.operatorKeyword, tags.controlKeyword, tags.definitionKeyword, tags.moduleKeyword], fontWeight: '600' },
    { tag: [tags.string, tags.special(tags.string), tags.regexp], color: 'var(--color-secondary-foreground)' },
    { tag: [tags.comment, tags.meta], color: 'var(--color-muted-foreground)' },
    { tag: tags.heading, fontWeight: '600' },
  ])),
]

let crepe = null
let ready = false
let created = null

// YAML front matter (--- … --- at the top, as in skills) isn't markdown: Milkdown reads
// the closing --- as a heading underline. It's kept out of the editor, shown above the
// document as properties and written back untouched, blank lines after it included.
const FRONT_MATTER = /^---\r?\n[\s\S]*?\r?\n---[ \t]*(?:\r?\n|$)(?:[ \t]*\r?\n)*/
let frontMatter = ''

function splitFrontMatter(markdown) {
  frontMatter = FRONT_MATTER.exec(markdown)?.[0] ?? ''
  renderFrontMatter()
  return markdown.slice(frontMatter.length)
}

// `key: value` lines; an indented or unkeyed line continues the value before it.
function renderFrontMatter() {
  let el = document.getElementById('front-matter')
  if (!frontMatter) return el?.remove()
  if (!el) {
    el = document.createElement('dl')
    el.id = 'front-matter'
    document.getElementById('editor').before(el)
  }
  const fields = []
  for (const line of frontMatter.split(/\r?\n/).slice(1)) {
    if (/^---\s*$/.test(line)) break
    const field = /^([\w-]+):\s*(.*)$/.exec(line)
    if (field) fields.push([field[1], field[2]])
    else if (fields.length && line.trim()) fields.at(-1)[1] += ' ' + line.trim()
  }
  el.replaceChildren(...fields.flatMap(([key, value]) => {
    const dt = document.createElement('dt')
    const dd = document.createElement('dd')
    dt.textContent = key
    dd.textContent = value.replace(/^(['"])(.*)\1$/, '$2').replace(/^[>|]-?\s*/, '')
    return [dt, dd]
  }))
}

// Called from Swift once the page has loaded.
window.initEditor = async (markdown, baseHref) => {
  // Make relative image paths resolve against the document's folder (served via mdfile:// scheme).
  if (baseHref) {
    const base = document.createElement('base')
    base.href = baseHref
    document.head.appendChild(base)
  }
  const mermaid = preloadMermaid(markdown)

  crepe = new Crepe({
    root: document.getElementById('editor'),
    defaultValue: splitFrontMatter(markdown),
    featureConfigs: {
      [Crepe.Feature.CodeMirror]: {
        theme: codeTheme,
        // ```html and ```mermaid blocks show rendered; the toggle reveals the source.
        renderPreview,
        previewOnlyByDefault: true,
        previewToggleText: (previewOnly) => (previewOnly ? 'Edit' : 'Hide code'),
        previewLabel: 'Preview',
        onCopy: flashCopyButton,
      },
    },
  })

  crepe.on((listener) => {
    listener.markdownUpdated((_ctx, md, prev) => {
      retagPathCode()
      if (!ready || md === prev) return
      window.webkit.messageHandlers.contentChanged.postMessage(frontMatter + md)
    })
  })

  crepe.editor.use(commentsPlugin).use(contentsPlugin)
  startPreviews(document.getElementById('editor'))
  created = crepe.create()
  await created
  settleQuietly()
  retagPathCode()
  await mermaid
  // Swift keeps this web view hidden until the editor has rendered.
  window.webkit.messageHandlers.editorReady.postMessage(true)
}

// A code block's Copy says it worked for a moment. Crepe's onCopy doesn't name the
// button, and the button is Vue's to render, so the label is swapped in CSS (.copied).
let copyButton = null
document.addEventListener('click', (e) => {
  copyButton = e.target.closest?.('.milkdown-code-block .copy-button') ?? copyButton
}, true)

function flashCopyButton() {
  const button = copyButton
  if (!button) return
  clearTimeout(button.copiedTimer)
  button.classList.add('copied')
  button.copiedTimer = setTimeout(() => button.classList.remove('copied'), 1500)
}

// Called from Swift when the file changed on disk. Re-creating the state (flush)
// clears undo history, so ⌘Z can't bring the old text back.
window.setMarkdown = async (markdown) => {
  if (!created) return
  await created
  settleQuietly()
  crepe.editor.action(replaceAll(splitFrontMatter(markdown), true))
  retagPathCode()
}

// Milkdown reports changes 200 ms late, and right after (re)loading Crepe adjusts
// the document itself (list spacing, a trailing paragraph). Neither that nor an
// update still in flight from before a reload may reach Swift as an edit, or
// merely opening a file would rewrite it.
function settleQuietly() {
  ready = false
  setTimeout(() => { ready = true }, 500)
}

// Cmd+click on a link or a path-like inline code span opens it externally (handled by Swift).
const PATH_RE = /^(~\/|\.\.?\/|\/)/

// Tag path-like inline code spans so CSS can show the Cmd-held affordance on them only.
// Code blocks render via CodeMirror (no <code> element), so this matches inline code only.
function retagPathCode() {
  for (const code of document.querySelectorAll('#editor code')) {
    code.classList.toggle('path-code', PATH_RE.test(code.textContent.trim()))
  }
}

// Capture phase: run before ProseMirror's own click handling so we can hijack Cmd+clicks.
document.addEventListener('click', (e) => {
  if (!e.metaKey) return

  const link = e.target.closest('a[href]')
  const code = link ? null : e.target.closest('code')
  let target = null
  if (link) {
    // Raw attribute, not .href — the <base> tag would mangle ~/ paths.
    target = link.getAttribute('href')
  } else if (code && PATH_RE.test(code.textContent.trim())) {
    target = code.textContent.trim()
  }
  if (!target) return

  e.preventDefault()
  e.stopPropagation()
  window.webkit.messageHandlers.openLink.postMessage(target)
}, true)

const setCmdHeld = (held) => document.body.classList.toggle('cmd-held', held)
window.addEventListener('keydown', (e) => { if (e.key === 'Meta') setCmdHeld(true) })
window.addEventListener('keyup', (e) => { if (e.key === 'Meta') setCmdHeld(false) })
window.addEventListener('blur', () => setCmdHeld(false))
