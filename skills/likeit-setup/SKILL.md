---
name: likeit-setup
description: Sets up likeit in a project. Runs `likeit init` to make the likeit/ design folder, then fits its tokens.css, DESIGN.md, MOTION.md and AGENTS.md to a new brief or to an existing codebase's own colors, fonts, components and motion. Use it whenever the user wants to start designing in a repo that has no likeit/ folder yet, such as "set up likeit", "likeit init", "start a design board", "I want to try some designs for this", "explore a new page before we build it". Also use it before any likeit-canvas work when likeit/ or a .canvas board is missing, rather than creating the folder by hand.
---

# Setting up likeit

likeit (the app) shows a `.canvas` board of HTML screens that the user edits while you
work in the terminal. A project gets one `likeit/` folder. Its structure always comes from
the `likeit` command; your job is the content: making the tokens and docs true to this
project.

## 1. Find out what this is

Look before you ask:

- An existing codebase: `package.json`, a framework (`next.config.*`, `vite.config.*`),
  Tailwind (`tailwind.config.*`, or `@theme` in a global CSS file), CSS custom properties
  (`:root { --… }`), fonts (`next/font`, `@font-face`, font files), a component library
  (`components/ui/`, shadcn's `components.json`), motion (`motion`/`framer-motion`, GSAP,
  CSS transitions and keyframes).
- A standalone design: an empty or non-code folder.

Then ask the user, in one go (use AskUserQuestion when you have it):

- Is the design standalone, or for this codebase? Say what you found.
- A short brief: what is designed, for whom, and anything already decided (brand color,
  fonts, tone). In a codebase, ask only what the code can't tell you.

Already a `likeit/` folder? Don't run init. Read what's there and only fill in what's
still marked *To fill in*.

## 2. Make the folder

From the project root:

```sh
likeit init
```

If `likeit` isn't found (a shell without `~/.local/bin` on its PATH), use the full path:
`/Applications/likeit.app/Contents/Resources/likeit_likeit.bundle/Contents/Resources/Templates/bin/likeit init`.
If neither exists, the app isn't installed: tell the user to install likeit first.

It makes:

```
likeit/
  <repo>.canvas     the board, named after the repo, with a brief note on the left
  AGENTS.md         where an agent starts
  DESIGN.md         sections marked "To fill in"
  MOTION.md         calm defaults, to replace with the product's own
  tokens.css        the token names the app's editor knows, with neutral values
  motion.js         duration, ease, stagger and effects (the Motion tab reads them)
  assets/
  docs/             plans, briefs, research and notes, one .md each
  guide/            what likeit is, why, and that the folder has no fixed rules
  screens/
    archive/        replaced screens, off the board
  .gitignore        ignores .design/selection.json
```

## 3. Fill it in

Keep every token **name** in `tokens.css`; the app's properties panel and the
likeit-canvas skill rely on them. Change values, and add tokens only for values that
repeat and have no fitting name.

### Standalone

- `tokens.css`: accent (and its hover and on-accent), fonts, radius scale, from the brief.
  Fonts must be local files in `assets/` with an `@font-face`, or system fonts.
- `DESIGN.md`: fill every *To fill in* section from the brief. Short and concrete.
- `MOTION.md` and `motion.js`: keep the defaults unless the brief asks for something else.

### In an existing codebase

Choose how `tokens.css` gets the product's values, and write the choice in DESIGN.md's
*Source* section:

| The product's tokens are | Then |
|---|---|
| Plain CSS custom properties in a file that works without a build | **Import** it: `@import "../path/to/theme.css";` at the top of `tokens.css`, and set likeit's names to their variables: `--color-accent: var(--primary);` |
| Tailwind (`@theme`, a config), CSS-in-JS, Sass, or anything that needs a build | **Copy** the resolved values into `tokens.css`, and say in DESIGN.md which file they come from, so they can be synced again |

Frames load over the app's local `mdfile://` scheme with no network, so an import must be a relative path to a
local file, and that file must not import anything remote. When unsure, copy.

Then:

- Colors: map the product's roles to likeit's names (background → `--color-bg`, card →
  `--color-surface`, foreground → `--color-text`, muted foreground → `--color-text-muted`,
  border → `--color-line`, primary → `--color-accent`). Dark values go in the dark block.
- Fonts: the product's font files copied into `assets/` (or linked from where they are)
  with `@font-face` in `tokens.css`. No Google Fonts URLs.
- `DESIGN.md`: describe the product as built: its components (name the real ones, such
  as `Button` in `components/ui/button.tsx`) with their looks and states, layout widths,
  copy tone from the real UI text. Rules you infer are marked as inferred.
- `MOTION.md` and `motion.js`: the durations and easings the product actually uses, from
  its transitions, keyframes and motion library config. If it has none, keep the defaults
  and say so. Keep `motion.js` and the `--duration-*` and `--ease-*` tokens equal.
- `AGENTS.md`: fill in what is designed here, and add a line on how the design relates to
  the code (e.g. "screens mirror `app/(marketing)`; the code is the source of truth").

## 4. Hand over

- Replace the board's brief note with the real brief (keep its `x`, `y`, `width`, `height`).
- Open the board: `likeit open` (or `open -a likeit "likeit/<repo>.canvas"`).
- Tell the user, briefly: standalone or codebase, import or copy and from where, what you
  inferred and what they should check (colors in dark mode, fonts, motion values).

From here on, design work follows the **likeit-canvas** skill.
