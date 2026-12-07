// The canvas with the right panel in tabs. The frame picks the tab and state on <html>:
// data-tab="comments|design|motion", data-state="element" (an element selected in a
// frame) or "empty" (no MOTION.md or motion.js next to the board).
// The content is the real design/landing folder: DESIGN.md, MOTION.md, tokens.css, motion.js.

const { tab = 'design', state = '' } = document.documentElement.dataset
const sm = (name) => icon(name, ' style="width:12px;height:12px"')
const ext = '<path d="M14 4h6v6"/><path d="M20 4l-9 9"/><path d="M18 14v5a1 1 0 0 1-1 1H5a1 1 0 0 1-1-1V7a1 1 0 0 1 1-1h5"/>'
const editBtn = (file) => `<span class="edit" title="Open ${file} in a tab"><svg class="i" viewBox="0 0 24 24">${ext}</svg>Edit</span>`
const fhead = (file, extra = '') => `<div class="fhead">${tag(file)}<span class="nm">${base(file)}</span>${extra}<span class="grow"></span>${editBtn(file)}</div>`

// Window: the tab bar with landing.canvas active
const TABS = ['HANDOFF.md', 'landing.html', 'landing.canvas', 'tokens.css', 'motion.js', 'MOTION.md', 'DESIGN.md']
const winbar = () => `<div class="tabbar">
  <div class="traffic"><span></span><span></span><span></span></div>
  <div class="tab home">${icon('home')}</div>
  ${TABS.map((t) => `<div class="tab doc${t === 'landing.canvas' ? ' active' : ''}" style="width:150px">${tag(t)}<span>${base(t)}</span></div>`).join('')}
  <div class="grow"></div>
  <div class="tools"><span>${icon('moon')}</span><span>${icon('gear')}</span></div>
</div>`

const FILES = state === 'empty'
  ? ['landing.canvas', 'DESIGN.md', 'HANDOFF.md', 'tokens.css']
  : ['landing.canvas', 'DESIGN.md', 'HANDOFF.md', 'MOTION.md', 'motion.js', 'tokens.css']
const files = () => `<div class="files">
  <div class="head">landing<span class="grow"></span><small>Kind</small></div>
  <div class="rows">
    ${['assets', 'mockup', 'screens'].map((d) => `<div class="f dir">${icon('chevron')}${d}</div>`).join('')}
    ${FILES.map((f) => `<div class="f in${f === 'landing.canvas' ? ' sel' : ''}">${tag(f)}${base(f)}</div>`).join('')}
  </div>
</div>`

// The board: the landing group with three pages, pins on the comments tab
const PAGES = [['landing', 40, 60, 210, 132], ['download', 280, 60, 210, 150], ['changelog', 520, 60, 210, 190]]
const board = () => `<div class="board">
  <div class="grp" style="left:24px;top:56px;width:740px;height:640px"><b>Landing pages</b></div>
  ${PAGES.map(([n, x, y, w, h]) => `<div class="fr${state === 'element' && n === 'landing' ? ' sel' : ''}" style="left:${x + 16}px;top:${y + 20}px;width:${w}px">
    <div class="lab">${tag('x.html')}${n}<small>1440px</small></div><span class="thumb" style="width:${w}px;height:${h}px"><img src="../../assets/thumbs/${n}.jpg" alt=""></span></div>`).join('')}
  ${tab === 'comments' ? '<span class="pin" style="left:150px;top:150px">1</span><span class="pin" style="left:420px;top:150px">2</span><span class="pin done" style="left:640px;top:200px">3</span>' : ''}
  ${state === 'element' ? '<div class="el" style="left:80px;top:150px;width:130px;height:34px"><span>hero-title</span></div>' : ''}
  <div class="ctl"><span>Annotate</span><span>?</span><span>42%</span></div>
</div>`

// MARK: Tabs

const ptabs = () => `<div class="ptabs">
  ${[['comments', 'Annotations', '<span class="n">2</span>'], ['design', 'Design', ''], ['motion', 'Motion', '']]
    .map(([id, name, n]) => `<span class="t${tab === id ? ' on' : ''}">${name}${n}</span>`).join('')}
  <span class="grow"></span>
  <span class="toggle"><svg class="i" viewBox="0 0 16 16" style="stroke-width:1.3"><rect x="1.5" y="2.5" width="13" height="11" rx="2"/><path d="M10 2.5v11"/></svg></span>
</div>`

// A markdown file: its description from the front matter, then its ## headings
const outline = (heads, open, body) => `<div class="outline">${heads.map(([h, n]) => h === open
  ? `<div class="h open">${icon('chevron')}${h}<small>${n}</small></div><div class="md">${body}</div>`
  : `<div class="h">${icon('chevron')}${h}<small>${n}</small></div>`).join('')}</div>`

const COLORS = [['color-bg', '#FAFAF9'], ['color-surface', '#F3F3F1'], ['color-surface-raised', '#FFFFFF'], ['color-text', '#0A0A0A'], ['color-text-muted', '#55554F'], ['color-text-subtle', '#8B8B85'], ['color-line', '#E6E6E2'], ['color-accent', '#2F6BFF']]

function design() {
  return `
  <section class="ps">
    ${fhead('DESIGN.md')}
    <p class="desc">Design system for the likeit website. Read before adding or changing a page.</p>
    ${outline([['Priority order', 5], ['Colors', ''], ['Typography', ''], ['Spacing, radius, elevation', ''], ['Layout', ''], ['Components', ''], ['Imagery', ''], ['Copy', ''], ['Do and don\'t', '']], 'Priority order', `
      <ol>
        <li><b>Show the real product.</b> A screenshot of the app beats any illustration.</li>
        <li><b>Keep it monochrome.</b> Blue only where the app would mark something.</li>
        <li><b>One action per screen.</b> Download for Mac.</li>
        <li><b>Readable before clever.</b> Body text at 16px or more.</li>
        <li><b>Both themes, both widths.</b> 1440 and 390 px.</li>
      </ol>`)}
  </section>
  <section class="ps">
    ${fhead('tokens.css')}
    <h4>Color <small>19</small></h4>
    ${COLORS.map(([n, v]) => `<div class="tok"><span class="sw" style="background:${v}"></span><span class="name">${n}</span><span class="value">${v}</span></div>`).join('')}
    <span class="more">11 more</span>
  </section>
  <section class="ps"><div class="collapsed">${icon('chevron')}Space<small>13</small></div></section>
  <section class="ps"><div class="collapsed">${icon('chevron')}Text<small>9</small></div></section>
  <section class="ps"><div class="collapsed">${icon('chevron')}Radius<small>5</small></div></section>`
}

// A cubic-bezier as a small curve
const curve = (x1, y1, x2, y2) => `<svg viewBox="0 0 36 28"><path d="M4 24 C ${4 + 28 * x1} ${24 - 20 * y1} ${4 + 28 * x2} ${24 - 20 * y2} 32 4"/></svg>`

function motion() {
  return `
  <section class="ps">
    ${fhead('MOTION.md')}
    <p class="desc">How motion works on the likeit website. Builds on DESIGN.md.</p>
    ${outline([['The gate', ''], ['Tokens', ''], ['What moves, and how', ''], ['Never on this site', ''], ['Reduced motion and transparency', ''], ['Performance', '']], 'The gate', `
      <p>Before anything moves, answer two questions. If either has no answer, it doesn't animate.</p>
      <p><b>1. How often will a visitor see it?</b></p>
      <table>
        <tr><td>Every interaction</td><td>Feedback only, 160ms</td></tr>
        <tr><td>Once per visit</td><td>One short entrance</td></tr>
        <tr><td>Once, on purpose</td><td>Room for delight</td></tr>
      </table>`)}
  </section>
  <section class="ps">
    ${fhead('motion.js')}
    <h4>Duration</h4>
    ${[['fast', 160], ['base', 240], ['slow', 480]].map(([n, ms]) => `<div class="dur"><span class="name">${n}</span><span class="bar"><i style="width:${ms / 5}%"></i></span><span class="ms">${ms}ms</span></div>`).join('')}
    <h4>Easing</h4>
    <div class="ease"><span class="name">out</span>${curve(0.2, 0.8, 0.2, 1)}<span class="val">0.2, 0.8, 0.2, 1</span></div>
    <div class="ease"><span class="name">inOut</span>${curve(0.65, 0, 0.35, 1)}<span class="val">0.65, 0, 0.35, 1</span></div>
    <div class="warn"><span><b>out</b> differs from <code>--ease-out</code> in tokens.css</span><span>0.23, 1, 0.32, 1</span></div>
    <h4>Stagger <small>60ms</small></h4>
    <h4>Effects <small>data-motion</small></h4>
    <div class="fx"><span>fade-up</span><span>fade-in</span><span>scale-in</span></div>
  </section>
  <section class="ps">
    <div class="fhead">${tag('tokens.css')}<span class="nm">tokens</span><span class="grow"></span></div>
    <div class="ease"><span class="name">--ease-out</span>${curve(0.23, 1, 0.32, 1)}<span class="val">0.23, 1, 0.32, 1</span></div>
  </section>`
}

const COMMENTS = [
  [1, 'landing · hero-title', 'Make the headline one line on desktop', '', ''],
  [2, 'download · download-button', 'Should say the macOS version it needs', '', 'sel'],
  [3, 'changelog · entry-0-1', 'Dates in Danish format', 'Changed to 14. okt. 2026 in all entries.', 'done'],
]
const comments = () => `
  <section class="ps">
    <h4>Open <small>2</small></h4>
    ${COMMENTS.filter((c) => c[4] !== 'done').map(cm).join('')}
    <span class="copy">Copy for agent</span>
  </section>
  <section class="ps">
    <h4>Resolved <small>1</small></h4>
    ${COMMENTS.filter((c) => c[4] === 'done').map(cm).join('')}
  </section>`
function cm([n, where, txt, reply, cls]) {
  return `<div class="cm ${cls}"><span class="pin">${n}</span><span class="where">${where}</span><span class="txt">${txt}</span>${reply ? `<span class="reply">Agent: ${reply}</span>` : ''}</div>`
}

// An element selected inside a frame: its styles, as today, under the Design tab
const element = () => `
  <section class="ps">
    <span class="el-id">hero-title</span>
    <span class="el-meta">h1 · screens/landing.html</span>
    <div class="crumbs"><span>page</span><span>hero</span><span>hero-title</span></div>
  </section>
  <section class="ps">
    <h4>Typography</h4>
    <div class="row"><span>Font</span><span class="field">font-display</span></div>
    <div class="row"><span>Size</span><span class="field">text-5xl</span></div>
    <div class="row"><span>Line</span><span class="field">leading-display</span></div>
    <div class="row"><span>Align</span><div class="seg"><span class="on">Left</span><span>Center</span><span>Right</span></div></div>
    <div class="row"><span>Color</span><span class="field"><span class="sw" style="background:#0A0A0A"></span>color-text</span></div>
  </section>
  <section class="ps">
    <h4>Size</h4>
    <div class="row"><span>Width</span><div class="seg"><span>Hug</span><span class="on">Fill</span><span>Fixed</span></div></div>
    <div class="row"><span>Max W</span><span class="field">720px</span></div>
  </section>
  <section class="ps">
    <h4>Layout</h4>
    <div class="row"><span>Padding</span><span class="field">space-0</span></div>
  </section>`

const empty = () => `
  <div class="empty">
    <h5>No motion rules yet</h5>
    <p>Put a MOTION.md next to the board for how things move, and a motion.js with the values. The panel shows both, and your agents read the same files.</p>
    <div class="prompt">Write a MOTION.md and a motion.js for this board, based on DESIGN.md and tokens.css.</div>
    <div class="row2"><span class="edit">Copy prompt</span><span class="edit">New MOTION.md</span></div>
  </div>`

const body = state === 'element' ? element() : state === 'empty' ? empty() : { design, motion, comments }[tab]()

document.body.innerHTML = `<div class="window">${winbar()}
  <div class="main">${files()}${board()}<aside class="props">${ptabs()}<div class="pbody">${body}</div></aside></div>
</div>`
