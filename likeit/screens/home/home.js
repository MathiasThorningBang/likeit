// Data and pieces shared by the home tab explorations. The projects are real folders
// on this Mac (personal ones only), the minimaps come from their .canvas files
// (boards.js) and the page thumbnails are renders of the real pages (thumbs/).

const ICONS = {
  home: '<path d="M4 11.5 12 5l8 6.5"/><path d="M6 10v9h12v-9"/><path d="M10 19v-5h4v5"/>',
  moon: '<path d="M20 14.5A8 8 0 1 1 9.5 4a6.5 6.5 0 0 0 10.5 10.5z"/>',
  gear: '<circle cx="12" cy="12" r="3"/><path d="M12 3v2.5M12 18.5V21M3 12h2.5M18.5 12H21M5.6 5.6l1.8 1.8M16.6 16.6l1.8 1.8M5.6 18.4l1.8-1.8M16.6 7.4l1.8-1.8"/>',
  plus: '<path d="M12 5v14M5 12h14"/>',
  search: '<circle cx="11" cy="11" r="6.5"/><path d="m16 16 4 4"/>',
  folder: '<path d="M3.5 7.5a2 2 0 0 1 2-2h4l2 2h7a2 2 0 0 1 2 2v8a2 2 0 0 1-2 2h-13a2 2 0 0 1-2-2z"/>',
  open: '<path d="M3.5 7.5a2 2 0 0 1 2-2h4l2 2h7a2 2 0 0 1 2 2v1"/><path d="M3.5 7.5v10a2 2 0 0 0 2 2h12l3-8h-14l-3 8"/>',
  next: '<circle cx="12" cy="12" r="8.5"/><path d="M9.5 15.5v-7l6 8"/><path d="M14.5 8.5v4"/>',
  note: '<path d="M7 3.5h7l4 4V20a.5.5 0 0 1-.5.5h-10.5a.5.5 0 0 1-.5-.5V4a.5.5 0 0 1 .5-.5z"/><path d="M9.5 12h5M9.5 15.5h5"/>',
  board: '<rect x="3.5" y="4.5" width="17" height="15" rx="2"/><rect x="6.5" y="7.5" width="5" height="6" rx="1"/><rect x="13.5" y="7.5" width="4" height="4" rx="1"/>',
  chevron: '<path d="m9 6 6 6-6 6"/>',
  down: '<path d="m6 9 6 6 6-6"/>',
  more: '<circle cx="6" cy="12" r="1"/><circle cx="12" cy="12" r="1"/><circle cx="18" cy="12" r="1"/>',
  clock: '<circle cx="12" cy="12" r="8.5"/><path d="M12 7.5V12l3 2"/>',
  grid: '<rect x="4" y="4" width="7" height="7" rx="1.5"/><rect x="13" y="4" width="7" height="7" rx="1.5"/><rect x="4" y="13" width="7" height="7" rx="1.5"/><rect x="13" y="13" width="7" height="7" rx="1.5"/>',
  list: '<path d="M8 6.5h12M8 12h12M8 17.5h12M4 6.5h.01M4 12h.01M4 17.5h.01"/>',
  finder: '<rect x="3.5" y="4.5" width="17" height="15" rx="2.5"/><path d="M12 4.5c-1.5 3-1.5 6 0 9.5M8.5 9v1.5M15.5 9v1.5M8 15.5c2.5 1.5 5.5 1.5 8 0"/>',
  live: '<circle cx="12" cy="12" r="3"/><path d="M6.3 6.3a8 8 0 0 0 0 11.4M17.7 6.3a8 8 0 0 1 0 11.4"/>',
}
const icon = (name, extra = '') => `<svg class="i" viewBox="0 0 24 24"${extra}>${ICONS[name]}</svg>`

// Kind of a file, from its extension, in the boards' words (FileKind in FileSidebar.swift)
const KIND = { canvas: 'canvas', html: 'page', md: 'note' }
const kindOf = (file) => KIND[file.split('.').pop()] || 'code'
const label = (file) => { const ext = file.split('.').pop(); return kindOf(file) === 'code' ? ext.toUpperCase() : kindOf(file) === 'note' ? 'MD' : kindOf(file).toUpperCase() }
const tag = (file) => `<span class="tag t-${kindOf(file)}">${label(file)}</span>`
const base = (file) => file.split('/').pop().replace(/\.[^.]+$/, '')

// Projects: a folder with one or more boards. A board lists what's on it; `loose`
// is what lies in the folder without being on a board. `nested` points to a
// project inside this one's folder.
const PROJECTS = [
  {
    id: 'landing', name: 'landing', path: '~/Projects/likeit/design/landing', when: '12 min ago', open: true,
    boards: [{
      file: 'landing.canvas', map: 'landing',
      groups: [
        { name: 'Landing pages', pages: ['landing', 'download', 'changelog', 'next-live', 'next-comments'] },
        { name: 'Like it', pages: ['name-likeit', 'likeit-type', 'likeit-color', 'likeit-shortlist'] },
      ],
      notes: ['HANDOFF.md'],
    }],
    loose: ['tokens.css', 'motion.js'],
    folders: [{ name: 'assets', count: 23 }],
    nested: ['tidsrum'],
  },
  {
    id: 'tidsrum', name: 'tidsrum', path: '~/Projects/likeit/design/landing/mockup/tidsrum', when: '2 h ago', parent: 'landing',
    boards: [{ file: 'tidsrum.canvas', map: 'tidsrum', groups: [{ pages: ['tidsrum-landing', 'tidsrum-dashboard'], names: ['landing', 'dashboard'] }] }],
    loose: ['tokens.css'],
  },
  {
    id: 'next-demo', name: 'next-demo', path: '~/Projects/likeit/examples/next-demo', when: 'Yesterday', next: true, running: true,
    boards: [{ file: 'next-demo.canvas', map: 'next-demo', routes: ['/', '/pricing', '/login', '/dashboard', '/settings'] }],
    loose: ['README.md', 'AGENTS.md', 'globals.css'],
    folders: [{ name: 'app', count: 7 }, { name: 'components', count: 13 }],
  },
  {
    id: 'design-test', name: 'design-test', path: '~/Projects/likeit/examples/design-test', when: 'Oct 9',
    boards: [
      { file: 'design-test.canvas', map: 'design-test', groups: [{ pages: ['test-landing', 'test-dashboard'], names: ['landing', 'dashboard'] }] },
      { file: 'Test board/board.canvas', empty: true },
      { file: 'Nyt board/Nyt board.canvas', empty: true },
    ],
    loose: ['tokens.css'],
  },
  {
    id: 'skuffen', name: 'skuffen', path: '~/Projects/skuffen', when: 'Oct 6', next: true, running: false,
    boards: [{ file: 'skuffen.canvas', map: 'skuffen', routes: ['/'] }],
    loose: ['README.md', 'CLAUDE.md', 'AGENTS.md'],
    folders: [{ name: 'src', count: 5 }],
  },
]
const project = (id) => PROJECTS.find((p) => p.id === id)

// Files opened lately, across projects (SessionModel.recents)
const RECENT = [
  { file: 'landing.canvas', project: 'landing', when: '12 min ago', open: true, map: 'landing' },
  { file: 'HANDOFF.md', project: 'landing', when: '14 min ago', open: true },
  { file: 'screens/landing.html', project: 'landing', when: '20 min ago', open: true, thumb: 'landing' },
  { file: 'tokens.css', project: 'landing', when: '21 min ago', open: true },
  { file: 'screens/dashboard.html', project: 'tidsrum', when: '2 h ago', thumb: 'tidsrum-dashboard' },
  { file: 'next-demo.canvas', project: 'next-demo', when: 'Yesterday', map: 'next-demo' },
  { file: 'screens/changelog.html', project: 'landing', when: 'Yesterday', thumb: 'changelog' },
  { file: 'README.md', project: 'skuffen', when: 'Oct 6' },
]

// Counts per kind, for a project's summary line
function counts(p) {
  const c = { canvas: 0, page: 0, note: 0, code: 0 }
  for (const b of p.boards) {
    c.canvas++
    for (const g of b.groups || []) c.page += g.pages.length
    for (const n of b.notes || []) c[kindOf(n)]++
  }
  for (const f of p.loose || []) c[kindOf(f)]++
  return c
}
const countTags = (p) => Object.entries(counts(p)).filter(([, n]) => n)
  .map(([k, n]) => `<span class="tag t-${k}">${n} ${k.toUpperCase()}</span>`).join('')

// Minimap of a real board, fitted to its box and centered (fitMaps, after layout)
function minimap(key, cls = '', style = '') {
  const b = BOARDS[key]
  const rects = b ? b.rects.map(([k, x, y, w, h, t]) => `<i class="n-${k}" style="left:${x}%;top:${y}%;width:${w}%;height:${h}%${t && THUMBS.includes(t) ? `;background-image:url(../../assets/thumbs/${t}.jpg)` : ''}"></i>`).join('') : ''
  return `<div class="minimap ${cls}" data-map="${key}" style="${style}"><div class="plane">${rects}</div></div>`
}
function fitMaps() {
  for (const el of document.querySelectorAll('.minimap[data-map]')) {
    const b = BOARDS[el.dataset.map]
    if (!b) continue
    const w = el.clientWidth, h = el.clientHeight, pad = 0.12
    let pw = w * (1 - pad * 2), ph = pw / b.ratio
    if (ph > h * (1 - pad * 2)) { ph = h * (1 - pad * 2); pw = ph * b.ratio }
    Object.assign(el.querySelector('.plane').style, { width: pw + 'px', height: ph + 'px', left: (w - pw) / 2 + 'px', top: (h - ph) / 2 + 'px' })
  }
}
addEventListener('resize', fitMaps)
addEventListener('load', fitMaps)

// Pages with a render in thumbs/
const THUMBS = ['landing', 'download', 'changelog', 'next-live', 'next-comments', 'likeit-shortlist', 'likeit-color', 'likeit-type', 'name-likeit', 'tidsrum-landing', 'tidsrum-dashboard', 'test-landing', 'test-dashboard']

const thumb = (name, style = '') => name
  ? `<span class="thumb" style="${style}"><img src="../../assets/thumbs/${name}.jpg" alt=""></span>`
  : `<span class="thumb ph" style="${style}"><b></b><b></b><b style="width:80%"></b><b style="width:70%"></b></span>`

// Today's tab bar with the home tab active and the user's four tabs
function tabbar() {
  const tabs = window.TABS || ['HANDOFF.md', 'landing.html', 'tokens.css', 'landing.canvas']
  return `<div class="tabbar">
    <div class="traffic"><span></span><span></span><span></span></div>
    <div class="tab home active">${icon('home')}</div>
    ${tabs.map((t) => `<div class="tab doc">${tag(t)}<span>${base(t)}</span></div>`).join('')}
    <div class="tab" style="border:0">${icon('plus')}</div>
    <div class="grow"></div>
    <div class="tools"><span>${icon('moon')}</span><span>${icon('gear')}</span></div>
  </div>`
}

// Wraps the page's own markup (#home) in the window
document.addEventListener('DOMContentLoaded', () => {
  const home = document.getElementById('home')
  if (!home) return
  const win = document.createElement('div')
  win.className = 'window'
  win.innerHTML = tabbar() + '<div class="content"></div>'
  home.replaceWith(win)
  win.querySelector('.content').append(home)
  requestAnimationFrame(fitMaps)
})
