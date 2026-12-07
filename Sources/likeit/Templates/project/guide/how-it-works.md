# How likeit works

likeit has no chat box, no model of its own and no connection to your agent. You and the
agent change the same files, and the app shows each change as it lands on disk.

```mermaid
flowchart LR
    A["Your agent<br/>in the terminal"] -- writes --> F["Files in this folder"]
    U["You<br/>in likeit"] -- edits, notes, selection --> F
    F -- shows --> U
    F -- reads --> A
```

Any agent that can read and write files works. likeit doesn't need to know which one you
use.

## What the app shows

| File | Shown as |
|---|---|
| `.md` | A formatted document you write in directly. Code blocks marked `mermaid` become diagrams, and `html` blocks become small pages with Chart.js built in |
| `.html` | A page you can click through and pin notes on |
| `.canvas` | A board of frames, cards, links and groups ([JSON Canvas](https://jsoncanvas.org)) |
| Images and SVG | The image, fitted. Click for actual size |
| `.css`, `.js`, `.json` and other code | A code editor |

On a board, an `.html` file is a live frame and a `.md` file is a card. A link to
`localhost` shows the page of your running dev server, so the real app can sit next to the
sketches.

## How you hand things to the agent

You don't type into the app to reach the agent. You leave something in a file, and the
agent reads it.

- **Edit a frame.** Select an element and change its text or style in the side panel. The
  change is written into the `.html` file.
- **Select.** The selected element is written to `.design/selection.json`. Tell your agent
  "make this smaller", and it knows what "this" is.
- **Annotate.** Press A, click an element or a passage, and write a note. Notes go into
  `.design/annotations.json`. Copy them for your agent with ⌘↵ or the panel's button, and
  paste them in the terminal. When the agent is done, the note turns grey with its reply.

Files open in likeit stay in sync with disk. A file the agent changes reloads by itself.
If you were editing it at the same time, likeit asks before it overwrites anything.

## Local only

Nothing in this folder leaves your Mac through likeit. Pages on a board and in a document
can't load anything from the internet: fonts, scripts and images must be local files in
`assets/`. Your agent might use the network, but that's between you and the agent.
