// Draws the window chrome shared by every screen: sidebar and toolbar.
// A screen describes its state on <body>:
//   data-active    file shown in the detail column ("" = none)
//   data-open      comma-separated open files (gray dot), data-dirty (accent dot)
//   data-subtitle  word/token count (markdown files only)
//   data-settings  settings page is showing
// and puts its own view in <div class="content">.
// Sidebar rows link to the screen that shows that file, so the canvas frames click through.

// Projects and files as in the real sidebar (real folders). Rows link to the screen for their file type.
const PROJECTS = [
  { path: '~/Projects/likeit/design', files: ['app.canvas'] },
  { path: '~/Projects/mcp-server', files: ['CLAUDE.md', 'handoff.md'] },
  { path: '~/Projects/likeit/examples/canvas', files: ['demo.canvas', 'noter.md'] },
  { path: '~/Projects/likeit/examples/canvas/screens', files: ['checkout-1-cart.html', 'login-a.html', 'login-b.html'] },
  { path: '~/Projects/likeit/examples', files: ['markdown-in-numbers.html', 'why-markdown.md'] },
  { path: '~/Projects/mcp-server/best-practices', files: ['README.md', 'status.md'] },
  { path: '~/Projects/order-agent/docs', files: ['ai-pipeline.md', 'architecture.md'] },
  { path: '~/Projects/checklist/docs', files: ['sso-setup.md'] },
  { path: '~/Projects/pet-shop', files: ['AGENTS.md', 'DESIGN.md'] },
  { path: '~/Downloads', files: ['test-batch-1.md', 'workshop-notes.md'] },
].map((p) => ({ ...p, name: p.path.split('/').pop() }))

// Project headers, under design (data-header on <body>):
//   name    today: folder name only
//   tail    the last three folders inline: …/Intern/Prod/MCP
//   twoline folder name, the two nearest parent folders below in gray (…/Intern/Prod); chosen, the default
//   smart   folder name, plus as many parent folders as it takes to tell two projects apart
function header(p) {
  const headerMode = state.header || 'twoline'
  const parts = p.path.split('/')
  // Parent folder path, cut at whole folders: the two nearest, or all of it when short
  const up = parts.slice(0, -1)
  const parent = up.length > 3 ? '…/' + up.slice(-2).join('/') : up.join('/')
  const count = `<span class="count">${p.files.length}</span>`
  // Head truncation: rtl box, with &lrm; so the leading ~ or … stays in place
  const cut = (text) => `<span class="cut">&lrm;${text}</span>`
  if (headerMode === 'tail') {
    const tail = parts.length > 4 ? '…/' + parts.slice(-3).join('/') : p.path
    return `<div class="section-header" title="${p.path}"><span class="title-path">${tail}</span>${count}</div>`
  }
  if (headerMode === 'twoline') {
    return `<div class="section-header two" title="${p.path}"><span><span>${p.name}</span>${cut(parent)}</span>${count}</div>`
  }
  if (headerMode === 'smart') {
    let depth = 1
    const label = (q, d) => q.path.split('/').slice(-d - 1, -1).reverse().join(' › ')
    while (PROJECTS.some((q) => q !== p && q.name === p.name && label(q, depth) === label(p, depth))) depth++
    const twin = PROJECTS.some((q) => q !== p && q.name === p.name)
    return `<div class="section-header" title="${p.path}"><span>${p.name}${twin ? ` <span class="hint">${label(p, depth)}</span>` : ''}</span>${count}</div>`
  }
  return `<div class="section-header" title="${p.path}"><span>${p.name}</span>${count}</div>`
}
const SCREENS = { md: 'doc-md.html', html: 'doc-html.html', canvas: 'doc-canvas.html' }

// Stand-ins for the SF Symbols in MainWindowView: moon/sun.max, gearshape, doc.on.clipboard
const ICONS = {
  moon: '<path d="M20 14.5A8 8 0 1 1 9.5 4a6.5 6.5 0 0 0 10.5 10.5z"/>',
  sun: '<circle cx="12" cy="12" r="4"/><path d="M12 2v2M12 20v2M4.9 4.9l1.4 1.4M17.7 17.7l1.4 1.4M2 12h2M20 12h2M4.9 19.1l1.4-1.4M17.7 6.3l1.4-1.4"/>',
  gear: '<circle cx="12" cy="12" r="3"/><path d="M19.4 15a1.7 1.7 0 0 0 .3 1.8l.1.1a2 2 0 1 1-2.8 2.8l-.1-.1a1.7 1.7 0 0 0-1.8-.3 1.7 1.7 0 0 0-1 1.5V21a2 2 0 1 1-4 0v-.1a1.7 1.7 0 0 0-1.1-1.5 1.7 1.7 0 0 0-1.8.3l-.1.1a2 2 0 1 1-2.8-2.8l.1-.1a1.7 1.7 0 0 0 .3-1.8 1.7 1.7 0 0 0-1.5-1H3a2 2 0 1 1 0-4h.1a1.7 1.7 0 0 0 1.5-1.1 1.7 1.7 0 0 0-.3-1.8l-.1-.1a2 2 0 1 1 2.8-2.8l.1.1a1.7 1.7 0 0 0 1.8.3H9a1.7 1.7 0 0 0 1-1.5V3a2 2 0 1 1 4 0v.1a1.7 1.7 0 0 0 1 1.5 1.7 1.7 0 0 0 1.8-.3l.1-.1a2 2 0 1 1 2.8 2.8l-.1.1a1.7 1.7 0 0 0-.3 1.8V9a1.7 1.7 0 0 0 1.5 1H21a2 2 0 1 1 0 4h-.1a1.7 1.7 0 0 0-1.5 1z"/>',
  sidebar: '<rect x="3" y="4" width="18" height="16" rx="3"/><path d="M9 4v16M5.5 8h1.5M5.5 11h1.5"/>',
  clipboard: '<rect x="8" y="3" width="8" height="4" rx="1"/><path d="M16 5h2a2 2 0 0 1 2 2v13a2 2 0 0 1-2 2H6a2 2 0 0 1-2-2V7a2 2 0 0 1 2-2h2"/>',
}
const icon = (name) => `<svg viewBox="0 0 24 24">${ICONS[name]}</svg>`

const state = document.body.dataset
const list = (value) => (value || '').split(',').filter(Boolean)
const open = list(state.open)
const dirty = list(state.dirty)
const settings = 'settings' in state
const active = settings ? '' : state.active || ''
const dark = matchMedia('(prefers-color-scheme: dark)').matches

// File-type tags in the sidebar, under design (data-sidebar on <body>):
//   left  name without extension, fixed-width tag before it (chosen, the default)
//   none  before: full file name
//   pill  name without extension, tinted tag on the right
//   quiet like pill, but .md (most files) gets no tag
const variant = state.sidebar === 'none' ? '' : state.sidebar || 'left'
function row(name) {
  const ext = name.split('.').pop().toLowerCase()
  const base = name.slice(0, -(ext.length + 1))
  const tag = `<span class="tag tag-${ext}">${ext}</span>`
  // Open: with tags the dot takes the file type's color (unsaved only lasts until autosave)
  const dot = dirty.includes(name) ? `<span class="dot dirty${variant ? ` dot-${ext}` : ''}" title="Unsaved"></span>`
    : open.includes(name) ? `<span class="dot${variant ? ` dot-${ext}` : ''}" title="Open"></span>`
    // Variants keep the dot's slot, so the tags line up
    : variant ? '<span class="dot" style="visibility:hidden"></span>' : ''
  const label = variant ? base : name
  const parts = {
    '': `<span class="name">${label}</span>${dot}`,
    pill: `<span class="name">${label}</span>${tag}${dot}`,
    left: `${tag}<span class="name">${label}</span>${dot}`,
    quiet: `<span class="name">${label}</span>${ext === 'md' ? '' : tag}${dot}`,
  }[variant]
  return `<a class="row${variant ? ` v-${variant}` : ''}${name === active ? ' active' : ''}" href="${SCREENS[ext]}" title="${name}">${parts}</a>`
}

const sidebar = `
  <nav class="sidebar">
    <div class="traffic"><span></span><span></span><span></span><span class="toggle" title="Hide sidebar">${icon('sidebar')}</span></div>
    ${PROJECTS.map((p) => `
      <div class="section">
        ${header(p)}
        ${p.files.map((name) => row(name)).join('')}
      </div>`).join('')}
  </nav>`

const toolbar = `
  <header class="toolbar">
    <div class="title">
      <strong>Markdown Editor</strong>
      ${state.subtitle && !settings ? `<small>${state.subtitle}</small>` : ''}
    </div>
    <div class="tools">
      <a title="${dark ? 'Switch to light mode' : 'Switch to dark mode'}">${icon(dark ? 'sun' : 'moon')}</a>
      <a class="${settings ? 'on' : ''}" href="${settings ? 'doc-md.html' : 'settings.html'}" title="Settings (⌘,)">${icon('gear')}</a>
      ${active ? `<a title="Copy the file's path to the clipboard">${icon('clipboard')}</a>` : ''}
    </div>
  </header>`

// Tab chrome (data-chrome="tabs", design in progress): like Figma, a home tab plus one
// tab per open file in the title bar, no sidebar and no toolbar.
//   data-tabs    comma-separated open files, in tab order
//   data-active  the file showing, or "" for the home tab
// Tabs link to the screen given in TAB_SCREENS, so the frames click through.
const TAB_SCREENS = { '': 'tabs-home.html', 'design-test.canvas': 'tabs-canvas.html' }
ICONS.home = '<path d="M4 11.5 12 5l8 6.5V20a1 1 0 0 1-1 1h-4.5v-6h-5v6H5a1 1 0 0 1-1-1z"/>'
ICONS.plus = '<path d="M12 5v14M5 12h14"/>'
ICONS.close = '<path d="M7 7l10 10M17 7 7 17"/>'
ICONS.panel = '<rect x="3" y="4" width="18" height="16" rx="3"/><path d="M15 4v16"/>'
// A document tab as in TabBarView's DocumentTab: the type's tag (FileTypeTag), the file's
// pretty name (URL.prettyName: dashes to spaces, first letter up), and a close button
// on a muted square on the active tab.
const prettyName = (base) => { const n = base.replace(/-/g, ' '); return n.charAt(0).toUpperCase() + n.slice(1) }
// File names, under design (data-names on <body>): unset, the type's tag and then the name
// (as built); "label", the name itself in the type's colored label, no separate tag.
const fileLabel = (name, extra = '') => {
  const ext = name.split('.').pop().toLowerCase()
  const base = prettyName(name.slice(0, -(ext.length + 1)))
  return state.names === 'label'
    ? `<span class="tag tag-${ext} name-tag" title="${ext.toUpperCase()}"><span class="name-text">${base}</span>${extra}</span>`
    : `<span class="tag tag-${ext} tab-tag">${ext.toUpperCase()}</span><span class="name">${base}</span>`
}
// data-tabgroups="tint": the group owns the color, so a tab is neutral and shows its
// type by a one-color icon instead of the type's colored tag (the sidebar keeps the tags).
ICONS.typeMd = '<path d="M6 3h8l4 4v14H6z"/><path d="M14 3v4h4M9 12h6M9 16h6"/>'
ICONS.typeHtml = '<path d="M8 8l-4 4 4 4M16 8l4 4-4 4M13.5 6l-3 12"/>'
ICONS.typeCanvas = '<rect x="3" y="4" width="8" height="7" rx="1.5"/><rect x="13" y="13" width="8" height="7" rx="1.5"/><path d="M11 7.5h3.5a2 2 0 0 1 2 2V13"/>'
ICONS.typeCode = '<path d="M9 5c-2 0-2 1.5-2 3.5S5 12 5 12s2 0 2 3.5S7 19 9 19M15 5c2 0 2 1.5 2 3.5S19 12 19 12s-2 0-2 3.5S17 19 15 19"/>'
const TYPE_ICONS = { md: 'typeMd', html: 'typeHtml', canvas: 'typeCanvas', js: 'typeCode', css: 'typeCode' }
function tintTab(name, title) {
  const on = name === active
  const ext = name.split('.').pop().toLowerCase()
  return `<a class="tab${on ? ' on' : ''}" href="${TAB_SCREENS[name] || '#'}" title="${title}">
      <span class="tab-icon">${icon(TYPE_ICONS[ext] || 'typeMd')}</span><span class="name">${prettyName(name.slice(0, -(ext.length + 1)))}</span>
      ${on ? `<span class="tab-close" title="Close tab (⌘W)">${icon('close')}</span>` : ''}</a>`
}
function docTab(name, title) {
  if (state.tabgroups === 'tint') return tintTab(name, title)
  const on = name === active
  const close = on ? `<span class="tab-close" title="Close tab (⌘W)">${icon('close')}</span>` : ''
  const label = state.names === 'label'
  return `<a class="tab${on ? ' on' : ''}" href="${TAB_SCREENS[name] || '#'}" title="${title}">
      ${fileLabel(name, label ? close : '')}<span class="tab-fill"></span>
      ${label ? '' : close}</a>`
}

// Tab groups by project (#16, design in progress), data-tabgroups="chip" on <body>: each
// project's tabs in a tray tinted with its color, after a colored label; a click on the
// label folds the group. Tabs are given as "project/file", in the order they were opened;
// groups take the place of their first tab. data-collapsed lists folded projects.
const GROUP_COLORS = ['teal', 'rose', 'amber', 'slate']
function tabGroups() {
  const groups = []
  for (const entry of list(state.tabs)) {
    const [project, name] = entry.split('/')
    let g = groups.find((x) => x.project === project)
    if (!g) groups.push(g = { project, files: [], color: GROUP_COLORS[groups.length % GROUP_COLORS.length] })
    g.files.push(name)
  }
  const collapsed = list(state.collapsed)
  groups.forEach((g) => { g.folded = collapsed.includes(g.project) })
  return groups
}
function groupedTabBar() {
  return tabGroups().map((g) => {
    const chip = `<span class="group-chip" title="${g.folded ? 'Show' : 'Hide'} ${g.project}'s tabs">${state.tabgroups === 'tint' ? prettyName(g.project) : g.project}${g.folded ? `<span class="group-count">${g.files.length}</span>` : ''}</span>`
    return `<div class="tab-group c-${g.color}${g.folded ? ' folded' : ''}">${chip}${g.folded ? '' : g.files.map((n) => docTab(n, `${g.project}/${n}`)).join('')}</div>`
  }).join('')
}

// The file sidebar (FileSidebar.swift): the active tab's project folder, folders first,
// then files by kind with the type's tag (FileKind.label: Code files show their extension).
const FOLDERS = {
  'likeit': ['assets/', 'docs/', 'screens/', 'likeit.canvas', 'AGENTS.md', 'DESIGN.md', 'HANDOFF.md', 'MOTION.md', 'ROADMAP.md', 'motion.js', 'tokens.css'],
  'design-test': ['assets/', 'screens/', 'design-test.canvas', 'dashboard.html', 'landing.html', 'AGENTS.md', 'DESIGN.md', 'tokens.css'],
  'mcp-server': ['src/', 'CLAUDE.md', 'handoff.md', 'README.md'],
}
const PATHS = { 'likeit': '~/Desktop/personal/likeit/app', 'design-test': '~/Projects/likeit/examples', 'mcp-server': '~/Projects' }
ICONS.chevron = '<path d="M9 6l6 6-6 6"/>'
ICONS.back = '<path d="M15 6l-6 6 6 6"/>'
ICONS.folder = '<path d="M3 7a2 2 0 0 1 2-2h4l2 2h8a2 2 0 0 1 2 2v8a2 2 0 0 1-2 2H5a2 2 0 0 1-2-2z"/>'
const activeProject = () => (list(state.tabs).find((t) => t.endsWith('/' + active)) || '').split('/')[0]

// Two levels in the left column (data-level="projects" or "folder"): the projects that
// have open tabs, one row each (folder in the group's color, path, open-tab count), or one
// project's folder with a back arrow before its name. Never both at once.
// data-up / data-in name the other level's screen.
function treeRows(project) {
  const open = tabGroups().find((g) => g.project === project)?.files || []
  return (FOLDERS[project] || []).map((entry) => {
    if (entry.endsWith('/')) return `<div class="frow"><span class="fchev">${icon('chevron')}</span><span class="name">${entry.slice(0, -1)}</span></div>`
    const dot = open.includes(entry) && entry !== active ? '<span class="dot" title="Open in a tab"></span>' : ''
    return `<div class="frow${entry === active ? ' on' : ''}"><span class="fchev"></span>${fileLabel(entry)}${dot}</div>`
  }).join('')
}
const hideTool = `<span class="files-toggle" title="Hide files">${icon('sidebar')}</span>`
const sortTools = `<span class="files-sort" title="Sorted by kind. Click to sort by name">Kind</span><span class="files-toggle" title="Hide files">${icon('sidebar')}</span>`
function fileSidebar() {
  const project = activeProject()
  if (state.level === 'projects') return `
    <div class="files-head"><strong>Projects</strong>${hideTool}</div>
    <div class="files-rows">${tabGroups().map((g) => `
      <a class="prow c-${g.color}${g.project === project ? ' on' : ''}" href="${g.project === project ? state.in : '#'}" title="${PATHS[g.project]}/${g.project}">
        <span class="prow-folder">${icon('folder')}</span>
        <span class="prow-text"><span class="name">${g.project}</span><small>${PATHS[g.project]}</small></span>
        <span class="prow-count">${g.files.length} open</span>
        <span class="fchev">${icon('chevron')}</span>
      </a>`).join('')}</div>`
  return `
    <div class="files-head">${state.up ? `<a class="files-up" href="${state.up}" title="All projects">${icon('back')}</a>` : ''}<strong>${project}</strong>${sortTools}</div>
    <div class="files-rows">${treeRows(project)}</div>`
}

// A group's popovers, under its name (design in progress, set on <body>):
//   data-groupmenu   right-click on a group's name: rename it and pick its color
//   data-grouphover  hover on a folded group's name: its hidden tabs, a click opens one
// A click on the name folds or unfolds the group.
function groupPopover() {
  const project = state.groupmenu || state.grouphover
  const g = project && tabGroups().find((x) => x.project === project)
  if (!g) return
  const el = [...document.querySelectorAll('.tab-group')].find((x) => x.querySelector('.group-chip').textContent.startsWith(state.tabgroups === 'tint' ? prettyName(project) : project))
  const chip = el.querySelector('.group-chip')
  chip.classList.add(state.groupmenu ? 'pressed' : 'hover')
  const pop = document.createElement('div')
  pop.className = `picker group-pop c-${g.color}`
  if (state.groupmenu) pop.innerHTML = `
    <input class="group-name" value="${prettyName(g.project)}" aria-label="Group name">
    <small class="group-hint">Named after its folder</small>
    <div class="group-colors">${GROUP_COLORS.map((c) => `<span class="c-${c}${c === g.color ? ' on' : ''}" title="${c[0].toUpperCase() + c.slice(1)}"></span>`).join('')}</div>
    <hr>
    <div class="opt">${g.folded ? 'Show tabs' : 'Hide tabs'}</div>
    <div class="opt">Close ${g.files.length} tabs</div>`
  else pop.innerHTML = `
    ${g.files.map((n) => `<div class="opt">${icon(TYPE_ICONS[n.split('.').pop()] || 'typeMd')}<span>${prettyName(n.replace(/\.[^.]+$/, ''))}</span></div>`).join('')}
    <hr>
    <small class="group-hint">Click the name to show its tabs</small>`
  const r = chip.getBoundingClientRect()
  pop.style.left = `${r.left}px`
  pop.style.top = `${r.bottom + 8}px`
  document.body.append(pop)
}

function tabBar() {
  const tabs = state.tabgroups ? groupedTabBar() : list(state.tabs).map((name) => docTab(name, name)).join('')
  return `
  <header class="tabbar">
    <div class="traffic"><span></span><span></span><span></span></div>
    <a class="tab home${active ? '' : ' on'}" href="${TAB_SCREENS['']}" title="Home (⌘⇧H)">${icon('home')}</a>
    ${tabs}
    <a class="tab-new" title="New board (⇧⌘N)">${icon('plus')}</a>
    <div class="tabbar-tools">
      <a title="${dark ? 'Switch to light mode' : 'Switch to dark mode'}">${icon(dark ? 'sun' : 'moon')}</a>
      <a class="${settings ? 'on' : ''}" href="settings.html" title="Settings (⌘,)">${icon('gear')}</a>
      ${'panel' in state ? `<a class="on" title="Hide properties (⌥⌘0)">${icon('panel')}</a>` : ''}
    </div>
  </header>`
}

const content = document.querySelector('.content')
if (state.chrome === 'tabs') {
  const win = document.createElement('div')
  win.className = 'window tabbed'
  win.innerHTML = tabBar()
  if (state.tabgroups) {
    const row = document.createElement('div')
    row.className = 'below-tabs'
    row.innerHTML = `<nav class="files">${fileSidebar()}</nav>`
    row.append(content)
    win.append(row)
  } else win.append(content)
  document.body.prepend(win)
  groupPopover()
} else {
  const detail = document.createElement('main')
  detail.className = 'detail'
  detail.innerHTML = toolbar
  detail.append(content)
  const win = document.createElement('div')
  win.className = 'window'
  win.innerHTML = sidebar
  win.append(detail)
  document.body.prepend(win)
  if ('sidebarOnly' in state) document.body.classList.add('sidebar-only')
}

// Board stand-in for the tab screens: <div class="board" data-zoom data-ox data-oy> places each
// .node from its canvas coordinates (data-x/-y/-w/-h, as in a .canvas file), and an
// <iframe data-src> inside a node shows that real frame at the board's zoom.
document.querySelectorAll('.board[data-zoom]').forEach((board) => {
  const z = +board.dataset.zoom
  const ox = +(board.dataset.ox || 0)
  const oy = +(board.dataset.oy || 0)
  board.querySelectorAll('.node[data-x]').forEach((node) => {
    const d = node.dataset
    Object.assign(node.style, {
      left: `${ox + d.x * z}px`, top: `${oy + d.y * z}px`,
      width: `${d.w * z}px`, height: `${d.h * z}px`,
    })
    const frame = node.querySelector('iframe[data-src]')
    if (frame) {
      Object.assign(frame.style, { width: `${d.w}px`, height: `${d.h}px`, transform: `scale(${z})` })
      frame.src = frame.dataset.src
    }
  })
  // Selections are given in the frame's own pixels (data-rect="x,y,w,h" on .sel, inside the node)
  board.querySelectorAll('.sel[data-rect]').forEach((sel) => {
    const [x, y, w, h] = sel.dataset.rect.split(',').map(Number)
    Object.assign(sel.style, { left: `${x * z}px`, top: `${y * z}px`, width: `${w * z}px`, height: `${h * z}px` })
  })
})
