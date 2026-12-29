# Design

How the likeit app looks, so agents and people can follow it. Read before any visual
change. The values live in [tokens.css](tokens.css); this file says how to use them.

## Source

The Swift app one folder up is the source of truth. `tokens.css` **copies** its values,
because they live in HTML and Swift, not in a CSS file a frame could import:

| Values | Come from |
|---|---|
| Colors, light and dark | `:root` and its dark block in `Sources/likeit/Web/editor.html`, mirrored in `Sources/likeit/UI/Theme.swift` |
| Accent and fonts | `Brand` in `UI/Theme.swift` (`#2F6BFF`, Geist, Geist Mono) |
| File type colors | `Theme.fileType` and `--type-*` in `screens/window/app.css` |
| Motion | `HomeView.motion` and the transitions in `screens/` (see MOTION.md) |

To sync: compare those files with `tokens.css` and copy what changed. When a token
changes in the app, it changes in `editor.html`, `Theme.swift`,
`preview-runtime.js`, `code.html` and `editor/src/page-notes.js`, and then here.

The screens on the board predate `tokens.css`. They use the runtime's names
(`--color-background`, `--color-foreground`, `--color-card`, `--color-muted`,
`--color-border`, `--color-primary`), which the app injects into every frame and which
follow Settings. New screens may link `tokens.css` as well; keep to one set of names
per screen.

## Priority order

1. The real app. A screen shows what the app does or will do, with real file names and
   real states. If the screen and the Swift code disagree, the code is right until the
   screen has been chosen and built.
2. Readability in both light and dark.
3. The likeit look: neutral grays, one signal blue, Geist.

## Colors

- `--color-bg` is the window, the sidebar and the document. `--color-surface` is for
  quiet fills.
- Text in three levels: `--color-text`, `--color-text-muted` for labels and section
  headers, `--color-text-subtle` for counts, hints and placeholders.
- `--color-line` for every divider and border; 1px.
- `--color-accent` is the signal blue. Use it for the primary action, focus and
  links. Not for selection: a selected row is a neutral tint
  (`color-mix` of the text color at 9 %, 11 % in dark), because blue fought the tags.
- `--color-type-*` only for file types: the tag next to a name.
  md is blue (#2e7ab5), html orange, canvas purple, code files green.
- Window controls keep their system colors (#ff5f57, #febc2e, #28c840) in both modes.

## Typography

- Document content and web views: Geist (`--font-sans`), Geist Mono for code and
  file names in tags.
- Native chrome (sidebar, toolbar, tabs, settings) is drawn at 12 to 13px semibold or
  regular, as SwiftUI does. That is the macOS convention and the exception to the 16px
  rule; nothing goes below 12px.
- Running text in documents, notes and dialogs: 16px (`--text-base`) or more.

## Spacing, radius, elevation

- Sidebar rows: 4px vertical padding, 6–10px sides (`.row` in `app.css`).
- Radius: `--radius-sm` 4px for tags, `--radius-md` 6px for rows, buttons and inputs,
  `--radius-lg` 8px for menus and popovers, `--radius-xl` 12px for cards on Home and
  toasts, `--radius-full` for pills.
- Shadows only on things that float: menus, toasts, a Home card on hover.

## Layout

- A macOS window: sidebar 240px (200–400), a tab bar, the document. Screens are drawn
  at the window size they show, usually 1440 × 900.
- The properties panel sits on the right of a board.
- There is no mobile layout. 390px does not apply to this folder.

## Components

All chrome is drawn by `screens/window/chrome.js` from attributes on `<body>`
(`data-active`, `data-open`, `data-dirty`, `data-settings`, `data-header`,
`data-sidebar`); a screen only writes its own `.content`. Styles in
`screens/window/app.css`, with the Swift view each part mirrors in its comments.

| Part | Mirrors | Notes |
|---|---|---|
| Sidebar | `UI/FileSidebar.swift` | Two levels: Projects, or one project's folder with a back arrow and Kind/Name sort. Rows: type tag, name, gray dot when open in another tab |
| Tab bar | `UI/TabBarView.swift` | Home tab first, then documents. A tab shows a one-color type icon, blue when active |
| Home: boards as cards, folders as a list | `UI/HomeView.swift`, `UI/HomeCovers.swift`, `screens/home/redesign.*` | A board's card shows its first page as a sheet on a gray ground (a minimap for localhost boards); hover lifts 2px in 200ms. A folder without a board is a row |
| Properties panel: Annotations, Agents, Design, Motion | `editor/src/canvas.js` | `screens/panel/` |
| An `.html` tab: Desktop, Tablet, Mobile | `Editor/PageTabView.swift`, `Editor/PageViewport.swift`, `editor/src/page-panel.js` | `screens/window/viewport-center-*`. A device is scaled down on a muted ground, never up; the buttons are centered under it, the annotations beside it |
| Settings | `UI/SettingsView.swift` | A page in the editor area, not a window |
| Update states | `App/UpdateChecker.swift`, `UI/SettingsView.swift` | Toast bottom right, updating, failed; Update in Settings › About |

Because the chrome is generated, its elements have no `data-id` in the source and can't
be edited in the properties panel. Change them in `chrome.js` and `app.css`.

## Copy

English, short, macOS-like: "Show in Finder", "Settings (⌘,)".
Sentence case. Shortcuts in titles in parentheses. No exclamation marks.

## Do and don't

- Do use the real folder and file names in mock data, so a screen reads like the app.
- Do put variants next to each other in their group, with a note that says what differs.
- Don't add a color outside the tokens; a new file type gets its color in
  `Theme.fileType` first.
- Don't draw the chrome by hand in a screen. Use `chrome.js`.

## How pages are written

Pages are plain HTML in `screens/`, one screen per file, following the likeit-canvas
skill: `data-id` on every element the user may select, inline styles with tokens,
flexbox layout, one `<style>` block for states. The shared window chrome is the
exception (see Components). Screens that are replaced move to `screens/archive/` and
leave the board.
