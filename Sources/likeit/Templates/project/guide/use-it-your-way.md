# Use it your way

There are no rules for how to use likeit. The app has one limit, which is what it can
show. Everything else is up to you and your agent.

Use a board for screens, or only for notes and links. Keep one big board or ten small
ones. Write plans and research as markdown documents and never draw a screen at all.
Put the folder in your project's repo, or keep it on its own.

## What this folder is

`likeit init` made this folder as a starting point, not as a format you must follow.

| File | What it's for |
|---|---|
| `<repo>.canvas` | The board, named after your repo. Rename it, add more |
| `tokens.css` | Colors, type, spacing and motion values the screens use |
| `AGENTS.md`, `DESIGN.md`, `MOTION.md` | What your agent reads before it designs |
| `screens/`, `assets/` | Pages and the files they use |
| `docs/` | Plans, briefs, research and notes, one `.md` each |
| `guide/` | These three notes. Delete them when you've read them |

Change any of it. Delete what you don't need. The app only cares whether it can show a
file, not where it is.

## What the skills do

Your agent has never seen likeit. When the app starts, it copies three skills to
`~/.claude/skills` and `~/.agents/skills`. Claude Code, Codex, OpenCode, Gemini CLI and
Cursor look for them there.

| Skill | What it teaches the agent |
|---|---|
| `likeit-setup` | Making a `likeit/` folder and filling in tokens and design rules from your brief or your code |
| `likeit-canvas` | Boards, frames, edges, selections and annotations, and how to write pages the side panel can edit |
| `likeit-docs` | What the app renders in `.md` and `.html` files, and when to use a diagram, a chart or plain text |
| `likeit-watch` | Watch mode: each annotation goes to the agent the moment you save it, and on to a subagent on the right model |

The skills describe what works in the app. They don't decide how you work. If a skill
asks for something you don't want, tell your agent, or write your own rule in
`AGENTS.md`. Your files win.
