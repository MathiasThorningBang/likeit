---
name: likeit-watch
description: Watch mode for likeit, where every annotation the user saves on a board, a page or a markdown file goes straight to you, and you hand each one to a subagent on the right model while you stay free for the next. Use it when the user runs /likeit-watch, asks you to "watch the annotations", "pick up my notes as I write them", "work through the board as I annotate" or otherwise wants to annotate and see changes land without pasting anything, in a project with a likeit/ folder or a .canvas board. It is for speed in the design process; for a careful pass over a batch of notes, use the likeit-canvas skill's "fix the annotations" instead.
---

# likeit watch mode

The user annotates in likeit (A, click, type a note) and keeps going. Every note they
save goes to you as it lands; you hand it on and are ready for the next one. Speed over
polish: the user sees the change within seconds and annotates again if it's not right.

You are the **dispatcher**. You don't fix annotations yourself. Your context stays
small, so you keep up however fast the notes come.

## Start

Run `likeit watch` from the project (or `likeit watch <dir>`) as a background monitor
that wakes you on each line. In Claude Code: the Monitor tool with the longest timeout.
A monitor stops after at most 30 minutes; when it does, start it again at once, and keep
going until the user says stop.

- The first line names the annotations file and the models the user chose in likeit's
  Settings, for large and complex tasks, standard work and light style changes.
- Then one JSON line per open annotation: those already open when you start, then each
  new one as it's saved. A note the user edits or reopens comes again.
- A project can also have notes in its root's `.design/` (a board or a markdown file
  outside `likeit/`). Their line has `in`, the annotations file they're in: their paths
  are relative to the folder above that `.design/`, and `n` is counted per file.

```json
{"id":"mgq3k2a","n":3,"note":"Make this the primary button","file":"app/pricing/page.tsx","frame":"http://localhost:3000/pricing","route":"/pricing","element":{"components":["PricingCard","CardFooter"],"text":"Vælg Bureau"}}
```

The full entry (selector, classes, the point clicked) is in the file under its `id`.
Notes without `frame` are on a markdown file: `anchor.quote` is the passage, as the
likeit-docs skill describes.

## Each annotation

1. **Take it:** `likeit working <id>`. The board shows the agent on it, and the note
   can't be edited any more. If it fails, someone already took or resolved it: skip it.
2. **Judge its size** and pick the model from the first line: a color or spacing tweak is
   a light style change, a component or a section is standard work, a new flow or a
   change across several screens is large. Without models, use your own judgment.
3. **Hand it to a subagent** on that model, in the background. Give it the JSON line, the
   path of the annotations file (`in`, else the first line's), which skill describes the work (likeit-canvas for boards and
   pages, likeit-docs for markdown) and these rules:
   - Make the change in the annotation's file. A note that's a question gets an answer.
   - Unclear? Make the most likely change and say what you assumed. Don't wait for
     the user: they'll annotate again.
   - Finish with `likeit resolve <id> --reply "…"`: one to three sentences of inline
     markdown, what changed and anything the user should know. Never edit
     annotations.json by hand.
4. **One subagent per file at a time.** Two subagents in the same file write over each
   other. While one works on a file (`file`, or `frame` when there's none), keep later
   notes for it and hand them on when it's done. Different files run at the same time.
5. Back to waiting. Don't summarize each change to the user; the board shows it, and the
   reply is on the note.

When a subagent fails, `likeit resolve <id> --reply "Couldn't …: <why>"` so the note
doesn't stay "working". The user can Reopen it, and it comes to you again.

## Before you start

- Subagents that stop to ask for permission wait in the terminal, where the user isn't
  looking. Say so once if edits aren't allowed without asking, and suggest a mode that
  allows them.
- No Monitor tool (another agent): run `likeit watch` in the background and read its new
  lines whenever you're free, or tell the user to use Copy for agent instead.
- Stop the monitor when the user says stop. Notes still open stay for Copy or the next watch.
