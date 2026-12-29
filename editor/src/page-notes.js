// Annotations on an .html file opened in its own tab (HTMLViewerController). Built to
// Web/preview-comments.js and run in its own content world, so the page's scripts can't
// reach the message handler. Same .design/annotations.json and format as the board's:
// A, click an element, write a note. The page has the pins and the box being written; the
// list is beside it (page-panel.js), and the buttons are the app's (PageTabView). The page
// stays interactive outside annotate mode, so a menu or an animation can be opened first
// and then annotated.
// Expects window.__likeitNotes = { frame, folder, theme } and gets the list through
// likeitNotes.set(list). Swift assigns id, n and dates and writes the file. It also holds
// the note being written, and hands it back through likeitNotes.restore after a reload.
// What's on, active and picked is kept here; Swift passes it on to the panel and the buttons.
import { h, draftCard, pick, toCopy, agentPrompt, pulsePhase, written, pageKey } from './notes-panel.js'
import panelCSS from './notes-panel.css'

(() => {
  const config = window.__likeitNotes || {}
  const post = (message) => window.webkit.messageHandlers.previewNotes.postMessage(message)

  let notes = [] // this page's annotations, resolved ones too
  let on = false
  let hovered = null
  let draft = null // { pin, card, element }
  let copyNext = null // ⌘Enter: the note to copy for the agent once Swift has saved it
  let active = null
  const picked = new Set()
  let scale = 1 // how much larger than the page's own the pins and the box are drawn

  const host = document.createElement('div')
  host.style.cssText = 'position:fixed;inset:0;pointer-events:none;z-index:2147483647'
  const shadow = host.attachShadow({ mode: 'open' })
  // The pins and the box use the app's tokens, not the page's: a page may name its own the same.
  // Light and dark as in editor.html; accent and fonts from Brand.
  const theme = Object.entries(config.theme ?? {}).map(([k, v]) => `${k}: ${v};`).join(' ')
  const sheet = document.createElement('style')
  sheet.textContent = `
    :host {
      --color-primary: #2f6bff; --color-on-primary: #ffffff; --color-background: #ffffff; --color-foreground: #171717;
      --color-muted: #f5f5f5; --color-muted-foreground: #a3a3a3; --color-secondary-foreground: #525252;
      --color-border: #e5e5e5; --font-body: system-ui, sans-serif; --font-mono: ui-monospace, monospace;
      ${theme}
      font: 13px/1.4 var(--font-body); color: var(--color-foreground);
    }
    @media (prefers-color-scheme: dark) {
      :host {
        --color-background: #181818; --color-foreground: #ffffff; --color-muted: #2a2a2a;
        --color-muted-foreground: #8a8a8a; --color-secondary-foreground: #b4b4b4; --color-border: #2e2e2e;
      }
    }
    ${panelCSS}
    .pin, .note-draft { pointer-events: auto; }
    .box { position: fixed; box-sizing: border-box; border: calc(1px * var(--scale, 1)) solid var(--color-primary); pointer-events: none; }
    .pin { position: fixed; margin-top: -26px; zoom: var(--scale, 1); }
    .note-draft { zoom: var(--card-scale, 1); }
    .pin.active { box-shadow: 0 0 0 2px var(--color-background), 0 0 0 4px var(--color-primary); }
    .pin.picked { box-shadow: 0 0 0 2px var(--color-background), 0 0 0 4px var(--color-primary), 0 2px 6px rgb(0 0 0 / .25); }
  `

  const pinsLayer = h('div')
  // Apart from the pins: taking the card out to redraw them would drop its focus.
  const draftLayer = h('div')
  shadow.append(sheet, pinsLayer, draftLayer)

  // Where a note's element is now: on the element when it's found, else where it was pinned.
  function spot(note) {
    let el = null
    try { el = document.querySelector(note.element?.selector) } catch {}
    const r = el?.getBoundingClientRect()
    if (r && (r.width || r.height)) {
      const at = note.element.at ?? [0.5, 0.5]
      return { x: r.left + r.width * at[0], y: r.top + r.height * at[1], lost: false }
    }
    const point = note.element?.point
    return point ? { x: point[0] - scrollX, y: point[1] - scrollY, lost: true } : null
  }

  // A page drawn smaller than it is (Tablet, Mobile) has its pins at their usual size: they
  // have a CSS zoom of their own, which counts for left and top too.
  function putPin(pin, x, y) {
    pin.style.left = `${x / scale}px`
    pin.style.top = `${y / scale}px`
  }

  // Clicks on the pins and the card stay there, also in annotate mode.
  const keep = (el) => {
    for (const type of ['pointerdown', 'mousedown', 'click']) el.addEventListener(type, (e) => e.stopPropagation())
    return el
  }

  // Pins and the hover box: redrawn as the page scrolls and moves.
  function renderPins() {
    const parts = []
    if (on && hovered) {
      const r = hovered.getBoundingClientRect()
      const box = h('div', { class: 'box' })
      Object.assign(box.style, { left: `${r.left}px`, top: `${r.top}px`, width: `${r.width}px`, height: `${r.height}px` })
      parts.push(box)
    }
    for (const note of notes) {
      if (note.status === 'resolved') continue
      const s = spot(note)
      if (!s) continue
      const pin = keep(h('div', {
        class: 'pin' + (note.status === 'working' ? ' working' : '') + (s.lost ? ' lost' : '') + (note.id === active ? ' active' : '') + (picked.has(note.id) ? ' picked' : ''),
        style: note.status === 'working' ? pulsePhase() : null,
        title: note.note,
        onclick: (e) => selectNote(note, e),
      }, String(note.n)))
      putPin(pin, s.x, s.y)
      parts.push(pin)
    }
    pinsLayer.replaceChildren(...parts)
    if (draft) draft.pin.textContent = String(Math.max(0, ...notes.map((n) => n.n || 0)) + 1)
  }

  function setDraft(next) {
    const had = draft
    draft = next
    draftLayer.replaceChildren(...(draft ? [draft.pin, draft.card] : []))
    if (had && !draft) keepDraft()
  }

  // A reload takes this script's state with it, and the page's storage is the page's own:
  // Swift holds a written note, sent on every change, until it's saved or closed.
  const page = `${config.folder}/${config.frame}`
  function keepDraft(e) {
    const box = draft?.card.querySelector('textarea')
    const focused = !!box && shadow.activeElement === box
    // Blurred by the focus leaving the web view, WebKit reports the caret at 0: the last one stands.
    if (focused && e?.type !== 'blur') draft.selection = [box.selectionStart, box.selectionEnd, box.selectionDirection]
    post({ action: 'draft', page, draft: written(draft?.card)
      ? { element: draft.element, text: box.value, selection: draft.selection, focused }
      : null })
  }

  // For the buttons and the panel.
  const sync = () => post({ action: 'state', page, on, active, picked: [...picked] })
  const redraw = () => { renderPins(); sync() }

  // A pin or a row: ⇧-click picks it for Copy, a click shows it in both places.
  function selectNote(note, e) {
    active = note.id
    if (!pick(picked, note, e)) {
      post({ action: 'showPanel' })
      const s = spot(note)
      // Not scrollBy: on a page drawn smaller, WebKit's smooth one goes further than it's told.
      if (s && (s.y < 0 || s.y > innerHeight)) scrollTo({ top: scrollY + s.y - innerHeight / 2, behavior: 'smooth' })
    }
    redraw()
    post({ action: 'reveal', id: note.id })
  }

  // The board's Copy for agent, for the picked or open notes of this page. `flash`: the
  // panel's button says so too.
  function copyForAgent(list, flash = false) {
    if (list.length) post({ action: 'copy', flash, ...agentPrompt(list, config.folder) })
  }

  // The card where the note is written, by the pin, as on the board.
  function newDraft(element) {
    const close = () => setDraft(null)
    const card = keep(draftCard({
      onSave: (value, copy) => {
        const note = value.trim()
        if (note) {
          post({ action: 'add', annotation: { element: draft.element, note } })
          copyNext = copy ? note : null
        }
        close()
      },
      onClose: close,
    }))
    const box = card.querySelector('textarea')
    for (const type of ['input', 'select', 'selectionchange', 'keyup', 'mouseup', 'focus', 'blur']) box.addEventListener(type, keepDraft)
    return { card, pin: h('div', { class: 'pin draft' }), element }
  }

  function placeDraft(x, y, element, lost = false) {
    const { card, pin } = draft
    draft.element = element
    card.querySelector('.note-actions span').textContent = element.dataId ?? element.tag
    // Its usual size on screen, narrower where the page is, and smaller only when that's not enough.
    const width = Math.max(180, Math.min(280, (innerWidth - 16) / scale))
    const size = Math.min(scale, (innerWidth - 16) / width)
    host.style.setProperty('--card-scale', size)
    card.style.width = `${width}px`
    card.style.left = `${Math.max(8, Math.min(x + 16, innerWidth - (width + 16) * size)) / size}px`
    // Clear of the app's buttons, which lie over the bottom of a page that fills the tab.
    card.style.top = `${Math.max(8, Math.min(y - 12, innerHeight - 190 * size)) / size}px`
    pin.classList.toggle('lost', lost)
    putPin(pin, x, y)
  }

  // The page has another size or is laid out anew: the open card goes along with its element.
  function followDraft() {
    const s = draft && spot(draft)
    if (s) placeDraft(s.x, s.y, draft.element, s.lost)
  }

  // A click on another element moves the open card there, with its text and caret.
  function openDraft(x, y, element) {
    // Only a new card goes in: adding it again would end a dead key's composition.
    if (!draft) setDraft(newDraft(element))
    placeDraft(x, y, element)
    active = null
    renderPins()
    draft.card.querySelector('textarea').focus()
    keepDraft()
  }

  // The note that was being written when the page reloaded: on its element, or where it
  // was when that's gone, as a saved pin.
  function restoreDraft(saved) {
    if (draft) return
    on = true
    setDraft(newDraft(saved.element))
    const box = draft.card.querySelector('textarea')
    box.value = saved.text
    draft.selection = saved.selection
    if (saved.selection) box.setSelectionRange(...saved.selection)
    const place = () => {
      if (draft?.element !== saved.element) return // saved, closed or moved since
      const s = spot(saved)
      placeDraft(s.x, s.y, saved.element, s.lost)
    }
    place()
    redraw()
    if (saved.focused) box.focus()
    keepDraft()
    // Images and scripts may still move the element, or bring it.
    if (document.readyState !== 'complete') addEventListener('load', place, { once: true })
  }

  function setOn(value) {
    // Turning annotate mode off would drop a written note: back to its box instead.
    if (!value && written(draft?.card)) {
      redraw()
      return draft.card.querySelector('textarea').focus()
    }
    on = value
    hovered = null
    if (!on) setDraft(null)
    redraw()
  }

  // What an agent needs to find the element: as describeNote in preview-runtime.js.
  function describe(el, x, y) {
    const r = el.getBoundingClientRect()
    const round = (n) => Math.round(Math.min(1, Math.max(0, n)) * 100) / 100
    return {
      selector: selectorOf(el),
      tag: el.tagName.toLowerCase(),
      text: (el.innerText || el.textContent || '').replace(/\s+/g, ' ').trim().slice(0, 120),
      classes: (el.getAttribute('class') || '').slice(0, 300),
      dataId: el.closest('[data-id]')?.getAttribute('data-id') ?? null,
      at: [round((x - r.left) / (r.width || 1)), round((y - r.top) / (r.height || 1))],
      point: [Math.round(x + scrollX), Math.round(y + scrollY)],
    }
  }

  function selectorOf(el) {
    const parts = []
    let anchored = false
    for (let e = el; e && e !== document.body && e !== document.documentElement; e = e.parentElement) {
      if (e.id) { parts.unshift('#' + CSS.escape(e.id)); anchored = true; break }
      const dataId = e.getAttribute('data-id')
      if (dataId) { parts.unshift(`[data-id="${dataId.replace(/["\\]/g, '\\$&')}"]`); anchored = true; break }
      let i = 1
      for (let sib = e.previousElementSibling; sib; sib = sib.previousElementSibling) if (sib.tagName === e.tagName) i++
      parts.unshift(`${e.tagName.toLowerCase()}:nth-of-type(${i})`)
    }
    if (!anchored) parts.unshift('body')
    return parts.join(' > ')
  }

  const fromPage = (e) => e.target instanceof Element && e.target !== host
  const pickable = (target) => target.closest('svg') ?? target

  // Annotate mode takes the clicks; the page doesn't act on them.
  addEventListener('mousemove', (e) => {
    if (!on || !fromPage(e)) return
    const el = pickable(e.target)
    if (el !== hovered) { hovered = el; renderPins() }
  }, true)
  for (const type of ['pointerdown', 'mousedown', 'pointerup', 'mouseup', 'dblclick']) {
    addEventListener(type, (e) => {
      if (!on || !fromPage(e)) return
      e.preventDefault()
      e.stopImmediatePropagation()
    }, true)
  }
  addEventListener('click', (e) => {
    if (!fromPage(e)) return
    if (!on) {
      if (active || picked.size) { active = null; picked.clear(); redraw() }
      return
    }
    e.preventDefault()
    e.stopImmediatePropagation()
    openDraft(e.clientX, e.clientY, describe(pickable(e.target), e.clientX, e.clientY))
  }, true)

  // A key, here or in the panel, or one of the app's buttons.
  function press(key) {
    if (key === 'reload') post({ action: 'reload' })
    else if (key === 'copy') copyForAgent(toCopy(notes, picked), true)
    else if (key === 'annotate') setOn(!on)
    else if (on || active || picked.size) { active = null; picked.clear(); setOn(false) }
  }

  addEventListener('keydown', (e) => {
    const key = pageKey(e, on)
    if (!key || (key === 'copy' && !toCopy(notes, picked).length)) return
    if (key !== 'escape') e.preventDefault()
    press(key)
  }, true)

  // Pins follow their elements through scrolling, layout changes and animation.
  let queued = false
  const queue = () => {
    if (queued) return
    queued = true
    requestAnimationFrame(() => { queued = false; renderPins() })
  }
  addEventListener('scroll', queue, true)
  addEventListener('resize', () => { followDraft(); queue() })
  new MutationObserver((records) => {
    if (records.some((r) => !host.contains(r.target))) queue()
  }).observe(document.documentElement, { subtree: true, childList: true, attributes: true, characterData: true })
  setInterval(() => { if (notes.length) queue() }, 500)

  window.likeitNotes = {
    restore: restoreDraft,
    press,
    select(id, shiftKey) {
      const note = notes.find((n) => n.id === id)
      if (note) selectNote(note, { shiftKey })
    },
    clearPicked() { picked.clear(); redraw() },
    scale(value) {
      scale = value
      host.style.setProperty('--scale', value)
      followDraft()
      renderPins()
    },
    set(list) {
      notes = (list ?? []).filter((n) => n.frame === config.frame)
      if (active && !notes.some((n) => n.id === active)) active = null
      for (const id of picked) if (!notes.some((n) => n.id === id)) picked.delete(id)
      redraw()
      if (copyNext) {
        const saved = notes.findLast((n) => n.note === copyNext)
        copyNext = null
        if (saved) copyForAgent([saved])
      }
    },
  }

  document.documentElement.append(host)
  redraw()
  post({ action: 'ready', page })
  // Back and forward bring a page from WebKit's cache with this script as it was: Swift has
  // another page's notes, scale and buttons by then.
  addEventListener('pageshow', (e) => { if (e.persisted) post({ action: 'ready', page }) })
})()
