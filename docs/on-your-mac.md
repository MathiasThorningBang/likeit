# What likeit does on your Mac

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
  your files or anything about your agent. [TELEMETRY.md](../TELEMETRY.md) lists every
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
  carries over. Frames still can't reach the internet. Google refuses to sign in inside
  apps like this one, and a session that only lives in localStorage stays in the window:
  frames have their own.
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
  [Files outside your project](#files-outside-your-project).

If you build without a fixed signing identity (see [`build.sh`](../build.sh)), macOS may ask for these
permissions again after each build.

## Files outside your project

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
