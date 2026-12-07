# HTML design

You design in plain HTML that the user also edits in the app: they select elements,
edit text in place and change inline styles in a properties panel with token pickers.
A rectangle is a `<div>`. Styling goes through the CSS variables in `tokens.css`, so you
never write a design's CSS from scratch.

## Project layout

```
likeit/
  <repo>.canvas     the board, named after the repo
  AGENTS.md         where you start: what is designed here and what to read
  DESIGN.md         the design's rules: read before any visual change
  MOTION.md         how things move: read before animating
  tokens.css        the project's design tokens
  motion.js         entrance effects via data-motion, same values as the motion tokens
  screens/
    landing.html    one screen per file
    dashboard.html
    archive/        replaced screens, no longer on the board
  assets/           images, local fonts, SVGs
  docs/             notes and plans as .md files
  guide/            three notes on what likeit is
```

`likeit init` (the **likeit-setup** skill) makes this folder; New Board in the app (⇧⌘N)
makes the same one under another name. Don't build it by hand. Keep the token **names** in
`tokens.css`; add new ones only when a value is reused and has no fitting token.

When a screen is replaced by a new version, move the old file to `screens/archive/` and
take its node off the board. Never delete a screen.

## The frame convention

This is what makes a frame editable in the app. Follow it exactly.

```html
<!doctype html>
<html lang="da">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width">
<title>Landing</title>
<link rel="stylesheet" href="../tokens.css">
</head>
<body>
<header data-id="nav" style="display: flex; align-items: center; justify-content: space-between; padding: var(--space-4) var(--space-8); border-bottom: 1px solid var(--color-line)">
  <span data-id="nav-logo" style="font-weight: var(--weight-bold); font-size: var(--text-lg)">Acme</span>
  <a data-id="nav-cta" href="#" style="padding: var(--space-2) var(--space-4); border-radius: var(--radius-md); background: var(--color-accent); color: var(--color-on-accent); text-decoration: none">Get started</a>
</header>
</body>
</html>
```

### data-id

- Every element the user may want to select gets a `data-id`: containers, text,
  buttons, images, icons. Skip only purely structural wrappers you could delete.
- Readable kebab-case, unique within the file, describing the role:
  `hero-title`, `pricing-card-pro`, `kpi-revenue-value`.
- Ids are stable. Never rename or reuse an id when you edit; the user, the app and
  annotations refer to elements by it. A new element gets a new id.
- The user can insert boxes, text and images, duplicate and delete elements in the app.
  Those get ids like `box`, `text-2` or `nav-2` (a copy); rename them to their role when
  you next work on them, unless an annotation already refers to them.
- Attribute order: `data-id` first, then other attributes, `style` last.
  One element per line for leaf elements, so source edits stay local.

### Inline style with tokens

- Design properties go in the element's inline `style`, with values from
  `tokens.css`: `padding: var(--space-6)`, `color: var(--color-text-muted)`.
- Format: `property: value` pairs separated by `; `, no trailing semicolon.
- Off-token values are allowed when the design needs them (`width: 360px`,
  `max-width: 1120px`, `border: 1px solid var(--color-line)`), but colors,
  spacing, radius, font size, weight and shadow should always be tokens.
- Never hardcode hex colors in a frame. They break dark mode and the token panel.
- Don't use the app's theme variables (`--color-primary`, `--color-background`,
  `--font-body`, …) that the app injects into every frame. They follow the user's
  app settings, not the project.

The panel can edit these inline properties: `display`, `flex-direction`,
`flex-wrap`, `align-items`, `justify-content`, `align-self`, `gap`, `padding*`,
`margin*`, `flex`, `width`, `height`, `min-*`, `max-*`, `background`, `color`,
`border*`, `border-radius`, `box-shadow`, `opacity`, `font-family`, `font-size`,
`font-weight`, `line-height`, `letter-spacing`, `text-align`, `text-decoration`.
Anything else (and anything in a `<style>` block) shows as read-only.
Percentages are fine where they carry meaning, such as a progress bar's `width: 72%`.

Inline styles can't express states. Put hover, focus and active states in one
`<style>` block in `<head>`, targeting `[data-id="…"]` and state pseudo-classes
only (`:hover`, `:focus-visible`, `:active`, `:disabled`). The base look of an
element always stays inline.

### Layout: flexbox

- Every container lays out its children with `display: flex`, a
  `flex-direction` and `gap`. Use `gap` for spacing between siblings, not margins.
- Grids of cards: `flex-wrap: wrap` with children at `flex: 1 1 <min-width>`
  (e.g. `flex: 1 1 240px`). Don't use CSS grid; the editor can't edit it yet.
- "Move" in this tool means changing order or parent, never x/y. So don't use
  `position: absolute` for layout. It's allowed only for overlays that float above
  the flow (a badge on an avatar, a dropdown, a modal), on an element whose parent
  has `position: relative`.
- Sizing, per axis, is one of three modes (like Figma's auto layout):

| Mode | Width | Height |
|---|---|---|
| Hug (default) | nothing, or `width: fit-content` in a column | nothing |
| Fill | `flex: 1` in a row, `align-self: stretch` in a column | `flex: 1` in a column, `align-self: stretch` in a row |
| Fixed | `width: 320px` | `height: 48px` |

  Cap content width with `max-width` plus `width: 100%`, centered by the parent's
  `align-items: center`.

### Content

- Text sits directly in leaf elements: `<h1>`, `<p>`, `<span>`, `<a>`, `<button>`,
  `<li>`. Inline `<strong>`, `<em>` and `<a>` inside a paragraph are fine; deeper
  nesting inside text is not.
- Semantic tags where they fit (`header`, `nav`, `main`, `section`, `footer`,
  `button`, `ul`), `div` otherwise.
- Real, specific copy in the language the user writes in, not lorem ipsum. Set
  `<html lang>` to match the copy.
- Images: files in `assets/` (`<img src="../assets/hero.jpg">`) or inline SVG.
  A placeholder is a `div` with `background: var(--color-surface)` and a fixed
  aspect (`aspect-ratio: 16 / 9`).
- No network: CDN scripts, web fonts, remote images and `fetch` are blocked.
  Fonts must be local files in `assets/` with an `@font-face` in `tokens.css`,
  or system fonts.
- Keep scripts out of frames unless the user asks for interaction. Static HTML is
  what the editor can work with. The one exception is
  `<script src="../motion.js" defer></script>` for entrances (`data-motion`, see
  MOTION.md). Links between local pages
  (`<a href="checkout.html">`) navigate inside the frame, so simple click-through
  prototypes need no script. Never use `alert()`, `confirm()` or `prompt()`.
- Form elements (`input`, `button`, `select`) are leaf elements like any other:
  `data-id` and inline style.

## On the board

```json
{
	"nodes": [
		{ "id": "note", "type": "text", "x": -520, "y": 0, "width": 440, "height": 320,
		  "text": "# Acme launch\n\nLanding page and the dashboard behind the login." },
		{ "id": "landing", "type": "file", "file": "screens/landing.html",
		  "x": 0, "y": 0, "width": 1440, "height": 2400 },
		{ "id": "dashboard", "type": "file", "file": "screens/dashboard.html",
		  "x": 1680, "y": 0, "width": 1440, "height": 900 }
	],
	"edges": [
		{ "id": "e1", "fromNode": "landing", "toNode": "dashboard",
		  "fromElement": "login-button", "label": "Log in" }
	]
}
```

- A node is viewport size, what `100vh` means in the page: 1440 × 900, 768 × 1024 or
  390 × 844. The board shows the whole page however long it is, without changing the
  file, and moves what's below out of the way; `vh` stays the node's height. So don't make
  a node taller to fit the page.
- One screen per `.html` file. For mobile, the same file in a second node 390 wide, in a
  group with the desktop node. Make the layout adapt with flexbox (`flex-wrap: wrap`,
  `flex: 1 1 <min-width>`, `max-width` + `width: 100%`) so it works at both widths; a
  `@media` rule in the `<style>` block is fine for what flexbox can't do (it's read-only in
  the panel). A separate file (`landing-mobile.html`) only when the layout really differs.
- New variant: new file (`landing-b.html`) and new node beside it, so the user can compare.
- Not for many small items (post-its, quotes, tags): those are `text` nodes (SKILL.md).
- A new screen: put its node on the board **first**, at its viewport size, then write the
  file. Until the file exists the board shows a skeleton there, so the user sees where you
  are building.

## Iterating

- **Read before you write.** The user may have changed a frame, moved nodes or
  edited tokens since your last turn. Work from the file on disk, not from memory.
- **Edit surgically.** Change the elements you need, found by `data-id`. Don't
  rewrite a whole file to change one thing, and don't reformat lines you don't
  change; the user's edits live in those lines (the app patches single tags by id).
- Style change across the design: change the token in `tokens.css`, not every frame.
- Frames follow their file: a change shows in place, with the changed elements outlined
  for a moment. A change to `tokens.css`, the `<head>` or a script reloads the frame.

## Selections and annotations

`.design/selection.json` names the selected element by `data-id` in `file` (see SKILL.md).
An annotation on an `.html` frame has `"file"` set to the frame's path and usually an
`element.dataId`: edit that element. Without one, use `element.selector` and `text`.

## Hand-off to code

Inline styles are for while the design is moving. When the user says the design
has landed (or asks for hand-off), promote patterns:

- Repeated style sets become classes in a `components.css` next to `tokens.css`
  (`.button`, `.card`, `.kpi`), using the same tokens. Keep `data-id`s.
- Leave one-off layout styles inline.
- Tell the user which parts are now read-only in the panel because they moved to classes.

When the design moves into a real codebase (say a Next.js app), map tokens to the
project's theme (Tailwind theme variables or CSS variables) rather than copying inline
styles, and show the result on a board as described in [localhost.md](localhost.md).
