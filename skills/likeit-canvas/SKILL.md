---
name: likeit-canvas
description: How to design with the likeit app, covering screens, pages, components and variants as HTML on a .canvas board, a running localhost project (Next.js, React, Vite) as live frames, and the user's selections, edges and annotations (.design/selection.json, .design/annotations.json). Use it whenever the project has a likeit/ folder or a .canvas file and the user asks for anything visual — a new screen, a variant, "make this bigger", "fix the annotations", "show the app on the board" — even if they don't mention likeit. Also use it when a pasted text starts with "Fix … from …/annotations.json" or "Handle these annotations from …", or has a "Flow on the board" block. Covers both ways of working, the board format, and how to check and show the result.
---

# likeit

likeit is a local design tool. The user sees a `.canvas` board of live frames
and works next to you in a terminal. There is no chat panel or API between you: you
and the user change **the same files**, and the app follows them on disk.

There are two ways to work. Find out which one you're in, then read its file:

| The board shows | You work in | Read |
|---|---|---|
| `.html` files (`screens/*.html`, `tokens.css` next to the board) | HTML the user also edits in the app | [html-design.md](html-design.md) |
| Pages of a running dev server (`http://localhost:3000/...`) | The project's own code (Next.js, React, …) | [localhost.md](localhost.md) |

Signs: a `tokens.css` and `screens/` beside the `.canvas` file mean HTML design. A
`.canvas` inside a project with `package.json` and `link` nodes to `localhost` means a
localhost project. A new design without code is HTML design; "show my app on the
canvas" is a localhost project. No `likeit/` folder or board yet? Set one up with the
**likeit-setup** skill (`likeit init`) before you design.

## The board

The board is [JSON Canvas 1.0](https://jsoncanvas.org/spec/1.0/), named after its project
(`my-app/likeit/my-app.canvas` from `likeit init`, `my-design/my-design.canvas` from New Board;
an older `likeit init` named it `likeit.canvas`). Paths are relative to the `.canvas` file.
Write it with tab indentation, as the app does.

| Node | Shown as |
|---|---|
| `file` → `.html` | Live frame, full page height (HTML design) |
| `link` → `http://localhost:<port>/…` or `127.0.0.1` | Live frame on the dev server, full page height |
| `link` → any other URL | Link card |
| `file` → `.md`, `text` | Card with rendered markdown: ```mermaid as its diagram, tables, code; ```html stays code |
| `file` → image | The image, fitted |
| `group` | Labeled area behind the nodes inside it |

- Viewport sizes: desktop 1440 × 900, tablet 768 × 1024, mobile 390 × 844. The board's
  Desktop / Tablet / Mobile buttons hide `.html` frames 1440, 768 and 390 wide too, so use
  those widths for screens.
- Frames of one page or screen side by side, 80 px apart, inside a `group` with 40 px
  padding. Groups 240 px apart. Flows left to right with edges.
- Frames in a row share one `y`. A frame is drawn as tall as its page and the board moves
  the rows below down by itself: place by the node's own height and never change `y` to
  make up for a long page.
- Notes and decisions: a text node to the left, about 440 px wide.
- Many small items (post-its, quotes, tags, research findings): `text` nodes with a
  `color`, not one `.html` file each. Every `.html` frame is a page to load and picture,
  so hundreds of them fill in slowly. `.html` frames are for screens and components.
  A frame bigger than 1440 × 2500 (a long desktop page) shows a picture unless it's one of
  the four nearest the middle of the screen at 30 % zoom or more, or the user is in it.
- Keep the user's `x`, `y`, `width` and `height` on existing nodes; put new nodes in free
  space. Touch the `.canvas` only to add, remove or connect nodes, and write the whole
  file at once (half-written JSON shows as an error). No fields beyond the spec, except
  `fromElement` on an edge.

## Edges: the user's flow

Edges are how the user means the screens to connect, and the user draws them too: from a
frame, or from an element in it (`fromElement` is that element's `data-id`):

```json
{ "id": "e7", "fromNode": "dashboard", "toNode": "budget",
  "fromElement": "kpi-budget", "label": "Budget" }
```

- Read the edges in and out of a screen before you change it: they say where its links,
  buttons and breadcrumbs lead. They are context, not a task; don't add or change links
  only because an edge exists, unless the user asks.
- Never remove or rewire the user's edges. Add your own for flows you build.

## What the user selected

In HTML design the user can select an element. When they say "this", "the selected one"
or "make it smaller", read `.design/selection.json` next to the `.canvas` file:

```json
{
  "board": "my-design.canvas",
  "file": "screens/dashboard.html",
  "id": "kpi-budget",
  "tag": "div",
  "ancestors": ["app", "main", "content", "kpi-row"],
  "source": "<div data-id=\"kpi-budget\" style=\"…\">",
  "text": "62 %",
  "edges": [
    { "from": "screens/dashboard.html", "fromElement": "kpi-budget",
      "to": "screens/budget.html", "label": "Budget" }
  ],
  "updated": "2026-10-14T11:02:13Z"
}
```

`{"selection": null}` means nothing is selected. `text` is only there for text elements.
`edges` lists the board's edges in and out of the selected element's page, by file, when
there are any. A pasted "Fix …" text has the same flow, when there is one.

## Annotations

In both ways of working the user pins annotations to elements (A, click, type a note), on the board or in a page opened in its own tab.
In its own tab an `.html` page can also be shown as Tablet (768 × 1024) or Mobile (390 × 844): a
note may be about how it looks there, so check those widths too.
They live in `.design/annotations.json` next to the `.canvas` file. "Fix the annotations",
or a pasted text that starts with "Fix … from …/.design/annotations.json" (or, from Copy
all, "Handle these annotations from …"), means: work through those annotations. A pasted
text lists the ids to handle; otherwise take every `"status": "open"` one. The `note` in
the file is the current text: the user can edit a note after copying it, so it wins over
the text in a pasted prompt. Find annotations by `id`; `n` is the number on the pin, which the
user may say ("annotation 2"). When it ends with "Use the right model for the task…", the
user has named a model per size of task in Settings: judge the size and use that model,
through a subagent when you can't switch your own. "Use <model> for this task…" names one.

```json
{ "annotations": [{
  "id": "mgq3k2a", "n": 3, "status": "open",
  "frame": "http://localhost:3000/pricing", "route": "/pricing",
  "file": "app/(marketing)/pricing/page.tsx",
  "element": {
    "selector": "body > div:nth-of-type(2) > main:nth-of-type(1) > …",
    "tag": "a", "text": "Vælg Bureau", "classes": "inline-flex h-8 …",
    "components": ["PricingPage", "PricingCard", "Card", "CardFooter", "LinkComponent"],
    "dataId": null, "at": [0.5, 0.4], "point": [812, 640]
  },
  "note": "Gør den her til den primære knap",
  "created": "2026-10-14T11:20:00Z"
}] }
```

- `frame` is the page the pin is on: an `.html` path (HTML design) or a localhost URL.
  `file` is the file behind it. How to find the element: see your way of working's file.
- When an annotation is done, run `likeit resolve <id> --reply "…"`, or re-read
  `annotations.json` and set its `"status"` to `"resolved"`, `"resolvedBy"` to `"agent"`
  and a short `"reply"`. Do it right after each fix, not at the end: the pin turns grey and
  the panel shows your reply while you work, and the next "Copy for agent" skips it.
- `"status": "working"` means an agent in watch mode has taken it (the likeit-watch skill):
  leave it to that agent.
- The reply is for the user, one to three sentences of inline markdown: what you
  changed, then anything they should know (a decision you made, something left to do,
  a side effect elsewhere). Link what the change lives in, such as a pull request or an
  issue: `[PR #42](https://github.com/…/pull/42)`. Links open in the browser.
- Unclear annotation: leave it open and put your question in `"reply"` (in watch mode the
  likeit-watch skill says otherwise).
- Keep the other fields and never delete annotations; the user does that.
- Entries without a `frame` are comments on `.md` files (they have an `anchor`); the
  board never shows them. See the likeit-docs skill.

## Checking your work

Look at the result before you hand over. Headless Chrome renders a page to a PNG. Take
every viewport in one go: each Chrome gets a profile of its own, so they run side by side.

```sh
url="file://$PWD/screens/pricing.html"   # or the localhost URL
out=$(mktemp -d)
for size in 1440,2400 768,2400 390,2400; do
  page=$url
  if [ ${size%,*} -lt 500 ]; then   # Chrome's window stops at 500 px wide: frame the page
    page="file://$out/frame.html"
    echo "<body style=\"margin:0\"><iframe src=\"$url\" style=\"border:0;width:${size%,*}px;height:${size#*,}px\"></iframe>" > "$out/frame.html"
  fi
  "/Applications/Google Chrome.app/Contents/MacOS/Google Chrome" --headless=new \
    --hide-scrollbars --window-size=$size --user-data-dir="$out/profile-$size" \
    --screenshot="$out/$size.png" "$page" &
done; wait; ls "$out"/*.png
```

With several pages, run the block once per page: each run makes its own folder, so nothing
is overwritten and nothing needs cleaning up (an `rm -rf` on a variable can stop at a
permission prompt). A missing PNG or an empty 390 one means the page didn't load, or, for
390, that the server refuses to be framed.

Read the images. The tall window shows the whole page; the node on the board stays at
viewport size. Check every viewport the board shows, not only desktop.

## Showing it

Show the user a design on its board instead of giving a path or a link:

```sh
likeit show screens/pricing.html                    # its board opens with the frame selected
likeit show screens/pricing.html --node pricing-m   # the file has more frames: say which
likeit show my-design.canvas --node dashboard       # any node, such as a live localhost frame
```

Run it when the first version is ready, and when you hand over a change the user should
look at. The app follows file changes by itself, so not after every edit. Show the frame
you mean when a file has several (desktop, mobile). If `likeit` isn't found, use
`open -a likeit "/path/to/folder/folder.canvas"`; if that fails too, the app isn't
installed: give the path.
