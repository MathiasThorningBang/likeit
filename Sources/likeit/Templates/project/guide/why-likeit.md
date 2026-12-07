# Why likeit exists

likeit started as a markdown editor. I built it so I could read along while my agent
wrote. It turned into a place to design and decide together with the agent, before any
of it reaches the codebase.

## Agents work in files

Claude Code, Codex and the others read and write files on your disk. Markdown, HTML and
JSON are where they're quick and cheap. When I tested a batch of real work files, a model
spent about six times the tokens on PDFs, decks and spreadsheets as on the same content in
markdown. For decks full of images it was 15 to 30 times, and you pay that on every read.

The catch is that those files are written for the agent. Raw markdown is tiring to read,
and a folder of HTML files is not a design review. likeit shows the same files so a person
can read them, edit them and point at them. The agent keeps working in its own format.

## Iterate here, not in production

An agent can build a page in the time it takes to write the prompt. Explore that way inside
the real codebase and every round leaves something behind: a component nobody imports, a
prop for an idea you dropped, three buttons that differ by four pixels.

So the searching happens on the board. Put three headlines side by side and compare them.
Pin a note on the price. When something is settled, that and only that goes into the real
app.

> Production code should hold the decision you made, not the twenty rounds of searching it
> took to get there.

## Local, on purpose

Everything in this folder lives on your Mac. Nothing is uploaded, and there's no account.
Frames on a board can't reach the internet. Only your own `localhost` gets through, so a
dev server can show on the board.

That also means the work outlives the app. A board is [JSON Canvas](https://jsoncanvas.org),
a screen is HTML, a note is markdown. Put the folder in git next to your code, review it on
a branch, open it in any editor. If likeit disappeared tomorrow, every file would still
open.

*Mathias Bang, October 2026. The full manifesto is at
[likeit.website/manifesto](https://www.likeit.website/manifesto).*
