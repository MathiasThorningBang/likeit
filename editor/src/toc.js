// Contents of a markdown document, a tab in its panel (panel.js): the file's words and tokens,
// then its H1–H3 headings, indented by level. A click scrolls the text to a heading, and the
// heading of the section being read is marked while the window scrolls.
import { $prose } from '@milkdown/utils'
import { Plugin } from '@milkdown/prose/state'
import { h } from './notes-panel.js'
import { setContents } from './panel.js'

const LEVELS = 3 // H1–H3
const READING = 96 // px from the top of the window: the last heading above it is being read

let view = null
let headings = [] // { pos, level, text }, in document order
let signature = null // the headings' levels and texts, to rebuild the list only when they change
let stats = '' // "1,240 words · ≈ 1.7k tokens", OpenDocument.stats from Swift
let statsEl = null
let items = [] // the list's rows, one per heading
let clicked = -1 // the heading picked in the list: marked until you scroll yourself

// Headings in code blocks are code, and an empty one (a bare ##) has nothing to show.
function headingsOf(doc) {
  const list = []
  doc.descendants((node, pos) => {
    if (node.type.name !== 'heading') return true
    const text = node.textContent.trim()
    if (text && node.attrs.level <= LEVELS) list.push({ pos, level: node.attrs.level, text })
    return false
  })
  return list
}

export const contentsPlugin = $prose(() => new Plugin({
  view(editorView) {
    view = editorView
    refresh()
    return { update: (_, prev) => { if (prev.doc !== view.state.doc) refresh() } }
  },
}))

function refresh() {
  headings = headingsOf(view.state.doc)
  const now = headings.map((x) => `${x.level} ${x.text}`).join('\n')
  if (now !== signature) {
    signature = now
    clicked = -1
    setContents(headings.length >= 2 ? contentsBody : null)
  }
  markReading()
}

function contentsBody() {
  const top = Math.min(...headings.map((x) => x.level))
  statsEl = h('p', { class: 'toc-stats' }, stats)
  items = headings.map((x, i) => h('button', {
    type: 'button', class: `toc-item d${x.level - top}`, onclick: () => goTo(i),
  }, x.text))
  queueMicrotask(markReading) // once the panel is on the page
  return [statsEl, h('nav', { class: 'toc', 'aria-label': 'Contents' }, items)]
}

function goTo(i) {
  const smooth = !matchMedia('(prefers-reduced-motion: reduce)').matches
  const el = view.nodeDOM(headings[i].pos)
  if (el instanceof Element) el.scrollIntoView({ block: 'start', behavior: smooth ? 'smooth' : 'auto' })
  clicked = i
  markReading()
}

const topOf = (pos) => {
  const el = view.nodeDOM(pos)
  return el instanceof Element ? el.getBoundingClientRect().top : Infinity
}

// The last heading above the reading line, or the first while it's still on screen below it.
function markReading() {
  if (!items[0]?.isConnected) return
  let at = clicked
  if (at < 0) {
    const tops = headings.map((x) => topOf(x.pos))
    at = tops.findLastIndex((top) => top <= READING)
    if (at < 0 && tops[0] < innerHeight) at = 0
  }
  items.forEach((el, i) => el.classList.toggle('on', i === at))
}

addEventListener('scroll', markReading, { passive: true }) // at most once a frame
// Scrolling by hand lets go of the heading picked in the list; mousedown comes before its click.
for (const type of ['wheel', 'touchstart', 'keydown', 'mousedown']) {
  addEventListener(type, () => { clicked = -1 }, { passive: true })
}

// From Swift, on load and whenever the text changes.
window.setStats = (text) => {
  stats = text
  if (statsEl) statsEl.textContent = text
}
