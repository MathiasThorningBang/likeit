// The annotations beside an .html file in its own tab, in a web view of their own
// (HTMLViewerController): the board's list (notes-panel.js). The page keeps which note is
// active and picked (page-notes.js), so a click here goes there through Swift and comes back
// in setPanel. A note being edited is held here, and by Swift should this page reload or the
// tab go to another page and back.
import { h, notesList, notesPanel, toCopy, shorten, agentPrompt, flashCopied, copyable, restoreEdit, dropEdit, replaceKeepingEdit, pageKey } from './notes-panel.js'
import './notes-panel.css'

const post = (message) => window.webkit.messageHandlers.pagePanel.postMessage(message)
const layer = document.body.appendChild(h('div'))

let state = { page: null, folder: '', frame: '', notes: [], on: false, active: null, picked: [] }
let showResolved = false

const own = () => state.notes.filter((n) => n.frame === state.frame)

// Open notes elsewhere in the file, for Copy all.
function others() {
  const rest = state.notes.filter((n) => n.frame !== state.frame && copyable(n))
  return { count: rest.length, files: [...new Set(rest.map((n) => n.file ?? n.frame))] }
}

const whereOf = (note) => {
  const el = note.element ?? {}
  return [el.dataId ? `[data-id="${el.dataId}"]` : el.tag, el.text ? `“${shorten(el.text, 40)}”` : null].filter(Boolean).join(' · ')
}

function copyForAgent(list, button) {
  if (!list.length) return
  post({ action: 'copy', ...agentPrompt(list, state.folder) })
  flashCopied(button)
}

const editNote = (note, text) => post({ action: 'edit', id: note.id, note: text })
const keepEdit = (edit) => post({ action: 'editDraft', page: state.page, draft: edit })

function render() {
  const list = own()
  const open = list.filter((n) => n.status !== 'resolved').length
  const scroll = layer.querySelector('.notes-body')?.scrollTop ?? 0
  replaceKeepingEdit(layer, notesPanel({ open, onHide: () => post({ action: 'hidePanel' }) }, notesList({
    list, picked: new Set(state.picked), showResolved, active: state.active, whereOf,
    empty: 'Press A and click an element to leave a note for your agent.',
    openLink: (href) => post({ action: 'openLink', href }),
    onToggleResolved: () => { showResolved = !showResolved; render() },
    onClearPicked: () => post({ action: 'clearPicked' }),
    onClick: (note, e) => post({ action: 'select', id: note.id, shift: e.shiftKey }),
    onStatus: (note, status) => post({ action: status === 'resolved' ? 'resolve' : 'reopen', id: note.id }),
    onDelete: (note) => post({ action: 'delete', id: note.id }),
    onEdit: editNote,
    onKeepEdit: keepEdit,
    others: others(),
    onCopyAll: () => post({ action: 'copyAll' }),
    onCopy: copyForAgent,
  })))
  layer.querySelector('.notes-body').scrollTop = scroll
}

// An edit from before this page reloaded, or from the last time the tab showed its page.
function restoreEditing(saved) {
  const note = own().find((n) => n.id === saved.id && n.status !== 'working')
  // Deleted, or the agent's now: the note can't change any more.
  if (!note) return keepEdit(null)
  const edit = restoreEdit(note, saved, editNote, keepEdit)
  if (!edit) return
  // A resolved note is behind Show resolved: its box mustn't come back out of sight.
  if (note.status === 'resolved') showResolved = true
  render()
  if (saved.focused) {
    edit.input.scrollIntoView({ block: 'nearest' })
    edit.input.focus()
  }
  edit.keep()
}

// What changed, from Swift; `edit` comes with a new page, `reveal` is a note to bring into view.
window.setPanel = ({ edit, reveal, ...next }) => {
  const active = state.active
  if (next.page && next.page !== state.page) { dropEdit(); showResolved = false }
  state = { ...state, ...next }
  render()
  if (edit) restoreEditing(edit)
  // A panel made by the click on a pin learns what's active once it has loaded.
  const show = reveal ?? (state.active !== active ? state.active : null)
  if (show) layer.querySelector(`[data-note="${show}"]`)?.scrollIntoView({ block: 'nearest' })
}

// ⇧⌘C in the page: the button here says it's copied, as when it's clicked.
window.flashPanelCopied = () => flashCopied(layer.querySelector('.copy'))

addEventListener('keydown', (e) => {
  const key = pageKey(e, state.on)
  if (!key || (key === 'copy' && !toCopy(own(), new Set(state.picked)).length)) return
  if (key !== 'escape') e.preventDefault()
  post({ action: 'key', key })
}, true)

post({ action: 'ready' })
