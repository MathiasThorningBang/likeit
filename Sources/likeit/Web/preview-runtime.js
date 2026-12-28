// Theme runtime shared by ```html previews (sandboxed iframes, via the editor
// bundle) and opened .html files (WKUserScript from Swift). Runs before any
// page content; expects window.__mdTheme = { primary, fontBody, fontMono, fontFaces, fragment, canvas }.
(() => {
  const theme = window.__mdTheme || {}

  // Mirrors the tokens in editor.html and UI/Theme.swift — keep in sync.
  const LIGHT = {
    background: '#ffffff', foreground: '#171717', card: '#f7f7f7', muted: '#f5f5f5',
    'muted-foreground': '#a3a3a3', 'secondary-foreground': '#525252',
    border: '#e5e5e5', blue: '#2e7ab5',
  }
  const DARK = {
    background: '#181818', foreground: '#ffffff', card: '#212121', muted: '#2a2a2a',
    'muted-foreground': '#8a8a8a', 'secondary-foreground': '#b4b4b4',
    border: '#2e2e2e', blue: '#5b9bd5',
  }

  const primary = theme.primary || '#2f6bff'
  const fontBody = theme.fontBody || 'system-ui, sans-serif'
  const fontMono = theme.fontMono || 'ui-monospace, monospace'
  const vars = (t) => Object.entries(t).map(([k, v]) => `--color-${k}:${v};`).join('')

  // A live frame: a dev server's page (a Next.js app) on a board. Its own styles
  // must win, and our --color-* tokens share names with Tailwind's and shadcn's,
  // so it gets no tokens or theme, only the board's tools.
  if (theme.canvas && window.top !== window && /^https?:$/.test(location.protocol)) {
    window.__mdChart?.call(window) // the page's scripts may use Chart.js at once; no theme here
    setupCanvasFrame(true)
    return
  }

  // The canvas page is the app's UI: it follows the app's theme (data-app-theme, set by
  // Swift), while the web view's appearance, and so prefers-color-scheme, is the frames'.
  const canvasPage = theme.canvas && window.top === window
  // --color-nm-blue: the old name of --color-blue, kept for documents that use it.
  let css = `:root{--color-primary:${primary};--color-on-primary:#ffffff;--font-body:${fontBody};--font-mono:${fontMono};` +
    '--color-nm-blue:var(--color-blue);'
  if (canvasPage) {
    document.documentElement.dataset.appTheme = theme.appTheme || 'light'
    css += `${vars(LIGHT)}color-scheme:light}:root[data-app-theme=dark]{${vars(DARK)}color-scheme:dark}`
  } else {
    css += `${vars(LIGHT)}color-scheme:light dark}@media (prefers-color-scheme: dark){:root{${vars(DARK)}}}`
  }
  // Geist for the 'Geist' names above; a page's own font-family still wins. The canvas
  // page bundles its fonts already.
  if (!canvasPage) css += theme.fontFaces || ''
  if (theme.fragment) {
    // Fragments sit inside the document: transparent, document type, no scrollbars.
    css += 'html,body{margin:0;padding:0;background:transparent;overflow:hidden}' +
      'body{color:var(--color-foreground);font:16px/1.6 var(--font-body);display:flow-root}'
  }
  // A frame on a board shows its page at rest, like its picture: entrances (motion.js,
  // CSS keyframes) would otherwise replay and blink each time the frame is shown again.
  // Opened as a tab, the page still moves.
  if (theme.canvas && !canvasPage) {
    css += '*,*::before,*::after{animation-delay:0s!important;animation-duration:0s!important}'
    const animate = Element.prototype.animate
    Element.prototype.animate = function (...args) {
      const animation = animate.apply(this, args)
      try { animation.finish() } catch {} // an endless one keeps running
      return animation
    }
  }
  const style = document.createElement('style')
  style.textContent = css
  // First child of <html>: the page's own styles come later and win.
  document.documentElement.prepend(style)

  const dark = matchMedia('(prefers-color-scheme: dark)')
  const tokens = dark.matches ? DARK : LIGHT

  // Series colors: the accent first, then the other accent presets.
  const palette = [...new Set([primary, tokens.blue, '#2f9e6b', '#e07a2e', '#7c5cd6',
    tokens['secondary-foreground']].map((c) => c.toLowerCase()))]

  // Resolved colors for page scripts, e.g. mdTheme.primary or mdTheme.palette[1].
  window.mdTheme = {
    primary, palette, fontBody, fontMono, dark: dark.matches,
    ...Object.fromEntries(Object.entries(tokens).map(([k, v]) =>
      [k.replace(/-(\w)/g, (_, c) => c.toUpperCase()), v])),
    nmBlue: tokens.blue, // the old name of mdTheme.blue
  }

  // Chart.js (window.__mdChart, build.mjs) runs the first time a page reads window.Chart,
  // still before its first `new Chart`, and gets the theme then. A page that brings its
  // own Chart.js keeps it, without the theme.
  if (window.__mdChart) {
    let chart
    let loaded = false
    Object.defineProperty(window, 'Chart', {
      configurable: true,
      get() {
        if (!loaded) {
          loaded = true
          window.__mdChart.call(window) // the UMD sets globalThis.Chart: set() below
          if (chart) themeChart(chart)
        }
        return chart
      },
      set(value) {
        chart = value
        loaded = true
      },
    })
  }

  function themeChart(Chart) {
    Chart.defaults.color = tokens['secondary-foreground']
    Chart.defaults.borderColor = tokens.border
    Chart.defaults.font.family = fontBody
    Chart.defaults.font.size = 13
    // Documents, not dashboards: draw at once (offscreen iframes never finish animating).
    Chart.defaults.animation = false
    Chart.defaults.elements.arc.borderColor = tokens.background
    // Datasets without explicit colors get the theme palette.
    Chart.defaults.plugins.colors.enabled = false
    Chart.register({
      id: 'mdPalette',
      beforeUpdate(chart) {
        chart.data.datasets.forEach((ds, i) => {
          const type = ds.type || chart.config.type
          if (['pie', 'doughnut', 'polarArea'].includes(type)) {
            ds.backgroundColor ??= ds.data.map((_, j) => palette[j % palette.length])
          } else {
            // Fill and points follow the line color, so one explicit color is enough.
            ds.borderColor ??= palette[i % palette.length]
            ds.backgroundColor ??= ds.borderColor
            ds.pointBackgroundColor ??= ds.borderColor
          }
        })
      },
    })
  }
  // Charts resolved their colors at load; for .html files a fresh load is simplest.
  // (Fragments are re-mounted by the editor instead; the canvas page itself
  // follows the app through data-app-theme and keeps its pan/zoom.)
  if (!theme.fragment && !canvasPage) dark.addEventListener('change', () => location.reload())
  if (theme.canvas && !canvasPage) setupCanvasFrame()
  if (boardViewport()) fixViewportUnits(boardViewport())

  // An .html frame on a board shows its whole page, so it's taller than the screen it
  // stands for. vh still means that screen: the board passes its height (?lkvh=900 in the
  // URL, mdViewport after a resize) and vh in the page's styles becomes --lk-vh, in the
  // DOM only. A style attribute keeps its text as written in el.lkStyle, for the panel.
  function boardViewport() {
    return Number(new URLSearchParams(location.search).get('lkvh')) || 0
  }
  function hasVh(css) {
    return /(?:\d|\.\d)[sld]?vh\b/.test(css)
  }
  function viewportValue(css) {
    return css.replace(/(-?(?:\d+\.?\d*|\.\d+))[sld]?vh\b/g, 'calc($1 * var(--lk-vh))')
  }
  function fixViewportUnits(screenHeight) {
    const root = document.createElement('style')
    const setHeight = (height) => { root.textContent = `:root{--lk-vh:${height / 100}px}` }
    setHeight(screenHeight)
    document.documentElement.append(root)
    addEventListener('message', (e) => {
      if (e.source === parent && e.data?.mdViewport > 0) setHeight(e.data.mdViewport)
    })
    const fixed = new WeakSet() // style sheets done; a changed <style> gets a new one
    const fixRules = (rules) => {
      for (const rule of rules) {
        // The whole text: a shorthand holding var() reads as '' property by property.
        const style = rule.style
        if (style && hasVh(style.cssText)) style.cssText = viewportValue(style.cssText)
        if (rule.cssRules) fixRules(rule.cssRules)
      }
    }
    const fixSheets = () => {
      for (const sheet of document.styleSheets) {
        if (fixed.has(sheet)) continue
        try { fixRules(sheet.cssRules); fixed.add(sheet) } catch {} // not loaded yet
      }
    }
    const fixInline = (el) => {
      const css = el.getAttribute('style')
      if (!css || !hasVh(css)) return
      el.lkStyle = css
      el.setAttribute('style', viewportValue(css))
    }
    const start = () => {
      fixSheets()
      document.querySelectorAll('[style]').forEach(fixInline)
      new MutationObserver((records) => {
        for (const r of records) {
          if (r.type === 'attributes') fixInline(r.target)
          else for (const n of r.addedNodes) {
            if (n.nodeType !== Node.ELEMENT_NODE) continue
            fixInline(n)
            n.querySelectorAll('[style]').forEach(fixInline)
          }
        }
        fixSheets()
      }).observe(document.documentElement, { subtree: true, childList: true, attributes: true, attributeFilter: ['style'] })
    }
    if (document.readyState === 'loading') addEventListener('DOMContentLoaded', start)
    else start()
    document.addEventListener('load', fixSheets, true) // a <link> stylesheet that came in
    addEventListener('load', fixSheets)
    return setHeight
  }

  // The page's own height, so the board can show all of it. Measured from the body's
  // children, not scrollHeight, which never drops below the frame.
  function pageHeight() {
    const children = [...(document.body?.children ?? [])]
    const bottom = Math.max(0, ...children.map((c) => c.getBoundingClientRect().bottom))
    const margin = document.body ? parseFloat(getComputedStyle(document.body).marginBottom) || 0 : 0
    return bottom ? Math.ceil(bottom + scrollY + margin) : 0
  }
  if (boardViewport()) window.__lkPageHeight = pageHeight // for the board's pictures (FrameSnapshotter)

  // A frame on a board, entered by the canvas page. In edit mode it selects
  // elements by data-id and edits text in place; the canvas page writes the
  // changes to the file. Overlays live in a shadow root, away from page CSS.
  function setupCanvasFrame(live = false) {
    const NO_TEXT = /^(IMG|INPUT|TEXTAREA|SELECT|VIDEO|AUDIO|CANVAS|IFRAME|HR|BR|SVG)$/
    let on = false // edit mode; off is Interact (clicks reach the prototype)
    let hovered = null
    let selected = null
    let editing = null
    let editBefore = ''
    let annotating = false // comment mode: a click pins a note to any element
    let noteHover = null
    let located = [] // [{ id, selector, at }]: the board's pins on this page

    const host = document.createElement('div')
    host.style.cssText = 'position:fixed;inset:0;pointer-events:none;z-index:2147483647'
    const shadow = host.attachShadow({ mode: 'open' })
    const sheet = document.createElement('style')
    // The overlay's own colors: a live page's --color-primary is the app's, not ours.
    sheet.textContent = `:host{--color-primary:${primary};--color-background:#fff;--font-mono:${fontMono}}` +
      '.box{position:fixed;box-sizing:border-box;pointer-events:none}' +
      '.hover{border:1px solid var(--color-primary);opacity:.6}' +
      '.parent{border:1px dashed var(--color-primary)}' +
      '.sel{border:2px solid var(--color-primary)}' +
      '.label{position:absolute;left:-2px;bottom:100%;padding:1px 6px;border-radius:4px 4px 4px 0;' +
      'background:var(--color-primary);color:var(--color-background);font:12px var(--font-mono);white-space:nowrap}' +
      '.low .label{bottom:auto;top:2px;left:2px;border-radius:4px}' +
      '.flash{border:2px solid var(--color-primary);animation:flash 1.5s ease-in forwards}' +
      '@keyframes flash{to{opacity:0}}'
    // Apart from draw()'s boxes: re-adding an outline would restart its fade.
    const flashes = document.createElement('div') // outlines of what the last update changed
    const layer = document.createElement('div')
    shadow.append(sheet, flashes, layer)
    // A live page hydrates with React: add the overlay once that's done, and say
    // hello so the board knows the dev server answered.
    if (live) {
      // vh as in an .html frame. The board says how tall the screen is, on hello and on a
      // resize; without that it's the height the frame has once loaded.
      let screenHeight = 0
      addEventListener('message', (e) => {
        if (e.source === parent && e.data?.mdViewport > 0) screenHeight = e.data.mdViewport
      })
      addEventListener('load', () => {
        fixViewportUnits(screenHeight || innerHeight)
        document.documentElement.append(host)
      })
      addEventListener('DOMContentLoaded', () => parent.postMessage({ mdLiveHello: true }, '*'))
    } else {
      document.documentElement.append(host)
    }
    // The page's height for the board: a live page's, and an .html frame's (vh fixed).
    if (live || boardViewport()) {
      let heightTimer = 0
      let reported = 0
      let reportedAt = 0 // the frame's height then
      let added = false // elements or files that came in since
      const reportHeight = () => {
        clearTimeout(heightTimer)
        heightTimer = setTimeout(() => {
          const height = pageHeight()
          if (!height) return
          // The frame grew to the last report and the page grew as much again with nothing new
          // on it: it's sized by the frame (vh in a style sheet we can't read), without end.
          if (!added && innerHeight === reported && innerHeight > reportedAt &&
              height - reported >= innerHeight - reportedAt - 2) return
          added = false
          reported = height
          reportedAt = innerHeight
          parent.postMessage({ mdLiveHeight: height }, '*')
        }, 150)
      }
      document.addEventListener('load', () => { added = true }, true)
      addEventListener('load', () => {
        reportHeight()
        // The body is swapped when the file changes (update): watch the whole document.
        new MutationObserver((records) => {
          if (records.some((r) => [...r.addedNodes].some((n) => n.nodeType === Node.ELEMENT_NODE))) added = true
          reportHeight()
        }).observe(document.documentElement, { subtree: true, childList: true, characterData: true })
        new ResizeObserver(reportHeight).observe(document.documentElement)
      })
    }

    const byId = (id) => document.querySelector(`[data-id="${id.replace(/["\\]/g, '\\$&')}"]`)
    const closestId = (target) => (target instanceof Element ? target.closest('[data-id]') : null)
    const parentOf = (el) => el.parentElement?.closest('[data-id]') ?? null
    const isTextLeaf = (el) => !NO_TEXT.test(el.tagName) &&
      [...el.childNodes].every((n) => n.nodeType === Node.TEXT_NODE || n.nodeName === 'BR')

    // A text leaf's text, where a newline is always a <br> (the file gets it back as one):
    // those in the source only separate words, unless the element keeps them.
    function leafText(el) {
      const keeps = /^(pre|break)/.test(getComputedStyle(el).whiteSpace)
      const text = [...el.childNodes].map((n) => {
        if (n.nodeName === 'BR') return '\n'
        return keeps ? n.textContent : n.textContent.replace(/[ \t\r\n\f]*[\r\n][ \t\r\n\f]*/g, ' ')
      }).join('')
      return text === '\n' ? '' : text // a lone <br> is what WebKit leaves in an emptied element
    }
    function setLeafText(el, text) {
      el.replaceChildren(...text.split('\n').flatMap((line, i) => (i ? [document.createElement('br'), line] : [line])))
    }

    // Typing makes WebKit turn spaces into U+00A0. Those in the changed part become spaces
    // again; the ones around it were there before.
    function unpadded(text, before) {
      let start = 0
      while (start < text.length && text[start] === before[start]) start++
      let end = 0
      while (end < Math.min(text.length, before.length) - start && text.at(-1 - end) === before.at(-1 - end)) end++
      return text.slice(0, start) + text.slice(start, text.length - end).replaceAll('\u00a0', ' ') + text.slice(text.length - end)
    }

    function draw() {
      const boxes = []
      const add = (el, cls, label) => {
        const rect = el.getBoundingClientRect()
        if (!rect.width && !rect.height) return
        const box = document.createElement('div')
        box.className = `box ${cls}` + (rect.top < 22 ? ' low' : '')
        Object.assign(box.style, { left: `${rect.left}px`, top: `${rect.top}px`, width: `${rect.width}px`, height: `${rect.height}px` })
        if (label) {
          const tag = document.createElement('span')
          tag.className = 'label'
          tag.textContent = label
          box.append(tag)
        }
        boxes.push(box)
      }
      if (annotating && noteHover) add(noteHover, 'hover')
      if (on) {
        if (hovered && hovered !== selected && hovered !== editing && !annotating) add(hovered, 'hover')
        if (selected) {
          const up = parentOf(selected)
          if (up) add(up, 'parent')
          add(selected, 'sel', selected.getAttribute('data-id'))
        }
      }
      layer.replaceChildren(...boxes)
    }

    function describe(el) {
      const cs = getComputedStyle(el)
      const up = el.parentElement ? getComputedStyle(el.parentElement) : null
      const rect = el.getBoundingClientRect()
      const ancestors = []
      for (let p = parentOf(el); p; p = parentOf(p)) ancestors.unshift(p.getAttribute('data-id'))
      const leaf = isTextLeaf(el)
      return {
        id: el.getAttribute('data-id'),
        tag: el.tagName.toLowerCase(),
        ancestors,
        display: cs.display,
        style: parseStyle(el.lkStyle ?? el.getAttribute('style') ?? ''),
        inherited: {
          color: cs.color, fontFamily: cs.fontFamily, fontSize: cs.fontSize,
          fontWeight: cs.fontWeight, lineHeight: cs.lineHeight, textAlign: cs.textAlign,
        },
        isTextLeaf: leaf,
        text: leaf ? leafText(el) : null,
        parent: { direction: up && up.display.includes('flex') ? (up.flexDirection.startsWith('column') ? 'column' : 'row') : null },
        size: { width: Math.round(rect.width), height: Math.round(rect.height) },
      }
    }

    // What an agent needs to find an element in the code: its text, classes and, in
    // a React dev build, the components around it (nearest last).
    function describeNote(el, x, y) {
      const rect = el.getBoundingClientRect()
      const round = (n) => Math.round(Math.min(1, Math.max(0, n)) * 100) / 100
      return {
        selector: selectorOf(el),
        tag: el.tagName.toLowerCase(),
        text: (el.innerText || el.textContent || '').replace(/\s+/g, ' ').trim().slice(0, 120),
        classes: (el.getAttribute('class') || '').slice(0, 300),
        dataId: el.closest('[data-id]')?.getAttribute('data-id') ?? null,
        components: componentsOf(el),
        at: [round((x - rect.left) / (rect.width || 1)), round((y - rect.top) / (rect.height || 1))],
      }
    }

    // Shortest stable path: up to an id or data-id, else nth-of-type steps from <body>.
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

    // Outermost first, e.g. PricingPage › PricingCard › Button. Server components
    // only show up in a dev build's _debugInfo; Next's own router parts end the chain.
    const NEXT_ROUTER = /^(InnerLayoutRouter|OuterLayoutRouter|SegmentViewNode|LayoutRouterContext|RedirectBoundary|RedirectErrorBoundary|ErrorBoundary|LoadingBoundary|HTTPAccessFallback\w*)$/
    function componentsOf(el) {
      const key = Object.keys(el).find((k) => k.startsWith('__reactFiber$'))
      const names = []
      outer: for (let f = key ? el[key] : null; f && names.length < 6; f = f.return) {
        const t = f.type
        const own = typeof t === 'function' ? t.displayName || t.name
          : t && typeof t === 'object' ? t.displayName || t.render?.name || t.type?.name : null
        const server = (f._debugInfo ?? []).map((d) => d?.name).filter(Boolean).reverse()
        for (const name of [own, ...server]) {
          if (!name || !/^[A-Z]/.test(name)) continue
          if (NEXT_ROUTER.test(name)) break outer
          if (names[0] !== name) names.unshift(name)
        }
      }
      return names.slice(-6)
    }

    // Where the board's pins sit now, in this page's viewport; null when the element is gone.
    function locate() {
      if (!located.length) return
      const spots = {}
      for (const { id, selector, at } of located) {
        let el = null
        try { el = document.querySelector(selector) } catch {}
        const r = el?.getBoundingClientRect()
        spots[id] = r && (r.width || r.height) ? [r.left + r.width * at[0], r.top + r.height * at[1]] : null
      }
      parent.postMessage({ mdLocated: spots }, '*')
    }
    let locateTimer = 0
    const queueLocate = () => { clearTimeout(locateTimer); locateTimer = setTimeout(locate, 120) }
    // Hot reload and scrolling move elements: follow them.
    const observeLayout = () => new MutationObserver(queueLocate)
      .observe(document.documentElement, { subtree: true, childList: true, attributes: true, characterData: true })
    if (document.readyState === 'loading') addEventListener('DOMContentLoaded', observeLayout)
    else observeLayout()
    addEventListener('scroll', queueLocate, true)
    addEventListener('resize', queueLocate)

    const pickable = (target) => (target instanceof Element ? target.closest('svg') ?? target : null)

    function select(el) {
      selected = el
      draw()
      parent.postMessage({ mdSelect: el ? describe(el) : null }, '*')
    }

    function startEdit(el) {
      if (el !== selected) select(el)
      editing = el
      editBefore = leafText(el)
      el.setAttribute('contenteditable', 'plaintext-only')
      el.addEventListener('blur', endEdit)
      el.addEventListener('keydown', editKey)
      el.focus()
      const range = document.createRange()
      range.selectNodeContents(el)
      const sel = getSelection()
      sel.removeAllRanges()
      sel.addRange(range)
      draw()
    }

    // Esc or Enter ends the edit (⇧Enter for a line break); the text is kept either way.
    function editKey(e) {
      if (e.key === 'Escape' || (e.key === 'Enter' && !e.shiftKey)) {
        e.preventDefault()
        e.stopPropagation()
        editing?.blur()
      }
    }

    // Blur, Esc or Enter: keep the new text, and tell the page only if it changed.
    function endEdit() {
      const el = editing
      if (!el) return
      editing = null
      el.removeEventListener('blur', endEdit)
      el.removeEventListener('keydown', editKey)
      el.removeAttribute('contenteditable')
      const text = unpadded(leafText(el), editBefore)
      if (text !== editBefore) {
        setLeafText(el, text) // as the file will have it
        parent.postMessage({ mdText: { id: el.getAttribute('data-id'), text, before: editBefore } }, '*')
      }
      draw()
    }

    function setOn(value) {
      on = value
      if (!on) {
        endEdit()
        hovered = null
        selected = null
      }
      draw()
    }

    function parseStyle(css) {
      const out = {}
      let depth = 0
      let quote = null
      let decl = ''
      const flush = () => {
        const i = decl.indexOf(':')
        const prop = i < 0 ? '' : decl.slice(0, i).trim().toLowerCase()
        if (prop) out[prop] = decl.slice(i + 1).trim()
        decl = ''
      }
      for (const ch of css) {
        if (quote) { if (ch === quote) quote = null } else if (ch === '"' || ch === "'") quote = ch
        else if (ch === '(') depth++
        else if (ch === ')') depth = Math.max(0, depth - 1)
        else if (ch === ';' && depth === 0) { flush(); continue }
        decl += ch
      }
      flush()
      return out
    }

    addEventListener('message', (e) => {
      if (e.source !== parent) return
      const data = e.data && typeof e.data === 'object' ? e.data : {}
      if ('mdEdit' in data) setOn(!!data.mdEdit)
      if ('mdAnnotate' in data) {
        annotating = !!data.mdAnnotate
        noteHover = null
        draw()
      }
      if (data.mdLocate) {
        located = data.mdLocate
        locate()
      }
      if (data.mdUpdate) update(data.mdUpdate)
      if (data.mdSelectId) {
        const el = byId(data.mdSelectId)
        if (el) select(el)
      }
      if (data.mdApplyStyle) {
        const { id, prop, value } = data.mdApplyStyle
        const el = byId(id)
        if (el) {
          // vh fixed for the board (fixViewportUnits): the attribute's own text changes too.
          if (boardViewport() && (el.lkStyle != null || hasVh(value ?? ''))) {
            const css = parseStyle(el.lkStyle ?? el.getAttribute('style') ?? '')
            if (value == null) delete css[prop]
            else css[prop] = value
            el.lkStyle = Object.entries(css).map(([k, v]) => `${k}: ${v}`).join('; ')
          }
          if (value == null) el.style.removeProperty(prop)
          else el.style.setProperty(prop, boardViewport() ? viewportValue(value) : value)
          draw()
        }
      }
      if (data.mdApplyText) {
        const el = byId(data.mdApplyText.id)
        if (el && el !== editing) { setLeafText(el, data.mdApplyText.text); draw() }
      }
    })

    // The file changed on disk, usually by the agent: swap in the new body, keep the
    // scroll and outline each data-id element whose own markup changed. A different
    // <head>, scripts or another page in the frame need a real load (mdStale).
    let shown = null // the body as last read from the file, to compare against
    if (!live) addEventListener('DOMContentLoaded', () => { shown = document.body.cloneNode(true) })

    function update({ path, html }) {
      const next = new DOMParser().parseFromString(html, 'text/html')
      if (!shown || editing || decodeURIComponent(location.pathname) !== path ||
          next.head.innerHTML !== document.head.innerHTML ||
          next.body.querySelector('script') || document.body.querySelector('script')) {
        parent.postMessage({ mdStale: true }, '*')
        return
      }
      const before = signatures(shown)
      const changed = [...signatures(next.body)].filter(([id, sig]) => before.get(id) !== sig).map(([id]) => id)
      shown = next.body.cloneNode(true)
      const { scrollX: x, scrollY: y } = window
      const id = selected?.getAttribute('data-id')
      document.body.replaceWith(document.adoptNode(next.body))
      scrollTo(x, y)
      hovered = null
      if (selected) select(id ? byId(id) : null)
      flash(changed.map(byId).filter(Boolean))
    }

    // Each data-id element's own markup: data-id elements inside it count by id only.
    function signatures(root) {
      const out = new Map()
      for (const el of root.querySelectorAll('[data-id]')) {
        const copy = el.cloneNode(true)
        for (const child of copy.querySelectorAll('[data-id]')) child.replaceWith(`#${child.getAttribute('data-id')}`)
        out.set(el.getAttribute('data-id'), copy.outerHTML)
      }
      return out
    }

    let flashTimer = 0
    function flash(list) {
      flashes.replaceChildren(...list.map((el) => {
        const rect = el.getBoundingClientRect()
        const box = document.createElement('div')
        box.className = 'box flash'
        Object.assign(box.style, { left: `${rect.left}px`, top: `${rect.top}px`, width: `${rect.width}px`, height: `${rect.height}px` })
        return box
      }))
      clearTimeout(flashTimer)
      flashTimer = setTimeout(() => flashes.replaceChildren(), 1600)
    }

    // Comment mode comes first and keeps the page from acting on the click.
    addEventListener('mousemove', (e) => {
      if (!annotating) return
      e.stopImmediatePropagation()
      const el = pickable(e.target)
      if (el !== noteHover) { noteHover = el; draw() }
    }, true)
    for (const type of ['pointerdown', 'mousedown', 'pointerup', 'mouseup', 'dblclick']) {
      addEventListener(type, (e) => {
        if (!annotating) return
        e.preventDefault()
        e.stopImmediatePropagation()
      }, true)
    }
    addEventListener('click', (e) => {
      if (!annotating) return
      e.preventDefault()
      e.stopImmediatePropagation()
      const el = pickable(e.target)
      if (el) parent.postMessage({ mdAnnotatePick: { x: e.clientX, y: e.clientY, element: describeNote(el, e.clientX, e.clientY) } }, '*')
    }, true)

    addEventListener('mousemove', (e) => {
      if (!on || editing) return
      const el = closestId(e.target)
      if (el !== hovered) { hovered = el; draw() }
    }, true)
    document.documentElement.addEventListener('mouseleave', () => { hovered = null; draw() })

    // Clicks select; links and buttons don't act while editing.
    addEventListener('click', (e) => {
      if (!on || (editing && editing.contains(e.target))) return
      e.preventDefault()
      e.stopPropagation()
      select(closestId(e.target))
    }, true)

    addEventListener('dblclick', (e) => {
      if (!on || editing) return
      const el = closestId(e.target)
      if (!el || !isTextLeaf(el)) return
      e.preventDefault()
      e.stopPropagation()
      startEdit(el)
    }, true)

    addEventListener('keydown', (e) => {
      if (editing) return
      const typing = e.target instanceof Element && e.target.matches('input, textarea, select, [contenteditable]')
      if (annotating && e.key === 'Escape') {
        parent.postMessage({ mdCanvasComment: false }, '*')
        return
      }
      if (e.key === 'a' && !e.metaKey && !e.ctrlKey && !e.altKey && !typing) {
        parent.postMessage({ mdCanvasComment: 'toggle' }, '*')
        return
      }
      if (e.key === 'Escape') {
        const up = on && selected && parentOf(selected)
        if (up) { e.preventDefault(); select(up); return }
        // Nothing selected, or at the top: the canvas lets go of the frame.
        parent.postMessage({ mdCanvasEscape: true }, '*')
      } else if (on && e.key === 'Enter' && selected) {
        const child = selected.querySelector('[data-id]')
        if (child) { e.preventDefault(); select(child) }
      } else if (e.key === 'p' && !e.metaKey && !e.ctrlKey && !e.altKey && !typing) {
        parent.postMessage({ mdCanvasInteract: true }, '*')
      } else if (e.metaKey && e.key.toLowerCase() === 'z' && !typing) {
        e.preventDefault()
        parent.postMessage({ mdCanvasHistory: { redo: e.shiftKey } }, '*')
      } else if (e.metaKey && !e.altKey && e.code === 'KeyC' && !typing
        && (e.shiftKey || (annotating && !String(getSelection() ?? '')))) {
        // ⇧⌘C, and plain ⌘C while annotating: the board copies its notes for the agent.
        e.preventDefault()
        parent.postMessage({ mdCanvasCopy: true }, '*')
      } else if (on && selected && !typing && (e.key === 'Backspace' || e.key === 'Delete')) {
        e.preventDefault()
        parent.postMessage({ mdCanvasElement: 'remove' }, '*')
      } else if (on && selected && !typing && e.metaKey && e.key.toLowerCase() === 'd') {
        e.preventDefault()
        parent.postMessage({ mdCanvasElement: 'duplicate' }, '*')
      }
    }, true)

    addEventListener('scroll', draw, true)
    addEventListener('resize', draw)

    // Pan and zoom belong to the board, as in Figma: the frame hands them up with
    // its own coordinates, so a zoom centers on the pointer. In Interact, plain
    // scrolling stays with the prototype; pinching and ⌘+wheel always zoom the board.
    const toBoard = (message) => parent.postMessage({ mdCanvasView: message }, '*')
    addEventListener('wheel', (e) => {
      const zoom = e.ctrlKey || e.metaKey
      if (!on && !annotating && !zoom) return
      e.preventDefault()
      toBoard({ wheel: { dx: e.deltaX, dy: e.deltaY, zoom, x: e.clientX, y: e.clientY } })
    }, { capture: true, passive: false })
    addEventListener('gesturestart', (e) => { e.preventDefault(); toBoard({ pinch: 'start' }) })
    addEventListener('gesturechange', (e) => {
      e.preventDefault()
      toBoard({ pinch: e.scale, x: e.clientX, y: e.clientY })
    })
    // Space-drag pans: while space is down the board covers the frame with its shield.
    addEventListener('keydown', (e) => {
      if (editing || e.repeat) return
      const typing = e.target instanceof Element && e.target.matches('input, textarea, select, [contenteditable]')
      if (e.key === ' ' && !typing) { e.preventDefault(); toBoard({ space: true }) }
      else if (e.metaKey && ['0', '=', '+', '-'].includes(e.key)) { e.preventDefault(); toBoard({ key: e.key }) }
    }, true)
    addEventListener('keyup', (e) => { if (e.key === ' ') toBoard({ space: false }) }, true)
    addEventListener('blur', () => toBoard({ space: false }))
  }

  if (theme.fragment && window.parent !== window) {
    // Measure the body, not the document: the document is never shorter than the
    // iframe itself, so it could grow but never shrink back.
    const report = () => parent.postMessage(
      { mdPreviewHeight: document.body.getBoundingClientRect().height }, '*')
    addEventListener('DOMContentLoaded', () => {
      new ResizeObserver(report).observe(document.body)
      report()
    })
    addEventListener('load', report)
  }
})()
