# likeit

**Make the mess on the board. Ship the decision.**

likeit is a local canvas for you and your coding agent. Your agent writes screens as
HTML files on your disk. likeit shows them live, side by side on a board, where you can
select, edit and pin comments on them. When a design is settled, only that version goes
into your real codebase.

It runs on your Mac. There is no account, no cloud and no chat box. Claude Code, Codex
or whatever agent you already use stays in your terminal, and the app follows the
files it changes.

## Why

Agents work in files. They read and write markdown, HTML and JSON quickly and
cheaply, and they don't open Figma. The trouble is that those files are written for
the agent. Raw markdown is tiring to read, and a folder of HTML files is not a design
review. likeit shows the same files so a person can read them, edit them and point at
them.

Generating a design is cheap now. Iterating on it inside a production codebase isn't.
Every round leaves something behind: a component nobody imports, a prop for an idea you
dropped, three buttons that differ by four pixels. Twenty iterations later the design
has moved on and the code still carries all twenty. On a board, the nine rounds of a
hero stay HTML files next to each other, and only the one you chose gets built.

Looking good is the easy part. A sign-up form can look finished and still ask for
things nobody has at hand. You only catch that if someone stops and looks before it
ships. likeit is the place to do that, together with the agent.

The full argument is in the [manifesto](https://www.likeit.website/manifesto).

## How it works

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

## What it holds on to

- **Your Mac, your files.** No file, file name or content is uploaded. Frames can't reach
  the internet; only your own localhost gets through. On its own, likeit makes the update
  check and, if you said yes, sends usage data. Both are described below.
- **Formats that outlive the app.** A board is JSON Canvas, a screen is HTML, a note is
  markdown. If likeit disappeared tomorrow, every file would still open.
- **Bring your own agent.** likeit has no model of its own.

## What it does on your Mac

Besides the files you open, this is everything likeit touches, and why.

- **The update check.** It's a plain GET with no body. likeit adds no ID and no data
  about you or your files. The server sees your IP address, your language and a
  User-Agent, which differs by build (below). As a browser would, likeit sends back a
  cookie the server has set; likeit.website and the download from GitHub set none when
  this was checked.
  - A downloaded app uses [Sparkle](https://sparkle-project.org). At launch and once a day it
    fetches `https://www.likeit.website/appcast.xml`. A newer version is downloaded from GitHub in
    the background, checked against likeit's signing key and installed when you quit, and
    a small notice says so. Turn off Settings › About › Update automatically, and nothing
    is downloaded until you click Update. Sparkle's system profile is off. The
    User-Agent, to likeit.website and to GitHub alike, holds likeit's and Sparkle's
    version (`likeit/1.4.2 Sparkle/2.11.1`), not macOS's.
  - An app you built from a clone fetches `https://www.likeit.website/latest.json` at
    launch and every 24 hours. If there's a newer version, a small notice offers Update.
    Click it, and likeit fetches from the clone's origin, fast-forwards to the release
    tag, runs `./build.sh` and relaunches. It only does that on `main` with no
    uncommitted changes. The User-Agent is macOS's default: likeit's build number and
    the versions of CFNetwork and Darwin (`likeit/7 CFNetwork/… Darwin/…`), which give
    away your macOS version.
- **Usage data, if you say yes.** likeit asks once whether it may count how the app is
  used: that it was opened, which parts you use and what kinds of files you open. It's
  off until you say yes, and Settings › Usage data changes it. Events go to PostHog
  (EU cloud) with a random ID for the install, and never hold file names, anything in
  your files or anything about your agent. [TELEMETRY.md](TELEMETRY.md) lists every
  event.
- **Your dev server.** The home screen sends a HEAD request to `http://localhost:<port>/`
  for each Next.js project it lists, to show whether its dev server is running. Live
  frames load their pages from that server. Neither leaves your Mac.
- **The sign-in window.** ▾ on a live page › Sign in… opens your app's page in a small
  window that works like a browser: unlike everything else that shows a page of yours in
  likeit, it may use the internet, so it can reach the service your app signs in with. The
  title shows the host you're on. Only you can open it, the pages in it get nothing of
  likeit's (no way into the app, no files) and likeit never reads what you type. The
  window has website data of its own, apart from your frames', so nothing a page starts
  there can lend a frame its internet access. Your app's cookies (those of `localhost` or
  `127.0.0.1`, never the login service's) are copied into the window when it opens, and
  what you changed there is copied back to the frames when it closes, so signing in or out
  carries over. Frames
  still can't reach the internet. Google refuses to sign in inside apps like this one, and a session
  that only lives in localStorage stays in the window: frames have their own.
- **The page open in your browser.** On a board with live frames, while it's the tab in
  front, likeit asks Chrome, Safari, Arc, Brave and Edge for the URL of each window's
  front tab, about once a second. A frame showing the same page gets an "In browser"
  highlight, so you can tell which screen you're looking at. Only browsers that are
  already running are asked, and the URLs stay in the app. This goes through
  AppleScript, so macOS asks once per browser whether likeit may control it. Click
  Don't Allow to say no: the highlight just won't show for that browser. You can change
  your answer in System Settings › Privacy & Security › Automation. There's no switch
  for it in likeit yet.
- **Images in markdown.** A markdown file can link an image on the web. The editor shows
  it, so opening that file fetches the image, as any markdown viewer would.
- **Protected folders.** The first time likeit opens a file in Desktop, Documents or
  Downloads, macOS asks whether it may. It only reads the files you open and the
  folders of your projects.
- **Files outside your project.** The skills and the `likeit` command, listed under
  [Install](#install).

If you build without a fixed signing identity (see `build.sh`), macOS may ask for these
permissions again after each build.

## Install

Download the DMG from the
[latest release](https://github.com/MathiasThorningBang/likeit/releases/latest), open it and
drag likeit to Applications. It needs macOS 14 or later and a Mac with Apple silicon.

Or build it yourself. That needs Swift 6 (the Xcode Command Line Tools:
`xcode-select --install`).

```sh
git clone https://github.com/MathiasThorningBang/likeit ~/Developer/likeit
cd ~/Developer/likeit
./build.sh   # builds and installs /Applications/likeit.app
open -a likeit
```

The first time it starts, and after each update, likeit installs what your agent needs:

| What | Where | For |
|---|---|---|
| Skills: `likeit-setup`, `likeit-canvas`, `likeit-docs`, `likeit-watch` | `~/.claude/skills` and `~/.agents/skills` | Claude Code, Codex, OpenCode, Gemini CLI, Cursor |
| The `likeit` command | `~/.local/bin/likeit` | You and your agent in the terminal |

`likeit-setup` sets up a project, `likeit-canvas` covers boards, screens, selections and
comments, `likeit-docs` covers the markdown, mermaid diagrams and charts the app
renders, and `likeit-watch` hands each annotation to the agent the moment you save it. If your agent loads skills from another folder, copy them there from
`~/.agents/skills`. If it has no skills at all, the `AGENTS.md` that `likeit init` writes
points it at the same files.

`~/.local/bin` has to be on your `PATH` to run `likeit` by name. Settings › About shows
when it isn't.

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

- [`examples/landing/likeit`](examples/landing/likeit) is the likeit website, designed in
  likeit as plain HTML. Open `likeit.canvas`. Earlier versions are in `screens/archive/`.
- [`examples/next-demo`](examples/next-demo) is a small Next.js app with shadcn. Run
  `pnpm install && pnpm dev` in it, then open `likeit/likeit.canvas`: its routes show as
  live frames.

`examples/why-markdown.md` and `markdown-in-numbers.html` show what likeit renders in
plain documents.

## Build

Changes in `editor/src/` need a bundle rebuild before `./build.sh`:
`cd editor && node build.mjs` (install its dependencies once with `pnpm dlx npm@10 ci`).
The built bundles, `Sources/likeit/Web/*.bundle.js`, are in the repo because `build.sh`
doesn't run the JS build, so building the app needs only the Xcode tools. On a fresh
clone, run `swift build` once before `node build.mjs`: the script copies Sparkle's
license from its checkout into `THIRD_PARTY_NOTICES.md`.

`./build.sh --dev` is for trying a change: a debug build, which compiles three to five times faster,
then it quits likeit, installs the new build and opens it. Judge a board's speed on a build
without it.

likeit is early. The app started as a fork of
[markdown-editor](https://github.com/MathiasThorningBang/markdown-editor) and had the working
name LocalCanvas.

## License

MIT

The name likeit and its icon aren't covered by the MIT license.
