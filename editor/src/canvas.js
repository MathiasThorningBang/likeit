import { marked } from 'marked'
import DOMPurify from 'dompurify'
import { h, notesList, panelTabs, agentPrompt, draftCard, pick as pickNote, toCopy as notesToCopy, flashCopied, pulsePhase, written, replaceKeepingEdit, unsavedEdit } from './notes-panel.js'
import './notes-panel.css'

// likeit design tokens: fonts, bundled offline via esbuild dataurl loader
import '@fontsource/geist/400.css'
import '@fontsource/geist/500.css'
import '@fontsource/geist/600.css'
import '@fontsource/geist/700.css'
import '@fontsource/geist-mono/400.css'

// A card or a doc from a file may hold HTML: a form in it does nothing.
DOMPurify.setConfig({ FORBID_TAGS: ['form'] })

// A JSON Canvas (jsoncanvas.org) on a pan/zoom surface. Swift owns the file:
// it sends the text with setCanvas and gets the new JSON back (contentChanged)
// after a change on the board. Unknown fields survive, since the parsed
// object is edited in place.

const viewport = document.getElementById('viewport')
const world = document.getElementById('world')
const edgeLayer = document.getElementById('edges')
const zoomLabel = document.getElementById('zoom')
const errorBar = document.getElementById('error')
const emptyHint = document.getElementById('empty')
const serverBar = document.getElementById('server')
const marquee = document.getElementById('marquee')
const help = document.getElementById('help')
const helpButton = document.getElementById('help-button')

const post = (name, body = null) => window.webkit?.messageHandlers[name]?.postMessage(body)

let canvas = { nodes: [], edges: [] }
let text = '' // the file as last received or sent, so nothing is echoed back
let path = ''
let folder = ''
let files = {} // absolute path -> { version, text?, empty? }
let view = null // { x, y, z }: screen = world * z + (x, y)
let selection = new Set() // node ids; a single selected card is live (it scrolls)
let entered = null // id of the frame in edit mode (double-clicked), or null
let interactive = false // the entered frame is clicked through (Interact)
let selected = null // the element selected in the entered frame, as the frame reported it
let measuring = null // { id, axis }: Fixed waits for the frame to report the element's size
let tokens = [] // [{ name: '--space-4', value: '16px' }], from tokens.css in source order
let annotations = [] // .design/annotations.json: notes pinned to elements in frames, for the agent
let annotating = false // annotate mode (A): a click in a frame pins a note
let docs = {} // { design, motion, motionJS, agents }: { path, text } of DESIGN.md, MOTION.md, motion.js, AGENTS.md next to the board
let devServer = null // { command, folder, copy }: how to start the live frames' dev server, when there's a package.json
const editStack = [] // inverse of this session's panel and text edits, for ⌘Z in a frame
let gesture = null
let broken = false // the file on disk isn't valid JSON: never write over it
// Undo/redo: earlier versions of the file text. An outside change clears them,
// so undo never writes an old version over an agent's edit.
const undoStack = []
const redoStack = []
let undidInFrame = false // the last ⌘Z took back a frame edit, which has no redo
const elements = new Map() // node id -> { el, key }

const IMAGE = /\.(png|jpe?g|gif|webp|svg|avif|heic)$/i
const GRID = 24
const LABEL = 28 // room above frames for their label

// MARK: Paths

// A file node an agent wrote without `file` must not stop the board from drawing.
function resolve(file = '', base = folder) {
  const parts = (file.startsWith('/') ? file : `${base}/${file}`).split('/')
  const out = []
  for (const part of parts) {
    if (part === '..') out.pop()
    else if (part && part !== '.') out.push(part)
  }
  return '/' + out.join('/')
}

// A file's name as the app shows it (URL.prettyName in Swift): no extension, dashes as
// spaces, the first letter capitalized. Only for labels; paths stay as they are.
const prettyName = (p) => {
  const name = basename(p).replace(/\.[^.]+$/, '').replaceAll('-', ' ')
  return name.charAt(0).toUpperCase() + name.slice(1)
}
const dirname = (p) => p.slice(0, p.lastIndexOf('/')) || '/'
const basename = (p) => p.slice(p.lastIndexOf('/') + 1)
// A link's %20 and the like decoded; a lone % (`50%-off.png`) is part of the name.
const decodePath = (p) => p.replace(/(?:%[\da-f]{2})+/gi, (run) => { try { return decodeURI(run) } catch { return run } })

function fileURL(abs) {
  const version = files[abs]?.version ?? 0
  return 'mdfile://' + abs.split('/').map(encodeURIComponent).join('/') + `?v=${version}`
}

// MARK: Swift API

window.setCanvas = ({ text: newText, path: newPath, folder: newFolder, files: newFiles, tokens: newTokens, annotations: newAnnotations, docs: newDocs, devServer: newDevServer }) => {
  cancelGesture() // a drag must never write its stale copy over the new file
  let parsed
  try {
    parsed = newText.trim() ? JSON.parse(newText) : {}
  } catch (error) {
    // Half-written by an agent, or broken: keep showing the last good version.
    errorBar.textContent = `This canvas isn't valid JSON: ${error.message}`
    errorBar.hidden = false
    broken = true
    return
  }
  errorBar.hidden = true
  broken = false
  if (newText !== text) undoStack.length = redoStack.length = 0
  canvas = parsed
  canvas.nodes ??= []
  canvas.edges ??= []
  text = newText
  if (newPath !== path) {
    try { hiddenViewports = new Set(JSON.parse(localStorage.getItem(`viewports:${newPath}`)) ?? []) } catch { hiddenViewports = new Set() }
  }
  path = newPath
  folder = newFolder
  files = newFiles
  tokens = newTokens ?? []
  annotations = newAnnotations ?? []
  docs = newDocs ?? {}
  devServer = newDevServer ?? null
  render()
  canvas.nodes.forEach(syncFrame) // edges from elements: where those are
  renderPanel()
  if (!view) {
    view = restoreView() ?? fitView()
    applyView()
  }
}

// A loaded .html frame takes the new text in place (preview-runtime.js answers
// mdStale when it can't); one without a loaded page drops it and gets a new one when
// it's live (updateStill). Anything else is built again, also a frame whose file was
// empty (its skeleton) or now is.
window.reloadFile = (abs, info) => {
  files[abs] = info
  // An .html file's text comes along only when it was changed outside the app: undo must
  // not write old values over that. (Structure edits are checked by Swift.)
  if (info.text && !info.own) {
    for (let i = editStack.length - 1; i >= 0; i--) {
      if (editStack[i].path === abs && !editStack[i].structure) editStack.splice(i, 1)
    }
  }
  forgetPictures(abs)
  let rebuild = false
  for (const node of canvas.nodes) {
    if (node.type !== 'file' || resolve(node.file) !== abs) continue
    const entry = elements.get(node.id)
    const pageFrame = entry?.el.querySelector('.still-image') && !info.empty
    const iframe = entry?.el.querySelector('iframe')
    if (pageFrame && info.text && loadedFrames.has(iframe)) {
      iframe.contentWindow.postMessage({ mdUpdate: { path: abs, html: info.text } }, '*')
    } else if (pageFrame) {
      iframe?.remove()
      entry.el.classList.add('still')
    } else {
      entry?.el.remove()
      elements.delete(node.id)
      rebuild = true
      continue
    }
    entry.key = nodeKey(node)
  }
  // A tokens.css change reloads every frame, one call each: they're taken in one go.
  if (rebuild) render()
  else if (!stillQueued) {
    stillQueued = true
    requestAnimationFrame(() => {
      stillQueued = false
      updateStill()
      wantPictures()
    })
  }
}
const loadedFrames = new WeakSet()
let stillQueued = false

// Pictures of HTML frames, for when they're still (updateStill), by file and size.
// Swift keeps them as files in .design/snapshots next to the board.
const snapshots = new Map() // `${abs}|${width}|${height}` -> picture file
const snapshotKey = (abs, width, height) => `${abs}|${Math.round(width)}|${Math.round(height)}`

// The image remembers the size it shows, so place() can ask again after a resize.
function showSnapshot(node, img) {
  img.dataset.key = snapshotKey(resolve(node.file), node.width, node.height)
  showPicture(node, img)
}

// Each picture comes in two sizes (FrameSnapshotter): the small one of SMALL_PIXELS, enough
// far out, where a board shows all its frames at once, and the big one for a near frame
// drawn wider than the small one has pixels. A frame takes the big one as soon as it
// needs it, also mid-gesture, and goes back to the small one once the view has settled.
// The one showing stays until the other has loaded, and while a new picture is being made
// (the image keeps its file).
const SMALL_PIXELS = 500_000 // smallPixels in FrameSnapshotter
function showPicture(node, img, near = view && placement(node).near) {
  const file = snapshots.get(img.dataset.key) ?? img.dataset.file
  if (!file) return
  img.dataset.file = file
  const b = box(node)
  const smallWidth = Math.sqrt(SMALL_PIXELS * b.width / b.height)
  const big = !!view && near && b.width * view.z * devicePixelRatio > smallWidth
  if (!big && moving && img.dataset.big) return
  const src = fileURL(big ? file : file.replace(/\.jpg$/, '-small.jpg'))
  if (img.dataset.src !== src) {
    img.dataset.src = src
    if (big) img.dataset.big = '1'
    else delete img.dataset.big
    img.src = src
  }
}

// A changed file's pictures go; the old one shows until the new one comes. A picture of
// the file as it was may still be on its way from Swift: setSnapshots turns it away until
// wantPictures has asked for the file again.
const forgotten = new Set() // files whose pictures went and haven't been asked for since
function forgetPictures(abs) {
  for (const key of snapshots.keys()) if (key.startsWith(`${abs}|`)) snapshots.delete(key)
  forgotten.add(abs)
  wanted = '' // asked for again, for the file as it is now
}

// An edit made in a frame here: Swift writes the file and doesn't reload the frame, so
// nothing else says its picture is old. The new one is asked for when the edits have
// stopped a moment: dragging a value in the panel is many of them.
let editedTimer = null
function pictureEdited(abs) {
  if (!abs) return
  forgetPictures(abs)
  clearTimeout(editedTimer)
  editedTimer = setTimeout(wantPictures, 400)
}

window.setSnapshots = (list) => {
  const keys = new Set()
  let grew = false
  for (const p of list) {
    if (forgotten.has(p.path)) continue
    const key = snapshotKey(p.path, p.width, p.height)
    snapshots.set(key, p.file)
    keys.add(key)
    // The picture is the whole page: its height places the frame until the page itself says.
    for (const node of canvas.nodes) {
      if (node.type !== 'file' || snapshotKey(resolve(node.file), node.width, node.height) !== key) continue
      if (loadedFrames.has(elements.get(node.id)?.el.querySelector('iframe'))) continue
      if (p.page > 0 && Math.abs((liveHeights.get(node.id) ?? 0) - p.page) >= 2) {
        liveHeights.set(node.id, p.page)
        grew = true
      }
    }
  }
  if (grew) relayout()
  for (const [id, { el }] of elements) {
    const img = el.querySelector('.still-image')
    if (img && keys.has(img.dataset.key)) showPicture(nodeById(id), img)
  }
}

// Swift renders the pictures one at a time. Whenever the list may have changed, once the
// view is still, it gets the near frames that have none yet, nearest the middle of the
// screen first; the list replaces the last one.
let wanted = '' // the list as last sent
let wantQueued = false
function wantPictures() {
  if (wantQueued) return
  wantQueued = true
  requestAnimationFrame(() => {
    wantQueued = false
    if (!view || moving) return // settleView asks again
    const list = []
    for (const node of canvas.nodes) {
      const el = elements.get(node.id)?.el
      const img = el?.querySelector('.still-image')
      if (!img || el.hidden || snapshots.has(img.dataset.key)) continue
      const { near, distance } = placement(node)
      if (near) list.push({ distance, job: { path: resolve(node.file), width: Math.round(node.width), height: Math.round(node.height) } })
    }
    const jobs = list.sort((a, b) => a.distance - b.distance).map((p) => p.job)
    const json = JSON.stringify(jobs)
    if (json === wanted) return
    wanted = json
    post('snapshots', jobs)
    for (const job of jobs) forgotten.delete(job.path)
  })
}

// Files dropped from Finder, already copied next to the canvas by Swift:
// [{ file, width?, height? }] at a point in page coordinates.
window.addFiles = (dropped, px, py) => {
  if (broken || !view) return
  let x = Math.round((px - view.x) / view.z)
  const y = Math.round((py - view.y) / view.z)
  for (const { file, width, height } of dropped) {
    let size = [440, 340] // notes
    if (/\.html?$/i.test(file)) size = [390, 844] // a mobile frame
    else if (width && height) {
      const scale = Math.min(1, 480 / width) // images: natural size, at most 480 wide
      size = [Math.round(width * scale), Math.round(height * scale)]
    }
    const id = newId()
    const node = { id, type: 'file', file, x, y, width: size[0], height: size[1] }
    canvas.nodes.push(node)
    if (isHidden(node)) setViewportHidden(viewportOf(node), false) // what was just dropped shows
    x += size[0] + 40
  }
  render()
  commit()
}

// For "Copy as Reference".
window.selectedNode = () => {
  const node = canvas.nodes.find((n) => selection.has(n.id))
  return node ? { id: node.id, file: node.file, text: node.text ?? node.label } : null
}

// MARK: Rendering

// Presets or hex only: the value ends up in markup.
const colorVar = (color) =>
  /^[1-6]$/.test(color) ? `var(--canvas-${color})` : /^#[0-9a-f]{3,8}$/i.test(color) ? color : null

function nodeKey(node) {
  const file = node.type === 'file' ? resolve(node.file) : null
  return JSON.stringify([node.type, file, file && files[file]?.version, node.text, node.url,
    node.label, node.color])
}

function render() {
  const ids = new Set(canvas.nodes.map((n) => n.id))
  for (const [id, { el }] of elements) {
    if (!ids.has(id)) { el.remove(); elements.delete(id) }
  }
  // The file's order, later nodes on top, but groups always behind the rest: one an agent
  // appended after its frames would cover them. Placed back to front, so a node moves only
  // when it's out of place: moving an iframe in the DOM reloads its page.
  let next = world.querySelector('.edge-label, .edge-origin, .edge-dot')
  const isGroup = (n) => n.type === 'group'
  for (const node of [...canvas.nodes].reverse().sort((a, b) => isGroup(a) - isGroup(b))) {
    const key = nodeKey(node)
    let entry = elements.get(node.id)
    if (entry?.key !== key) {
      entry?.el.remove()
      entry = { el: createNode(node), key }
      elements.set(node.id, entry)
    }
    if (entry.el.nextElementSibling !== next || !entry.el.isConnected) world.insertBefore(entry.el, next)
    next = entry.el
  }
  for (const id of liveHeights.keys()) if (!ids.has(id)) liveHeights.delete(id)
  for (const id of liveTick.keys()) if (!ids.has(id)) liveTick.delete(id)
  layout()
  canvas.nodes.forEach(place)
  letGo()
  emptyHint.hidden = canvas.nodes.length > 0
  renderEdges()
  renderPins()
  renderBrowsing()
  renderServerBanner()
  updateSelection()
  renderViewportButtons()
  updateStill()
  wantPictures()
}

// Where nodes are drawn can differ from the file, for frames only:
// - A frame shows its whole page: as tall as the page measures (preview-runtime.js, or an
//   .html frame's picture until its page is in), never shorter than its node, at most
//   MAX_PAGE. The rows below move down with it, each as one, so nodes with the same y stay
//   on a line. The node's height stays the viewport.
// - A viewport hidden on this board (Desktop, Tablet, Mobile) closes up: what's to its
//   right in the same band moves left by its width and the gap after it.
// - A group around frames is drawn around where its frames are drawn, padding kept.
const MAX_PAGE = 12000
const VIEWPORTS = [['desktop', 'Desktop'], ['tablet', 'Tablet'], ['mobile', 'Mobile']]
const liveHeights = new Map() // node id -> the page's height, live frames and .html frames
let hiddenViewports = new Set() // per board, in localStorage
let boxes = new Map() // node id -> drawn rect; missing = hidden
const inPageGroup = new Set() // live frames in a group named after their page: labelled by viewport
const LABEL_ROOM = 44 // screen px above a group's frames for their labels
let labelRoom = false // a group makes room for its frames' labels, so zoom changes its layout
// Further out, frames in a group drop their labels: the group's name says what they are, and
// the room for them would push the group up into the one above.
const FRAME_LABELS_MIN_Z = 0.25
const frameLabels = () => (view?.z ?? 1) >= FRAME_LABELS_MIN_Z
const grouped = new Set() // nodes inside a group
// While nodes are dragged, every node keeps the shift it had as the drag began: a dragged
// node follows the pointer and nothing hops as it passes a grown page. Drop settles it.
let frozen = null // node id -> { x, y }

const growthOf = (n) => (liveHeights.has(n.id) ? Math.max(0, Math.min(liveHeights.get(n.id), MAX_PAGE) - n.height) : 0)
const isPage = (n) => n.type === 'file' && /\.html?$/i.test(n.file ?? '')
// Live frames by width. An .html frame only at the sizes screens are made at: a card or a
// component of another width is no viewport, so it's never hidden.
const SCREEN_WIDTHS = [1440, 768, 390]
const viewportOf = (n) => (isLive(n) || (isPage(n) && SCREEN_WIDTHS.includes(n.width))
  ? n.width >= 1024 ? 'desktop' : n.width >= 600 ? 'tablet' : 'mobile'
  : null)
// Not the frame being resized: its width passes through other viewports on the way.
const isHidden = (n) => hiddenViewports.has(viewportOf(n)) && !(gesture?.type === 'resize' && gesture.node === n)
const overlapsY = (a, b) => a.y < b.y + b.height && a.y + a.height > b.y

function layout() {
  boxes = new Map()
  const frames = canvas.nodes.filter((n) => n.type !== 'group')
  const shown = frames.filter((n) => !isHidden(n))
  const closed = frames.filter(isHidden).map((h) => {
    const gaps = frames.filter((m) => m !== h && m.x >= h.x + h.width && overlapsY(h, m)).map((m) => m.x - h.x - h.width)
    return { h, width: h.width + (gaps.length ? Math.min(400, ...gaps) : 0) }
  })
  const dx = (n) => closed.reduce((sum, c) => (c.h.x + c.h.width <= n.x && overlapsY(c.h, n) ? sum - c.width : sum), 0)
  const sorted = [...shown].sort((a, b) => a.y - b.y)
  // Rows, from the top: nodes that all overlap each other in y.
  const rows = []
  for (const n of sorted) {
    const row = rows.at(-1)
    if (row && n.y < row.bottom) {
      row.nodes.push(n)
      row.bottom = Math.min(row.bottom, n.y + n.height)
    } else rows.push({ nodes: [n], bottom: n.y + n.height })
  }
  // A row moves as one, by the most that anything above it within its whole width asks for.
  const dy = new Map()
  const above = []
  for (const { nodes } of rows) {
    const left = Math.min(...nodes.map((n) => n.x))
    const right = Math.max(...nodes.map((n) => n.x + n.width))
    const lowest = nodes.at(-1).y
    let shift = 0
    for (const a of above) {
      if (a.y + a.height <= lowest && a.x < right && a.x + a.width > left) {
        shift = Math.max(shift, dy.get(a.id) + growthOf(a))
      }
    }
    for (const n of nodes) dy.set(n.id, shift)
    above.push(...nodes)
  }
  for (const n of shown) {
    const shift = frozen?.get(n.id) ?? { x: dx(n), y: dy.get(n.id) }
    boxes.set(n.id, { x: n.x + shift.x, y: n.y + shift.y, width: n.width, height: n.height + growthOf(n) })
  }
  inPageGroup.clear()
  grouped.clear()
  labelRoom = false
  for (const g of canvas.nodes.filter((n) => n.type === 'group')) {
    const members = contained(g).filter((n) => n.type !== 'group')
    const pageGroup = members.length > 0 && members.every((n) => isLive(n) && new URL(n.url).pathname === g.label)
    if (pageGroup) members.forEach((n) => inPageGroup.add(n.id))
    members.forEach((n) => grouped.add(n.id))
    const drawn = members.map((n) => boxes.get(n.id)).filter(Boolean)
    if (!members.length) boxes.set(g.id, { x: g.x, y: g.y, width: g.width, height: g.height })
    if (!drawn.length) continue
    labelRoom = true
    const left = Math.min(...members.map((n) => n.x)) - g.x
    // The group's label and its frames' labels keep their screen size: room for both.
    const pad = Math.min(...members.map((n) => n.y)) - g.y
    const top = frameLabels() ? Math.max(pad, LABEL_ROOM / (view?.z ?? 1)) : pad
    const right = g.x + g.width - Math.max(...members.map((n) => n.x + n.width))
    const bottom = g.y + g.height - Math.max(...members.map((n) => n.y + n.height))
    const x = Math.min(...drawn.map((b) => b.x)) - left
    const y = Math.min(...drawn.map((b) => b.y)) - top
    boxes.set(g.id, {
      x, y,
      width: Math.max(...drawn.map((b) => b.x + b.width)) + right - x,
      height: Math.max(...drawn.map((b) => b.y + b.height)) + bottom - y,
    })
  }
}

const box = (n) => boxes.get(n.id) ?? { x: n.x, y: n.y, width: n.width, height: n.height }

// What's no longer drawn (also a group of hidden frames), whatever hid it, is let go of:
// ⌫, a drag or a key would act on it unseen. An empty note box on it closes.
function letGo() {
  for (const id of selection) if (!boxes.has(id)) selection.delete(id)
  const edge = edgeById(selectedEdge)
  if (edge && !(boxes.has(edge.fromNode) && boxes.has(edge.toNode))) selectedEdge = null
  if (entered && !boxes.has(entered)) leaveFrame()
  if (!boxes.has(woken)) woken = null
  if (draft && !boxes.has(draft.node.id) && !written(draft.el)) closeDraft()
  updateSelection()
}

function relayout() {
  layout()
  canvas.nodes.forEach(place)
  letGo()
  renderEdges()
  renderPins()
  updateStill()
}

// The dragged nodes stay where they were dropped when some stored place draws them there:
// the layout's shift at the new place may differ from the one they were dragged with.
function settle(moved) {
  const lead = moved[0].n
  const want = box(lead)
  frozen = null
  layout()
  const off = { x: want.x - box(lead).x, y: want.y - box(lead).y }
  if (off.x || off.y) {
    const nudge = (sign) => moved.forEach(({ n }) => { n.x += sign * off.x; n.y += sign * off.y })
    nudge(1)
    layout()
    if (box(lead).x !== want.x || box(lead).y !== want.y) nudge(-1) // dropped on a grown page: it lands past it
  }
  relayout()
}

function setLiveHeight(node, height) {
  if (Math.abs((liveHeights.get(node.id) ?? 0) - height) < 2) return
  liveHeights.set(node.id, height)
  // Live frames load as they come near, so one above what's looked at may grow only now: the
  // frame nearest the middle of the screen (its nearest point: a long page's own middle may be
  // far off) stays where it is. Not for a board seen from its top.
  const above = view && box(node).y * view.z + view.y < 0
  const anchor = above && canvas.nodes.filter((n) => n.type !== 'group' && boxes.has(n.id) && placement(n).onScreen &&
    (n !== node || placement(n).reach === 0)) // the growing page only when it's what's looked at
    .sort((a, b) => placement(a).reach - placement(b).reach)[0]
  const was = anchor && box(anchor).y
  relayout()
  if (!anchor || box(anchor).y === was) return
  const shift = (box(anchor).y - was) * view.z
  view.y -= shift
  if (pinAhead) pinAhead.view.y -= shift // not a move of the user's
  if (gesture?.type === 'pan') gesture.y -= shift // a drag works from where it started
  applyView()
}

function place(node) {
  const el = elements.get(node.id)?.el
  if (!el) return
  const b = box(node)
  el.hidden = !boxes.has(node.id)
  el.classList.toggle('in-group', grouped.has(node.id))
  Object.assign(el.style, {
    left: `${b.x}px`, top: `${b.y}px`,
    width: `${b.width}px`, height: `${b.height}px`,
  })
  const size = el.querySelector('.size')
  if (size) size.textContent = ` · ${Math.round(node.width)}px`
  // A frame resized here, by undo or in the file: a picture at its new size, once the drag ends.
  const still = el.querySelector('.still-image')
  if (still && !gesture && still.dataset.key !== snapshotKey(resolve(node.file), node.width, node.height)) {
    showSnapshot(node, still)
    wantPictures()
  }
  // A resized .html or live frame: its page's vh follows the new height.
  const iframe = el.querySelector('iframe')
  if (iframe && el.dataset.vh !== String(Math.round(node.height))) {
    el.dataset.vh = Math.round(node.height)
    iframe.contentWindow?.postMessage({ mdViewport: Math.round(node.height) }, '*')
  }
  if (isLive(node)) {
    el.querySelector('.label .name').textContent = inPageGroup.has(node.id)
      ? VIEWPORTS.find(([key]) => key === viewportOf(node))[1]
      : new URL(node.url).pathname
  }
}

function createNode(node) {
  const el = document.createElement('div')
  el.className = `node node-${node.type}`
  el.dataset.id = node.id
  const color = colorVar(node.color)
  if (color) el.style.setProperty('--node-color', color)

  const body = document.createElement('div')
  body.className = 'body'
  el.append(body)

  if (node.type === 'group') {
    el.append(label(node.label || 'Group'), palette())
  } else if (node.type === 'file') {
    const abs = resolve(node.file)
    if (/\.html?$/i.test(abs) && files[abs]?.empty) {
      // Not written yet: the agent puts the node on the board first.
      el.classList.add('frame', 'building')
      body.innerHTML = '<div class="skeleton"><div class="sk-bar"><i></i><i></i></div>' +
        '<div class="sk-hero"><i></i><i></i></div><div class="sk-cards"><i></i><i></i><i></i></div></div>' +
        '<p class="sk-note">Agent is building…</p>'
      el.append(label(prettyName(abs), true, 'Page'))
    } else if (/\.html?$/i.test(abs)) {
      // A picture of the page until it's live: then it gets the page itself (ensurePage).
      el.classList.add('frame', 'still')
      const still = document.createElement('img')
      still.className = 'still-image'
      still.decoding = 'async'
      still.alt = ''
      still.draggable = false
      const shield = document.createElement('div')
      shield.className = 'shield'
      body.append(still, shield)
      showSnapshot(node, still)
      el.append(label(prettyName(abs), true, 'Page'))
    } else if (IMAGE.test(abs)) {
      el.classList.add('card', 'image')
      const img = document.createElement('img')
      img.src = fileURL(abs)
      img.alt = basename(abs)
      img.draggable = false
      body.append(img)
    } else if (/\.md$/i.test(abs)) {
      el.classList.add('card')
      body.append(markdown(files[abs]?.text ?? '', dirname(abs), abs))
      el.append(label(prettyName(abs), false, 'MD'))
    } else {
      el.classList.add('card')
      body.textContent = basename(abs)
      el.append(label(basename(abs)))
    }
  } else if (isLive(node)) {
    el.classList.add('frame')
    const frame = document.createElement('iframe')
    // Same origin as the dev server, not the canvas page: the app gets its storage
    // and cookies, and still can't reach the board or Swift.
    frame.setAttribute('sandbox', 'allow-scripts allow-forms allow-same-origin')
    due.add(frame) // its src comes when it's near the screen and its turn (loadLive)
    frame.addEventListener('load', () => {
      // Not for the empty page it starts with: that load can come after the src is set. A dev
      // server's page is another origin, and can't be read.
      try {
        if (frame.contentWindow.location.href === 'about:blank') return
      } catch {}
      arrived(frame)
      frameLoaded(node.id)
    })
    el.classList.add('waiting')
    const shield = document.createElement('div')
    shield.className = 'shield'
    const offline = document.createElement('div')
    offline.className = 'offline'
    offline.innerHTML = '<p class="w-host"></p><p class="w-text"></p>'
    offline.querySelector('.w-host').textContent = new URL(node.url).host
    body.append(frame, offline, shield)
    markServer(el, serversDown.has(new URL(node.url).host))
    const pageLabel = label(new URL(node.url).pathname, true)
    pageLabel.append(h('span', { class: 'in-browser' }, 'In browser'), viewportMenuButton(node.url))
    el.append(pageLabel)
  } else if (node.type === 'link') {
    el.classList.add('card')
    const host = (() => { try { return new URL(node.url).host } catch { return node.url } })()
    body.innerHTML = '<div class="link-host"></div><div class="link-url"></div>'
    body.firstChild.textContent = host
    body.lastChild.textContent = node.url
  } else {
    el.classList.add('card')
    body.append(markdown(node.text ?? '', folder))
  }

  const handle = document.createElement('div')
  handle.className = 'resize'
  el.append(handle)
  return el
}

// Color swatches beside a selected group's label: none, then presets 1-6.
function palette() {
  const el = document.createElement('div')
  el.className = 'palette'
  for (const color of ['', '1', '2', '3', '4', '5', '6']) {
    const swatch = document.createElement('span')
    swatch.dataset.color = color
    if (color) swatch.style.background = `var(--canvas-${color})`
    el.append(swatch)
  }
  return el
}

// A page on a dev server (a Next.js app): shown live and kept current by its hot reload.
const isLive = (node) => node.type === 'link' && /^https?:\/\/(localhost|127\.0\.0\.1):\d+(\/|$)/.test(node.url ?? '')

// The pages the user has open in a browser (Swift asks the browsers each second):
// their frames get a highlight, so the board shows where you are in the app.
let browsing = new Set() // origin + path, without a trailing slash
const pagePath = (url) => {
  try {
    const u = new URL(url)
    return u.origin + u.pathname.replace(/\/+$/, '')
  } catch { return null }
}
window.setBrowsing = (urls) => {
  browsing = new Set(urls.map(pagePath).filter(Boolean))
  renderBrowsing()
}
function renderBrowsing() {
  for (const node of canvas.nodes) {
    elements.get(node.id)?.el.classList.toggle('browsing', isLive(node) && browsing.has(pagePath(node.url)))
  }
}

// Live frames load in turn: those near the screen, nearest its middle first, a few at a time.
// A Next.js page calls history.replaceState as it starts, and WebKit allows 100 such calls in
// 10 s to the board's page and all its frames together: past that, pages come up broken,
// without their CSS. So no more than LOAD_RATE start in any LOAD_SPAN.
const LOADING_AT_ONCE = 6
const LOAD_RATE = 40
const LOAD_SPAN = 10000
const LOAD_PATIENCE = 8000 // then the next starts, and this one goes on loading
const LOAD_GIVE_UP = 60000 // a dropped load says nothing: it's tried again, waiting twice as long
const tries = new WeakMap() // live iframe -> loads given up on
const liveHellos = new WeakSet() // live iframes that have had a page
const due = new WeakSet() // live iframes to load: new ones, and after reloadLive
const arriving = new WeakMap() // iframe -> its load under way, until a hello or load
const slots = new Set() // the iframes among them that count towards LOADING_AT_ONCE
let starts = [] // when the latest loads started
let rateTimer = 0

// Runs on every view change, relayout and render (updateStill), and as loads arrive.
function loadLive() {
  if (!view) return
  for (const iframe of slots) if (!iframe.isConnected) slots.delete(iframe)
  starts = starts.filter((at) => Date.now() - at < LOAD_SPAN)
  const waiting = []
  for (const node of canvas.nodes) {
    if (!isLive(node) || serversDown.has(new URL(node.url).host)) continue
    const el = elements.get(node.id)?.el
    const iframe = el?.querySelector('iframe')
    if (!iframe || el.hidden || !due.has(iframe)) continue
    const spot = placement(node)
    // The entered frame at once; the others once the view has settled.
    if (node.id === entered) waiting.push({ node, iframe, distance: -1 })
    else if (!moving && spot.near) waiting.push({ node, iframe, distance: spot.distance })
  }
  for (const { node, iframe } of waiting.sort((a, b) => a.distance - b.distance)) {
    if (node.id !== entered && (slots.size >= LOADING_AT_ONCE || starts.length >= LOAD_RATE)) break
    startLoad(iframe, node.url)
  }
  clearTimeout(rateTimer)
  if (starts.length >= LOAD_RATE) rateTimer = setTimeout(loadLive, starts[0] + LOAD_SPAN - Date.now())
}

function startLoad(iframe, url) {
  const load = {}
  due.delete(iframe)
  arriving.set(iframe, load)
  slots.add(iframe)
  starts.push(Date.now())
  setTimeout(() => {
    if (arriving.get(iframe) === load && slots.delete(iframe)) loadLive()
  }, LOAD_PATIENCE)
  iframe.src = url
  watchServer(iframe, url, load)
}

function arrived(iframe) {
  if (!arriving.delete(iframe)) return
  slots.delete(iframe)
  tries.delete(iframe)
  iframe.closest('.node')?.classList.remove('waiting')
  loadLive()
}

// A load that fails gets no load event: while a page hasn't arrived, ask Swift whether the
// server is there at all. One that is may be slow, and its page is left to load.
const serversDown = new Map() // hosts that don't answer -> the timer that asks again
const serverUp = (url) => webkit.messageHandlers.serverUp.postMessage(url)

async function watchServer(iframe, url, load) {
  const giveUp = Date.now() + LOAD_GIVE_UP * 2 ** (tries.get(iframe) ?? 0)
  while (iframe.isConnected && arriving.get(iframe) === load) {
    const up = await serverUp(url)
    if (arriving.get(iframe) !== load) return
    if (!up || Date.now() > giveUp) {
      arriving.delete(iframe)
      slots.delete(iframe)
      due.add(iframe)
      if (up) tries.set(iframe, (tries.get(iframe) ?? 0) + 1)
      else serverDown(url)
      return loadLive() // its slot is free, for another server's frames too
    }
    await new Promise((resolve) => setTimeout(resolve, 4000))
  }
}

function serverDown(url) {
  const host = new URL(url).host
  if (serversDown.has(host)) return
  const retry = async () => {
    const up = await serverUp(url)
    if (!serversDown.has(host)) return // a hello came in meanwhile
    if (up) serverBack(host)
    else serversDown.set(host, setTimeout(retry, 4000))
  }
  serversDown.set(host, setTimeout(retry, 4000))
  markServers()
}

function serverBack(host) {
  clearTimeout(serversDown.get(host))
  if (!serversDown.delete(host)) return
  markServers()
  loadLive()
}

// Only a frame without a page yet says so: one that has a page keeps showing it.
function markServer(el, down) {
  const iframe = el.querySelector('iframe')
  el.classList.toggle('no-server', down && !liveHellos.has(iframe))
  el.querySelector('.w-text').textContent = down ? 'Not running' : 'Waiting to load'
}

function markServers() {
  for (const node of canvas.nodes) {
    const el = isLive(node) && elements.get(node.id)?.el
    if (el) markServer(el, serversDown.has(new URL(node.url).host))
  }
  renderServerBanner()
}

// Signed in or out of the dev server: its frames load their page again, but for the one
// it happened in (`except`), which stays where it is. null: all of them (the sign-in window).
window.reloadLive = (hostname, except = entered) => {
  let rebuild = false
  for (const node of canvas.nodes) {
    if (!isLive(node) || node.id === except || new URL(node.url).hostname !== hostname) continue
    const el = elements.get(node.id)?.el
    const iframe = el?.querySelector('iframe')
    if (!iframe) continue
    if (node.url.includes('#')) {
      // The same address with its #fragment only scrolls: a new frame loads.
      el.remove()
      elements.delete(node.id)
      rebuild = true
    } else {
      // In its turn: it shows its old page until then.
      due.add(iframe)
      arriving.delete(iframe)
      slots.delete(iframe)
    }
  }
  if (rebuild) render()
  else loadLive()
}
// The page is about to move to the dev server's address (Swift), which starts it over and
// gives it storage of its own. keepState hands Swift what would be lost, or null while a
// frame is entered or something is being written or dragged; the new page takes it back.
window.keepState = () => {
  if (entered || draft || gesture || typing() || unsavedEdit()) return null
  return JSON.stringify({
    path, text, view, selection: [...selection], selectedEdge, annotating,
    undoStack, redoStack, editStack, panelTab, hidden: [...hiddenViewports],
    noPanel: document.body.classList.contains('no-panel'),
  })
}
window.restoreState = (s) => {
  if (s.path !== path) return
  // Undo only for the file as it was: an outside change clears it, as in setCanvas.
  if (s.text === text) {
    undoStack.push(...s.undoStack)
    redoStack.push(...s.redoStack)
  }
  editStack.push(...s.editStack)
  setPanel(s.noPanel)
  for (const [key] of VIEWPORTS) setViewportHidden(key, s.hidden.includes(key))
  setPanelTab(s.panelTab)
  view = s.view ?? view
  applyView()
  saveView()
  relayout()
  selection = new Set(s.selection.filter(nodeById))
  selectedEdge = s.selectedEdge
  updateSelection()
  renderEdges()
  if (s.annotating) setAnnotating(true)
}

// One banner for the board while frames wait for their dev server, with the command
// for the project (devServer, from Swift). Copy puts a `cd` in front of it.
let serverBannerText = ''
function renderServerBanner() {
  const hosts = [...new Set(canvas.nodes.filter((n) => isLive(n) && elements.get(n.id)?.el.classList.contains('no-server'))
    .map((n) => new URL(n.url).host))]
  const now = hosts.length ? hosts.join() + (devServer?.copy ?? '') : ''
  if (now === serverBannerText) return
  serverBannerText = now
  serverBar.hidden = !hosts.length
  if (!hosts.length) return
  const names = hosts.length > 1 ? `${hosts.slice(0, -1).join(', ')} and ${hosts.at(-1)}` : hosts[0]
  const banner = serverBar.firstElementChild
  banner.replaceChildren(h('span', {}, h('strong', {}, `No dev server at ${names}.`),
    devServer ? ` Start it in ${devServer.folder}:` : ' Start it in a terminal.'))
  if (devServer) {
    banner.append(h('code', {}, devServer.command), h('button', {
      type: 'button', title: devServer.copy,
      onclick: (e) => { post('copyText', { text: devServer.copy, toast: 'Command copied' }); flashCopied(e.currentTarget) },
    }, 'Copy'))
  }
}

// Messages any frame may send, entered or not (preview-runtime.js).
addEventListener('message', (e) => {
  const data = e.data
  if (!data || typeof data !== 'object') return
  if (!(data.mdLiveHello || data.mdLiveHeight || data.mdLocated || data.mdAnnotatePick || 'mdCanvasComment' in data || data.mdCanvasCopy || data.mdCanvasView || data.mdStale)) return
  const node = canvas.nodes.find((n) => elements.get(n.id)?.el.querySelector('iframe')?.contentWindow === e.source)
  if (!node) return
  if (data.mdLiveHello) {
    const iframe = elements.get(node.id).el.querySelector('iframe')
    liveHellos.add(iframe)
    arrived(iframe)
    iframe.closest('.node').classList.remove('waiting', 'no-server')
    serverBack(new URL(node.url).host)
    renderServerBanner()
    // vh in the page is the screen's height, not the grown frame's (also after its own reload).
    iframe.contentWindow.postMessage({ mdViewport: Math.round(node.height) }, '*')
    syncFrame(node)
  } else if (data.mdLiveHeight) {
    setLiveHeight(node, data.mdLiveHeight)
    reachPin()
  } else if (data.mdStale) {
    elements.get(node.id).el.remove()
    elements.delete(node.id)
    render()
  } else if (data.mdLocated) {
    for (const [id, spot] of Object.entries(data.mdLocated)) pinSpots.set(spotKey(node.id, id), spot)
    renderPins()
    renderEdges()
  } else if (data.mdAnnotatePick) {
    openDraft(node, data.mdAnnotatePick)
  } else if ('mdCanvasComment' in data) {
    setAnnotating(data.mdCanvasComment === 'toggle' ? !annotating : false)
  } else if (data.mdCanvasCopy) {
    copyNotes()
  } else if (data.mdCanvasView && node.id !== entered) {
    frameView(frameOf(node), data.mdCanvasView) // comment mode: any frame hands up pan and zoom
  }
})

// A frame's or card's name above it. `tag` says what the file is, in its type's color,
// as the app's tabs do; the name then goes without its extension.
function label(textContent, withSize = false, tag = null) {
  const el = document.createElement('div')
  el.className = 'label'
  if (tag) el.append(h('span', { class: `tag tag-${tag.toLowerCase()}` }, tag))
  const name = document.createElement('span')
  name.className = 'name'
  name.textContent = textContent
  el.append(name)
  if (withSize) {
    const size = document.createElement('span')
    size.className = 'size'
    el.append(size)
  }
  return el
}

const TASK = /^((?:>\s?)*\s*(?:[-*+]|\d+[.)])\s+)\[[ xX]\](?=\s|$)/

// Swift finds a ticked box by its number among the file's task lines
// (CanvasController.settingTask, mirrored here). marked doesn't make a box of each of those
// (in a comment, an indented block, an empty item), so each line carries its number.
function numberTasks(source) {
  let fence = null
  let count = 0
  return source.split('\n').map((line) => {
    const trimmed = line.replace(/^ +/, '')
    if (fence) {
      if (trimmed.startsWith(fence)) fence = null
      return line
    }
    if (trimmed.startsWith('```') || trimmed.startsWith('~~~')) {
      fence = trimmed.slice(0, 3)
      return line
    }
    const task = TASK.exec(line)
    if (!task) return line
    const index = count++
    const rest = line.slice(task[0].length)
    // A number on an empty item would make a box of it.
    return /\S/.test(rest) ? `${task[0]} \uE000${index}\uE000${rest}` : line
  }).join('\n')
}

// The canvas page can message Swift, so note HTML is always sanitized.
// Task boxes on a .md card can be ticked: Swift writes the change to `file`.
function markdown(source, base, file = null) {
  const el = document.createElement('div')
  el.className = 'markdown'
  // YAML front matter isn't shown on the card (marked would make a heading of it)
  const html = (md) => DOMPurify.sanitize(marked.parse(md.replace(FRONT_MATTER, '')))
  el.innerHTML = html(source)
  if (file) {
    el.dataset.file = file
    const numbered = document.createElement('template')
    numbered.innerHTML = html(numberTasks(source))
    const marks = numbered.content.querySelectorAll('input[type="checkbox"]')
    el.querySelectorAll('input[type="checkbox"]').forEach((box, i) => {
      const index = /^\s*\uE000(\d+)\uE000/.exec(marks[i]?.nextSibling?.textContent ?? '')?.[1]
      if (index === undefined) return // no task line behind it: it can't be ticked
      box.disabled = false
      box.dataset.task = index
    })
  }
  for (const img of el.querySelectorAll('img[src]')) {
    const src = img.getAttribute('src')
    if (!/^[a-z]+:/i.test(src)) img.src = fileURL(resolve(decodePath(src), base))
  }
  for (const a of el.querySelectorAll('a[href]')) a.dataset.base = base
  // ```mermaid becomes its diagram, as in the tab. Other fenced code stays code.
  for (const code of el.querySelectorAll('pre > code.language-mermaid')) {
    const slot = document.createElement('div')
    slot.className = 'diagram'
    slot.dataset.source = code.textContent
    code.parentElement.replaceWith(slot)
    drawDiagram(slot)
  }
  return el
}

// Mermaid is over 3 MB: its own file, added the first time a card has a diagram.
let mermaidLoaded = null
function drawDiagram(slot) {
  mermaidLoaded ??= new Promise((done, fail) => {
    const script = document.createElement('script')
    script.src = 'canvas-mermaid.js'
    script.onload = done
    script.onerror = fail
    document.head.append(script)
  })
  diagramSizes.observe(slot)
  // Drawn in the card, so a gantt chart is the card's width, not the board's.
  mermaidLoaded.then(() => {
    slot.drawnWidth = slot.offsetWidth
    window.mountMermaid(slot, slot.dataset.source,
      document.documentElement.dataset.appTheme === 'dark', slot)
  })
}

// A resized card redraws its diagrams at the new width, once the resize has settled.
const resizedDiagrams = new Set()
let resizeTimer = null
const diagramSizes = new ResizeObserver((entries) => {
  for (const { target } of entries) {
    if (!target.isConnected) diagramSizes.unobserve(target)
    else if (target.drawnWidth !== undefined && target.offsetWidth !== target.drawnWidth) resizedDiagrams.add(target)
  }
  clearTimeout(resizeTimer)
  resizeTimer = setTimeout(() => {
    resizedDiagrams.forEach(drawDiagram)
    resizedDiagrams.clear()
  }, 150)
})

// Cards follow the app's light or dark (Swift sets data-app-theme): redraw their diagrams.
new MutationObserver(() => world.querySelectorAll('.diagram').forEach(drawDiagram))
  .observe(document.documentElement, { attributeFilter: ['data-app-theme'] })

// MARK: Edges

const SIDES = {
  top: [0.5, 0, 0, -1], bottom: [0.5, 1, 0, 1],
  left: [0, 0.5, -1, 0], right: [1, 0.5, 1, 0],
}

function anchor(node, side) {
  const [fx, fy, dx, dy] = SIDES[side]
  const b = box(node)
  return { x: b.x + b.width * fx, y: b.y + b.height * fy, dx, dy }
}

// Facing sides when the file doesn't say.
function guessSides(a, b) {
  const ax = a.x + a.width / 2, ay = a.y + a.height / 2
  const bx = b.x + b.width / 2, by = b.y + b.height / 2
  return Math.abs(bx - ax) >= Math.abs(by - ay)
    ? (bx > ax ? ['right', 'left'] : ['left', 'right'])
    : (by > ay ? ['bottom', 'top'] : ['top', 'bottom'])
}

// An edge can start at an element in its frame (`fromElement`, a data-id): the frame
// reports where that element is (mdLocate, as for pins), under the key `edge:<id>`.
// Without that spot it starts at the frame's side, as any other edge.
let selectedEdge = null // id of the selected edge; apart from `selection`, which holds nodes
let editingEdge = null // id of the edge whose label is being typed
const attr = (value) => String(value).replace(/[&"<>]/g, (c) => `&#${c.charCodeAt(0)};`)

function elementAnchor(node, key, towardX) {
  const spot = pinSpots.get(spotKey(node.id, key))
  const b = box(node)
  if (!spot || spot[0] < 0 || spot[1] < 0 || spot[0] > b.width || spot[1] > b.height) return null
  const x = b.x + spot[0]
  return { x, y: b.y + spot[1], dx: towardX >= x ? 1 : -1, dy: 0 }
}

// Where an edge starts and ends, and the curve between.
function edgeEnds(edge, from, to) {
  const [gf, gt] = guessSides(from, to)
  const tb = box(to)
  const a = (edge.fromElement && elementAnchor(from, `edge:${edge.id}`, tb.x + tb.width / 2)) ||
    anchor(from, Object.hasOwn(SIDES, edge.fromSide) ? edge.fromSide : gf)
  const b = anchor(to, Object.hasOwn(SIDES, edge.toSide) ? edge.toSide : gt)
  return { a, b }
}

function edgeCurve(a, b) {
  const bend = Math.max(40, Math.hypot(b.x - a.x, b.y - a.y) / 3)
  const c1 = { x: a.x + a.dx * bend, y: a.y + a.dy * bend }
  const c2 = { x: b.x + b.dx * bend, y: b.y + b.dy * bend }
  return { d: `M${a.x},${a.y} C${c1.x},${c1.y} ${c2.x},${c2.y} ${b.x},${b.y}`, c1, c2 }
}

function renderEdges() {
  const byId = new Map(canvas.nodes.map((n) => [n.id, n]))
  const parts = []
  // While one is dragged the dots stay as they are: the dragged one holds the pointer.
  const connecting = gesture?.type === 'connect'
  world.querySelectorAll(connecting ? '.edge-label:not(.editing), .edge-origin' : '.edge-label:not(.editing), .edge-origin, .edge-dot').forEach((el) => el.remove())
  const dot = (x, y, data) => world.append(h('div', { class: 'edge-dot', style: `left:${x}px;top:${y}px`, ...data }))
  const reconnecting = connecting ? gesture.edge : null
  const covering = canvas.nodes.filter((n) => n.type !== 'group' && boxes.has(n.id)).map(box) // what a line runs under
  for (const edge of canvas.edges) {
    const from = byId.get(edge.fromNode), to = byId.get(edge.toNode)
    if (!from || !to || edge === reconnecting || !boxes.has(from.id) || !boxes.has(to.id)) continue
    const { a, b } = edgeEnds(edge, from, to)
    const { d, c1, c2 } = edgeCurve(a, b)
    const chosen = edge.id === selectedEdge
    const color = chosen ? 'var(--color-primary)' : colorVar(edge.color) ?? 'var(--color-muted-foreground)'
    const start = edge.fromEnd === 'arrow' ? 'marker-start="url(#arrow)"' : ''
    const end = (edge.toEnd ?? 'arrow') === 'arrow' ? 'marker-end="url(#arrow)"' : ''
    parts.push(`<path d="${d}" style="stroke:${color};color:${color}" ${start} ${end}/>`,
      `<path class="edge-hit" data-edge="${attr(edge.id)}" d="${d}"/>`)
    if (edge.label || edge.id === editingEdge) {
      // The middle of the curve's longest stretch over open board: its own midpoint can
      // lie over a frame (its own, or one the line passes under), where the label reads as
      // part of the design. The label being typed stays put; only its place changes.
      let el = edge.id === editingEdge ? world.querySelector('.edge-label.editing') : null
      if (!el) {
        el = h('div', { class: 'edge-label' + (edge.id === editingEdge ? ' editing' : ''), 'data-edge': edge.id })
        el.textContent = edge.label ?? ''
        world.append(el)
      }
      el.classList.toggle('selected', chosen)
      const at = curvePoint(a, c1, c2, b, openMiddle(a, c1, c2, b, covering))
      el.style.left = `${at.x}px`
      el.style.top = `${at.y}px`
    }
    // From an element: the line runs under its frame to the frame's edge, so a dot on the
    // element shows where it starts.
    if (edge.fromElement && inside(a, box(from))) {
      world.append(h('div', { class: 'edge-origin', style: `left:${a.x}px;top:${a.y}px;background:${color}` }))
    }
    if (chosen && !connecting) {
      dot(a.x, a.y, { 'data-end': 'from' })
      dot(b.x, b.y, { 'data-end': 'to' })
    }
  }
  if (connecting && gesture.point) {
    // The edge being drawn, from its fixed end to the pointer.
    const p = { ...gesture.point, dx: 0, dy: 0 }
    const fixed = gesture.fixed()
    const [a, b] = gesture.end === 'from' ? [p, fixed] : [fixed, p]
    parts.push(`<path class="edge-preview" d="${edgeCurve(a, b).d}" marker-end="url(#arrow)"/>`)
  } else if (!connecting && !selectedEdge) {
    // Handles to draw a new edge: from a selected node, or from the element selected in the entered frame.
    const node = selection.size === 1 && byId.get([...selection][0])
    const at = node && entered === node.id ? (selected?.id && !isLive(node) && elementAnchor(node, 'selected', Infinity))
      : node && node.type !== 'group' && boxes.has(node.id) && anchor(node, 'right')
    if (at) dot(at.x, at.y, { 'data-connect': node.id, 'data-element': entered === node.id ? selected.id : null })
  }
  edgeLayer.innerHTML = '<defs><marker id="arrow" viewBox="0 0 10 10" refX="9" refY="5" ' +
    'markerWidth="8" markerHeight="8" orient="auto-start-reverse">' +
    '<path d="M0,0 L10,5 L0,10 z" fill="context-stroke"/></marker></defs>' + parts.join('')
}

const curvePoint = (a, c1, c2, b, t) => {
  const u = 1 - t
  return {
    x: u * u * u * a.x + 3 * u * u * t * c1.x + 3 * u * t * t * c2.x + t * t * t * b.x,
    y: u * u * u * a.y + 3 * u * u * t * c1.y + 3 * u * t * t * c2.y + t * t * t * b.y,
  }
}
const inside = (p, r) => p.x > r.x && p.x < r.x + r.width && p.y > r.y && p.y < r.y + r.height

// Where along the curve (0–1) the middle of its longest stretch outside the rects is;
// 0.5 when no part of it is outside them.
function openMiddle(a, c1, c2, b, rects) {
  const STEPS = 48
  let best = null, start = null
  for (let i = 0; i <= STEPS + 1; i++) {
    const open = i <= STEPS && !rects.some((r) => inside(curvePoint(a, c1, c2, b, i / STEPS), r))
    if (open && start === null) start = i
    if (!open && start !== null) {
      if (!best || i - 1 - start > best[1] - best[0]) best = [start, i - 1]
      start = null
    }
  }
  return best ? (best[0] + best[1]) / 2 / STEPS : 0.5
}

const edgeById = (id) => canvas.edges.find((e) => e.id === id)

function selectEdge(id) {
  // Pressed again (a double-click's second press): rebuilding now would replace the line under the pointer.
  if (id === selectedEdge && !selection.size) return
  select([])
  selectedEdge = id
  renderEdges()
}

function removeEdge() {
  if (broken) return
  canvas.edges = canvas.edges.filter((e) => e.id !== selectedEdge)
  selectedEdge = null
  renderEdges()
  commit()
}

function editEdgeLabel(edge) {
  editingEdge = edge.id
  renderEdges()
  const el = world.querySelector('.edge-label.editing')
  if (!el) return (editingEdge = null)
  editText(el, (value) => {
    el.remove()
    editingEdge = null
    // The file may have changed while typing: the name goes on the edge as it is now.
    const current = edgeById(edge.id)
    if (current && value !== null && value !== (edge.label ?? '')) {
      if (value) current.label = value
      else delete current.label
      commit()
    }
    renderEdges()
  })
}

// The topmost node (not a group) at a board point.
const nodeAt = (p) => canvas.nodes.findLast((n) => n.type !== 'group' && boxes.has(n.id) &&
  ((b) => p.x >= b.x && p.x <= b.x + b.width && p.y >= b.y && p.y <= b.y + b.height)(box(n)))

// A dot was grabbed: draw a new edge from it, or move one end of the selected edge.
function startConnect(e, dotEl) {
  const edge = dotEl.dataset.end && edgeById(selectedEdge)
  if (edge) {
    const end = dotEl.dataset.end
    const fixedNode = () => nodeById(end === 'to' ? edge.fromNode : edge.toNode)
    startGesture(e, {
      type: 'connect', edge, end,
      fixed: () => {
        const from = nodeById(edge.fromNode), to = nodeById(edge.toNode)
        const ends = from && to ? edgeEnds(edge, from, to) : null
        return ends ? (end === 'to' ? ends.a : ends.b) : anchor(fixedNode(), 'right')
      },
      other: edge[end === 'to' ? 'fromNode' : 'toNode'],
    })
    return
  }
  const node = nodeById(dotEl.dataset.connect)
  if (!node) return
  const fromElement = dotEl.dataset.element || null
  startGesture(e, {
    type: 'connect', fromNode: node.id, fromElement, other: node.id,
    fixed: () => (fromElement && elementAnchor(node, 'selected', gesture?.point?.x ?? Infinity)) || anchor(node, 'right'),
  })
}

function moveConnect(e) {
  gesture.point = toWorld(e.clientX, e.clientY)
  const over = nodeAt(gesture.point)
  gesture.over = over && over.id !== gesture.other ? over : null
  for (const [id, { el }] of elements) el.classList.toggle('connect-target', id === gesture.over?.id)
  renderEdges()
}

function endConnect(done) {
  if (!done.moved || !done.over || broken) return renderEdges()
  if (done.edge) {
    // Moved to another node: the side the file gave no longer applies, nor the element.
    if (done.end === 'to') {
      done.edge.toNode = done.over.id
      delete done.edge.toSide
    } else {
      done.edge.fromNode = done.over.id
      delete done.edge.fromSide
      delete done.edge.fromElement
    }
    commit()
    return renderEdges() // still selected, so selectEdge wouldn't draw it
  }
  const edge = { id: newId(), fromNode: done.fromNode, toNode: done.over.id }
  if (done.fromElement) {
    edge.fromElement = done.fromElement
    pinSpots.set(spotKey(done.fromNode, `edge:${edge.id}`), pinSpots.get(spotKey(done.fromNode, 'selected')))
  }
  canvas.edges.push(edge)
  commit()
  selectEdge(edge.id)
  syncFrame(nodeById(edge.fromNode))
  editEdgeLabel(edge)
}

// The board's edges in and out of a node, by file, for the agent.
function nodeName(n) {
  if (!n) return null
  if (n.type === 'file') return relativePath(resolve(n.file))
  if (n.type === 'link') return n.url
  return n.label ?? n.text?.split('\n')[0].slice(0, 60) ?? n.id
}
const edgesOf = (node) => canvas.edges.filter((e) => e.fromNode === node.id || e.toNode === node.id)
function describeEdge(e) {
  const out = { from: nodeName(nodeById(e.fromNode)), to: nodeName(nodeById(e.toNode)) }
  if (e.fromElement) out.fromElement = e.fromElement
  if (e.label) out.label = e.label
  return out
}

// MARK: View

const FLAT_BELOW = 0.5
let laidOutAt = null // zoom the groups' label room was set for
function applyView() {
  // Groups make room for labels at this zoom; while zooming that waits for the end.
  if (labelRoom && laidOutAt !== view.z && !zooming) { laidOutAt = view.z; relayout() }
  world.style.transform = `translate(${view.x}px, ${view.y}px) scale(${view.z})`
  // Its own layer is drawn at full size whatever the zoom: far out, what's on screen is
  // many screens of it. Below FLAT_BELOW it's painted with the page instead, at screen size.
  world.style.willChange = view.z < FLAT_BELOW ? 'auto' : 'transform'
  world.style.setProperty('--z', view.z) // labels keep their screen size
  world.classList.toggle('no-frame-labels', !frameLabels())
  viewport.style.backgroundSize = `${GRID * view.z}px ${GRID * view.z}px`
  viewport.style.backgroundPosition = `${view.x}px ${view.y}px`
  zoomLabel.textContent = `${Math.round(view.z * 100)}%`
  saveView()
  updateStill()
  if (!moving) wantPictures()
}

// Wheel, pinch and pan move the view at most once per frame; 150 ms after the last move
// the gesture has settled.
let viewQueued = false
let zooming = false
let moving = false // until the view settles: no pages are made or dropped meanwhile
let settleTimer = null
let gestureFrame = null // the frame handing up the current gesture (frameView)
function requestView() {
  moving = true
  if (!viewQueued) {
    viewQueued = true
    requestAnimationFrame(() => { viewQueued = false; applyView() })
  }
  clearTimeout(settleTimer)
  settleTimer = setTimeout(settleView, 150)
}

function settleView() {
  zooming = false
  moving = false
  gestureFrame = null
  applyView()
}

// An .html frame only has a page (an iframe) while it's live or was live lately: at most
// MAX_LIVE are live, the ones nearest the middle of the screen (the picture looks the same),
// and at most MAX_LOADED keep their page. A board then costs what's on screen, not its size.
const STILL_BELOW = 0.2
const MAX_LIVE = 24
const MAX_LOADED = 48
// A page bigger than this (a long desktop page) isn't made live for being near: WebKit
// draws all of it again at every zoom. It's live while entered, woken or in a gesture, and
// from TALL_LIVE_FROM on so are the MAX_TALL_LIVE of them on screen nearest its middle.
const TALL_AREA = 1440 * 2500
const MAX_TALL_LIVE = 4
const MAX_TALL_LOADED = 8
const isTall = (node) => node.width * box(node).height > TALL_AREA
const TALL_LIVE_FROM = 0.3
const liveTick = new Map() // node id -> when its frame was last live, to drop the oldest page
let tick = 0
let woken = null // annotating: a frame clicked awake, so the next click can pin a note
let viewportSize = null // [width, height], read once and on window resize

// Near: within half a screen of it. Distance: of its middle from the screen's. Reach: of
// its nearest point from the screen's middle (a long page's own middle may be far below).
function placement(node) {
  viewportSize ??= [viewport.clientWidth, viewport.clientHeight]
  const [width, height] = viewportSize
  const b = box(node)
  const x = b.x * view.z + view.x, y = b.y * view.z + view.y
  const w = b.width * view.z, h = b.height * view.z
  return {
    near: x < width * 1.5 && x + w > -width * 0.5 && y < height * 1.5 && y + h > -height * 0.5,
    distance: Math.hypot(x + w / 2 - width / 2, y + h / 2 - height / 2),
    onScreen: x < width && x + w > 0 && y < height && y + h > 0,
    reach: Math.hypot(Math.max(x - width / 2, 0, width / 2 - x - w), Math.max(y - height / 2, 0, height / 2 - y - h)),
  }
}

// A frame shows a picture of its page instead of the page itself (Swift renders it,
// wantPictures) while zooming and below STILL_BELOW, so WebKit doesn't redraw every
// page at every step; a frame far off screen isn't drawn at all. The entered frame and
// a live frame on screen always stay live (a live frame has no picture). Runs on every
// view change, relayout and render.
function updateStill() {
  if (!view) return
  const pages = [] // .html frames: { node, el, ...placement(node) }
  for (const node of canvas.nodes) {
    const el = elements.get(node.id)?.el
    if (!el?.classList.contains('frame') || el.classList.contains('building')) continue
    // A hidden frame is nowhere near the screen: no page for it, and no place among the live.
    const spot = el.hidden ? { near: false, onScreen: false } : placement(node)
    if (isLive(node)) setStill(node, el, node.id !== entered && node.id !== gestureFrame && !spot.near)
    else pages.push({ node, el, ...spot })
  }
  const live = new Set([entered, gestureFrame, woken])
  if (!zooming && view.z >= STILL_BELOW) {
    const tall = (p) => isTall(p.node)
    pages.filter((p) => p.near && !tall(p)).sort((a, b) => a.distance - b.distance)
      .slice(0, MAX_LIVE).forEach((p) => live.add(p.node.id))
    if (view.z >= TALL_LIVE_FROM) {
      pages.filter((p) => p.onScreen && tall(p)).sort((a, b) => a.reach - b.reach)
        .slice(0, MAX_TALL_LIVE).forEach((p) => live.add(p.node.id))
    }
  }
  for (const { node, el } of pages) {
    let on = live.has(node.id)
    if (on) liveTick.set(node.id, ++tick)
    if (on && !el.querySelector('iframe')) {
      // Its page once the view settles; the frames being worked in at once.
      if (moving && node.id !== entered && node.id !== woken) on = false
      else ensurePage(node, el)
    }
    setStill(node, el, !on)
  }
  for (const { node, el, near } of pages) showPicture(node, el.querySelector('.still-image'), near)
  if (!moving) dropPages(pages)
  loadLive()
}

function setStill(node, el, still) {
  // Back to live: the picture stays on top a moment, until WebKit has painted the
  // page again, so the frame doesn't flash empty. A new page: until it has loaded.
  if (!still && el.classList.contains('still')) {
    el.classList.add('waking')
    clearTimeout(el.wakeTimer)
    const loading = !isLive(node) && !loadedFrames.has(el.querySelector('iframe'))
    if (!loading) el.wakeTimer = setTimeout(() => el.classList.remove('waking'), 400)
  } else if (still) {
    el.classList.remove('waking')
  }
  el.classList.toggle('still', still)
}

// Inside the frame's body, so the node itself never moves (that would reload the page).
function ensurePage(node, el) {
  const frame = document.createElement('iframe')
  // No allow-same-origin: a prototype can't reach the canvas page or Swift.
  frame.setAttribute('sandbox', 'allow-scripts allow-forms')
  // The screen it stands for, so vh means that and not the drawn height (preview-runtime.js).
  frame.src = `${fileURL(resolve(node.file))}&lkvh=${Math.round(node.height)}`
  el.dataset.vh = Math.round(node.height)
  frame.addEventListener('load', () => {
    if (!frame.isConnected) return
    loadedFrames.add(frame)
    clearTimeout(el.wakeTimer)
    el.wakeTimer = setTimeout(() => el.classList.remove('waking'), 100) // once it has painted
    frameLoaded(node.id)
  })
  el.querySelector('.shield').before(frame)
}

// Past MAX_LOADED, still frames lose their page, the one live longest ago first. Long
// pages before that, past MAX_TALL_LOADED: a hidden one still holds all of its page.
function dropPages(pages) {
  const drop = (kept, max) => {
    const loaded = kept.filter((p) => p.el.querySelector('iframe'))
    loaded.filter((p) => p.el.classList.contains('still'))
      .sort((a, b) => (liveTick.get(a.node.id) ?? 0) - (liveTick.get(b.node.id) ?? 0))
      .slice(0, Math.max(0, loaded.length - max))
      .forEach((p) => p.el.querySelector('iframe').remove())
  }
  drop(pages.filter((p) => isTall(p.node)), MAX_TALL_LOADED)
  drop(pages, MAX_LOADED)
}

let saveQueued = false
function saveView() {
  if (saveQueued) return
  saveQueued = true
  requestAnimationFrame(() => {
    saveQueued = false
    try { sessionStorage.setItem(`view:${path}`, JSON.stringify(view)) } catch {}
  })
}

function restoreView() {
  try { return JSON.parse(sessionStorage.getItem(`view:${path}`)) } catch { return null }
}

// All of the board in the middle of the screen. Nodes far apart don't all fit at MIN_ZOOM,
// which can leave that empty: then the nodes around one of them, those nearest what's on
// screen, or before there is a view, where there are most.
function fitView() {
  const all = canvas.nodes.filter((n) => boxes.has(n.id))
  if (!all.length) return { x: 0, y: 0, z: 1 }
  const pad = 64
  const width = viewport.clientWidth, height = viewport.clientHeight // the board, beside the panel
  const around = (rects) => ({
    minX: Math.min(...rects.map((r) => r.x)), minY: Math.min(...rects.map((r) => r.y)) - LABEL,
    maxX: Math.max(...rects.map((r) => r.x + r.width)), maxY: Math.max(...rects.map((r) => r.y + r.height)),
  })
  const fit = ({ minX, minY, maxX, maxY }) => {
    const z = clampZoom(Math.min(1, (width - pad * 2) / (maxX - minX), (height - pad * 2) / (maxY - minY)))
    return {
      z,
      x: (width - (maxX - minX) * z) / 2 - minX * z,
      y: (height - (maxY - minY) * z) / 2 - minY * z,
    }
  }
  const whole = fit(around(all.map(box)))
  const nodes = all.filter((n) => n.type !== 'group')
  const rects = (nodes.length ? nodes : all).map(box)
  // A group on screen is something to see too, unless it's bigger than the screen: stretched
  // around far nodes, its blank inside can be all there is.
  const groups = all.filter((n) => n.type === 'group').map(box)
    .filter((g) => g.width * MIN_ZOOM <= width && g.height * MIN_ZOOM <= height)
  const { x, y, z } = whole
  if ([...rects, ...groups].some((r) => r.x * z + x < width && (r.x + r.width) * z + x > 0 &&
    r.y * z + y < height && (r.y + r.height) * z + y > 0)) return whole
  // c and the nodes nearest it, as many as are wholly on screen together at MIN_ZOOM.
  const near = (c) => {
    const away = (r) => Math.hypot(r.x + r.width / 2 - c.x - c.width / 2, r.y + r.height / 2 - c.y - c.height / 2)
    let part = { ...around([c]), count: 1 }
    for (const r of rects.filter((r) => r !== c).sort((a, b) => away(a) - away(b))) {
      const minX = Math.min(part.minX, r.x), minY = Math.min(part.minY, r.y - LABEL)
      const maxX = Math.max(part.maxX, r.x + r.width), maxY = Math.max(part.maxY, r.y + r.height)
      if ((maxX - minX) * MIN_ZOOM <= width && (maxY - minY) * MIN_ZOOM <= height) {
        part = { minX, minY, maxX, maxY, count: part.count + 1 }
      }
    }
    return part
  }
  const parts = rects.map(near)
  if (view) {
    // By their middles, where a fit puts the screen's: ⌘0 again stays.
    const cx = (width / 2 - view.x) / view.z, cy = (height / 2 - view.y) / view.z
    const far = (p) => Math.hypot((p.minX + p.maxX) / 2 - cx, (p.minY + p.maxY) / 2 - cy)
    parts.sort((a, b) => far(a) - far(b))
  } else parts.sort((a, b) => b.count - a.count)
  return fit(parts[0])
}

const MIN_ZOOM = 0.05
const clampZoom = (z) => Math.min(4, Math.max(MIN_ZOOM, z))

function zoomAt(z, cx, cy) {
  z = clampZoom(z)
  view = { z, x: cx - (cx - view.x) * (z / view.z), y: cy - (cy - view.y) * (z / view.z) }
  if (!zooming) { zooming = true; updateStill() }
  requestView()
}

// Scrolling pans; pinch (ctrl+wheel) and ⌘+wheel, for a mouse, zoom. A live frame or
// a selected card that can scroll keeps its own scrolling.
viewport.addEventListener('wheel', (e) => {
  if (!view) return
  const zoom = e.ctrlKey || e.metaKey
  const scroller = e.target.closest?.('.node.live .body')
  if (!zoom && scroller && scroller.scrollHeight > scroller.clientHeight) return
  e.preventDefault()
  wheelBy(e.deltaX, e.deltaY, zoom, e.clientX - boardLeft(), e.clientY)
}, { passive: false })

function wheelBy(dx, dy, zoom, cx, cy) {
  if (zoom) {
    zoomAt(view.z * Math.exp(-dy * 0.01), cx, cy)
  } else {
    view.x -= dx
    view.y -= dy
    requestView()
  }
}

// WebKit's own trackpad pinch.
let pinchStart = 1
addEventListener('gesturestart', (e) => { e.preventDefault(); pinchStart = view?.z ?? 1 })
addEventListener('gesturechange', (e) => {
  e.preventDefault()
  if (view) zoomAt(pinchStart * e.scale, e.clientX - boardLeft(), e.clientY)
})

// ⌘0, ⌘= and ⌘- around the middle of the board.
function zoomKey(key) {
  const cx = viewport.clientWidth / 2, cy = innerHeight / 2
  if (key === '0') { view = fitView(); applyView() }
  else if (key === '=' || key === '+') zoomAt(view.z * 1.25, cx, cy)
  else if (key === '-') zoomAt(view.z / 1.25, cx, cy)
  else return false
  return true
}

// Pan and zoom from inside the entered frame (preview-runtime.js), in the frame's
// own pixels: scaled to the board so a zoom stays under the pointer.
function frameView(frame, { wheel, pinch, space, key, x, y }) {
  if (!view) return
  // From the view, not the iframe's rect: reading that forces a layout per wheel event.
  // The frame a gesture comes from stays live until it settles: hidden, it would lose the rest.
  if (wheel || pinch !== undefined) gestureFrame = frame.node.id
  const b = box(frame.node)
  const at = (fx, fy) => [view.x + (b.x + (fx ?? b.width / 2)) * view.z, view.y + (b.y + (fy ?? b.height / 2)) * view.z]
  if (wheel) wheelBy(wheel.dx, wheel.dy, wheel.zoom, ...at(wheel.x, wheel.y))
  else if (pinch === 'start') pinchStart = view.z
  else if (typeof pinch === 'number') zoomAt(pinchStart * pinch, ...at(x, y))
  else if (typeof space === 'boolean') setSpace(space)
  else if (key) zoomKey(key)
}

zoomLabel.addEventListener('click', () => { view = fitView(); applyView() })
helpButton.addEventListener('click', () => { help.hidden = !help.hidden })

addEventListener('pointerdown', (e) => {
  if (!e.target.closest('#help, #help-button')) help.hidden = true
}, true)

let spaceHeld = false
// While space is down, the shield covers an entered frame too, so a drag pans.
function setSpace(held) {
  spaceHeld = held
  document.body.classList.toggle('panning', held)
}
// Keys belong to the text being typed: a rename, or a field in the panel.
const typing = () => {
  const el = document.activeElement
  return !!el && (el.isContentEditable || el.matches('input, textarea, select'))
}

addEventListener('keydown', (e) => {
  if (!view || typing()) return
  if (e.key === 'Escape' && picker) { closePicker(); return }
  if (e.key === 'Escape' && draft) { written(draft.el) ? focusDraft() : closeDraft(); return }
  if (e.key === 'Escape' && annotating) { setAnnotating(false); return }
  if (e.key === 'Escape' && picked.size) { picked.clear(); renderPins(); renderPanel(); return }
  if (e.key === 'a' && !e.metaKey && !e.ctrlKey && !e.altKey) { e.preventDefault(); setAnnotating(!annotating); return }
  if (e.key === ' ') { setSpace(true); e.preventDefault(); return }
  if (e.key === 'Escape') {
    help.hidden = true
    if (entered) leaveFrame()
    else select([])
  }
  if (e.key === '?') { help.hidden = !help.hidden; return }
  if (e.key === 'p' && !e.metaKey && entered) { toggleInteract(); return }
  if ((e.key === 'Backspace' || e.key === 'Delete') && !e.metaKey) {
    if (entered && selected) { editStructure('remove'); e.preventDefault() }
    else if (entered) return
    else if (selectedEdge) { removeEdge(); e.preventDefault() }
    else if (removeNodes()) e.preventDefault()
    return
  }
  if (e.metaKey && e.key.toLowerCase() === 'd' && entered && selected) { editStructure('duplicate'); e.preventDefault(); return }
  if (!e.metaKey) return
  const key = e.key.toLowerCase()
  if (key === 'c' && (e.shiftKey || (annotating && !textSelected()))) copyNotes()
  else if (key === 'z') history(e.shiftKey)
  else if (key === 'g' && e.shiftKey) removeNodes((n) => n.type === 'group')
  else if (key === 'g') groupSelection()
  else if (!zoomKey(key)) return
  e.preventDefault()
})
addEventListener('keyup', (e) => { if (e.key === ' ') setSpace(false) })
addEventListener('blur', () => { if (!enteredFrame()) setSpace(false) })

// Messages from the entered frame (preview-runtime.js).
addEventListener('message', (e) => {
  const frame = enteredFrame()
  if (!frame || e.source !== frame.iframe.contentWindow || !e.data || typeof e.data !== 'object') return
  const data = e.data
  if (data.mdCanvasView) frameView(frame, data.mdCanvasView)
  else if (data.mdCanvasEscape) leaveFrame()
  else if (data.mdCanvasInteract) toggleInteract()
  else if (data.mdCanvasHistory) history(data.mdCanvasHistory.redo)
  else if ('mdSelect' in data) {
    const wanted = measuring
    measuring = null
    setSelected(data.mdSelect)
    if (wanted && wanted.id === selected?.id) writeSize(wanted.axis, 'fixed')
  }
  else if (data.mdText) textEdited(data.mdText)
  else if (data.mdCanvasElement) editStructure(data.mdCanvasElement)
})

// MARK: Selection

function select(ids) {
  selection = new Set(ids)
  selectedEdge = null
  if (entered && !selection.has(entered)) leaveFrame()
  updateSelection()
  renderEdges()
}

// Swift compares the dev server's cookies from when a live frame is entered to when it's left.
let liveEntered = null
function reportLiveFrame() {
  const node = entered && nodeById(entered)
  const id = node && isLive(node) ? entered : null
  if (id === liveEntered) return
  post('liveFrame', { left: liveEntered, entered: id })
  liveEntered = id
}

function updateSelection() {
  reportLiveFrame()
  for (const [id, { el }] of elements) {
    el.classList.toggle('selected', selection.has(id))
    el.classList.toggle('entered', id === entered)
    // A frame is live only when entered; a selected card scrolls on its own.
    el.classList.toggle('live', selection.size === 1 && selection.has(id) && !el.classList.contains('frame'))
  }
}

const nodeById = (id) => canvas.nodes.find((n) => n.id === id)

const within = (n, r) => n.x >= r.x && n.y >= r.y && n.x + n.width <= r.x + r.width && n.y + n.height <= r.y + r.height

// Groups take the nodes inside them along.
function contained(group) {
  return canvas.nodes.filter((n) => n !== group && within(n, group))
}

// Screen to board: where the board starts on screen.
const boardLeft = () => viewport.offsetLeft
const toWorld = (cx, cy) => ({ x: (cx - boardLeft() - view.x) / view.z, y: (cy - view.y) / view.z })

function rectFrom(a, b) {
  const x = Math.min(a.x, b.x), y = Math.min(a.y, b.y)
  return { x: Math.round(x), y: Math.round(y), width: Math.round(Math.abs(b.x - a.x)), height: Math.round(Math.abs(b.y - a.y)) }
}

// Marquee: nodes it touches, but groups only when they're fully inside. As drawn: a hidden
// node can't be selected.
function inRect(r) {
  return canvas.nodes.filter((n) => boxes.has(n.id) && ((b) => n.type === 'group'
    ? within(b, r)
    : b.x < r.x + r.width && b.x + b.width > r.x && b.y < r.y + r.height && b.y + b.height > r.y)(box(n)))
}

// MARK: Groups

const newId = () => crypto.randomUUID().replaceAll('-', '').slice(0, 16)
const GROUP_PAD = 40

// ⌘G: a group around the selection.
function groupSelection() {
  const nodes = canvas.nodes.filter((n) => selection.has(n.id))
  if (!nodes.length || broken) return
  addGroup(groupAround(nodes))
}

function groupAround(nodes) {
  const x = Math.min(...nodes.map((n) => n.x)) - GROUP_PAD
  const y = Math.min(...nodes.map((n) => n.y)) - GROUP_PAD
  const width = Math.max(...nodes.map((n) => n.x + n.width)) + GROUP_PAD - x
  const height = Math.max(...nodes.map((n) => n.y + n.height)) + GROUP_PAD - y
  return { x, y, width, height }
}

function addGroup(rect) {
  const group = { id: newId(), type: 'group', label: 'Group', ...rect }
  canvas.nodes.unshift(group) // first in the file: behind everything
  render()
  select([group.id])
  commit()
  rename(group)
}

// ⌫ on the board: the selected frames, cards and groups leave the board, with their
// edges. Files stay on disk, and ⌘Z brings the nodes back. A group's nodes stay. ⌘⇧G
// takes only the selected groups.
function removeNodes(only = () => true) {
  const ids = new Set(canvas.nodes.filter((n) => selection.has(n.id) && only(n)).map((n) => n.id))
  if (!ids.size || broken) return false
  canvas.nodes = canvas.nodes.filter((n) => !ids.has(n.id))
  canvas.edges = canvas.edges.filter((e) => !ids.has(e.fromNode) && !ids.has(e.toNode))
  select([])
  render()
  commit()
  return true
}

function rename(group) {
  const name = elements.get(group.id)?.el.querySelector('.label .name')
  if (!name) return
  editText(name, (value) => {
    // The file may have changed while typing: the name goes on the group as it is now.
    const current = nodeById(group.id)
    if (current && value && value !== group.label) {
      current.label = value
      render()
      commit()
    } else {
      name.textContent = current?.label || 'Group'
    }
  })
}

// Types into `el` in place: done(text) on Enter or blur, done(null) on Escape.
function editText(el, done) {
  el.contentEditable = 'plaintext-only'
  el.focus()
  getSelection()?.selectAllChildren(el)
  const finish = (save) => {
    el.removeEventListener('blur', onBlur)
    el.removeEventListener('keydown', onKey)
    el.contentEditable = 'false'
    done(save ? el.textContent.trim() : null)
  }
  const onBlur = () => finish(true)
  const onKey = (e) => {
    e.stopPropagation()
    if (e.key === 'Enter') { e.preventDefault(); el.blur() }
    if (e.key === 'Escape') { finish(false); el.blur() }
  }
  el.addEventListener('blur', onBlur)
  el.addEventListener('keydown', onKey)
}

function setColor(group, color) {
  if (color) group.color = color
  else delete group.color
  render()
  commit()
}

// MARK: Moving, resizing, marquee

viewport.addEventListener('pointerdown', (e) => {
  if (!view || (e.button !== 0 && e.button !== 2) || e.target.isContentEditable) return
  if (e.button === 0 && spaceHeld) {
    startGesture(e, { type: 'pan', x: view.x, y: view.y })
    return
  }
  if (e.button === 0 && e.target.closest('.edge-dot')) {
    startConnect(e, e.target.closest('.edge-dot'))
    return
  }
  const edgeEl = e.target.closest('[data-edge]')
  if (edgeEl) {
    e.preventDefault()
    selectEdge(edgeEl.dataset.edge)
    return
  }
  const swatch = e.target.closest('.palette [data-color]')
  if (swatch) {
    e.preventDefault()
    const group = nodeById(swatch.closest('.node').dataset.id)
    if (group) setColor(group, swatch.dataset.color)
    return
  }
  let el = e.target.closest('.node')
  // A group is grabbed by its label; its inside is canvas.
  if (el?.classList.contains('node-group') && !e.target.closest('.label, .resize')) el = null
  const node = el && nodeById(el.dataset.id)
  // Annotating, a frame showing its picture wakes on a click: the next one pins a note.
  if (annotating && e.button === 0 && node?.type === 'file' && el.classList.contains('still')) {
    e.preventDefault()
    woken = node.id
    updateStill()
    return
  }
  if (entered && node?.id !== entered) leaveFrame()
  if (!node) {
    if (e.button !== 0) return select([])
    const start = toWorld(e.clientX, e.clientY)
    if (e.altKey) {
      select([])
      startGesture(e, { type: 'draw', start })
    } else {
      const keep = e.shiftKey ? [...selection] : []
      if (!e.shiftKey) select([])
      startGesture(e, { type: 'marquee', start, keep })
    }
    return
  }
  if (e.shiftKey && e.button === 0) {
    // Shift-click adds to or takes from the selection.
    const ids = new Set(selection)
    ids.has(node.id) ? ids.delete(node.id) : ids.add(node.id)
    select(ids)
    return
  }
  if (!selection.has(node.id)) select([node.id])
  if (e.button !== 0) return // right-click selects, for Copy as Reference
  if (e.target.closest('.resize')) {
    startGesture(e, { type: 'resize', node, width: node.width, height: node.height })
    return
  }
  // Frames move by their label; clicking a resting frame only brings it to life.
  // Cards move by any part that isn't a link.
  if (e.target.closest('.shield, a, .markdown input')) return
  if (e.target.closest('.label') || !el.classList.contains('frame')) {
    // The whole selection moves, groups with what's inside them.
    const moving = new Set()
    for (const n of canvas.nodes.filter((n) => selection.has(n.id))) {
      moving.add(n)
      if (n.type === 'group') contained(n).forEach((c) => moving.add(c))
    }
    startGesture(e, { type: 'move', nodes: [...moving].map((n) => ({ n, x: n.x, y: n.y })) })
  }
})

function startGesture(e, g) {
  e.preventDefault() // no native selection or image drag alongside ours
  getSelection()?.removeAllRanges()
  gesture = { ...g, startX: e.clientX, startY: e.clientY, moved: false, target: e.target, id: e.pointerId }
  try { e.target.setPointerCapture(e.pointerId) } catch {}
  document.body.classList.add('dragging')
}

function showMarquee(r) {
  Object.assign(marquee.style, {
    left: `${r.x * view.z + view.x + boardLeft()}px`, top: `${r.y * view.z + view.y}px`,
    width: `${r.width * view.z}px`, height: `${r.height * view.z}px`,
  })
  marquee.hidden = false
}

viewport.addEventListener('pointermove', (e) => {
  if (!gesture) return
  const sx = e.clientX - gesture.startX, sy = e.clientY - gesture.startY
  if (!gesture.moved && Math.hypot(sx, sy) < 3) return
  if (!gesture.moved && gesture.type === 'move') {
    frozen = new Map(canvas.nodes.filter((n) => n.type !== 'group' && boxes.has(n.id)).map((n) => [n.id, { x: box(n).x - n.x, y: box(n).y - n.y }]))
  }
  gesture.moved = true
  if (gesture.type === 'pan') {
    view.x = gesture.x + sx
    view.y = gesture.y + sy
    requestView()
    return
  }
  if (gesture.type === 'connect') return moveConnect(e)
  if (gesture.type === 'marquee' || gesture.type === 'draw') {
    gesture.rect = rectFrom(gesture.start, toWorld(e.clientX, e.clientY))
    showMarquee(gesture.rect)
    marquee.classList.toggle('draw', gesture.type === 'draw')
    if (gesture.type === 'marquee') select([...gesture.keep, ...inRect(gesture.rect).map((n) => n.id)])
    return
  }
  const dx = Math.round(sx / view.z), dy = Math.round(sy / view.z)
  if (gesture.type === 'move') {
    for (const { n, x, y } of gesture.nodes) {
      n.x = x + dx
      n.y = y + dy
    }
  } else {
    gesture.node.width = Math.max(80, gesture.width + dx)
    gesture.node.height = Math.max(60, gesture.height + dy)
  }
  relayout()
})

function endGesture() {
  if (!gesture) return
  const done = gesture
  if (done.type === 'move' && done.moved) settle(done.nodes)
  cancelGesture()
  if (done.type === 'connect') return endConnect(done)
  if (!done.moved) return
  if (done.type === 'resize') {
    // A width of a viewport that's off turns it on again: what was just resized shows.
    if (isHidden(done.node)) setViewportHidden(viewportOf(done.node), false)
    place(done.node)
    renderViewportButtons() // its width may be another viewport's now
  }
  if (done.type === 'move') wantPictures() // frames moved into view
  if (done.type === 'move' || done.type === 'resize') commit()
  else if (done.type === 'draw' && done.rect.width >= 40 && done.rect.height >= 40) addGroup(done.rect)
}

viewport.addEventListener('pointerup', endGesture)
viewport.addEventListener('pointercancel', endGesture)

function cancelGesture() {
  if (!gesture) return
  try { gesture.target.releasePointerCapture(gesture.id) } catch {}
  gesture = null
  frozen = null
  world.querySelectorAll('.connect-target').forEach((el) => el.classList.remove('connect-target'))
  marquee.hidden = true
  document.body.classList.remove('dragging')
}

function commit() {
  if (broken) return
  const newText = JSON.stringify(canvas, null, '\t') + '\n'
  if (newText === text) return
  undoStack.push(text)
  if (undoStack.length > 200) undoStack.shift()
  redoStack.length = 0
  undidInFrame = false
  text = newText
  post('contentChanged', newText)
}

function restore(from, to) {
  if (broken || !from.length) return
  cancelGesture()
  to.push(text)
  text = from.pop()
  canvas = JSON.parse(text.trim() ? text : '{}')
  canvas.nodes ??= []
  canvas.edges ??= []
  select([...selection].filter((id) => nodeById(id)))
  render()
  canvas.nodes.forEach(syncFrame)
  post('contentChanged', text)
}
const undo = () => {
  undidInFrame = false
  restore(undoStack, redoStack)
}
const redo = () => restore(redoStack, undoStack)

// ⌘Z while a frame is entered undoes its last panel or text edit; otherwise the board's own history.
function history(shift) {
  const frame = !shift && enteredFrame()
  const last = frame ? editStack.findLastIndex((edit) => edit.path === frame.path) : -1
  if (shift) {
    if (!undidInFrame) redo() // not an older board change instead
  } else if (last >= 0) {
    undidInFrame = true
    undoEdit(frame, editStack.splice(last, 1)[0])
  } else undo()
}

// MARK: Editing a frame

// Double-click a frame: its elements can be selected and edited (preview-runtime.js).
// Interact turns that off so the prototype can be clicked through.
const hint = document.getElementById('hint')
const interactButton = document.getElementById('interact')
const hintText = document.getElementById('hint-text')

function frameOf(node) {
  const iframe = elements.get(node.id)?.el.querySelector('iframe') ?? null
  const live = isLive(node)
  return { node, iframe, live, path: live || !node.file ? null : resolve(node.file) }
}

// Other frames of the same page show an edit too: the file they'd reload from is likeit's own.
function sendToOthers(frame, message) {
  for (const node of canvas.nodes) {
    if (node.type !== 'file' || node.id === frame.node.id || resolve(node.file) !== frame.path) continue
    frameSend(frameOf(node), message)
  }
}

function enteredFrame() {
  const node = entered && nodeById(entered)
  const frame = node ? frameOf(node) : null
  return frame?.iframe ? frame : null
}

const frameSend = (frame, message) => frame?.iframe?.contentWindow.postMessage(message, '*')

// A live frame is always clicked through: its source is the app's code, not a file
// the panel can edit.
function enterFrame(node) {
  entered = node.id
  interactive = isLive(node)
  selected = null
  select([node.id])
  updateStill() // its page, if it had none: frameLoaded sends mdEdit then
  frameSend(enteredFrame(), { mdEdit: !interactive })
  renderHint()
  renderPanel()
  reportSelection()
}

function leaveFrame() {
  if (!entered) return
  const node = nodeById(entered)
  const frame = node && frameOf(node) // its path even if it has no page
  closePicker()
  frameSend(frame, { mdEdit: false })
  if (frame?.path) post('frameSelection', { path: frame.path, selection: null })
  entered = null
  undidInFrame = false
  interactive = false
  selected = null
  updateStill()
  renderHint()
  renderPanel()
  updateSelection()
  renderEdges()
}

function toggleInteract() {
  if (!entered || enteredFrame()?.live) return
  interactive = !interactive
  frameSend(enteredFrame(), { mdEdit: !interactive })
  setSelected(null)
  renderHint()
}

// A frame that reloads from disk starts over: its edit mode and selection went with the old page.
function frameLoaded(id) {
  syncFrame(nodeById(id))
  if (id !== entered) return
  frameSend(enteredFrame(), { mdEdit: !interactive })
  setSelected(null)
}

function setSelected(data) {
  if (data?.id !== selected?.id) {
    closePicker() // its preview goes back on the element it was opened for
    minMaxOpen = false
  }
  selected = data ?? null
  // The dot to draw an edge from it goes where the frame says the element is.
  pinSpots.delete(spotKey(entered, 'selected'))
  if (entered) syncFrame(nodeById(entered))
  renderEdges()
  renderPanel()
  reportSelection()
}

// The agent's view of the selection: Swift writes .design/selection.json.
function reportSelection() {
  const frame = enteredFrame()
  if (frame?.path) post('frameSelection', { path: frame.path, selection: selected, edges: edgesOf(frame.node).map(describeEdge) })
}

function renderHint() {
  const live = !!enteredFrame()?.live
  hint.hidden = !entered
  hintText.textContent = live
    ? 'Live app · Pinch or ⌃-scroll to zoom · Esc to leave'
    : 'Click to select · Double-click text to edit · Esc to leave'
  interactButton.style.display = live ? 'none' : ''
  interactButton.classList.toggle('on', interactive)
  interactButton.setAttribute('aria-pressed', String(interactive))
}

interactButton.addEventListener('click', toggleInteract)
// The properties panel hides from its head and comes back from the board's corner.
function setPanel(hidden) {
  document.body.classList.toggle('no-panel', hidden)
  try { localStorage.setItem('no-panel', hidden ? '1' : '') } catch {}
}
try { setPanel(!!localStorage.getItem('no-panel')) } catch {}
document.getElementById('props-toggle').addEventListener('click', () => setPanel(true))
document.getElementById('props-show').addEventListener('click', () => setPanel(false))

function pushEdit(edit) {
  editStack.push(edit)
  if (editStack.length > 200) editStack.shift()
}

const BORDER_LONGHANDS = ['border-color', 'border-width']

// Shows one style on an element in the frame. Removing a border longhand there also takes
// what the `border` shorthand in `style` gave it, so that is set again.
function showStyle(frame, id, prop, value, style, to = (message) => frameSend(frame, message)) {
  const send = (p, v) => to({ mdApplyStyle: { id, prop: p, value: v } })
  send(prop, value)
  if (value != null || !BORDER_LONGHANDS.includes(prop) || !style?.border) return
  send('border', style.border)
  for (const p of BORDER_LONGHANDS) if (p !== prop && style[p] != null) send(p, style[p])
}

// Changes one frame's inline styles: the live frame, the selected copy and the file.
// Swift writes the file and doesn't reload the frame, which already shows the change.
function applyStyle(frame, id, changes) {
  const style = selected?.id === id && entered === frame.node.id ? selected.style : null
  for (const [prop, value] of Object.entries(changes)) {
    showStyle(frame, id, prop, value, style, (message) => { frameSend(frame, message); sendToOthers(frame, message) })
    if (!style) continue
    if (value == null) delete style[prop]
    else style[prop] = value
  }
  post('editFrame', { path: frame.path, id, style: changes })
  pictureEdited(frame.path)
}

// A panel edit on the selected element: one undo step.
function editStyle(changes) {
  const frame = enteredFrame()
  if (!frame || !selected) return
  const before = {}
  for (const prop of Object.keys(changes)) before[prop] = selected.style[prop] ?? null
  pushEdit({ path: frame.path, id: selected.id, style: before })
  applyStyle(frame, selected.id, changes)
  reportSelection()
  renderPanel()
}

// Blur or Esc in a frame's text: the frame already shows it, so only the file changes.
function textEdited({ id, text, before }) {
  const frame = enteredFrame()
  if (!frame || text === before) return
  pushEdit({ path: frame.path, id, text: before })
  sendToOthers(frame, { mdApplyText: { id, text } })
  if (selected?.id === id) selected.text = text
  post('editFrame', { path: frame.path, id, text })
  pictureEdited(frame.path)
  reportSelection()
}

// Insert, duplicate or delete the selected element: Swift changes the file, the frame
// takes it in place, and structureEdited selects the new element (or the parent).
function editStructure(action, kind) {
  const frame = enteredFrame()
  if (!frame?.path || !selected) return
  if (action === 'remove' && !selected.ancestors.length) return // the page's outermost element stays
  post('editStructure', { path: frame.path, id: selected.id, action, kind, select: selected.ancestors.at(-1) ?? null })
}

window.structureEdited = (abs, id, undone) => {
  if (!undone) pushEdit({ path: abs, structure: true })
  const frame = enteredFrame()
  if (frame?.path === abs && id) frameSend(frame, { mdSelectId: id })
}

function undoEdit(frame, edit) {
  if (edit.structure) { post('editStructure', { path: edit.path, action: 'undo' }); return }
  if ('text' in edit) {
    frameSend(frame, { mdApplyText: { id: edit.id, text: edit.text } })
    sendToOthers(frame, { mdApplyText: { id: edit.id, text: edit.text } })
    if (selected?.id === edit.id) selected.text = edit.text
    post('editFrame', { path: edit.path, id: edit.id, text: edit.text })
    pictureEdited(edit.path)
  } else {
    applyStyle(frame, edit.id, edit.style)
  }
  reportSelection()
  renderPanel()
}

// MARK: Properties panel

const props = document.getElementById('props-body')
let picker = null
let pickerRestore = null
let minMaxOpen = false

const swatch = (color) => {
  const el = h('span', { class: 'sw' })
  el.style.background = color
  return el
}

const section = (title, ...children) => h('section', {}, h('h4', {}, title), children)
const row = (label, control) => h('div', { class: 'row-label' }, h('span', {}, label), control)

// Changing these on an element with no display makes it a flex container.
const NEEDS_FLEX = ['flex-direction', 'flex-wrap', 'align-items', 'justify-content', 'gap']

const tokenName = (value) => /^var\((--[\w-]+)\)$/.exec(value ?? '')?.[1] ?? null
const tokenValue = (name) => tokens.find((t) => t.name === name)?.value
const familyTokens = (family) => tokens.filter((t) => t.name.startsWith(`--${family}-`))

// Not where a stylesheet already lays the element out (`display`, computed).
const needsFlex = () => selected.style.display == null && !/flex|grid/.test(selected.display)

function writeProp(prop, value) {
  const changes = { [prop]: value }
  if (NEEDS_FLEX.includes(prop) && selected && needsFlex()) changes.display = 'flex'
  editStyle(changes)
}

function closePicker() {
  pickerRestore?.()
  pickerRestore = null
  picker?.remove()
  picker = null
  removeEventListener('pointerdown', pickerOutside, true)
}

function pickerOutside(e) {
  if (picker && !picker.contains(e.target)) closePicker()
}

// Shows a value on the selected element in the frame only, without touching the file.
// Returns a function that puts the element back as it was.
function previewProp(prop) {
  const frame = enteredFrame()
  const id = selected?.id
  if (!frame || !id) return null
  const send = (p, value) => showStyle(frame, id, p, value, selected.style)
  const display = selected.style.display ?? null
  const before = selected.style[prop] ?? null
  const flex = NEEDS_FLEX.includes(prop) && needsFlex()
  let shown = false
  return {
    show(value) {
      shown = true
      send(prop, value)
      if (flex) send('display', value == null ? null : 'flex')
    },
    restore() {
      if (!shown) return
      shown = false
      send(prop, before)
      if (flex) send('display', display)
    },
  }
}

// The token picker beside the panel: the family's tokens, unset, and a custom value.
// Hovering an option or typing a value previews it in the frame.
function openPicker(anchor, family, current, prop) {
  closePicker()
  const preview = previewProp(prop)
  pickerRestore = preview?.restore ?? null
  const choose = (value) => { pickerRestore = null; closePicker(); writeProp(prop, value) }
  const hover = (value) => (preview ? () => preview.show(value) : null)
  const list = family ? familyTokens(family) : []
  const el = h('div', { class: 'picker', onmouseleave: () => preview?.restore() },
    list.map((token) => h('div', {
      class: 'opt' + (tokenName(current) === token.name ? ' on' : ''),
      onclick: () => choose(`var(${token.name})`),
      onmouseenter: hover(`var(${token.name})`),
    }, family === 'color' ? swatch(token.value) : null,
      h('span', { class: 'tok' }, token.name.slice(2)),
      h('span', { class: 'px' }, token.value))),
    list.length ? h('hr') : null,
    current != null ? h('div', { class: 'opt', onclick: () => choose(null), onmouseenter: hover(null) }, h('span', { class: 'tok' }, 'Unset')) : null,
    h('input', {
      placeholder: 'Custom value…',
      value: current && !tokenName(current) ? current : '',
      oninput: (e) => {
        const value = e.target.value.trim()
        if (value) preview?.show(value)
        else preview?.restore()
      },
      onkeydown: (e) => {
        e.stopPropagation()
        if (e.key === 'Enter') choose(e.target.value.trim() || null)
        else if (e.key === 'Escape') closePicker()
      },
    }))
  const box = anchor.getBoundingClientRect()
  const panel = props.getBoundingClientRect()
  el.style.left = `${Math.max(8, (panel.width ? panel.left : innerWidth) - 236)}px`
  el.style.top = `${Math.min(Math.max(8, box.top), innerHeight - 240)}px`
  document.body.append(el)
  picker = el
  addEventListener('pointerdown', pickerOutside, true)
}

// A property as a field: its token name, an off-token value, the inherited value
// (greyed), or unset. Clicking opens the token picker.
function field(prop, value, { family, inherited } = {}) {
  const name = tokenName(value)
  let cls = 'field'
  let text
  if (value != null) {
    if (name) text = h('span', { class: 'v tok' }, name.slice(2))
    else { cls += ' off'; text = h('span', { class: 'v' }, value) }
  } else if (inherited != null) {
    cls += ' inherited'
    text = h('span', { class: 'v' }, inherited)
  } else {
    cls += ' unset'
    text = h('span', { class: 'v' }, 'not set')
  }
  const color = value ?? inherited
  const el = h('div', { class: cls }, family === 'color' && color != null
    ? swatch(name ? tokenValue(name) ?? value : color) : null, text)
  el.addEventListener('click', () => openPicker(el, family, value, prop))
  return el
}

// Segmented control: [value, label] options; the current one is on.
function seg(prop, options, current) {
  return h('div', { class: 'seg' }, options.map(([value, label]) => h('span', {
    class: value === current ? 'on' : '',
    onclick: () => writeProp(prop, value),
  }, label)))
}

// Width or height: Hug (no size), Fill (grows along the parent's axis, or stretches
// across it) or Fixed. Fixed shows its value and opens the picker when clicked again.
function sizeState(el, axis) {
  const direction = el.parent?.direction ?? null
  const main = axis === 'width' ? direction !== 'column' : direction === 'column'
  const fill = main ? /^1(\s|$)/.test(el.style.flex ?? '') : el.style['align-self'] === 'stretch'
  const mode = fill ? 'fill' : el.style[axis] != null ? 'fixed' : 'hug'
  return { main, fill, mode, fillProp: main ? 'flex' : 'align-self' }
}

function sizeMode(axis, mode) {
  if (mode !== 'fixed') return writeSize(axis, mode)
  // The size it was selected with is stale after a change: selecting it again reports it anew.
  measuring = { id: selected.id, axis }
  frameSend(enteredFrame(), { mdSelectId: selected.id })
}

function writeSize(axis, mode) {
  const { main, fill, fillProp } = sizeState(selected, axis)
  const changes = { [axis]: null }
  if (mode === 'fill') changes[fillProp] = main ? '1' : 'stretch'
  if (mode === 'fixed') changes[axis] = `${selected.size[axis]}px`
  if (fill && mode !== 'fill') changes[fillProp] = null
  editStyle(changes)
}

function sizeRow(axis) {
  const { mode } = sizeState(selected, axis)
  const value = selected.style[axis]
  const token = tokenName(value)
  const fixed = mode === 'fixed'
  return row(axis === 'width' ? 'Width' : 'Height', h('div', { class: 'seg' },
    h('span', { class: mode === 'hug' ? 'on' : '', onclick: () => sizeMode(axis, 'hug') }, 'Hug'),
    h('span', { class: mode === 'fill' ? 'on' : '', onclick: () => sizeMode(axis, 'fill') }, 'Fill'),
    h('span', {
      class: (fixed ? 'on' : '') + (fixed && !token ? ' off-token' : ''),
      onclick: (e) => (fixed
        ? openPicker(e.currentTarget, 'space', value, axis)
        : sizeMode(axis, 'fixed')),
    }, fixed ? (token ? token.slice(2) : value) : 'Fixed')))
}

// Border color and width may come from the `border` shorthand.
function borderPart(shorthand, part) {
  if (!shorthand) return undefined
  const pattern = part === 'color'
    ? /var\(--[\w-]+\)|#[0-9a-f]{3,8}\b|rgba?\([^)]*\)/i
    : /-?\d*\.?\d+px\b/
  return pattern.exec(shorthand)?.[0]
}

const MIN_MAX = ['min-width', 'max-width', 'min-height', 'max-height']
const TYPOGRAPHY = ['font-family', 'font-size', 'font-weight', 'line-height', 'letter-spacing', 'text-align', 'color']

// Where Insert puts a new element: inside these (as HTMLSourcePatch.containers), after anything else.
const INSIDE = new Set(['div', 'section', 'main', 'header', 'footer', 'nav', 'aside', 'article', 'form', 'figure', 'ul', 'ol', 'body'])

function renderElement(frame) {
  const el = selected
  const style = el.style
  const inherited = el.inherited
  const crumbs = [...el.ancestors, el.id]
  const relative = frame.path.startsWith(folder + '/') ? frame.path.slice(folder.length + 1) : frame.path
  const background = style['background-color'] != null && style.background == null ? 'background-color' : 'background'
  const sections = [
    h('section', {},
      h('span', { class: 'el-id' }, el.id),
      h('span', { class: 'el-meta' }, `${el.tag} · ${relative}`),
      h('div', { class: 'crumbs' }, crumbs.map((id, i) => h('span', {
        title: i < crumbs.length - 1 ? 'Select ' + id : null,
        onclick: i < crumbs.length - 1 ? () => frameSend(enteredFrame(), { mdSelectId: id }) : null,
      }, id))),
      h('div', { class: 'el-actions' },
        h('span', {}, 'Insert'),
        ['box', 'text', 'image'].map((kind) => h('button', {
          type: 'button', title: `Insert ${kind === 'image' ? 'an image' : `a ${kind}`} ${INSIDE.has(el.tag) ? 'inside' : 'after'} ${el.id}`,
          onclick: () => editStructure('insert', kind),
        }, kind[0].toUpperCase() + kind.slice(1))),
        h('span', { class: 'spacer' }),
        h('button', { type: 'button', title: 'Duplicate (⌘D)', onclick: () => editStructure('duplicate') }, 'Duplicate'),
        el.ancestors.length ? h('button', { type: 'button', title: 'Delete (⌫)', onclick: () => editStructure('remove') }, 'Delete') : null)),
    section('Layout',
      row('Direction', seg('flex-direction', [['row', 'Row'], ['column', 'Column']], style['flex-direction'] ?? 'row')),
      row('Wrap', seg('flex-wrap', [['nowrap', 'No wrap'], ['wrap', 'Wrap']], style['flex-wrap'] ?? 'nowrap')),
      row('Gap', field('gap', style.gap, { family: 'space' })),
      row('Padding', field('padding', style.padding, { family: 'space' })),
      row('Align', seg('align-items', [['flex-start', 'Start'], ['center', 'Center'], ['flex-end', 'End'], ['stretch', 'Stretch']], style['align-items'])),
      row('Justify', seg('justify-content', [['flex-start', 'Start'], ['center', 'Center'], ['flex-end', 'End'], ['space-between', 'Between']], style['justify-content']))),
    section('Size',
      sizeRow('width'),
      sizeRow('height'),
      MIN_MAX.some((prop) => style[prop] != null) || minMaxOpen
        ? MIN_MAX.map((prop) => row(prop.replace('min-', 'Min ').replace('max-', 'Max ')
          .replace('width', 'W').replace('height', 'H'), field(prop, style[prop], { family: 'space' })))
        : h('button', { class: 'add', onclick: () => { minMaxOpen = true; renderPanel() } }, '+ Min / max')),
  ]
  if (el.isTextLeaf || TYPOGRAPHY.some((prop) => style[prop] != null)) {
    sections.push(section('Typography',
      row('Font', field('font-family', style['font-family'], { family: 'font', inherited: inherited.fontFamily })),
      row('Size', field('font-size', style['font-size'], { family: 'text', inherited: inherited.fontSize })),
      row('Weight', field('font-weight', style['font-weight'], { family: 'weight', inherited: inherited.fontWeight })),
      row('Line', field('line-height', style['line-height'], { family: 'leading', inherited: inherited.lineHeight })),
      row('Tracking', field('letter-spacing', style['letter-spacing'])),
      row('Align', seg('text-align', [['left', 'Left'], ['center', 'Center'], ['right', 'Right']], style['text-align'] ?? inherited.textAlign)),
      row('Color', field('color', style.color, { family: 'color', inherited: inherited.color }))))
  }
  sections.push(
    section('Fill', row('Color', field(background, style[background], { family: 'color' }))),
    section('Border',
      row('Color', field('border-color', style['border-color'] ?? borderPart(style.border, 'color'), { family: 'color' })),
      row('Width', field('border-width', style['border-width'] ?? borderPart(style.border, 'width'))),
      row('Radius', field('border-radius', style['border-radius'], { family: 'radius' }))),
    section('Effects',
      row('Shadow', field('box-shadow', style['box-shadow'], { family: 'shadow' })),
      row('Opacity', field('opacity', style.opacity))))
  return sections
}

// Motion tokens (--ease-out, --duration-fast …) go under Motion, the rest under Design.
const MOTION_TOKEN = /^--(ease|duration|stagger|motion|delay)\b/

function renderTokens() {
  const design = tokens.filter((t) => !MOTION_TOKEN.test(t.name))
  if (!design.length) return []
  const order = ['color', 'space', 'text', 'radius', 'shadow', 'weight', 'leading', 'font']
  const groups = new Map()
  for (const token of design) {
    const family = token.name.slice(2).split('-')[0]
    if (!groups.has(family)) groups.set(family, [])
    groups.get(family).push(token)
  }
  const rank = (family) => (order.includes(family) ? order.indexOf(family) : order.length)
  return [
    h('section', { class: 'doc-file' }, fileHead('tokens.css', resolve('tokens.css'))),
    ...[...groups.keys()].sort((a, b) => rank(a) - rank(b)).map((family) => h('section', {},
      h('h4', {}, family[0].toUpperCase() + family.slice(1), h('small', {}, String(groups.get(family).length))),
      groups.get(family).map((token) => h('div', { class: 'tok-row' },
        family === 'color' ? swatch(token.value) : null,
        h('span', { class: 'name' }, token.name.slice(2)),
        h('span', { class: 'value' }, token.value))))),
  ]
}

// MARK: Panel tabs

// Annotations, Agents, Design and Motion. Selecting an element in a frame shows Design, where
// its styles are; the tab is remembered per board.
const PANEL_TABS = [['annotations', 'Annotations'], ['agents', 'Agents'], ['design', 'Design'], ['motion', 'Motion']]
let panelTab = 'design'
let panelTabPath = null
let lastSelected = null

function setPanelTab(tab) {
  panelTab = tab
  try { localStorage.setItem(`panel-tab:${path}`, tab) } catch {}
  renderPanel()
}

function renderPanelTabs() {
  const open = annotations.filter((a) => a.status !== 'resolved').length
  const tabs = PANEL_TABS.map(([id, name]) => [id, name, id === 'annotations' ? open : 0])
  document.getElementById('panel-tabs').replaceChildren(...panelTabs(tabs, panelTab, setPanelTab).childNodes)
}

// MARK: Design and motion files

// The file's tag and name, and Open, which shows it in its own tab.
function fileHead(name, abs) {
  const ext = name.split('.').pop().toLowerCase()
  return h('div', { class: 'file-head' },
    h('span', { class: `ftag ftag-${ext}` }, ext.toUpperCase()),
    h('span', { class: 'file-name' }, name.replace(/\.[^.]+$/, '')),
    h('button', { type: 'button', class: 'file-open', title: `Open ${name} in a tab`, onclick: () => post('openFile', abs) }, 'Open'))
}

const FRONT_MATTER = /^---\r?\n([\s\S]*?)\r?\n---[ \t]*(?:\r?\n|$)/
const openHeadings = {} // doc key -> the ## heading shown open

// A markdown file as a preview: the description from its front matter (or its first
// paragraph), then its ## headings, which open one at a time.
function renderDoc(key, title) {
  const doc = docs[key]
  if (!doc) return [emptyDoc(key, title)]
  const front = FRONT_MATTER.exec(doc.text)
  const body = front ? doc.text.slice(front[0].length) : doc.text
  const description = /^description:\s*(.+)$/m.exec(front?.[1] ?? '')?.[1].replace(/^(['"])(.*)\1$/, '$2')
    ?? body.split(/\n\s*\n/).map((block) => block.trim()).find((block) => block && !/^[#>|`-]/.test(block))
  const [, ...parts] = body.split(/^## +/m)
  const sections = parts.map((part) => {
    const end = part.indexOf('\n')
    return { heading: (end < 0 ? part : part.slice(0, end)).trim(), content: end < 0 ? '' : part.slice(end + 1) }
  })
  const open = openHeadings[key]
  return [h('section', { class: 'doc-file' },
    fileHead(basename(doc.path), doc.path),
    description ? docDescription(description) : null,
    sections.length ? h('div', { class: 'outline' }, sections.map(({ heading, content }) => [
      h('button', {
        type: 'button', class: 'outline-h' + (heading === open ? ' open' : ''),
        onclick: () => { openHeadings[key] = heading === open ? null : heading; renderPanel() },
      }, chevron(), h('span', {}, heading)),
      heading === open ? docMarkdown(content) : null,
    ])) : null)]
}

// One paragraph of inline markdown: `code`, **bold**, links.
function docDescription(source) {
  const el = h('p', { class: 'doc-desc' })
  el.innerHTML = DOMPurify.sanitize(marked.parseInline(source))
  return el
}

function docMarkdown(source) {
  const el = h('div', { class: 'doc-md' })
  el.innerHTML = DOMPurify.sanitize(marked.parse(source))
  // Links and paths in the preview don't navigate the panel.
  el.querySelectorAll('a').forEach((a) => a.addEventListener('click', (e) => e.preventDefault()))
  // A table is too wide for the panel: each row becomes a card, its first cell the
  // title and the others "column: value".
  el.querySelectorAll('table').forEach((table) => {
    const heads = [...table.querySelectorAll('thead th')].map((th) => th.textContent.trim())
    const rows = [...table.querySelectorAll('tbody tr')].map((tr) => {
      const [first, ...rest] = [...tr.children]
      const card = h('div', { class: 'md-row' }, h('div', { class: 'md-row-title' }, ...first.childNodes))
      rest.forEach((cell, i) => {
        if (!cell.textContent.trim()) return
        card.append(h('div', { class: 'md-row-field' }, h('span', {}, heads[i + 1] ?? ''), h('span', {}, ...cell.childNodes)))
      })
      return card
    })
    table.replaceWith(h('div', { class: 'md-rows' }, rows))
  })
  return el
}

const chevron = () => {
  const el = h('span', { class: 'chev' })
  el.innerHTML = '<svg width="12" height="12" viewBox="0 0 12 12" fill="none" stroke="currentColor" stroke-width="1.5" stroke-linecap="round" stroke-linejoin="round"><path d="m4.5 2.5 3.5 3.5-3.5 3.5"/></svg>'
  return el
}

// No DESIGN.md or MOTION.md: a prompt for the agent to write one, after our own rules.
function emptyDoc(key, title) {
  return h('section', { class: 'doc-empty' },
    h('h5', {}, `No ${title} yet`),
    h('p', {}, {
      design: 'A DESIGN.md next to the board says how this design works: priorities, tokens, components, copy. Your agents read it before they change a page.',
      motion: 'A MOTION.md next to the board says what moves and how, with the values in motion.js. Your agents read it before they animate anything.',
      agents: 'An AGENTS.md next to the board is where an agent starts: what this folder is, what to read first, how to work on a page and what to check before handing over.',
    }[key]),
    h('button', {
      type: 'button', class: 'copy',
      onclick: (e) => { post('copyText', { text: docPrompt(key), toast: `Prompt for ${title} copied` }); flashCopied(e.currentTarget) },
    }, `Copy prompt for ${title}`))
}

function docPrompt(key) {
  const where = `${folder} (next to ${basename(path)})`
  if (canvas.nodes.some(isLive)) return liveDocPrompt(key, where)
  if (key === 'agents') {
    return `Write an AGENTS.md in ${where}: the first file an agent reads before it works in this folder.

Read the board, the pages in screens/, tokens.css and any DESIGN.md, MOTION.md or HANDOFF.md first. Describe what is there.

Structure:
- A title and one paragraph: what this folder is (a design on a likeit board, or code), and what it is not.
- Read first: a table of the files to read and when (DESIGN.md before visual changes, MOTION.md before animation, HANDOFF.md for status, the likeit-canvas skill for boards, frames, selections and annotations). Say that DESIGN.md and MOTION.md win if this file disagrees with them.
- Layout: the folder tree with one line per file or folder.
- Working on a page: how pages are written (tokens only through var(--…), data-id on every element, one <style> block) and how to add a new one to the board.
- Board: where frames go, viewports, groups and spacing.
- Check before you hand over: the headless Chrome screenshot command, both themes and every viewport the board shows.
- Annotations: where they live and how to resolve them.
- Don't: the short list of mistakes to avoid here.

Keep it short and concrete. Link files instead of repeating them; rules live in DESIGN.md and MOTION.md, not here.`
  }
  if (key === 'design') {
    return `Write a DESIGN.md in ${where} that describes this board's design system, so agents and people can follow it.

Read tokens.css, the pages in screens/ and any notes on the board first. Describe what is there; mark anything you propose rather than found as a proposal.

Structure:
- YAML front matter: \`name\` and a \`description\` that says what the file covers and when to read it ("Read before adding or changing a page").
- A short concept paragraph: what the design should feel like, in plain words.
- Priority order: numbered rules to decide by when they pull in different directions.
- Colors: a table of token, light value, dark value and use. Say where the accent color may and may not appear.
- Typography: roles (display, body, labels, code) with token, family and settings, then the type scale per element.
- Spacing, radius, elevation: the scales and when to use which step.
- Layout: widths, grid, breakpoints and both themes.
- Components: each one with its markup pattern (data-id, classes) and states.
- Imagery, Copy (voice, sentence rules, words to avoid) and Do and don't.
- How pages are written: file layout, tokens only through var(--…), data-id on every element.

tokens.css is the source of truth for values: refer to tokens by name and never write a value that isn't in it. Be concrete and short; tables over prose where it's a list of values.`
  }
  return `Write a MOTION.md in ${where} that says how motion works in this design, and a motion.js with its values if there isn't one.

Read DESIGN.md, tokens.css and the pages in screens/ first. Motion has few jobs: confirm what the user did, show a change of state, keep things spatially consistent, or explain the product. Anything else stays still.

Structure:
- YAML front matter: \`name\` and a \`description\` that says when to read it ("Read before adding or changing any animation").
- The gate: how often a user sees it (every interaction, once per visit, once on purpose) decides the motion budget, and every animation names its purpose.
- Tokens: durations, easings and stagger in a table with their values, and whether each is in tokens.css yet.
- What moves, and how: per component (buttons, tabs, menus, sections on scroll, demos) the trigger, the properties, duration and easing.
- Never: what doesn't animate (keyboard actions, page load blockers, scroll hijacking, ease-in on UI).
- Reduced motion and transparency: what changes under prefers-reduced-motion (fades instead of movement, no parallax).
- Performance: transform and opacity only, no layout properties, nothing over 300ms on interactions.
- How to add motion to a page: the data-motion attributes and the motion.js API.

Rules: ease-out (cubic-bezier(0.23, 1, 0.32, 1)) for entrances and presses, ease-in-out for things moving across the screen, interactions between 150 and 250ms, enter from scale(0.95) rather than 0, stagger 30–80ms. Keep the values in motion.js and the motion tokens in tokens.css (--ease-*, --duration-*) the same.`
}

// A board of live frames shows a project's own code: no tokens.css, screens/ or data-id.
function liveDocPrompt(key, where) {
  if (key === 'agents') {
    return `Write an AGENTS.md in ${where}: the first file an agent reads before it works in this project.

Read package.json, the routes, the components, the global CSS and any DESIGN.md, MOTION.md or HANDOFF.md first. Describe what is there.

Structure:
- A title and one paragraph: what the project is, its stack, and how to run it (the dev command and the port the board's frames use).
- Read first: a table of the files to read and when (DESIGN.md before visual changes, MOTION.md before animation, HANDOFF.md for status, the likeit-canvas skill for the board, its live frames and annotations). Say that DESIGN.md and MOTION.md win if this file disagrees with them.
- Layout: the folder tree with one line per folder that matters (routes, components, shared UI, styles).
- Working on a page: where routes and components live, how styles are written (the project's own classes and variables), and what to reuse before writing something new.
- Check before you hand over: the lint and build commands, and a headless Chrome screenshot of the dev server in both themes and every viewport the board shows.
- Annotations: where they live and how to resolve them in the code.
- Don't: the short list of mistakes to avoid here.

Keep it short and concrete. Link files instead of repeating them; rules live in DESIGN.md and MOTION.md, not here.`
  }
  if (key === 'design') {
    return `Write a DESIGN.md in ${where} that describes this app's design system, so agents and people can follow it.

Read the global CSS (its custom properties, the Tailwind theme and the dark variant), the shared components (a ui/ folder and the project's own), the pages on the board and any notes on it first. Describe what is there; mark anything you propose rather than found as a proposal.

Structure:
- YAML front matter: \`name\` and a \`description\` that says what the file covers and when to read it ("Read before adding or changing a page or component").
- A short concept paragraph: what the design should feel like, in plain words.
- Priority order: numbered rules to decide by when they pull in different directions.
- Colors: a table of variable, light value, dark value, the utility class it backs and its use. Say where the accent color may and may not appear.
- Typography: roles (display, body, labels, code) with variable or class, family and settings, then the type scale per element.
- Spacing, radius, elevation: the scales as the project uses them, and when to use which step.
- Layout: widths, grid, breakpoints and both themes.
- Components: each one with its file, its variants or props, the classes it uses and its states. Say which come from a library and which are the project's own.
- Imagery, Copy (voice, sentence rules, words to avoid) and Do and don't.
- How code is written: where pages and components go, styles through the theme's variables and utility classes rather than raw values, and what to reuse before adding a component.

The global CSS is the source of truth for values: refer to variables and classes by name and never write a value that isn't in the code. Be concrete and short; tables over prose where it's a list of values.`
  }
  return `Write a MOTION.md in ${where} that says how motion works in this app.

Read DESIGN.md, the global CSS and the components that animate first, and how they do it (CSS transitions and keyframes, utility classes, an animation library). Motion has few jobs: confirm what the user did, show a change of state, keep things spatially consistent, or explain the product. Anything else stays still.

Structure:
- YAML front matter: \`name\` and a \`description\` that says when to read it ("Read before adding or changing any animation").
- The gate: how often a user sees it (every interaction, once per visit, once on purpose) decides the motion budget, and every animation names its purpose.
- Tokens: durations, easings and stagger in a table with their values, and where each lives in the code, or that it doesn't yet.
- What moves, and how: per component (buttons, tabs, menus, sections on scroll, demos) the trigger, the properties, duration and easing.
- Never: what doesn't animate (keyboard actions, page load blockers, scroll hijacking, ease-in on UI).
- Reduced motion and transparency: what changes under prefers-reduced-motion (fades instead of movement, no parallax).
- Performance: transform and opacity only, no layout properties, nothing over 300ms on interactions.
- How to add motion to a component: the project's own way, with an example from the code.

Rules: ease-out (cubic-bezier(0.23, 1, 0.32, 1)) for entrances and presses, ease-in-out for things moving across the screen, interactions between 150 and 250ms, enter from scale(0.95) rather than 0, stagger 30–80ms. Keep each value in one place in the code.`
}

// MARK: Motion values

// The values in motion.js, read rather than run: the `duration` and `ease` objects,
// `stagger` and the keys of `effects`.
function motionValues(js) {
  const block = (key) => new RegExp(`\\b${key}\\s*[:=]\\s*\\{([^{}]*)\\}`).exec(js)?.[1] ?? ''
  const pairs = (src) => [...src.matchAll(/["']?([\w-]+)["']?\s*:\s*(?:(["'`])(.*?)\2|([\d.]+))/g)]
    .map((m) => [m[1], m[3] ?? m[4]])
  // Up to the brace indented like the `effects` line, past those of the keyframes.
  const effects = /^([ \t]*).*\beffects\s*[:=]\s*\{([\s\S]*?)\n\1\}/m.exec(js)?.[2] ?? ''
  return {
    duration: pairs(block('duration')),
    ease: pairs(block('ease')),
    stagger: /\bstagger\s*:\s*([\d.]+)/.exec(js)?.[1],
    effects: [...effects.matchAll(/^\s*["']?([\w-]+)["']?\s*:\s*\[/gm)].map((m) => m[1]),
  }
}

const bezier = (value) => {
  const m = /cubic-bezier\(([^)]*)\)/.exec(value ?? '')
  const n = m?.[1].split(',').map(Number)
  return n?.length === 4 && n.every((x) => !Number.isNaN(x)) ? n : null
}

function curve(value) {
  const n = bezier(value)
  const el = h('span', { class: 'curve' })
  if (n) {
    const [x1, y1, x2, y2] = n
    el.innerHTML = `<svg viewBox="0 0 36 28"><path d="M4 24 C ${4 + 28 * x1} ${24 - 20 * y1} ${4 + 28 * x2} ${24 - 20 * y2} 32 4"/></svg>`
  }
  return el
}

const kebab = (name) => name.replace(/[A-Z]/g, (c) => '-' + c.toLowerCase())
const sameValue = (a, b) => String(a).replace(/\s+/g, '') === String(b).replace(/\s+/g, '')

function renderMotion() {
  const sections = renderDoc('motion', 'MOTION.md')
  const motionTokens = tokens.filter((t) => MOTION_TOKEN.test(t.name))
  if (docs.motionJS) {
    const v = motionValues(docs.motionJS.text)
    const max = Math.max(...v.duration.map(([, ms]) => Number(ms) || 0), 1)
    // A value that tokens.css also has, under --duration-<name> or --ease-<name>, must match.
    const differs = []
    for (const [name, ms] of v.duration) {
      const token = tokenValue(`--duration-${kebab(name)}`)
      if (token && !sameValue(token, `${ms}ms`)) differs.push([name, `--duration-${kebab(name)}`, token])
    }
    for (const [name, value] of v.ease) {
      const token = tokenValue(`--ease-${kebab(name)}`)
      if (token && !sameValue(token, value)) differs.push([name, `--ease-${kebab(name)}`, token])
    }
    sections.push(h('section', { class: 'doc-file' },
      fileHead(basename(docs.motionJS.path), docs.motionJS.path),
      v.duration.length ? [h('h4', {}, 'Duration'), v.duration.map(([name, ms]) => h('div', { class: 'dur' },
        h('span', { class: 'name' }, name),
        h('span', { class: 'bar' }, h('i', { style: `width:${(Number(ms) / max) * 100}%` })),
        h('span', { class: 'ms' }, `${ms}ms`)))] : null,
      v.ease.length ? [h('h4', {}, 'Easing'), v.ease.map(([name, value]) => h('div', { class: 'ease' },
        h('span', { class: 'name' }, name), curve(value),
        h('span', { class: 'value', title: value }, bezier(value)?.join(', ') ?? value)))] : null,
      differs.map(([name, token, value]) => h('p', { class: 'warn' },
        h('b', {}, name), ` in motion.js differs from ${token} in tokens.css (${bezier(value)?.join(', ') ?? value})`)),
      v.stagger ? h('h4', {}, 'Stagger', h('small', {}, `${v.stagger}ms`)) : null,
      v.effects.length ? [h('h4', {}, 'Effects', h('small', {}, 'data-motion')),
        h('div', { class: 'fx' }, v.effects.map((name) => h('span', {}, name)))] : null,
      !v.duration.length && !v.ease.length && !v.effects.length
        ? h('p', { class: 'note' }, 'No duration, ease or effects objects found.') : null))
  }
  if (motionTokens.length) {
    sections.push(h('section', { class: 'doc-file' },
      fileHead('tokens.css', resolve('tokens.css')),
      motionTokens.map((t) => h('div', { class: bezier(t.value) ? 'ease' : 'tok-row' },
        h('span', { class: 'name' }, t.name.slice(2)),
        bezier(t.value) ? curve(t.value) : null,
        h('span', { class: 'value', title: t.value }, bezier(t.value)?.join(', ') ?? t.value)))))
  }
  return sections
}

function renderPanel() {
  if (panelTabPath !== path) {
    panelTabPath = path
    try { panelTab = localStorage.getItem(`panel-tab:${path}`) || 'design' } catch {}
  }
  // A newly selected element shows its styles, under Design.
  if (selected && selected.id !== lastSelected) panelTab = 'design'
  lastSelected = selected?.id ?? null
  renderPanelTabs()
  const frame = selected ? enteredFrame() : null
  replaceKeepingEdit(props, ...(
    panelTab === 'annotations' ? renderComments()
      : panelTab === 'motion' ? renderMotion()
        : panelTab === 'agents' ? renderDoc('agents', 'AGENTS.md')
        : frame ? renderElement(frame)
          : [...renderDoc('design', 'DESIGN.md'), ...renderTokens()]))
}

window.setDocs = (newDocs) => {
  docs = newDocs ?? {}
  renderPanel()
}

// MARK: Viewports

// The sizes a page is shown at, side by side in a group named after the page.
const VIEWPORT_SIZE = { desktop: [1440, 900], tablet: [768, 1024], mobile: [390, 844] }
const VIEWPORT_GAP = 80
const viewportsEl = document.getElementById('viewports')

function setViewportHidden(key, hidden) {
  if (hidden) hiddenViewports.add(key)
  else hiddenViewports.delete(key)
  try { localStorage.setItem(`viewports:${path}`, JSON.stringify([...hiddenViewports])) } catch {}
  renderViewportButtons()
  relayout()
  wantPictures()
}

// Board-wide: hide a viewport on this board. Display only.
function renderViewportButtons() {
  const present = new Set(canvas.nodes.map(viewportOf).filter(Boolean))
  viewportsEl.hidden = !present.size
  viewportsEl.replaceChildren(...VIEWPORTS.filter(([key]) => present.has(key)).map(([key, name]) => h('span', {
    class: hiddenViewports.has(key) ? '' : 'on',
    title: `${hiddenViewports.has(key) ? 'Show' : 'Hide'} ${name.toLowerCase()} frames on this board`,
    onclick: () => setViewportHidden(key, !hiddenViewports.has(key)),
  }, name)))
}

// One page: ▾ on its label adds or removes a viewport, in the file, or opens the sign-in window.
function viewportMenuButton(url) {
  return h('span', {
    class: 'vp-menu', title: 'Viewports and sign-in',
    onpointerdown: (e) => e.stopPropagation(),
    onclick: (e) => { e.stopPropagation(); openViewportMenu(e.currentTarget, url) },
  }, '▾')
}

const samePage = (a, b) => pagePath(a) === pagePath(b)
const pageFrames = (url) => canvas.nodes.filter((n) => isLive(n) && samePage(n.url, url))
const groupsAround = (frames) => canvas.nodes.filter((g) => g.type === 'group' && frames.every((f) => contained(g).includes(f)))
// The group made for a page, not one of the user's own that happens to hold its frames.
const isPageGroup = (g, url) => g.label === new URL(url).pathname &&
  contained(g).every((n) => n.type === 'group' || (isLive(n) && samePage(n.url, url)))

function openViewportMenu(anchor, url) {
  closePicker()
  const frames = pageFrames(url)
  const has = new Set(frames.map(viewportOf))
  const el = h('div', { class: 'picker' }, VIEWPORTS.map(([key, name]) => h('div', {
    class: 'opt' + (has.has(key) ? ' on' : ''),
    onclick: () => { closePicker(); setPageViewport(url, key, !has.has(key)) },
  }, h('span', { class: 'tok' }, (has.has(key) ? '✓ ' : '  ') + name), h('span', { class: 'px' }, String(VIEWPORT_SIZE[key][0])))))
  // The app's login in a window that may use the internet (Swift); frames stay on this Mac.
  el.append(h('hr'), h('div', {
    class: 'opt',
    onclick: () => { closePicker(); post('signIn', url) },
  }, h('span', { class: 'tok' }, '  Sign in…')))
  const box = anchor.getBoundingClientRect()
  el.style.left = `${Math.min(box.left, innerWidth - 240)}px`
  el.style.top = `${box.bottom + 6}px`
  document.body.append(el)
  picker = el
  addEventListener('pointerdown', pickerOutside, true)
}

// Moves everything at or right of x, in the band of `rect`, by dx (not `except`).
function shiftRight(x, rect, dx, except) {
  for (const n of canvas.nodes) {
    if (except.includes(n) || n.x < x || !overlapsY(n, rect)) continue
    n.x += dx
  }
}

function setPageViewport(url, key, on) {
  if (broken) return
  const frames = pageFrames(url)
  const groups = groupsAround(frames)
  const band = groups[0] ?? frames[0]
  if (!on) {
    const gone = frames.find((n) => viewportOf(n) === key)
    if (!gone || frames.length === 1) return // the page's last frame stays
    const dx = gone.width + VIEWPORT_GAP
    canvas.nodes = canvas.nodes.filter((n) => n !== gone)
    canvas.edges = canvas.edges.filter((e) => e.fromNode !== gone.id && e.toNode !== gone.id)
    const own = groups.find((g) => isPageGroup(g, url))
    for (const g of groups) g.width -= dx
    shiftRight(gone.x + gone.width, band, -dx, groups)
    // A page group only when the page has more than one frame.
    if (own && frames.length - 1 <= 1) canvas.nodes = canvas.nodes.filter((n) => n !== own)
  } else {
    if (frames.some((n) => viewportOf(n) === key)) return
    const order = VIEWPORTS.map(([k]) => k)
    const before = frames.filter((n) => order.indexOf(viewportOf(n)) < order.indexOf(key))
    const x = before.length ? Math.max(...before.map((n) => n.x + n.width)) + VIEWPORT_GAP : Math.min(...frames.map((n) => n.x))
    const [width, height] = VIEWPORT_SIZE[key]
    const dx = width + VIEWPORT_GAP
    shiftRight(x, band, dx, groups)
    const frame = { id: newId(), type: 'link', url: frames[0].url, x, y: Math.min(...frames.map((n) => n.y)), width, height }
    canvas.nodes.push(frame)
    for (const g of groups) g.width += dx
    if (!groups.length) {
      canvas.nodes.unshift({
        id: newId(), type: 'group', label: new URL(frames[0].url).pathname,
        ...groupAround([...frames, frame]),
      })
    }
  }
  render()
  commit()
}

// MARK: Comments

// Notes pinned to elements in frames, written to .design/annotations.json so the
// agent can find them in the code (Swift adds the page file) and resolve them.
const commentButton = document.getElementById('comment-button')
// Per frame: a page's viewports lay it out differently.
const pinSpots = new Map() // spotKey -> [x, y] in that frame, null when its element is gone
const spotKey = (nodeId, id) => `${nodeId} ${id}`
let draft = null // { node, x, y, element, el }: a pin waiting for its note
let activeNote = null
let showResolved = false
let picked = new Set() // annotation ids ⇧-clicked together, copied as one group

// ⇧-click adds a note to the group or takes it out; a plain click starts over.
function pick(a, e) {
  if (!pickNote(picked, a, e)) return false
  activeNote = a.id
  renderPins()
  renderPanel()
  return true
}

// What ⇧⌘C and the panel's button copy: the picked group, or else every open note.
const toCopy = () => notesToCopy(annotations, picked)
// ⇧⌘C, and plain ⌘C while annotating; selected text stays the system's to copy.
const textSelected = () => !!String(getSelection() ?? '')
function copyNotes() {
  if (toCopy().length) copyForAgent(toCopy(), document.querySelector('#props .notes-list .copy'))
}

// Open notes on markdown files in the same annotations.json, for Copy all: { count, files, maxN }.
let otherNotes = null
window.setOtherNotes = (others) => {
  otherNotes = others
  renderPanel()
}

// A note saved with ⌘Enter, to copy when it's back from Swift.
let copyNext = null

window.setAnnotations = (list) => {
  annotations = list ?? []
  for (const node of canvas.nodes) syncFrame(node)
  renderPins()
  renderPanel()
  const saved = copyNext && annotations.find((a) => a.id === copyNext)
  if (saved) {
    copyNext = null
    copyForAgent([saved])
  }
}

const relativePath = (abs) => (abs.startsWith(folder + '/') ? abs.slice(folder.length + 1) : abs)
const frameKey = (node) => (isLive(node) ? node.url : relativePath(resolve(node.file)))
const notesOf = (node) => annotations.filter((a) => a.frame === frameKey(node))

// A loaded frame learns comment mode and where its pins go.
function syncFrame(node) {
  const frame = node && frameOf(node)
  if (!frame?.iframe) return
  frameSend(frame, { mdAnnotate: annotating })
  const byDataId = (id) => `[data-id="${id.replace(/["\\]/g, '\\$&')}"]`
  frameSend(frame, { mdLocate: [
    ...notesOf(node).map((a) => ({ id: a.id, selector: a.element.selector, at: a.element.at })),
    // Where edges from its elements start, and the selected element's dot: their right middle.
    ...canvas.edges.filter((e) => e.fromNode === node.id && e.fromElement)
      .map((e) => ({ id: `edge:${e.id}`, selector: byDataId(e.fromElement), at: [1, 0.5] })),
    ...(node.id === entered && selected?.id ? [{ id: 'selected', selector: byDataId(selected.id), at: [1, 0.5] }] : []),
  ] })
}

function setAnnotating(on) {
  // Turning it off would drop a written note: back to its box instead.
  if (!on && written(draft?.el)) return focusDraft()
  annotating = on
  if (!on) {
    closeDraft()
    woken = null
    updateStill()
  }
  document.body.classList.toggle('annotating', on)
  commentButton.classList.toggle('on', on)
  for (const node of canvas.nodes) frameSend(frameOf(node), { mdAnnotate: on })
}
commentButton.addEventListener('click', () => setAnnotating(!annotating))

function renderPins() {
  for (const node of canvas.nodes) {
    // On the node, not in its body: the body clips, and a pin by the frame's edge sticks out.
    const el = elements.get(node.id)?.el
    if (!el?.classList.contains('frame')) continue
    el.querySelectorAll(':scope > .pin').forEach((pin) => pin.remove())
    const size = box(node)
    for (const a of notesOf(node)) {
      if (a.status === 'resolved' && !showResolved) continue
      const spot = pinSpots.get(spotKey(node.id, a.id))
      const at = spot ?? a.element.point
      if (!at || at[0] < 0 || at[1] < 0 || at[0] > size.width || at[1] > size.height) continue
      el.append(h('div', {
        class: 'pin' + (a.status === 'resolved' ? ' resolved' : '') + (a.status === 'working' ? ' working' : '') + (spot === null ? ' lost' : '') + (a.id === activeNote ? ' active' : '') + (picked.has(a.id) ? ' picked' : ''),
        style: `left:${at[0]}px;top:${at[1]}px` + (a.status === 'working' ? `;${pulsePhase()}` : ''),
        title: a.note,
        onpointerdown: (e) => e.stopPropagation(),
        onclick: (e) => { e.stopPropagation(); if (pick(a, e)) return; activeNote = a.id; renderPins(); renderPanel() },
      }, String(a.n)))
    }
    if (draft?.node.id === node.id) {
      el.append(h('div', { class: 'pin draft', style: `left:${draft.x}px;top:${draft.y}px` }, String(nextNumber())))
    }
  }
}

// Numbers run across the whole file, notes on markdown files too.
const nextNumber = () => Math.max(0, otherNotes?.maxN ?? 0, ...annotations.map((a) => a.n || 0)) + 1

const focusDraft = () => draft.el.querySelector('textarea').focus()

// A click in comment mode: a pin and a field for the note, beside it on screen. A click
// on another element moves the open card there, with its text and caret.
function openDraft(node, { x, y, element }) {
  const iframe = elements.get(node.id)?.el.querySelector('iframe')
  if (!iframe) return
  const rect = iframe.getBoundingClientRect()
  const scale = rect.width / (iframe.offsetWidth || 1)
  const el = draft?.el ?? draftCard({
    // ⌘Enter saves the note and copies it for the agent, once Swift has saved it with
    // the page file behind a live frame.
    onSave: (value, copy) => { const a = saveDraft(value); if (a && copy) copyNext = a.id },
    onClose: closeDraft,
  })
  el.querySelector('.note-actions span').textContent = element.components?.at(-1) ?? element.tag
  el.style.left = `${Math.min(rect.left + x * scale + 16, innerWidth - 300)}px`
  el.style.top = `${Math.min(rect.top + y * scale - 12, innerHeight - 140)}px`
  if (!draft) document.body.append(el)
  draft = { node, x, y, element, el }
  renderPins()
  el.querySelector('textarea').focus()
}

function closeDraft() {
  if (!draft) return
  draft.el.remove()
  draft = null
  renderPins()
}

function saveDraft(value) {
  const note = value.trim()
  if (!draft || !note) return closeDraft()
  const { node, x, y, element } = draft
  const a = {
    id: 'a' + Date.now().toString(36),
    n: nextNumber(),
    status: 'open',
    frame: frameKey(node),
    element: { ...element, point: [Math.round(x), Math.round(y)] },
    note,
    created: new Date().toISOString(),
  }
  if (isLive(node)) a.route = new URL(node.url).pathname
  // Shown at once; Swift writes it and sends the file's list back.
  annotations.push(a)
  pinSpots.set(spotKey(node.id, a.id), [x, y])
  activeNote = a.id
  closeDraft()
  post('annotation', { action: 'add', id: a.id, annotation: { frame: a.frame, route: a.route, element: a.element, note } })
  renderPins()
  renderPanel()
  return a
}

// The nearest component that's the project's own: Next's Link says little.
const whereOf = (a) => [a.route ?? a.frame, a.element?.components?.filter((c) => c !== 'LinkComponent').at(-1)]
  .filter(Boolean).join(' · ')

// The board also says how its annotated frames connect.
function copyForAgent(list, button) {
  const { text, toast } = agentPrompt(list, folder)
  post('copyText', { text: text + flowOf(list), agent: true, toast })
  flashCopied(button)
}

// The board's edges in and out of the annotated frames: how the user means the screens to connect.
function flowOf(list) {
  const keys = new Set(list.map((a) => a.frame))
  const ids = new Set(canvas.nodes.filter((n) => (n.type === 'file' || isLive(n)) && keys.has(frameKey(n))).map((n) => n.id))
  const lines = canvas.edges.filter((e) => ids.has(e.fromNode) || ids.has(e.toNode)).map((e) => {
    const { from, fromElement, to, label } = describeEdge(e)
    return `- ${from}${fromElement ? ` [data-id="${fromElement}"]` : ''} → ${to}${label ? ` "${label}"` : ''}`
  })
  return lines.length ? '\n\nFlow on the board, from its edges (context, not a task):\n' + lines.join('\n') : ''
}

// Shows a comment's pin in the middle of the board. A pin further down a live page than its
// frame is drawn, as the page isn't in yet: the frame comes in first, so it loads, and the
// view goes on to the pin once the frame has grown to it (reachPin).
let pinAhead = null // { comment, node, view: as it was left for the frame to come in }
const pinAt = (node, a) => pinSpots.get(spotKey(node.id, a.id)) ?? a.element.point

function goToComment(a) {
  activeNote = a.id
  pinAhead = null
  const frames = canvas.nodes.filter((n) => (n.type === 'file' || isLive(n)) && frameKey(n) === a.frame)
  const node = frames.find((n) => !isHidden(n)) ?? frames[0]
  const at = node ? pinAt(node, a) : a.element.point
  if (node && at && view) {
    if (isHidden(node)) setViewportHidden(viewportOf(node), false)
    const b = box(node) // where the frame is drawn, not where the file has it
    const z = Math.max(view.z, 0.5)
    if (isLive(node) && at[1] > b.height) {
      view = { z, x: viewport.clientWidth / 2 - (b.x + b.width / 2) * z, y: 80 - b.y * z }
      pinAhead = { comment: a, node, view: { ...view } }
    } else view = { z, x: viewport.clientWidth / 2 - (b.x + at[0]) * z, y: viewport.clientHeight / 2 - (b.y + at[1]) * z }
    applyView()
  }
  renderPins()
  renderPanel()
}

// Not once the view has been moved, a frame entered or another comment or pin picked.
function reachPin() {
  if (!pinAhead) return
  const { comment, node, view: left } = pinAhead
  if (entered || gesture || activeNote !== comment.id || view.x !== left.x || view.y !== left.y || view.z !== left.z) pinAhead = null
  else if (boxes.has(node.id) && pinAt(node, comment)?.[1] <= box(node).height) goToComment(comment)
}

function renderComments() {
  return [notesList({
    list: annotations, picked, showResolved, active: activeNote, whereOf,
    empty: 'Press A and click an element to leave a note for your agent.',
    openLink: (href) => post('openLink', href),
    onToggleResolved: () => { showResolved = !showResolved; renderPins(); renderPanel() },
    onClearPicked: () => { picked.clear(); renderPins(); renderPanel() },
    onClick: (a, e) => { if (!pick(a, e)) goToComment(a) },
    // Each a change to one note, made by Swift on a fresh read, so the agent's changes
    // stay; the list comes back through setAnnotations.
    onStatus: (a, value) => post('annotation', { action: value === 'resolved' ? 'resolve' : 'reopen', id: a.id }),
    onDelete: (a) => post('annotation', { action: 'delete', id: a.id }),
    onEdit: (a, note) => post('annotation', { action: 'edit', id: a.id, note }),
    onCopy: copyForAgent,
    others: otherNotes,
    onCopyAll: () => post('copyAll', null),
  })]
}

// MARK: Files sidebar

// The app's files sidebar (FileSidebar.swift): a click on a file that's on this
// board selects its frame and brings it into view. False when it isn't here.
// `likeit show` (CanvasController.show) can name the node `id` instead, and `fit` zooms so
// the frame fills the screen (its width, for a page much taller than the screen), at most 100 %.
window.showFile = (abs, id, fit) => {
  const frames = canvas.nodes.filter((n) => n.type === 'file' && resolve(n.file) === abs)
  const node = (id && canvas.nodes.find((n) => n.id === id)) || frames.find((n) => !isHidden(n)) || frames[0]
  if (!node) return false
  if (isHidden(node)) setViewportHidden(viewportOf(node), false)
  select([node.id])
  if (!view) return true
  // Centered at the current zoom; a page taller than the board shows from its top.
  const b = box(node)
  const width = viewport.clientWidth, height = viewport.clientHeight
  if (fit) {
    const fitW = (width - 160) / b.width, fitH = (height - 160) / b.height
    view.z = Math.min(1, fitH * b.width >= width / 2 ? Math.min(fitW, fitH) : fitW)
  }
  view.x = width / 2 - (b.x + b.width / 2) * view.z
  view.y = b.height * view.z > height - 120 ? 80 - b.y * view.z : height / 2 - (b.y + b.height / 2) * view.z
  applyView()
  return true
}

// MARK: Opening

viewport.addEventListener('dblclick', (e) => {
  const edge = edgeById(e.target.closest('[data-edge]')?.dataset.edge)
  if (edge) return editEdgeLabel(edge)
  const el = e.target.closest('.node')
  const node = el && canvas.nodes.find((n) => n.id === el.dataset.id)
  if (!node || e.target.closest('.resize, .palette')) return
  if (node.type === 'group' && e.target.closest('.label')) rename(node)
  else if (el.classList.contains('frame') && !e.target.closest('.label')) {
    if (!el.classList.contains('building')) enterFrame(node) // nothing to edit yet
  }
  else if (node.type === 'file') post('openFile', resolve(node.file))
  else if (node.type === 'link') post('openLink', node.url)
})

// Links in notes: web links in the browser, local paths in the app.
viewport.addEventListener('click', (e) => {
  const a = e.target.closest('.markdown a[href]')
  if (!a) return
  e.preventDefault()
  const href = a.getAttribute('href')
  if (/^(https?|mailto):/i.test(href)) post('openLink', href)
  else if (!/^[a-z]+:/i.test(href) && !href.startsWith('#')) {
    post('openFile', resolve(decodePath(href.split('#')[0]), a.dataset.base))
  }
})

// The nth task box in a .md card is the nth task item in the file.
viewport.addEventListener('change', (e) => {
  const box = e.target.closest('.markdown input[data-task]')
  if (!box) return
  const file = box.closest('.markdown').dataset.file
  post('toggleTask', { path: file, index: Number(box.dataset.task), checked: box.checked })
})

// The board's size on screen: the window's, less the properties panel when it shows.
new ResizeObserver(() => {
  viewportSize = null
  if (view) applyView()
}).observe(viewport)

post('canvasReady')
