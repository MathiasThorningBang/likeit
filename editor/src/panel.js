// The right panel on a markdown document, in tabs as on the board: Contents (toc.js) and
// Annotations (comments.js). Each hands this file its part; this file decides what shows.
// Contents is there from two headings on and is the tab a document opens on. Without it the
// panel is Annotations alone, shown while there are notes or block mode is on.
import { notesPanel, panelTabs, showButton, replaceKeepingEdit } from './notes-panel.js'

let tab = 'contents' // not remembered: every document opens on Contents
let hidden = false // the panel, hidden with its toggle; remembered
try { hidden = !!localStorage.getItem('notes-hidden') } catch {}
let contents = null // () => the Contents body, while the document has two headings or more
let annotations = { open: 0, total: 0, active: false, body: () => [] }
const layer = document.createElement('div') // holds the panel, or its show button while hidden
let shownTab = null

export function setContents(body) {
  contents = body
  renderPanel()
}

export function setAnnotations(next) {
  annotations = next
  renderPanel()
}

// A new note, a click on a passage or block mode shows Annotations, as a selected element
// shows Design on the board. It doesn't bring a hidden panel back.
export function showTab(id) {
  if (tab === id) return
  tab = id
  renderPanel()
}

function setHidden(value) {
  hidden = value
  try { localStorage.setItem('notes-hidden', value ? '1' : '') } catch {}
  renderPanel()
}

function renderPanel() {
  const current = contents ? tab : 'annotations'
  const something = !!contents || annotations.total > 0
  const show = !hidden && (something || annotations.active)
  document.body.classList.toggle('with-notes', show)
  let next = null
  if (show) {
    const tabs = contents ? panelTabs([['contents', 'Contents'], ['annotations', 'Annotations', annotations.open]], current, showTab) : null
    next = notesPanel({ open: annotations.open, onHide: () => setHidden(true), tabs },
      current === 'contents' ? contents() : annotations.body())
  } else if (hidden && something) {
    next = showButton(annotations.open, () => setHidden(false), contents ? 'Show panel' : 'Show annotations')
  }
  // Keep the list's scroll: a click in it redraws the panel. Another tab starts at the top.
  const scroll = current === shownTab ? layer.querySelector('.notes-body')?.scrollTop ?? 0 : 0
  shownTab = current
  if (!layer.isConnected) document.body.append(layer)
  replaceKeepingEdit(layer, ...(next ? [next] : []))
  const body = layer.querySelector('.notes-body')
  if (body) body.scrollTop = scroll
}
