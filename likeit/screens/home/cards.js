// The home tab as project cards. One renderer for every review frame; the frame
// picks its state on <html>: data-state="hover" (a hovered card with its boards menu
// open), data-state="empty" (no projects yet), data-state="first" (the first-run
// proposal for #8 and #11), data-theme="dark".
// A click on a card opens the project's board (the last used one, if it has more).

const state = document.documentElement.dataset.state || 'default'
const home = document.getElementById('home')
const sm = (name) => icon(name, ' style="width:14px;height:14px"')

// Where the project folder sits: its parent path, cut from the left when long
const parentOf = (p) => '&lrm;' + p.path.split('/').slice(0, -1).join('/')

function card(p) {
  const b = p.boards[0]
  const hovered = state === 'hover' && p.id === 'design-test'
  const live = p.next ? `<span class="badge live${p.running ? '' : ' off'}"><span class="dot"></span>${p.running ? 'Running on :3000' : 'Not running'}</span>` : ''
  return `
  <div class="card${hovered ? ' hover' : ''}" data-id="card-${p.id}">
    <div class="cover">
      ${minimap(b.map || '')}
      <span class="more" title="More">${sm('more')}</span>
      <span class="open-hint">Open ${base(b.file)} <kbd>↵</kbd></span>
    </div>
    <div class="body">
      <div class="row">
        <span class="h2">${p.name}</span>
        ${p.open ? '<span class="opendot" title="Open in a tab"></span>' : ''}
        <span class="when">${p.when}</span>
      </div>
      <div class="where" title="${p.path}">${parentOf(p)}</div>
      <div class="foot">
        ${countTags(p)}
        <span class="grow"></span>
        ${live}
        ${p.parent ? `<span class="badge">${sm('folder')}in ${p.parent}</span>` : ''}
        ${p.boards.length > 1 ? `<span class="badge btn-like">${p.boards.length} boards ${sm('down')}</span>` : ''}
      </div>
    </div>
    ${hovered ? boardsMenu(p) : ''}
  </div>`
}

// The boards of a project with more than one: pick which to open
const boardsMenu = (p) => `
  <div class="menu" style="right:12px;bottom:46px;--origin:bottom right" data-id="boards-menu">
    <h6>Boards in ${p.name}</h6>
    ${p.boards.map((b, i) => `
      <div class="mi${i === 0 ? ' sel' : ''}">${minimap(b.map || '')}<span>${base(b.file)}</span><span class="when">${b.empty ? 'Empty' : i === 0 ? 'Last used' : ''}</span></div>`).join('')}
    <hr>
    <div class="mi">${sm('plus')}New board in ${p.name}</div>
  </div>`

// The update announcement (UpdateChecker): data-update on <html> picks it.
// bar: its own row above the top bar. pill: inside the top bar, quieter.
// updating / failed: the bar while the app pulls and builds, and when that fails.
const update = document.documentElement.dataset.update
const RELEASE = { version: '1.1', notes: 'Image preview and two example projects' }
function updateBar() {
  if (update === 'bar') return `
    <div class="upd" data-id="update-bar">
      <span class="upd-dot"></span>
      <span class="upd-text"><b>likeit ${RELEASE.version} is out</b><span>${RELEASE.notes}</span></span>
      <span class="btn ghost" data-id="update-notes">What's new</span>
      <span class="btn ghost" data-id="update-later">Later</span>
      <span class="btn primary" data-id="update-go">Update</span>
    </div>`
  if (update === 'updating') return `
    <div class="upd busy" data-id="update-bar">
      <span class="upd-spin"></span>
      <span class="upd-text"><b>Updating to ${RELEASE.version}</b><span class="mono">Building · about a minute. likeit restarts when it's done.</span></span>
      <span class="btn ghost" data-id="update-log">Show log</span>
      <i class="upd-progress"></i>
    </div>`
  if (update === 'failed') return `
    <div class="upd failed" data-id="update-bar">
      <span class="upd-dot"></span>
      <span class="upd-text"><b>Couldn't update to ${RELEASE.version}</b><span>Your clone has changes that aren't committed. Commit or stash them, then try again.</span></span>
      <span class="btn ghost" data-id="update-log">Show log</span>
      <span class="btn" data-id="update-retry">Try again</span>
    </div>`
  return ''
}
// toast: what shows once at launch, on whatever tab is open
if (update === 'toast') document.addEventListener('DOMContentLoaded', () =>
  document.body.insertAdjacentHTML('beforeend', `<div class="upd-toast" data-id="update-toast">likeit ${RELEASE.version} is out · What's new<b data-id="update-toast-go">Update</b></div>`))
const updatePill = () => update === 'pill' ? `
      <span class="upd-pill" data-id="update-pill"><span class="upd-dot"></span>likeit ${RELEASE.version} is out<b>Update</b></span>` : ''

function page() {
  return `
  <div class="page">${updateBar()}
    <div class="top" data-id="top">
      <div class="search">${icon('search')}<span class="ph">Search files and projects</span><kbd>⌘K</kbd></div>
      <div class="grow"></div>${updatePill()}
      <span class="btn ghost">${icon('open')}Open…</span>
      <span class="btn ghost">${icon('next')}From Next.js project</span>
      <span class="btn">${icon('note')}New note</span>
      <span class="btn primary">${icon('plus')}New board</span>
    </div>

    <div class="sec"><span class="h2">Recent</span><span class="grow"></span><span class="chip">Show all <small>24</small></span></div>
    <div class="recent" data-id="recent">${RECENT.slice(0, 6).map((r) => `
      <div class="r">
        <div class="name">${tag(r.file)}<span class="n">${base(r.file)}</span>${r.open ? '<span class="opendot"></span>' : ''}</div>
        <div class="path">${r.project} · ${r.when}</div>
      </div>`).join('')}
    </div>

    <div class="sec" data-id="projects-head">
      <span class="h2">Projects</span>
      <div class="chips"><span class="chip on">All <small>5</small></span><span class="chip">HTML design <small>3</small></span><span class="chip">Next.js <small>2</small></span></div>
      <span class="grow"></span>
      <span class="chip">Last opened ${sm('down')}</span>
    </div>
    <div class="cards" data-id="cards">
      ${PROJECTS.map(card).join('')}
      <div class="card new" data-id="card-new">
        <span class="plus">${icon('plus')}</span>
        <span class="h2">New board</span>
        <small>or drop a folder here</small>
      </div>
    </div>
  </div>`
}

// A board drawn as dashed outlines: a group of three pages and a note
const ART = [['n-note', 6, 18, 16, 30], ['', 28, 10, 66, 80], ['n-page', 32, 22, 17, 62], ['n-page', 53, 22, 17, 40], ['n-page', 74, 22, 17, 40]]
const empty = () => `
  <div class="empty">
    <div class="box">
      <div class="art minimap">${ART.map(([k, x, y, w, h]) => `<i class="${k}" style="left:${x}%;top:${y}%;width:${w}%;height:${h}%"></i>`).join('')}</div>
      <h1 class="h1">Start with a board</h1>
      <p>A board is a folder with a .canvas file. Pages, notes and tokens sit next to it, and your agents edit the same files.</p>
      <div class="actions">
        <span class="btn primary">${icon('plus')}New board</span>
        <span class="btn">${icon('open')}Open folder…</span>
        <span class="btn">${icon('next')}From Next.js project</span>
      </div>
      <div class="skill"><span>npx skills add MathiasThorningBang/likeit</span><span class="btn">Copy</span></div>
      <span class="hint">Give your agents the skill, then ask them for a board.</span>
    </div>
  </div>`

// First run (#8, #11): what likeit does, the ways in, an example, and a prompt for the agent.
const SETUP_PROMPT = '/likeit-setup and design the first screen with me'
const first = () => `
  <div class="empty first">
    <div class="box">
      <div class="art minimap">${ART.map(([k, x, y, w, h]) => `<i class="${k}" style="left:${x}%;top:${y}%;width:${w}%;height:${h}%"></i>`).join('')}</div>
      <h1 class="h1">Start with a board</h1>
      <p>A board is a folder with a .canvas file. Pages, notes and tokens sit next to it, and your agents edit the same files.</p>
      <ul class="can" data-id="first-can">
        <li>${icon('board')}<b>Every screen at once</b><span>Your pages live on one board, at every viewport.</span></li>
        <li>${icon('note')}<b>Point, then ask</b><span>Press A, click an element and write what should change.</span></li>
        <li>${icon('live')}<b>No export</b><span>Your agent edits the files. The board updates as it saves.</span></li>
      </ul>
      <div class="actions">
        <span class="btn primary accent" data-id="first-new">${icon('plus')}New board</span>
        <span class="btn">${icon('open')}Open folder…</span>
        <span class="btn">${icon('next')}From Next.js project</span>
      </div>
      <span class="btn ghost example" data-id="first-example">${icon('board')}Open an example board</span>
      <div class="ask" data-id="first-prompt">
        <span class="label">Or ask your agent, in your project's folder</span>
        <div class="skill"><span class="prompt">${SETUP_PROMPT}</span><span class="btn">Copy</span></div>
        <span class="hint">Works in Claude Code, Codex, Cursor, OpenCode and Gemini CLI. In a terminal: <code>likeit init</code></span>
      </div>
    </div>
  </div>`

if (state === 'empty' || state === 'first') window.TABS = []
home.innerHTML = state === 'empty' ? empty() : state === 'first' ? first() : page()
