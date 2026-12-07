# AGENTS.md

A likeit design folder: screens designed as plain HTML on a board that the user sees and
edits in the likeit app while you work in the terminal. This is design work, not
production code.

> **To fill in:** one or two sentences on what is designed here and for whom.

## Read first

| File | When |
|---|---|
| [DESIGN.md](DESIGN.md) | Before any visual change: tokens, layout, components, copy |
| [MOTION.md](MOTION.md) | Before adding or changing a transition, animation or scroll effect |
| `likeit-canvas` skill | How boards, frames, edges, selections and annotations work |
| `likeit-docs` skill | Writing .md and .html the app renders: mermaid, charts, KPI blocks |
| `likeit-watch` skill | Watch mode: picking up annotations as the user saves them |

No skills in your agent? Read them as files: `~/.agents/skills/likeit-canvas/SKILL.md`
(with `html-design.md` and `localhost.md` beside it) and `~/.agents/skills/likeit-docs/SKILL.md`.

DESIGN.md and MOTION.md are the rules. If this file and they disagree, they win; fix
this file.

## Layout

```
<repo>.canvas     the board, named after the repo
tokens.css        every color, size, font, easing and duration
motion.js         entrances via data-motion attributes (MOTION.md)
screens/          one screen per .html file
screens/archive/  screens that were replaced; not on the board
assets/           images, local fonts, icons
docs/             plans, briefs, research and notes; one .md per document
guide/            what likeit is and why, for the user; not rules
.design/          selection.json and annotations.json, written by the app
```

Every `.md` file you write goes in `docs/`, never in the root. Only AGENTS.md, DESIGN.md
and MOTION.md live there.

## Working on a screen

- Read the file from disk first. The user edits the same screens in the app.
- A new screen: put its node on the board first, at its viewport size, then write the
  file. The board shows a skeleton until the file exists.
- Change elements by `data-id`. Never rename or reuse an id.
- Design properties go inline with tokens. No hex colors, no off-token sizes. A new value
  that repeats becomes a token in `tokens.css`.
- A screen that is replaced by a new version moves to `screens/archive/` and its node
  leaves the board. Never delete screens.

## Check before you hand over

- [ ] Every viewport on the board, light and dark
- [ ] Every new animation has its `prefers-reduced-motion` rule
- [ ] Each node on the board is viewport size (1440 × 900, 768 × 1024, 390 × 844); the board shows
  the whole page, so never make a node taller to fit it

## Don't

- Load anything from the network: fonts, scripts and images are local files.
- Commit or push unless asked.
