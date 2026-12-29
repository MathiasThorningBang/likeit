// Comments on passages of a markdown file (likeit/screens/comments/ on the app's board).
// Swift keeps them in the nearest board's .design/annotations.json, anchored to the text
// as the editor shows it: the quote, a little text on each side, and the source line as a
// hint. Highlights are decorations, so they never touch the markdown or the undo history.
import { $prose } from '@milkdown/utils'
import { Plugin, PluginKey } from '@milkdown/prose/state'
import { Decoration, DecorationSet } from '@milkdown/prose/view'
import { h, notesList, draftCard, pick, toCopy, shorten, flashCopied, pulsePhase, written } from './notes-panel.js'
import { setAnnotations, showTab } from './panel.js'
import './notes-panel.css'

const CONTEXT = 32 // characters of prefix and suffix kept with a quote
const key = new PluginKey('likeit-comments')

let comments = [] // this file's entries from annotations.json
let config = { folder: '', file: '', saved: true }
let view = null
let selected = null // id of the comment shown strong in text and panel
let draft = null // { anchor, el } while a note is being written, its card by the passage
let copyNext = null // ⌘Enter: the note to copy for the agent once Swift has saved it
let blockMode = false // A: a click comments on a whole paragraph
let hovered = null // block DOM under the pointer in block mode
const picked = new Set() // ⇧-clicked together, copied as one group
let showResolved = false

const post = (body) => window.webkit.messageHandlers.comments.postMessage(body)

// MARK: Text and anchors

// The document's text, textblocks joined by "\n", with the doc position of each text run.
function textOf(doc) {
  let text = ''
  const runs = [] // [index in text, doc position]
  doc.descendants((node, pos) => {
    if (!node.isTextblock) return true
    if (text) text += '\n'
    node.forEach((child, offset) => {
      if (!child.isText) return
      runs.push([text.length, pos + 1 + offset, child.text.length])
      text += child.text
    })
    return false
  })
  return { text, runs }
}

function positionOf({ runs }, index, end) {
  for (let i = runs.length - 1; i >= 0; i--) {
    const [start, pos, length] = runs[i]
    // An end index on a run's start belongs to the run before it.
    if (index > start || (index === start && !(end && i > 0 && runs[i - 1][0] + runs[i - 1][2] === index))) {
      return pos + Math.min(index - start, length)
    }
  }
  return runs[0]?.[1] ?? 0
}

// A position outside every run (beside an image or a footnote at a paragraph's edge) takes
// the nearest text: after it for a start, before it for an end.
function indexOf({ runs }, pos, end) {
  const run = end ? runs.findLast(([, at]) => at <= pos) : runs.find(([, at, length]) => at + length >= pos)
  if (!run) return null
  const [start, at, length] = run
  return start + Math.max(0, Math.min(pos - at, length))
}

function anchorFor(state, from, to) {
  const model = textOf(state.doc)
  let start = indexOf(model, from)
  let end = indexOf(model, to, true)
  if (start === null || end === null) return null
  // Trim, so a sloppy selection doesn't anchor on a space.
  while (start < end && /\s/.test(model.text[start])) start++
  while (end > start && /\s/.test(model.text[end - 1])) end--
  const quote = model.text.slice(start, end)
  if (!quote) return null
  return {
    quote,
    prefix: model.text.slice(Math.max(0, start - CONTEXT), start),
    suffix: model.text.slice(end, end + CONTEXT),
  }
}

// Every place the quote occurs, scored by how much of the prefix and suffix still match.
function locate(model, anchor) {
  const { text } = model
  const quote = anchor?.quote
  if (!quote) return null
  let best = null
  for (let at = text.indexOf(quote); at !== -1; at = text.indexOf(quote, at + 1)) {
    let score = 0
    const prefix = anchor.prefix ?? ''
    const suffix = anchor.suffix ?? ''
    while (score < prefix.length && text[at - 1 - score] === prefix[prefix.length - 1 - score]) score++
    let after = 0
    while (after < suffix.length && text[at + quote.length + after] === suffix[after]) after++
    if (!best || score + after > best.score) best = { at, score: score + after }
  }
  if (!best) return null
  return [positionOf(model, best.at, false), positionOf(model, best.at + quote.length, true)]
}

// MARK: Highlights

function decorate(state) {
  const model = textOf(state.doc)
  const found = new Map()
  const decorations = []
  for (const c of comments) {
    if (c.status === 'resolved') continue
    const range = locate(model, c.anchor)
    if (!range) continue
    found.set(c.id, range)
    const cls = 'md-comment' + (c.id === selected ? ' on' : '') + (picked.has(c.id) ? ' picked' : '')
    decorations.push(Decoration.inline(range[0], range[1], { class: cls, 'data-comment': c.id }))
    decorations.push(Decoration.widget(range[1], () => {
      const n = document.createElement('sup')
      n.className = 'md-comment-n' + (c.status === 'working' ? ' working' : '')
      if (c.status === 'working') n.style = pulsePhase()
      n.dataset.comment = c.id
      n.textContent = c.n
      return n
    }, { key: `n-${c.id}-${c.n}-${c.status}`, side: -1 }))
  }
  if (draft) {
    const range = locate(model, draft.anchor)
    if (range) decorations.push(Decoration.inline(range[0], range[1], { class: 'md-comment-draft' }))
  }
  return { decorations: DecorationSet.create(state.doc, decorations), found }
}

export const commentsPlugin = $prose(() => new Plugin({
  key,
  state: {
    init: (_, state) => decorate(state),
    apply: (tr, old, _, state) => (tr.docChanged || tr.getMeta(key) ? decorate(state) : old),
  },
  props: {
    decorations: (state) => key.getState(state).decorations,
    handleClick(editorView, _pos, event) {
      const id = event.target.closest?.('[data-comment]')?.dataset.comment
      const c = id && comments.find((a) => a.id === id)
      if (!c) return false
      if (!pick(picked, c, event)) return select(id, true), false
      selected = id
      redraw()
      return true // ⇧-click picks, it doesn't extend the selection
    },
  },
  view(editorView) {
    view = editorView
    // Edits can lose or find a passage; only then does the panel change.
    let found = ''
    return {
      update: () => {
        placeButton()
        const now = [...key.getState(view.state).found.keys()].join()
        if (now !== found) { found = now; renderAnnotations() }
      },
    }
  },
}))

// Highlights and panel again, after a change to the comments or what's selected.
const redraw = () => {
  view?.dispatch(view.state.tr.setMeta(key, true))
  renderAnnotations()
}
const foundRange = (id) => (view ? key.getState(view.state).found.get(id) : null)

// MARK: Selection button

const button = document.createElement('button')
button.type = 'button'
button.className = 'md-comment-button'
button.innerHTML = '<svg viewBox="0 0 24 24"><path d="M5 5h14v10H9l-4 4z"/></svg>Annotate <kbd>⌥⌘C</kbd>'
button.addEventListener('mousedown', (e) => e.preventDefault()) // keep the selection
button.addEventListener('click', () => commentOnSelection())

function placeButton() {
  const sel = view?.state.selection
  if (!view || !sel || sel.empty || draft || blockMode || !view.hasFocus() || sel.$from.parent.type.spec.code) {
    button.remove()
    return
  }
  const end = view.coordsAtPos(sel.to)
  const start = view.coordsAtPos(sel.from)
  document.body.append(button)
  const left = Math.max(8, Math.min((start.left + end.left) / 2 - button.offsetWidth / 2, innerWidth - button.offsetWidth - 8))
  button.style.left = `${left + scrollX}px`
  button.style.top = `${end.bottom + 10 + scrollY}px`
}

window.commentOnSelection = () => {
  if (!view) return
  const { from, to, empty } = view.state.selection
  if (empty) return
  const end = view.coordsAtPos(to)
  startDraft(anchorFor(view.state, from, to), end.left, end.bottom + 8, blockName(from))
}

const blockName = (pos) => view.state.doc.resolve(pos).parent.type.name.replace(/_/g, ' ')
const commentOnSelection = window.commentOnSelection

// The card where the note is written, at (x, y) in the window, as on the board.
function startDraft(anchor, x, y, label) {
  if (!anchor) return
  if (!config.saved) {
    post({ action: 'add', annotation: { anchor, note: '' } }) // Swift explains: save first
    return
  }
  // Another passage takes the open card, with its text and caret.
  const el = draft?.el ?? draftCard({
    onSave: (value, copy) => {
      const note = value.trim()
      const { anchor } = draft
      if (note) {
        post({ action: 'add', annotation: { anchor, note } })
        copyNext = copy ? { quote: anchor.quote, note } : null
        showTab('annotations')
      }
      closeDraft()
      view?.focus()
    },
    onClose: () => { closeDraft(); view?.focus() },
  })
  el.querySelector('.note-actions span').textContent = label
  const moved = !!draft
  draft = { anchor, el }
  blockMode = false
  document.body.classList.remove('md-comment-mode')
  setHovered(null)
  button.remove()
  // In the page, so it scrolls with the passage; clear of the panel.
  const right = document.body.classList.contains('with-notes') ? 300 : 0
  el.style.position = 'absolute'
  el.style.left = `${Math.max(8, Math.min(x - 16, innerWidth - right - 296)) + scrollX}px`
  el.style.top = `${Math.min(y, innerHeight - 160) + scrollY}px`
  if (!moved) document.body.append(el)
  redraw()
  el.querySelector('textarea').focus()
}

function closeDraft() {
  if (!draft) return
  draft.el.remove()
  draft = null
  redraw()
}

// A click elsewhere drops an empty card. A written one stays until it's saved or closed.
document.addEventListener('mousedown', (e) => {
  if (!draft || draft.el.contains(e.target) || written(draft.el)) return
  draft.el.remove()
  draft = null
  // Redraw after the click: redrawing replaces the buttons, the pressed one included.
  addEventListener('mouseup', () => setTimeout(redraw), { once: true, capture: true })
})

// MARK: Block mode (A)

function setBlockMode(on) {
  blockMode = on
  document.body.classList.toggle('md-comment-mode', on)
  if (!on) setHovered(null)
  if (on) view?.dom.blur()
  renderAnnotations()
  if (on) showTab('annotations')
}

function setHovered(el) {
  hovered?.classList.remove('md-comment-block')
  hovered = el
  hovered?.classList.add('md-comment-block')
}

// The textblock under the pointer, as a doc range and its DOM.
function blockAt(event) {
  const at = view?.posAtCoords({ left: event.clientX, top: event.clientY })
  if (!at) return null
  const $pos = view.state.doc.resolve(at.pos)
  for (let d = $pos.depth; d > 0; d--) {
    if (!$pos.node(d).isTextblock) continue
    const dom = view.nodeDOM($pos.before(d))
    return { from: $pos.start(d), to: $pos.end(d), dom: dom instanceof Element ? dom : null }
  }
  return null
}

document.addEventListener('mousemove', (e) => {
  if (!blockMode) return
  setHovered(blockAt(e)?.dom ?? null)
})

// Capture: the click must not place the caret or open a link.
document.addEventListener('mousedown', (e) => {
  if (!blockMode || !e.target.closest('.ProseMirror')) return
  e.preventDefault()
  e.stopPropagation()
  const block = blockAt(e)
  if (!block) return
  // Under the paragraph, so the card doesn't cover what it's about.
  const bottom = block.dom?.getBoundingClientRect().bottom ?? e.clientY
  startDraft(anchorFor(view.state, block.from, block.to), e.clientX, bottom + 8, blockName(block.from))
}, true)

const typing = () => {
  const el = document.activeElement
  return el && (el.isContentEditable || el.matches('textarea, input'))
}

// Plain ⌘C copies the notes while annotating (A); selected text stays the system's to copy.
const plainCopy = () => blockMode && !document.activeElement?.matches('textarea, input')
  && (view?.state.selection.empty ?? true) && !String(getSelection() ?? '')

document.addEventListener('keydown', (e) => {
  if (e.metaKey && e.altKey && !e.shiftKey && e.code === 'KeyC') {
    e.preventDefault()
    commentOnSelection()
  } else if (e.metaKey && (e.shiftKey || plainCopy()) && !e.altKey && e.code === 'KeyC' && toCopy(comments, picked).length) {
    e.preventDefault()
    copyForAgent(toCopy(comments, picked), document.querySelector('.likeit-notes .copy'))
  } else if (['Escape', 'a', 'A'].includes(e.key) && !e.metaKey && !e.ctrlKey && !e.altKey && !typing() && written(draft?.el)) {
    // They'd close or replace nothing now: back to the written note's box.
    e.preventDefault()
    draft.el.querySelector('textarea').focus()
  } else if (e.key === 'Escape' && (blockMode || picked.size)) {
    picked.clear()
    setBlockMode(false)
    redraw()
  } else if (e.key === 'Escape' && !e.defaultPrevented && view?.hasFocus()) {
    // Esc leaves the text, so A can start comment mode.
    view.dom.blur()
  } else if ((e.key === 'a' || e.key === 'A') && !e.metaKey && !e.ctrlKey && !e.altKey && !typing()) {
    e.preventDefault()
    setBlockMode(!blockMode)
  }
})

// MARK: Panel

let annotate = null // the Annotate (A) button on the page

const lineOf = (c) => c.anchor?.line
// Where a note is: its line and the passage, or that the passage is gone.
const whereOf = (c) => {
  const line = lineOf(c)
  if (c.status !== 'resolved' && view && !foundRange(c.id)) return `Text not found${line ? ` · near line ${line}` : ''}`
  return `${line ? `L${line} · ` : ''}“${shorten(c.anchor?.quote ?? '', 60)}”`
}

function list() {
  return notesList({
    list: comments, picked, showResolved, active: selected, whereOf,
    empty: 'Select text and press ⌥⌘C, or press A and click a paragraph.',
    openLink: (href) => window.webkit.messageHandlers.openLink.postMessage(href),
    onToggleResolved: () => { showResolved = !showResolved; renderAnnotations() },
    onClearPicked: () => { picked.clear(); redraw() },
    onClick: (c, e) => { if (pick(picked, c, e)) { selected = c.id; redraw() } else select(c.id, false) },
    onStatus: (c, status) => post({ action: status === 'resolved' ? 'resolve' : 'reopen', id: c.id }),
    onDelete: (c) => { picked.delete(c.id); post({ action: 'delete', id: c.id }) },
    onEdit: (c, note) => post({ action: 'edit', id: c.id, note }),
    others: config.others,
    onCopyAll: () => post({ action: 'copyAll' }),
    onCopy: copyForAgent,
  })
}

// The Annotate button, and the Annotations tab for the panel (panel.js).
function renderAnnotations() {
  const next = h('button', {
    class: 'notes-annotate' + (blockMode ? ' on' : ''), type: 'button', title: 'Annotate a paragraph (A)',
    onclick: () => setBlockMode(!blockMode),
  }, blockMode ? 'Click a paragraph' : 'Annotate', h('kbd', {}, blockMode ? 'Esc' : 'A'))
  if (annotate) annotate.replaceWith(next)
  else document.body.append(next)
  annotate = next
  setAnnotations({
    open: comments.filter((c) => c.status !== 'resolved').length,
    total: comments.length, active: blockMode, body: list,
  })
}

// From the text (scroll the row into view) or from the panel (scroll the text).
function select(id, fromText) {
  selected = id
  picked.clear()
  redraw()
  if (fromText) {
    showTab('annotations')
    document.querySelector(`.likeit-notes [data-note="${id}"]`)?.scrollIntoView({ block: 'nearest' })
  } else {
    document.querySelector(`.md-comment[data-comment="${id}"]`)?.scrollIntoView({ block: 'center', behavior: 'smooth' })
  }
}

// MARK: Copy for agent

function copyForAgent(list, button) {
  if (!list.length) return
  const lines = list.map((c) => {
    const where = lineOf(c) ? `${config.file}:${lineOf(c)}` : config.file
    return `${c.n}. ${where} · "${shorten(c.anchor?.quote ?? '', 120)}"\n   ${c.note}`
  })
  const what = list.length === 1 ? `annotation ${list[0].n}` : 'these annotations'
  const text = `Handle ${what} on ${config.file} from ${config.folder}/.design/annotations.json ` +
    `(id: ${list.map((c) => c.id).join(', ')}). Each has the passage it is on: "anchor.quote" as the editor ` +
    'shows it (markdown marks stripped), the text before and after it, and "anchor.line" as a best guess. ' +
    'An annotation is a question or a change: answer it or make the change in the file. When one is done, set its ' +
    '"status" to "resolved", "resolvedBy" to "agent" and add a short "reply" with your answer or what you changed.\n\n' +
    lines.join('\n')
  post({ action: 'copy', text, toast: list.length === 1 ? `Annotation ${list[0].n} copied for your agent` : `${list.length} annotations copied for your agent` })
  flashCopied(button)
}

// MARK: From Swift

window.setComments = (list, next) => {
  comments = list.sort((a, b) => a.n - b.n)
  config = next ?? config
  if (selected && !comments.some((c) => c.id === selected)) selected = null
  for (const id of picked) if (!comments.some((c) => c.id === id)) picked.delete(id)
  redraw()
  if (copyNext) {
    const saved = comments.findLast((c) => c.note === copyNext.note && c.anchor?.quote === copyNext.quote)
    copyNext = null
    if (saved) copyForAgent([saved])
  }
}
