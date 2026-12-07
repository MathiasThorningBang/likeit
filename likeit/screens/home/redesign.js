// Home, redesigned: three directions for a calmer Home. One renderer; the frame picks
// its direction on <html>: data-variant="a" (boards and folders), "b" (one list),
// "c" (two columns). The data is its own: more folders than cards.js has, some with a
// board and some with only notes, some inside each other, as on a Mac in real use.

const variant = document.documentElement.dataset.variant || 'a'
const sm = (name) => icon(name, ' style="width:14px;height:14px"')
window.TABS = ['HANDOFF.md', 'landing.canvas']

// A folder with a board
const BOARDS_ = [
  { id: 'landing', name: 'landing', root: '~/Projects/likeit', has: '9 pages · 1 note', when: '12 min ago', open: true },
  { id: 'tidsrum', name: 'tidsrum', root: '~/Projects/likeit', inside: 'landing', has: '2 pages', when: '2 h ago' },
  { id: 'next-demo', name: 'next-demo', root: '~/Projects/likeit', has: '5 routes', when: 'Yesterday', running: true },
  { id: 'design-test', name: 'design-test', root: '~/Projects/likeit', has: '2 pages · 3 boards', when: '9 Oct' },
  { id: 'skuffen', name: 'skuffen', root: '~/Projects', has: '1 route', when: '6 Oct', running: false },
]
// A folder without one: notes and code only
const FOLDERS = [
  { id: 'app', name: 'app', root: '~/Projects/likeit', has: '14 notes · 55 code files', when: 'Just now', open: true },
  { id: 'research', name: 'research', root: '~/Documents', has: '12 notes', when: '28 min ago' },
  { id: 'interviews', name: 'interviews', root: '~/Documents', inside: 'research', has: '4 notes', when: '51 min ago' },
  { id: 'notes', name: 'notes', root: '~/Documents', has: '31 notes', when: '20 Nov' },
]
const FILES = [
  { file: 'HANDOFF.md', project: 'app', when: 'Just now', open: true },
  { file: 'Outline.md', project: 'interviews', when: '28 min ago' },
  { file: 'Questions.md', project: 'interviews', when: '51 min ago' },
  { file: 'landing.canvas', project: 'landing', when: '27 Nov' },
  { file: 'tidsrum.canvas', project: 'tidsrum', when: '27 Nov' },
  { file: 'landing.html', project: 'landing', when: '27 Nov' },
  { file: 'next-demo.canvas', project: 'next-demo', when: '26 Nov' },
  { file: 'README.md', project: 'skuffen', when: '6 Oct' },
]

const dot = (on) => on ? '<span class="opendot" title="Open in a tab"></span>' : ''
const live = (p) => p.running === undefined ? '' : `<span class="run${p.running ? ' on' : ''}"><i></i>${p.running ? 'Running' : 'Not running'}</span>`

// One menu for everything that makes or opens something
const topbar = () => `
  <div class="top" data-id="top">
    <div class="search" data-id="search">${icon('search')}<span class="ph">Search files and projects</span><kbd>⌘K</kbd></div>
    <div class="grow"></div>
    <span class="btn ghost" data-id="open">${icon('open')}Open…</span>
    <span class="btn primary accent" data-id="new">${icon('plus')}New ${sm('down')}</span>
  </div>`

const head = (id, title, hint = '', right = '') => `
  <div class="sec" data-id="${id}"><span class="h2">${title}</span>${hint ? `<span class="hint">${hint}</span>` : ''}<span class="grow"></span>${right}</div>`

const fileRow = (r) => `
  <div class="f" data-id="recent-${base(r.file).toLowerCase()}">
    ${tag(r.file)}<span class="n">${base(r.file)}</span>${dot(r.open)}
    <span class="meta">${r.project} · ${r.when}</span>
  </div>`

// What a board shows on its card. Today: a minimap. data-cover="page": one of its pages
// (the one set as cover, else its first) as a sheet on a gray ground, from the picture the
// app already makes for the board. A page of one viewport lies whole in the middle; a
// longer one starts near the top and runs off the bottom. A board of localhost frames has
// no pictures and keeps the minimap.
const COVERS = { landing: ['landing', true], tidsrum: ['tidsrum-dashboard', false], 'design-test': ['test-landing', true] }
function cover(p) {
  if (document.documentElement.dataset.cover !== 'page') return minimap(p.id)
  const [pic, long] = COVERS[p.id] || []
  return pic
    ? `<div class="ground"><div class="sheet${long ? ' long' : ''}"><img src="../../assets/thumbs/${pic}.jpg" alt=""></div></div>`
    : minimap(p.id)
}

const boardCard = (p) => `
  <div class="bc" data-id="board-${p.id}">
    <div class="cover">${cover(p)}</div>
    <div class="body">
      <div class="line"><span class="name">${p.name}</span>${dot(p.open)}<span class="grow"></span><span class="when">${p.when}</span></div>
      <div class="line sub"><span>${p.has}${p.inside ? ` · in ${p.inside}` : ''}</span><span class="grow"></span>${live(p)}</div>
    </div>
  </div>`

const folderRow = (p) => `
  <div class="fr" data-id="folder-${p.id}">
    <span class="ico">${icon('folder')}</span>
    <span class="name">${p.name}</span>${dot(p.open)}
    <span class="path">${p.root}${p.inside ? '/' + p.inside : ''}</span>
    <span class="grow"></span>
    <span class="has">${p.has}</span>
    <span class="when">${p.when}</span>
  </div>`

// A: boards are cards, folders without a board are a quiet list under them
// data-recent="none" leaves Recent out: boards and folders are sorted by last opened anyway.
const recent = () => document.documentElement.dataset.recent === 'none' ? '' : `
  ${head('recent-head', 'Recent', '', '<span class="chip">Show all <small>24</small></span>')}
  <div class="files strip" data-id="recent">${FILES.slice(0, 4).map(fileRow).join('')}</div>`
const a = () => `${recent()}
  ${head('boards-head', 'Boards', '', `<span class="chip">Last opened ${sm('down')}</span>`)}
  <div class="grid g4" data-id="boards">${BOARDS_.map(boardCard).join('')}</div>
  ${head('folders-head', 'Folders')}
  <div class="rows two" data-id="folders">${FOLDERS.map(folderRow).join('')}</div>`

// B: one list. A folder inside another sits under it; the folders that only hold
// other projects are headings, not projects.
const ROOTS = ['~/Projects/likeit', '~/Projects', '~/Documents']
const listRow = (p, board) => `
  <div class="lr${p.inside ? ' in' : ''}" data-id="row-${p.id}">
    ${board ? minimap(p.id, 'mini') : `<span class="ico">${icon('folder')}</span>`}
    <span class="name">${p.name}</span>${dot(p.open)}
    <span class="has">${p.has}</span>
    <span class="grow"></span>
    ${live(p)}
    <span class="when">${p.when}</span>
  </div>`
const ordered = (root) => {
  const all = [...BOARDS_.map((p) => [p, true]), ...FOLDERS.map((p) => [p, false])].filter(([p]) => p.root === root)
  const tops = all.filter(([p]) => !p.inside)
  return tops.flatMap((t) => [t, ...all.filter(([p]) => p.inside === t[0].name)])
}
const b = () => `
  ${head('recent-head', 'Recent', '', '<span class="chip">Show all <small>24</small></span>')}
  <div class="files strip" data-id="recent">${FILES.slice(0, 4).map(fileRow).join('')}</div>
  ${head('projects-head', 'Projects', '', `<div class="chips"><span class="chip on">All <small>9</small></span><span class="chip">Boards <small>5</small></span><span class="chip">Folders <small>4</small></span></div>`)}
  <div class="list" data-id="projects">${ROOTS.map((root) => `
    <div class="root" data-id="root-${root.split('/').pop().toLowerCase()}">${root}</div>
    ${ordered(root).map(([p, board]) => listRow(p, board)).join('')}`).join('')}
  </div>`

// C: files on the left, places on the right, each with half of Home
const c = () => `
  <div class="cols">
    <div class="col left" data-id="recent-col">
      ${head('recent-head', 'Recent', '', '<span class="chip">Show all <small>24</small></span>')}
      <div class="files stack" data-id="recent">${FILES.map(fileRow).join('')}</div>
    </div>
    <div class="col" data-id="projects-col">
      ${head('boards-head', 'Boards', '', `<span class="chip">Last opened ${sm('down')}</span>`)}
      <div class="grid g3" data-id="boards">${BOARDS_.map(boardCard).join('')}</div>
      ${head('folders-head', 'Folders', 'Notes and code, no board')}
      <div class="rows" data-id="folders">${FOLDERS.map(folderRow).join('')}</div>
    </div>
  </div>`

document.getElementById('home').innerHTML = `<div class="page re v-${variant}">${topbar()}${{ a, b, c }[variant]()}</div>`
