# AGENTS.md

The likeit website (landing, download, changelog, manifesto, privacy, contact) designed
as plain HTML on a likeit board. It ships with the app as an example of a set-up `likeit/`
folder. This is design work, not the production site: nothing here is deployed.

## Read first

| File                     | When                                                                        |
| ------------------------ | --------------------------------------------------------------------------- |
| [DESIGN.md](DESIGN.md)   | Before any visual change: tokens, layout, components, copy, do's and don'ts |
| [MOTION.md](MOTION.md)   | Before adding or changing a transition, animation or scroll effect          |
| `likeit-canvas` skill    | How boards, frames, edges, selections and annotations work                  |
| `likeit-docs` skill      | Writing .md and .html the app renders: mermaid, charts, KPI blocks          |
| `likeit-watch` skill     | Watch mode: picking up annotations as the user saves them                   |

No skills in your agent? Read them as files: `~/.agents/skills/likeit-canvas/SKILL.md`
(with `html-design.md` and `localhost.md` beside it) and `~/.agents/skills/likeit-docs/SKILL.md`.

DESIGN.md and MOTION.md are the rules. If this file and they disagree, they win; fix
this file.

## Layout

```
likeit.canvas       the board: a welcome note and the group "Landing pages"
tokens.css          every color, size, font, easing and duration
motion.js           scroll entrances via data-motion attributes (MOTION.md)
theme.js            the light/dark toggle in the nav
screens/            one page per file; landing.html is the home page
screens/archive/    earlier versions and variants (name, brand, manifesto visuals); not on the board
assets/             fonts, paintings from SMK, app screenshots, icons
.design/            selection.json and annotations.json, written by the app
```

## Working on a page

* Read the file from disk first. The user edits the same pages in the app.

* Change elements by `data-id`. Never rename or reuse an id; a new element gets a new one.

* Design properties go inline with tokens: `padding: var(--space-6)`. No hex values, no
  px font sizes. A new value that repeats becomes a token in `tokens.css`.

* Each page has one `<style>` block, only for states, animation, `[data-theme]` and
  `@media (max-width: 720px)`. It contains `data-id` selectors too, so when you search a
  page by `data-id="…"` to insert markup, skip the `<style>` block.

* Header and footer are copied into all four pages. Change them in every page.

* Panels toggled with `hidden` need `[hidden] { display: none !important }`, because the
  inline `display: flex` wins otherwise.

* Copy is English and a draft. Every claim must be true of the app today.

## Board

* Write `likeit.canvas` with tabs, the whole file at once. Keep the user's `x`, `y`,
  `width` and `height`; put new frames in free space inside the right group.

* A frame's height must fit its page at 1440 px. When a page grows, raise the node and
  its group.

* A page or visual that is replaced moves to `screens/archive/` and its node leaves the
  board. Never delete screens.

## Check before you hand over

```sh
CHROME="/Applications/Google Chrome.app/Contents/MacOS/Google Chrome"
"$CHROME" --headless=new --hide-scrollbars --window-size=1440,1400 \
  --virtual-time-budget=3000 --screenshot="$TMPDIR/check.png" "file://$PWD/screens/landing.html"
```

Headless Chrome won't go narrower than about 500 px. For 390 px, load the page in a
390 px wide `<iframe>` in a wrapper file and run the wrapper with
`--allow-file-access-from-files`.

* [ ] Light and dark (`data-theme`), 1440 and 390 px

* [ ] Body text at 16px or more, nothing below 12px

* [ ] Every new animation has its `prefers-reduced-motion` rule

* [ ] The frame on the board is tall enough for the page

## Annotations

"Fix the annotations" means `.design/annotations.json`. Handle the ids you're given, or
every `"status": "open"`. Right after each fix, set `"status": "resolved"`,
`"resolvedBy": "agent"` and a one-sentence `"reply"`. If a note is unclear, leave it open
and put your question in `"reply"`. Never delete annotations.

## Don't

* Load anything from the network: fonts, scripts and images are local files.

* Touch the app (`Sources/`, `editor/`) from work on the website.

* Commit or push unless asked.

