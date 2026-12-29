// Code files (tokens.css, scripts, JSON) in their own tab: CodeEditorController.
// Swift sends the text with initCode and again with setCode when the file changes
// on disk; every edit goes back as contentChanged, saved like a note.
import { EditorView, basicSetup } from 'codemirror'
import { ChangeSet, EditorState } from '@codemirror/state'
import { HighlightStyle, syntaxHighlighting } from '@codemirror/language'
import { css } from '@codemirror/lang-css'
import { javascript } from '@codemirror/lang-javascript'
import { json } from '@codemirror/lang-json'
import { yaml } from '@codemirror/lang-yaml'
import { xml } from '@codemirror/lang-xml'
import { tags } from '@lezer/highlight'
import '@fontsource/geist-mono/400.css'
import '@fontsource/geist-mono/600.css'

const LANGUAGES = {
  css: () => css(), scss: () => css(), less: () => css(),
  js: () => javascript(), mjs: () => javascript(), cjs: () => javascript(),
  jsx: () => javascript({ jsx: true }),
  ts: () => javascript({ typescript: true }),
  tsx: () => javascript({ jsx: true, typescript: true }),
  json: () => json(),
  yml: () => yaml(), yaml: () => yaml(),
  xml: () => xml(),
}

// Colors are CSS variables in code.html, so dark mode follows the app.
const theme = [
  EditorView.theme({
    '&': { height: '100%', color: 'var(--color-foreground)', backgroundColor: 'var(--color-background)' },
    '&.cm-focused': { outline: 'none' },
    '.cm-scroller': { fontFamily: 'var(--font-mono)', fontSize: '14px', lineHeight: '1.6' },
    // Top room for the files sidebar's icon when it's minimized (8 + 28 px).
    '.cm-content': { padding: '48px 0 16px', caretColor: 'var(--color-foreground)' },
    '.cm-line': { padding: '0 24px 0 12px' },
    '.cm-cursor': { borderLeftColor: 'var(--color-foreground)' },
    '.cm-gutters': { color: 'var(--color-muted-foreground)', backgroundColor: 'var(--color-background)', border: 'none', paddingLeft: '12px' },
    '.cm-activeLine': { backgroundColor: 'color-mix(in srgb, var(--color-foreground) 3%, transparent)' },
    '.cm-activeLineGutter': { backgroundColor: 'transparent', color: 'var(--color-secondary-foreground)' },
    '&.cm-focused .cm-selectionBackground, .cm-selectionBackground, ::selection': {
      backgroundColor: 'color-mix(in srgb, var(--color-primary) 22%, transparent)',
    },
    '.cm-foldGutter span': { color: 'var(--color-muted-foreground)' },
  }),
  syntaxHighlighting(HighlightStyle.define([
    { tag: [tags.keyword, tags.operatorKeyword, tags.controlKeyword, tags.definitionKeyword, tags.moduleKeyword], color: 'var(--syn-keyword)' },
    { tag: [tags.propertyName, tags.attributeName], color: 'var(--syn-property)' },
    { tag: [tags.variableName, tags.definition(tags.variableName)], color: 'var(--color-foreground)' },
    { tag: [tags.string, tags.special(tags.string), tags.regexp], color: 'var(--syn-string)' },
    { tag: [tags.number, tags.bool, tags.null, tags.atom, tags.color, tags.unit], color: 'var(--syn-value)' },
    { tag: [tags.className, tags.tagName, tags.typeName], color: 'var(--syn-type)' },
    { tag: [tags.comment, tags.meta], color: 'var(--color-muted-foreground)', fontStyle: 'italic' },
  ])),
]

const post = (name, value) => window.webkit.messageHandlers[name].postMessage(value)
let view = null
let language = []
let crlf = false // CodeMirror counts and joins lines with \n: CRLF files get theirs back

const textOf = (state) => (crlf ? state.doc.toString().replaceAll('\n', '\r\n') : state.doc.toString())

function stateFor(text) {
  crlf = text.includes('\r\n')
  return EditorState.create({
    doc: text,
    extensions: [
      basicSetup,
      theme,
      language,
      EditorView.updateListener.of((update) => {
        if (update.docChanged) post('contentChanged', textOf(update.state))
      }),
    ],
  })
}

window.initCode = (text, ext) => {
  language = LANGUAGES[ext]?.() ?? []
  view = new EditorView({ parent: document.getElementById('code'), state: stateFor(text) })
  view.focus()
  post('editorReady', true)
}

// The file changed on disk (an agent, another app): show it, keeping the cursor where it
// fits. A new state clears the undo history, so ⌘Z can't bring the old text back.
window.setCode = (text) => {
  if (!view || text === textOf(view.state)) return
  const head = view.state.selection.main.head
  const scroll = view.scrollSnapshot()
  const before = view.state.doc.length
  view.setState(stateFor(text))
  const { length } = view.state.doc
  view.dispatch({
    selection: { anchor: Math.min(head, length) },
    effects: scroll.map(ChangeSet.of(length < before ? { from: length, to: before } : [], before)),
  })
}
