---
name: likeit-landing-design
description: Design system for the likeit website (landing, download, changelog, manifesto). Read before adding or changing a page in design/landing/. Covers concept, tokens, layout, components, imagery, motion, copy and the rules for how pages are written.
---

# likeit landing: design

The likeit website looks like the app it sells: a quiet canvas with a dot grid, the
product shown as it really is, and very little else. Every page should feel like a
board you could open in likeit. Calm, editorial, product-first, near-monochrome.

Source of truth for values is `tokens.css`. This file says how to use them.

## Priority order

When rules pull in different directions, decide in this order:

1. **Show the real product.** A screenshot of the app, an HTML mockup of a real feature
   or a real file name beats any illustration or claim.
2. **Keep it monochrome.** Blue appears only where the app itself would mark something.
3. **One action per screen.** Download for Mac is the primary action everywhere.
4. **Readable before clever.** Body text at 16px or more, short paragraphs, plain words.
5. **Both themes, both widths.** Every page works in light and dark, at 1440 and 390 px.

## Colors

Near-monochrome. Ink on paper in light, paper on ink in dark. Never write a hex value in
a page; always `var(--color-…)`.

| Token | Light | Dark | Use |
|---|---|---|---|
| `--color-bg` | `#FAFAF9` | `#0B0B0B` | Page background, under the dot grid |
| `--color-surface` | `#F3F3F1` | `#141414` | Insets: card visuals, tab rails, placeholder frames |
| `--color-surface-raised` | `#FFFFFF` | `#191919` | Cards, panels, secondary buttons |
| `--color-text` | `#0A0A0A` | `#F2F2F0` | Headings, emphasis, the last sentence of a section |
| `--color-text-muted` | `#55554F` | `#A3A39E` | Body text, nav links |
| `--color-text-subtle` | `#8B8B85` | `#6F6F6B` | Labels, captions, credits, section numbers |
| `--color-line` | `#E6E6E2` | `#262626` | Every border and divider, 1px |
| `--color-grid` | `#D9D9D4` | `#232323` | The dot grid |
| `--color-ink` / `--color-on-ink` | `#0A0A0A` / `#FAFAF9` | inverted | Primary button |
| `--color-accent` | `#2F6BFF` | `#5B8CFF` | Selection outlines, comment pins, the logo mark, focus rings |
| `--color-terminal` | `#0F0F0F` | `#050505` | Terminal windows in mockups |
| `--color-success` / `--color-danger` | green / red | lighter | Only inside mockups (imports, diffs), never as decoration |

**Accent rule:** the blue is the app's selection color. Use it for a selected frame, a
`data-id` tag, a comment pin, the chosen item in a list, the logo and focus outlines.
Not for buttons, headings, links or backgrounds.

## Typography

Three families, all local in `assets/fonts/`.

| Role | Token | Family | Settings |
|---|---|---|---|
| Display: H1, H2, quotes | `--font-display` | Instrument Serif 400 | `--leading-display` (1.02) or `--leading-tight`, `--tracking-display` (-0.025em) |
| Body and UI | `--font-sans` | Instrument Sans 400/500/600 | `--leading-normal` (1.55) |
| Labels, file names, code | `--font-mono` | system mono (SF Mono) | `--text-xs` or `--text-sm` |
| Wordmark only | `--font-geist` | Geist 600 | `letter-spacing: -0.05em` |

| Element | Size | Notes |
|---|---|---|
| Hero H1 | `--text-8xl` (96) | `--text-5xl` under 720 px |
| Page H1 | `--text-7xl` (76) | Changelog, manifesto |
| Section H2 | `--text-6xl` (60) or `--text-5xl` (48) | `--text-4xl` under 720 px |
| Card title (H3) | `--text-lg`, weight 600 | Sans, `--tracking-tight` |
| Lede | `--text-xl` | Muted |
| Body | `--text-lg` in reading columns, `--text-base` in cards | Never below 16px |
| Label / eyebrow | `--text-xs` mono, uppercase | Subtle, or accent when it names a product area |

- Display headings are always weight 400. Emphasis in a heading is one word in
  `<em>` (Instrument Serif italic): "your *agents*", "the *decision*".
- Nothing below 12px. Labels are the only text at 12–14px.

## Spacing, radius, elevation

- **Spacing:** 4px steps, `--space-1` … `--space-24`. Sections use `--space-24` top and
  bottom, `--space-12` between a section's head and its content, `--space-4` between cards.
- **Radius:** `--radius-full` for buttons, pills and tabs. `--radius-xl` (16) for cards
  and panels. `--radius-lg` (12) for insets inside a card and terminals. `--radius-sm`
  for small frames and tags.
- **Elevation:** flat by default. `--shadow-sm` on cards that sit on the grid,
  `--shadow-md` on floating UI inside a mockup (pickers, popovers), `--shadow-lg` only
  for the app window and terminals in the hero.

## Layout

- **Background:** the canvas dot grid on the page wrapper:
  `radial-gradient(circle, var(--color-grid) 1px, transparent 1.2px)`, `24px 24px`.
- **Widths:** content `max-width: 1120px`. Long reading text `760px`. Figures inside a
  reading page `1008px`. Hero body `600px`.
- **Gutters:** `--space-6` left and right at every width.
- **Alignment:** marketing sections are centered (hero, section heads, final CTA).
  Reading pages (manifesto, changelog) are left-aligned in a single column.
- **Sections** are separated by space, or by a 1px `--color-line` top border in reading pages.
  Number reading sections `01`, `02` … in mono subtle above the H2.
- Flexbox only, `flex-wrap: wrap` with `flex: 1 1 <min>` for card rows. CSS grid only
  where a page already uses it (nav, changelog).

## Components

**Nav.** Sticky, 64px, `color-mix(in srgb, var(--color-bg) 72%, transparent)` with
`backdrop-filter: blur(16px) saturate(180%)` and a bottom line. Three columns: logo left,
links center (Features, Manifesto, Changelog), actions right (GitHub pill, theme switch,
Download). The header is copied into every page; change it in all of them.

**Buttons.** Two kinds, both pills.

| | Height | Style |
|---|---|---|
| Primary | 44px (36px in nav) | `--color-ink` background, `--color-on-ink` text, weight 500 |
| Secondary | same | `--color-surface-raised`, 1px `--color-line` border, `--color-text` |

Hover: opacity 0.86 (primary) or `--color-surface` background (secondary), only on
`(hover: hover) and (pointer: fine)`. Active: `scale(0.97)`. Focus: 2px accent outline,
offset 2px.

**Cards.** `--color-surface-raised`, 1px line, `--radius-xl`, `--space-6` padding,
`--space-5` gap. A feature card is a visual inset (`--color-surface`, `--radius-lg`) on
top, then title and one or two sentences. No icons in circles, no nested cards.

**Labels.** Mono, uppercase, `--text-xs`, separated by ` · `:
`ON THE BOARD · 9 ROUNDS · 3 COMMENTS`. They name the place or file, not a mood.

**Tabs.** A pill rail on `--color-surface`; the selected tab gets `--color-surface-raised`
and `--shadow-sm`. Panels use `hidden`, with `[hidden] { display: none !important }`.

**Terminal.** `--color-terminal`, `--radius-lg`, `--shadow-lg`, mono text in
`--color-terminal-text`. Show a real command and a short, believable agent reply.

**Mockups of the app.** Built in HTML, not drawn: frames are `--color-surface` boxes with
grey bars for headline, text and button; the selected one has a 2px accent border and a
mono `data-id` or file tag above it; comment pins are 18px accent circles with one square
corner (`border-radius: full full full 0`).

**Quote.** Instrument Serif italic, `--text-4xl`, 2px line on the left.

**Footer.** Logo left; GitHub, LinkedIn, Manifesto, Changelog, Privacy, Contact right,
`--text-sm` muted.

## Imagery

- **Paintings behind product shots.** Danish Golden Age skies and seas from SMK (public
  domain): Eckersberg, Købke, Lundbye. They sit behind the app screenshot or mockup in a
  `--radius-xl` stage, never alone.
- **Always credit** under the image, `--text-xs` subtle, right-aligned:
  "Behind it: C.W. Eckersberg, *Title*, 1826. SMK, public domain." with a link to SMK.
- **App screenshots** are real window captures (`assets/app-*.jpg`). Feature visuals are
  HTML mockups using the tokens, so they follow the theme.
- **Icon:** the blue comment pin with two lines (`assets/names/likeit-icon-*.svg`). The
  inline SVG mark in nav and footer uses `--color-accent`.
- No stock photos, no 3D, no gradients, no glows, no emoji.

## Motion

Default to stillness. Motion only confirms an action or brings one thing in. The full
rules, demos included, are in [MOTION.md](MOTION.md).

- Easing `--ease-out` (`cubic-bezier(0.23, 1, 0.32, 1)`).
- Press: `scale(0.97)`, 160ms. Tab panels: fade and 6px rise, 240ms. Hero icon: one entrance, 700ms.
- Theme switch knob: 240ms slide.
- Every animation has a `prefers-reduced-motion: reduce` fallback with none.

## Copy

- English, short sentences, first person in the manifesto, "you" everywhere else.
- Concrete over clever: name the file, the key, the agent ("Copy for agent", "`.design/selection.json`",
  "Claude Code or Codex").
- No em dashes. Use a period, a colon or ` · ` in labels.
- Claims must be true of the app today. If a feature is half-built, leave it out.
- Copy is a draft until Mathias has read it.

## Do and don't

**Do**

- Put the product on screen in every section.
- Use the accent once per visual, where the eye should land.
- Let the last sentence of a reading section carry the point, in `--color-text`.
- Check every page in light and dark, at 1440 and 390 px.

**Don't**

- Color buttons, links or headings blue.
- Add gradients, glows, blurred blobs or decorative illustrations.
- Use badges, icons in circles or cards inside cards.
- Bold display headings, or set body text in the serif.
- Hardcode hex, px font sizes or shadows in a page.

## How pages are written

Pages are likeit HTML frames, so the app can edit them (see the `likeit-canvas` skill):

- One page per file in `screens/`, linking `../tokens.css`.
- `data-id` on every element, kebab-case, stable. Never rename one.
- Design properties inline with tokens. One `<style>` block in `<head>` only for hover,
  focus, active, animation, `[data-theme]` and the `@media (max-width: 720px)` rules.
- Theme: `tokens.css` follows the system unless `<html data-theme>` is set; the nav switch
  stores the choice in `localStorage.theme`.
- New page: copy header and footer from `changelog.html`, add the page to the nav and
  footer of every page, and add a frame to `likeit.canvas`.
