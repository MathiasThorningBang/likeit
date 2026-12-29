# How likeit works

- **A board is a folder.** `likeit/<repo>.canvas` ([JSON Canvas](https://jsoncanvas.org))
  lays out the screens in `screens/*.html`, styled with variables from `tokens.css`.
  Notes are markdown.
- **You and the agent edit the same files.** Double-click a frame to select an element,
  change its text in place or its styles from your tokens. likeit writes small patches
  back into the HTML, so the agent's formatting survives.
- **Point, then prompt.** The element you select is written to `.design/selection.json`,
  so "make this smaller" is enough for the agent to find it.
- **Comments the agent can close.** Press A, click an element and write what's wrong.
  Comments live in `.design/annotations.json`. Copy them for your agent, and each pin
  turns grey with a short reply when it's fixed.
- **Your Next.js app on the same canvas.** Point likeit at a Next.js project and every
  static route opens as a live frame from your dev server, with hot reload. Comments there
  carry the route, the file and the React components, so the last round lands on the
  real code.
- **Design rules next to the board.** Put a `DESIGN.md`, `MOTION.md` or `AGENTS.md`
  beside the board and the properties panel shows them, the same files your agent reads.

## Set up a project

Ask your agent in the project's folder:

> Set up likeit for this project.

The `likeit-setup` skill asks whether the design stands alone or belongs to this
codebase, runs `likeit init` and fits the folder to the project. In an existing codebase
it takes the colors, fonts and motion from the code instead of inventing a brand.

Or do the first step yourself:

```sh
likeit init   # makes ./likeit/
likeit open   # opens its board in likeit
likeit show likeit/screens/landing.html   # opens the board with that frame selected
```

```
likeit/
  <repo>.canvas     the board, named after the repo
  AGENTS.md         where an agent starts
  DESIGN.md         the design's rules
  MOTION.md         how things move
  tokens.css        colors, type, spacing, radius, easing and durations
  motion.js         entrances, with the same values as the motion tokens
  screens/          one HTML file per screen
    archive/        screens that were replaced
  assets/           images and local fonts
  docs/             plans, briefs, research and notes
```

New Board in the app (⇧⌘N) makes the same folder anywhere you like.

## Examples

Two set-up projects to open and poke at:

- [`examples/landing/likeit`](../examples/landing/likeit) is the likeit website, designed in
  likeit as plain HTML. Open `likeit.canvas`. Earlier versions are in `screens/archive/`.
- [`examples/next-demo`](../examples/next-demo) is a small Next.js app with shadcn. Run
  `pnpm install && pnpm dev` in it, then open `likeit/likeit.canvas`: its routes show as
  live frames.

`examples/why-markdown.md` and `markdown-in-numbers.html` show what likeit renders in
plain documents.
