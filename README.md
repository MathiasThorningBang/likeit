<p align="center">
  <img src="icon/AppIcon-1024.png" alt="The likeit app icon" width="112">
</p>

<h1 align="center">likeit</h1>

<p align="center">A local canvas for you and your agents.</p>

<p align="center">
  <a href="https://github.com/MathiasThorningBang/likeit/releases/latest"><b>Download for Mac</b></a>
  &nbsp;·&nbsp;
  <a href="https://likeit.website">likeit.website</a>
  &nbsp;·&nbsp;
  <a href="https://www.linkedin.com/in/mathias-thorning-bang/">Mathias on LinkedIn</a>
</p>

<p align="center">
  <img src="docs/likeit.gif" alt="A likeit board with three web pages. Someone leaves two comments, &quot;Make the logo bigger.&quot; and &quot;Lime is a bit much. Try orange?&quot;. The agent changes the design on every page and answers &quot;Bigger. Three times bigger, to be safe.&quot;" width="100%">
</p>

Your agent writes the design as plain HTML files, and likeit shows them side by side on a board. The board is a folder in your repo, so it lives in git next to your code. You try things out there, and only the version you choose goes into the real code.

It started as a markdown editor, because I just wanted to read along while my agent was writing. Then it got a bit out of hand, and now it's where I design with my agent.

## Why not just try it out in the code?

It's tempting, but every round leaves something behind, like a component nobody imports or three buttons that are almost the same size. After twenty rounds you've moved on to a new design, and the code still has bits of the old ones in it.

On a board, the twenty rounds are just HTML files next to each other. You pick one and build that, and your codebase never hears about the other nineteen.

## It lives in your repo

```
your-project/
  app/
  components/
  likeit/       the board, the screens and your notes
```

Commit it with everything else. If someone on your team wants to see it, they pull the branch. Your notes are in there too, so you can also see why you ended up with the design you did.

## Get started

1. [Download likeit](https://github.com/MathiasThorningBang/likeit/releases/latest), drag it to Applications and open it.
2. Open your agent in your project and write "Set up likeit for this project."
3. Ask for a design. Then point at everything you don't like.

It's free, and it updates itself. You need macOS 14 or later and a Mac with Apple silicon. It works with the agent you already have, like Claude Code, Codex, OpenCode, Gemini CLI or Cursor.

## What you can do with it

- **Compare.** Put three headlines next to each other, so you don't have to remember them.
- **Comment.** Press A, click on something and write what's wrong. Your agent fixes it and answers you.
- **Change it yourself.** Double-click a headline and fix the typo. You don't need an agent for that.
- **See the real app.** If it's a Next.js project, you can put the running pages on the same board.
- **Read along.** Plans and notes in markdown open here too, with diagrams and charts.

## Your files stay on your Mac

There's no account, no cloud and no chat box, and likeit doesn't upload anything you make. It's all HTML, markdown and [JSON Canvas](https://jsoncanvas.org), so you can also open it without likeit (I hope you won't, but you can).

likeit asks once if it may count how the app is used. It's off until you say yes, and it never includes your files. Here's [what it counts](TELEMETRY.md) and [everything it does on your Mac](docs/on-your-mac.md).

## If you want to know more

- [How it works](docs/how-it-works.md), with the folder, the commands and two examples
- [Build it yourself](CONTRIBUTING.md)
- [Why I made it](https://www.likeit.website/manifesto)

Found a bug, or is something missing? [Open an issue](https://github.com/MathiasThorningBang/likeit/issues) or write to me on [LinkedIn](https://www.linkedin.com/in/mathias-thorning-bang/).

likeit is open source under the [MIT license](LICENSE). The name and the icon aren't part of that.
