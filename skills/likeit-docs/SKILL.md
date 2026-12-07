---
name: likeit-docs
description: How to write .md and .html files that the likeit app renders, covering when to use plain markdown, ```mermaid diagrams, ```html blocks with Chart.js or KPI cards, or a standalone .html page, and the rules for each (offline, theme variables, chart sizing). Use it whenever you write a plan, brief, report, note or AGENTS.md, DESIGN.md or MOTION.md in a project with a likeit/ folder or a .canvas board, or the user says they read your docs in likeit, especially when the document has a flow, a timeline, numbers or a comparison that a diagram or chart would show better.
---

# Writing for likeit

likeit shows `.md` files as a document (WYSIWYG) and renders ```mermaid and ```html
code blocks in them. It opens `.html` files as a read view, and `.md` files on a board
show as rendered cards, with their ```mermaid diagrams but ```html blocks as code.
Everything runs offline.

## What to use

- Text, lists, decisions and tables → plain markdown.
- Flow, process, timeline or structure → ```mermaid.
- Numbers and data (bar, line, doughnut), KPI cards, controlled grids → ```html.
- A whole visual dashboard that stands on its own → an `.html` file.
- Prototypes, screens, flows or variants side by side → a `.canvas` board. See the
  `likeit-canvas` skill.

Prose always stays in markdown, so the file also reads well for other models and on
GitHub. Diagrams and HTML blocks support the text: write the conclusion in markdown and
let the block show the numbers behind it.

## Where to put it

In a project with a `likeit/` folder, a new `.md` file goes in `likeit/docs/`, one file per
document and no subfolders, unless its AGENTS.md says otherwise. Make the folder if it
isn't there. AGENTS.md, DESIGN.md and MOTION.md stay where they are.

## Mermaid

The first choice for diagrams: it's text and easy to change. Mermaid 11: flowchart,
sequenceDiagram, gantt, timeline, mindmap, stateDiagram, erDiagram, pie and so on. The
app's theme sets colors and fonts, so don't style them.

````markdown
```mermaid
gantt
    title Campaign plan
    dateFormat YYYY-MM-DD
    section Research
    Brief and interviews   :a1, 2026-10-12, 5d
    section Concept
    Ideas                  :a2, after a1, 7d
    Client presentation    :milestone, after a2, 0d
```
````

A syntax error shows as error text in the document. Keep labels short and quote text
with special characters: `A["Brief (v2)"]`.

## HTML blocks

Each ```html block runs in its own sandboxed iframe. Rendered blocks and tables are
wider than the text (up to about 1040 px, narrower in small windows), so make the
content responsive with percentages, grid or flex, not fixed widths. The height follows
the content.

- Write a fragment only: no `<html>`, `<head>` or `<body>`. Inline `<style>` and
  `<script>` are fine, and ids can't clash with other blocks.
- No network: CDN scripts, web fonts, remote images and `fetch` are blocked.
- Chart.js 4 is built in as the global `Chart`. Text color, grid, font and series colors
  are set for you: the first series get the user's accent, then a fixed palette.
  Animation is off.
- Use the CSS variables for anything you style. They follow light and dark mode and the
  accent: `--color-background`, `--color-foreground`, `--color-card`, `--color-muted`,
  `--color-muted-foreground`, `--color-secondary-foreground`, `--color-border`,
  `--color-primary` (accent), `--color-blue`, `--font-body`, `--font-mono`.
- In scripts the same colors are values in `mdTheme`, e.g. `mdTheme.primary`,
  `mdTheme.border` and `mdTheme.palette[1]`. No `getComputedStyle` needed.
- Body text is 16px. Small labels may go down to 12px, never below.

### Charts: always put the canvas in a div with a fixed height

A `<canvas>` directly in a grid or flex cell keeps growing. Use this every time:

````markdown
```html
<div style="position:relative;height:260px">
  <canvas id="hours"></canvas>
</div>
<script>
  new Chart(hours, {
    type: 'bar',
    data: {
      labels: ['Week 41', 'Week 42', 'Week 43', 'Week 44'],
      datasets: [
        { label: 'Spent', data: [32, 41, 38, 45] },
        { label: 'Budget', data: [40, 40, 40, 40], type: 'line' }
      ]
    },
    options: { maintainAspectRatio: false }
  })
</script>
```
````

For charts side by side use `grid-template-columns: repeat(2, minmax(0, 1fr))` and give
each canvas its own fixed-height div. `1fr` without `minmax(0, …)` makes them grow.

### KPI cards

````markdown
```html
<style>
  .kpis { display: grid; grid-template-columns: repeat(auto-fit, minmax(160px, 1fr)); gap: 12px; }
  .kpi { background: var(--color-card); border: 1px solid var(--color-border); border-radius: 10px; padding: 14px 16px; }
  .kpi small { display: block; color: var(--color-secondary-foreground); font-size: 13px; }
  .kpi strong { font-size: 28px; }
  .kpi .up { color: var(--color-primary); font-size: 14px; }
</style>
<div class="kpis">
  <div class="kpi"><small>Hours spent</small><strong>124</strong> <span class="up">82 %</span></div>
  <div class="kpi"><small>Phases</small><strong>3</strong></div>
  <div class="kpi"><small>Deadline</small><strong>14 Nov</strong></div>
</div>
```
````

## Standalone .html files

The app shows `.html` files read-only and reloads them when the file changes, so you
can keep writing while the user watches. The same rules apply: no network, global
`Chart`, `mdTheme` and the CSS variables on `:root`.

Unlike blocks, the page sets its own layout:
`body { margin: 0; padding: 32px; background: var(--color-background);
color: var(--color-foreground); font-family: var(--font-body); }`.

(Screens on a design board are different: they use the project's `tokens.css`, not
these variables. See `likeit-canvas`.)

## Show the file

When a document the user should read is done, open it in the app:

```sh
likeit show "/path/to/report.md"
```

The app comes forward with the file selected; an .html or image that is a frame on a
board opens on that board instead. If `likeit` isn't found, use `open -a likeit` with
the same path. Images and SVGs open the same way, as a
picture that reloads when you write the file. Do it once when the document is done,
not after every edit: the app reloads open files by itself. If the command fails because
the app isn't installed, give the path instead.

The user can send you a reference from the app (right-click → Copy as Reference):
`path:lines` followed by the selected text as a quote. The line numbers are a best guess,
because the editor shows the text without markdown marks. If they don't match, find the
place from the quote.

## Comments on a document

The user can comment on passages of a `.md` file (select text → Comment, or A and click a
paragraph). The comments live in `.design/annotations.json` in the nearest folder up with
a `.canvas` board (else the file's own folder), beside the board's annotations, but
without a `frame`. A pasted "Handle … comments on <file> from …/annotations.json" means:
work through them.

```json
{ "id": "amvb2k1", "n": 3, "status": "open", "file": "docs/web-components.md",
  "anchor": { "quote": "ES-moduler virker sandsynligvis ikke.",
              "prefix": "…ændring i appen.\n", "suffix": " Frames er sandboxet…", "line": 118 },
  "note": "Kan vi teste det i stedet for at gætte?", "created": "2026-10-16T09:42:00Z" }
```

- `file` is relative to the folder holding `.design/`. `anchor.quote` is the text as the
  editor shows it, without markdown marks; `prefix` and `suffix` tell repeats apart, and
  `line` is a best guess. Find the passage by the quote.
- The `note` in the file is the current text; the user can edit it after copying.
- A comment is a question or a change. Answer it in `"reply"`, or change the file and say
  what you changed. Then set `"status": "resolved"` and `"resolvedBy": "agent"` (or run
  `likeit resolve <id> --reply "…"`), right after each one: the app shows the reply within
  a second. A `"working"` comment is taken by an agent in watch mode; leave it.
- If you rewrite the quoted text, the comment shows as "Text not found" until resolved;
  resolve it in the same step. Keep the other fields and never delete comments.

## Avoid

- CDN links and remote resources. They're blocked and the block stays empty.
- Hardcoded hex colors for text, backgrounds and borders. They break in dark mode.
- Important text that only exists inside HTML. It can't be read without a renderer.
- One huge HTML block with the whole document. Use several small blocks with markdown
  between them.
- ``` inside an html block: it ends the code block.
