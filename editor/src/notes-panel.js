// The annotations list, shared by the board's panel (canvas.js), markdown documents
// (comments.js) and pages in their own tab (page-notes.js): the same cards, Show
// resolved, Copy and ⇧-click to pick several. Each caller keeps its own state and says
// where a note is (whereOf) and what a click does.
import { marked } from 'marked'
import DOMPurify from 'dompurify'

export const h = (tag, attrs = {}, ...children) => {
  const el = document.createElement(tag)
  for (const [key, value] of Object.entries(attrs)) {
    if (value == null || value === false) continue
    if (key === 'class') el.className = value
    else if (key.startsWith('on')) el.addEventListener(key.slice(2), value)
    else el.setAttribute(key, value === true ? '' : value)
  }
  el.append(...children.flat(Infinity).filter((child) => child != null && child !== false))
  return el
}

export const shorten = (text, max = 80) => (text.length > max ? `${text.slice(0, max - 1)}…` : text)

// Open and not taken by the agent in watch mode ("working"): what Copy hands out.
// Mirrors AnnotationsFile.isOpen in Swift.
export const copyable = (a) => a.status !== 'resolved' && a.status !== 'working'

// What ⇧⌘C and the panel's button copy: the picked group, or else every copyable note.
export const toCopy = (list, picked) => list
  .filter((a) => copyable(a) && (!picked.size || picked.has(a.id))).toSorted((a, b) => a.n - b.n)

// A working note's pulse (notes-panel.css), in step across redraws: pins and badges are
// made anew on every change, and a new element would start its pulse over.
export const pulsePhase = () => `animation-delay: -${Date.now() % 2000}ms`

// ⇧-click adds a note to the group to copy, or takes it out; a plain click clears it.
export function pick(picked, a, e) {
  if (!e.shiftKey) { picked.clear(); return false }
  if (picked.has(a.id)) picked.delete(a.id)
  else picked.add(a.id)
  return true
}

// The agent's reply as inline markdown: what it changed, and a link to a PR or issue.
// A link opens in the browser instead of selecting the annotation.
export function replyOf(source, openLink) {
  const el = h('p', { class: 'comment-reply' })
  el.innerHTML = DOMPurify.sanitize(marked.parseInline(source))
  el.querySelectorAll('a').forEach((a) => a.addEventListener('click', (e) => {
    e.preventDefault()
    e.stopPropagation()
    openLink(a.getAttribute('href'))
  }))
  return el
}

// The note being edited. The list is drawn again when the file or the selection
// changes; the textarea stays where it is, so an accent being composed isn't ended.
let editing = null // { id, input, keep, slot }

// A saved note's edit that would be lost with the page.
export const unsavedEdit = () => !!editing && editing.input.value !== editing.from

// Like parent.replaceChildren(...next) for what holds a list: the textarea being edited
// and the elements around it stay in the document, and take the new ones' classes.
export function replaceKeepingEdit(parent, ...next) {
  const held = editing && [...parent.childNodes].find((node) => node.contains(editing.input))
  const i = held ? next.findIndex((node) => node.contains?.(editing.slot)) : -1
  if (i < 0) return parent.replaceChildren(...next)
  if (held !== editing.input) {
    held.className = next[i].className
    replaceKeepingEdit(held, ...next[i].childNodes)
  }
  for (const node of [...parent.childNodes]) if (node !== held) node.remove()
  held.before(...next.slice(0, i))
  held.after(...next.slice(i + 1))
}

// The textarea of a note being edited: Enter saves, ⇧Enter is a new line, Esc leaves the
// note as it was. An empty note isn't saved. `onKeep` gets the edit on every change and
// null once it's over, for a page to hold through a reload; `saved` is such an edit.
function editBox(a, onEdit, onKeep, saved) {
  const input = h('textarea', { class: 'comment-edit', rows: 3, onclick: (e) => e.stopPropagation() })
  // What the note said when the edit began: an untouched box never saves over a newer text.
  const from = saved?.from ?? a.note
  input.value = saved?.text ?? from
  let selection = saved?.selection
  if (selection) input.setSelectionRange(...selection)
  const keep = (e) => {
    if (editing !== box) return // over, or another note's since
    const focused = input.getRootNode().activeElement === input
    // On focus and blur WebKit can report the caret at 0: the last one stands.
    if (focused && e?.type !== 'focus' && e?.type !== 'blur') selection = [input.selectionStart, input.selectionEnd, input.selectionDirection]
    onKeep?.({ id: a.id, from, text: input.value, selection, focused })
  }
  const box = { id: a.id, input, keep, from }
  const finish = (save) => {
    const text = input.value.trim()
    const changed = save && text && text !== from
    if (editing === box) {
      editing = null
      onKeep?.(null)
    }
    input.replaceWith(h('p', { class: 'comment-note' }, changed ? text : a.note))
    if (changed) onEdit(a, text)
  }
  input.addEventListener('keydown', (e) => {
    e.stopPropagation()
    if (e.key === 'Enter' && !e.shiftKey) { e.preventDefault(); finish(true) }
    else if (e.key === 'Escape') { e.preventDefault(); finish(false) }
  })
  for (const type of ['input', 'select', 'selectionchange', 'keyup', 'mouseup', 'focus', 'blur']) input.addEventListener(type, keep)
  return box
}

// Edit swaps the note for its textarea in place.
function startEdit(a, note, onEdit, onKeep) {
  editing = editBox(a, onEdit, onKeep)
  const { input, keep } = editing
  note.replaceWith(input)
  input.focus()
  input.setSelectionRange(input.value.length, input.value.length)
  keep()
}

// An edit from before a reload: the next notesList shows it on its note. Returns the
// box, to focus once it's on the page, or null when another edit has begun meanwhile.
export function restoreEdit(a, saved, onEdit, onKeep) {
  if (editing) return null
  editing = editBox(a, onEdit, onKeep, saved)
  return editing
}

// Another page's notes come in the panel: its edit goes, still held by Swift for its page.
export const dropEdit = () => { editing = null }

// The keys for the notes of a page in its own tab, with the focus in the page or in the
// panel beside it: which one `e` is, or null. Selected text stays the system's to copy.
export function pageKey(e, annotating) {
  if (e.metaKey && !e.shiftKey && (e.key === 'r' || e.key === 'R')) return 'reload'
  const typing = e.composedPath().some((t) => t instanceof Element && t.matches('input, textarea, select, [contenteditable]'))
  const plainCopy = annotating && !typing && !String(getSelection() ?? '')
  if (e.metaKey && (e.shiftKey || plainCopy) && !e.altKey && e.code === 'KeyC') return 'copy'
  if (typing || e.metaKey || e.ctrlKey || e.altKey) return null
  if (e.key === 'a' || e.key === 'A') return 'annotate'
  return e.key === 'Escape' ? 'escape' : null
}

// Open notes on other files in the same annotations.json, and Copy all: one prompt for
// the folder's notes. `others` is { count, files } from Swift (PreviewNotes.others).
function othersRow(others, open, onCopyAll) {
  if (!others?.count || !onCopyAll) return null
  const name = (path) => path.split('/').pop()
  const where = others.files.length === 1 ? name(others.files[0]) : `${others.files.length} other files`
  return h('div', { class: 'copy-all' },
    h('span', { title: others.files.join('\n') }, `+${others.count} open in ${where}`),
    h('button', { class: 'add', type: 'button', onclick: (e) => { onCopyAll(); flashCopied(e.currentTarget) } },
      `Copy all ${open + others.count}`))
}

// The list: open notes and, behind Show resolved, the resolved ones, newest first.
export function notesList({
  list, picked, showResolved, active, empty, whereOf, openLink,
  onToggleResolved, onClearPicked, onClick, onStatus, onDelete, onCopy, onEdit,
  others, onCopyAll, onKeepEdit,
}) {
  // Gone, or taken by the agent while being edited: the note can't change any more.
  if (editing && !list.some((a) => a.id === editing.id && a.status !== 'working')) { editing = null; onKeepEdit?.(null) }
  // On the page already: replaceKeepingEdit() keeps it there, in the place the slot marks.
  if (editing) editing.slot = editing.input.isConnected ? h('div') : null
  if (!list.length) return h('section', { class: 'notes-list' }, h('p', { class: 'note' }, empty))
  const open = list.filter((a) => a.status !== 'resolved')
  const resolved = list.length - open.length
  const waiting = list.filter(copyable).length
  const copying = toCopy(list, picked)
  const stop = (fn) => (e) => { e.stopPropagation(); fn(e) }
  return h('section', { class: 'notes-list' },
    // Showing resolved sits at the top, so hiding them again needs no scrolling.
    h('h4', {}, h('span', {}, 'Open ', h('small', {}, String(open.length))), resolved ? h('button', {
      class: 'add', type: 'button', onclick: onToggleResolved,
    }, showResolved ? 'Hide resolved' : `Show ${resolved} resolved`) : null),
    // Picked notes may all be resolved or working: Clear stays.
    copying.length || picked.size ? h('div', { class: 'copy-row' },
      copying.length ? h('button', { class: 'copy', type: 'button', title: '⇧⌘C, or ⌘C while annotating', onclick: (e) => onCopy(copying, e.currentTarget) },
        picked.size ? `Copy ${copying.length} selected` : waiting === 1 ? 'Copy for agent' : `Copy ${waiting} open for agent`) : null,
      picked.size ? h('button', { class: 'add', type: 'button', onclick: onClearPicked }, 'Clear')
        : waiting > 1 ? h('span', { class: 'copy-hint' }, '⇧-click to pick') : null) : null,
    othersRow(others, waiting, onCopyAll),
    [open, showResolved ? list.filter((a) => a.status === 'resolved') : []]
      .flatMap((group) => group.toSorted((a, b) => b.n - a.n)).map((a) => h('div', {
      class: 'comment' + (a.status === 'resolved' ? ' resolved' : '') + (a.status === 'working' ? ' working' : '') + (a.id === active ? ' active' : '') + (picked.has(a.id) ? ' picked' : ''),
      'data-note': a.id,
      onclick: (e) => onClick(a, e),
    },
    h('div', { class: 'comment-head' },
      h('span', { class: 'comment-n', style: a.status === 'working' ? pulsePhase() : null }, a.status === 'resolved' ? '✓' : String(a.n)),
      h('span', { class: 'comment-where' }, whereOf(a))),
    editing?.id === a.id ? editing.slot ?? editing.input : h('p', { class: 'comment-note' }, a.note),
    a.status === 'resolved' ? h('p', { class: 'comment-done' },
      a.resolvedBy === 'agent' ? 'Resolved by the agent' : 'Resolved') : null,
    a.status === 'working' ? h('p', { class: 'comment-done' }, 'Agent working') : null,
    a.reply ? replyOf(a.reply, openLink) : null,
    h('div', { class: 'comment-actions' },
      copyable(a) ? h('button', {
        type: 'button', title: 'Copy this annotation for your agent', onclick: stop((e) => onCopy([a], e.currentTarget)),
      }, 'Copy') : null,
      copyable(a) && onEdit ? h('button', {
        type: 'button', onclick: stop((e) => {
          const note = e.currentTarget.closest('.comment').querySelector('.comment-note')
          if (note) startEdit(a, note, onEdit, onKeepEdit)
        }),
      }, 'Edit') : null,
      // A working note can be taken back, should the agent have stopped.
      a.status !== 'open' ? h('button', { type: 'button', onclick: stop(() => onStatus(a, 'open')) }, 'Reopen') : null,
      a.status !== 'resolved' ? h('button', { type: 'button', onclick: stop(() => onStatus(a, 'resolved')) }, 'Resolve') : null,
      h('button', { type: 'button', onclick: stop(() => onDelete(a)) }, 'Delete')))))
}

// The note being written, by its pin or passage, as on the board: Enter saves, ⌘Enter
// saves and copies it for the agent, Esc closes. `label` says what it's on. Once it's
// written, nothing else closes it: the caller moves it or gives its box focus back.
export const written = (card) => !!card?.querySelector('textarea').value.trim()

export function draftCard({ label, onSave, onClose }) {
  const input = h('textarea', { rows: 3, placeholder: 'Leave a note for your agent…' })
  const el = h('div', { class: 'note-draft' }, input,
    h('div', { class: 'note-actions' },
      h('span', {}, label),
      h('button', { type: 'button', onclick: () => onSave(input.value, false) }, 'Annotate')))
  // The label and the space around the button don't take focus from the box.
  el.addEventListener('mousedown', (e) => { if (e.target !== input) e.preventDefault() })
  input.addEventListener('keydown', (e) => {
    e.stopPropagation()
    if (e.key === 'Enter' && e.metaKey) { e.preventDefault(); onSave(input.value, true) }
    else if (e.key === 'Enter' && !e.shiftKey) { e.preventDefault(); onSave(input.value, false) }
    else if (e.key === 'Escape') { e.preventDefault(); onClose() }
  })
  return el
}

// The panel around the list on a document or page: the board's head and its hide toggle.
// `tabs` (panelTabs) takes the place of the "Annotations" title.
const TOGGLE_ICON = '<svg width="16" height="16" viewBox="0 0 16 16" fill="none" stroke="currentColor" stroke-width="1.3" aria-hidden="true"><rect x="1.5" y="2.5" width="13" height="11" rx="2"/><path d="M10 2.5v11"/></svg>'

export function notesPanel({ open, onHide, tabs }, ...body) {
  const toggle = h('button', { class: 'panel-toggle', type: 'button', title: tabs ? 'Hide panel' : 'Hide annotations', onclick: onHide })
  toggle.innerHTML = TOGGLE_ICON
  return h('aside', { class: 'likeit-notes' },
    h('div', { class: 'panel-head' },
      tabs || h('span', { class: 'panel-title' }, 'Annotations', open ? h('span', { class: 'panel-count' }, String(open)) : null),
      toggle),
    h('div', { class: 'notes-body' }, body))
}

// Tabs in a panel head, as on the board: [id, name, count] each, the count only when > 0.
export const panelTabs = (items, current, onSelect) => h('div', { class: 'panel-tabs' }, items.map(([id, name, count]) => h('button', {
  type: 'button', class: 'panel-tab' + (current === id ? ' on' : ''), onclick: () => onSelect(id),
}, name, count ? h('span', { class: 'panel-count' }, String(count)) : null)))

export function showButton(count, onShow, title = 'Show annotations') {
  const button = h('button', { class: 'panel-show notes-show', type: 'button', title, onclick: onShow })
  button.innerHTML = TOGGLE_ICON
  if (count) button.append(h('span', { class: 'panel-count' }, String(count)))
  return button
}

// Notes as a prompt: where each one is, and how to mark it done, so the next copy skips it.
export function agentPrompt(list, folder) {
  const lines = list.map((a) => {
    const parts = [a.route ?? a.frame]
    if (a.file && a.file !== a.frame) parts.push(a.file) // an .html frame is its own file
    if (a.element?.dataId) parts.push(`[data-id="${a.element.dataId}"]`)
    if (a.element?.components?.length) parts.push(a.element.components.join(' › '))
    if (a.element?.text) parts.push(`"${shorten(a.element.text)}"`)
    return `${a.n}. ${parts.join(' · ')}\n   ${a.note}`
  })
  // Say only what the lines carry: React components come from live frames.
  const where = list.some((a) => a.element?.components?.length)
    ? 'the page, its file, the React components around the element and its text'
    : 'the file, the element\'s data-id and its text'
  const one = list.length === 1
  return {
    text: `Fix ${one ? `annotation ${list[0].n}` : 'these annotations'} from ${folder}/.design/annotations.json ` +
      `(id: ${list.map((a) => a.id).join(', ')}). Each has ${where}. ` +
      'When one is done, set its "status" to "resolved", "resolvedBy" to "agent" and add a short "reply" ' +
      'saying what you changed.\n\n' + lines.join('\n'),
    toast: one ? `Annotation ${list[0].n} copied for your agent` : `${list.length} annotations copied for your agent`,
  }
}

// The copy button says it worked for a moment, keeping its width.
export function flashCopied(button) {
  if (!button) return
  clearTimeout(button.copiedTimer)
  if (!button.classList.contains('copied')) {
    button.dataset.label = button.textContent
    button.style.minWidth = `${button.offsetWidth}px`
  }
  button.textContent = 'Copied ✓'
  button.classList.add('copied')
  button.copiedTimer = setTimeout(() => {
    button.textContent = button.dataset.label
    button.classList.remove('copied')
    button.style.minWidth = ''
  }, 1500)
}
