# AGENTS.md

The likeit app itself (window, sidebar, tabs, Home, properties panel, settings, update
states) drawn as HTML screens on a likeit board, for trying UI changes before they are
built in Swift. This is design work, not production code: nothing here ships.

The app is the Swift package one folder up (`../Sources/likeit`). The code is the
source of truth: a screen shows the app as built, or a proposal for it. A change that is
more than a bug fix is sketched here first, then built there. The website has its own
design folder in `../../website/likeit`. Don't mix the two.

## Read first

| File | When |
|---|---|
| [DESIGN.md](DESIGN.md) | Before any visual change: tokens, chrome, components, copy |
| [MOTION.md](MOTION.md) | Before adding or changing a transition or animation |
| [docs/decisions/](docs/decisions/) | Before changing something a decision covers |
| `likeit-canvas` skill | How boards, frames, selections and annotations work |
| `likeit-docs` skill | Writing .md and .html that the app renders: mermaid, charts, KPI blocks |
| `likeit-watch` skill | Watch mode: picking up annotations as the user saves them |

DESIGN.md and MOTION.md are the rules. If this file and they disagree, they win; fix
this file.

## Layout

```
likeit.canvas       the board: one group per feature (sidebar, headers, file types,
                    settings, tabs, Home, properties panel, updates)
tokens.css          the app's colors, fonts, radius and motion, copied (DESIGN.md › Source)
motion.js           entrances via data-motion attributes (MOTION.md)
screens/window/     the window: sidebar, tabs, documents, settings, empty states;
                    app.css and chrome.js draw the shared chrome
screens/home/       the Home tab and the update states
screens/panel/      the properties panel: Comments, Design, Motion
screens/comments/   comments in markdown documents (comments.css), and the panel's Contents
                    and Annotations tabs (contents.css)
screens/archive/    replaced screens, off the board
assets/fonts/       Geist and Geist Mono
assets/thumbs/      renders of real pages, used on Home and in the panel
docs/handoffs/      dated handoffs: a log, not the current status
docs/decisions/     ADRs, numbered: 0001-short-title.md
docs/research/      research and comparisons behind the design
.design/            selection.json and annotations.json, written by the app
```

## Working on a screen

* Read the file from disk first. The user edits the same screens in the app.

* The chrome is not in the screens. A screen sets its state on `<body>` and fills
  `<div class="content">`; `screens/window/chrome.js` draws the sidebar and toolbar.
  A change to the chrome goes in `chrome.js` and `app.css`, once, and then shows on
  every screen. Rows and tabs link to the screen for their file, so frames click through.

* Change elements by `data-id`. Never rename or reuse an id.

* Screens are two levels deep: they link `../../tokens.css` and `../../assets/`.
  Screens in one folder link each other by bare file name.

* Each folder in `screens/` has a group on the board, or more than one. A new feature
  gets a group with a note that says what the variants are and which is chosen.

* A screen that is replaced moves to `screens/archive/` and leaves the board. Never
  delete screens.

* When the UI changes in Swift, keep the screens in step.

## Board

* Write `likeit.canvas` with tabs, the whole file at once. Keep the user's `x`, `y`,
  `width` and `height`; put new frames in free space inside the right group.

* Notes on the board are in Danish; UI text in the screens is English, as in the app.

## Check before you hand over

* [ ] Light and dark
* [ ] Text in documents and dialogs at 16px or more, nothing below 12px (native
  chrome at 12–13px is the macOS exception, DESIGN.md › Typography)
* [ ] Every new animation has its `prefers-reduced-motion` rule
* [ ] Each node on the board is window size; the board shows the whole screen, so never make
  a node taller to fit it

## Docs

Everything in `docs/` is in Danish, for Mathias to read in likeit.

* **Handoffs** (`docs/handoffs/YYYY-MM-DD-topic.md`): what was done in a session, what is
  open and what comes next. Never update an old one; write a new one.

* **Decisions** (`docs/decisions/NNNN-short-title.md`): one decision per file with
  *Status*, *Dato*, *Kontekst*, *Beslutning* and *Konsekvenser*. Write down only reasons
  that were actually given. A decision is never rewritten: a new ADR replaces it.

* **Research** (`docs/research/`): sources, comparisons and notes, one topic per file.
  Name the source for every claim.

## Annotations

"Fix the annotations" means `.design/annotations.json`. Handle the ids you're given, or
every `"status": "open"`. Right after each fix, set `"status": "resolved"`,
`"resolvedBy": "agent"` and a one-sentence `"reply"`. If a note is unclear, leave it open
and put your question in `"reply"`. Never delete annotations.

## Don't

* Load anything from the network: fonts, scripts and images are local files.

* Commit or push unless asked.
