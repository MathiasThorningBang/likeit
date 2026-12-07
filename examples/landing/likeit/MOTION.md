---
name: likeit-landing-motion
description: How motion works on the likeit website (landing, download, changelog, manifesto). Read before adding or changing any transition, animation or scroll effect in design/landing/. Builds on DESIGN.md.
---

# likeit landing: motion

The site sells a calm tool, so it moves like one. Motion has two jobs here and no
others: **confirm what the visitor did**, and **show how likeit works**. Everything else
stays still. A visitor should leave remembering the product, not the animation.

Built on Emil Kowalski's rules (the `animate`, `emil-design-eng` and
`animation-performance` skills) and Apple's notes on reduced motion (`apple-design`).

## The gate

Before anything moves, answer two questions. If either has no answer, it doesn't animate.

**1. How often will a visitor see it?**

| Frequency on this site | Examples | Motion budget |
|---|---|---|
| Every interaction | Nav links, buttons, tabs, theme switch | Near-invisible feedback only, 160ms |
| Once per visit | Hero entrance, a section scrolling in | One short entrance, then still for good |
| Once, on purpose | A product demo in a mockup | The only place with room for delight |

**2. What is it for?** Name one: *feedback*, *state change*, *spatial consistency* or
*explanation* (product demos only). "It looks nice" is not on the list.

## Tokens

| Token | Value | Status | Use |
|---|---|---|---|
| `--ease-out` | `cubic-bezier(0.23, 1, 0.32, 1)` | in `tokens.css` | Every entrance, press and exit |
| `--ease-in-out` | `cubic-bezier(0.77, 0, 0.175, 1)` | in `tokens.css` | Something moving across the screen (a tab indicator, a pin traveling) |
| `ease` | built-in | | Color and background on hover only |
| `--duration-fast` | `160ms` | in `tokens.css` | Press, hover, focus-adjacent changes |
| `--duration-base` | `240ms` | in `tokens.css` | Tab panels, theme switch knob, small reveals |
| `--duration-slow` | `480ms` | in `tokens.css` | Section entrances on scroll |
| `--stagger` | `60ms` | in `tokens.css` | Between siblings that enter together |

- Never `ease-in` and never `linear` on UI. Never a curve that isn't in this table.
- Interaction stays under 300ms. Only entrances and demos may be longer.
- `motion.js` has the same values as the tokens. Change both together; the Motion tab
  in likeit warns when they differ.

## What moves, and how

### Feedback: buttons, pills, tabs

- **Press:** `transform: scale(0.97)` on `:active`, `transition: transform 160ms var(--ease-out)`.
  On every clickable pill: Download, GitHub, tabs, the install copy button.
- **Hover:** primary buttons go to `opacity: 0.86`; secondary get `--color-surface`;
  links go from muted to `--color-text`. `160ms ease` on exactly those properties.
  Always inside `@media (hover: hover) and (pointer: fine)`, so taps on a phone don't stick.
- **Focus:** the accent outline appears instantly. Never animate focus.
- **No** lift-on-hover, shadow growth or scale-up on cards. Cards are content, not buttons.

### State: tabs and theme

- **Tab panels:** the new panel fades in and rises 6px, `240ms var(--ease-out)`. The old one
  disappears at once; no crossfade, so two panels never overlap.
- **Tab rail:** the selected background changes with a transition (not keyframes), so
  clicking quickly between tabs retargets instead of restarting.
- **Theme switch:** the knob slides 22px in `240ms var(--ease-out)`. The page itself should
  change in a short crossfade instead of a hard flash: wrap the switch in
  `document.startViewTransition()` with a 200ms fade where supported, and switch
  instantly where it isn't.

### Entrances: hero and sections

- **Hero, on load, once:** the icon comes in first (exists: 700ms, from `translateY(16px)
  scale(0.85) rotate(-8deg)`). Then headline, body and buttons fade up 8px in
  `480ms var(--ease-out)` with a 60ms stagger. The app mockup follows from
  `scale(0.98)` and `opacity: 0`. Everything is settled within about 1 second.
- **Sections on scroll, once:** a section head or card row fades up 16px, `480ms
  var(--ease-out)`, when 20% of it is in view. Siblings stagger by 60ms, at most six items;
  after that they come in together.
- **Never re-run** an entrance when scrolling back. Never hold content hidden until JS
  runs: the hidden state comes from the animation (`fill: backwards`), so a page without
  JS shows everything.
- **In a frame** (a likeit board, the Next.js tab frames) entrances are skipped and the
  page shows its end state: `data-framed` on `<html>` and a check in `motion.js`.
- **Reading pages** (manifesto, changelog) get no text entrances. Paragraphs are there to be
  read, so they never move. Only their figures may enter.

### Explanation: product demos

This is where the site may spend its delight budget, because a demo explains the product
faster than a sentence. A demo plays **once** when it scrolls into view, then rests in its
final state. That final state is also what reduced motion and the static board show.

| Demo | Motion |
|---|---|
| Selection (`card-edit`, manifesto visual) | The 2px accent outline appears in 160ms, then the mono `data-id` tag fades up 4px. |
| Comment pin | Scales from `0.9` to `1` with `opacity`, `240ms var(--ease-out)`, with `transform-origin` at its square corner (bottom-left), so it lands where it points. Never from `scale(0)`. |
| Terminal | Lines appear one by one, 120ms apart, like an agent replying. No fake typing per character. |
| Manifesto visual (B) | v1–v9 enter with a 50ms stagger, then v5's outline and the pins, then the production line. About 1.2 seconds in total. |
| Next.js tabs | The screenshot panel is the demo; the tab change above is enough. |

Rules for demos:

- They tell one story in under 2 seconds and then stop. No loops, no autoplay that restarts.
- Nothing in a demo moves while the visitor is pointing at it or reading the text beside it.
- One demo plays at a time. If two come into view together, the second waits for the first.

## Never on this site

| Never | Why |
|---|---|
| Parallax, scroll-jacking, scroll-linked scrubbing | The visitor owns the scroll. |
| Loops, marquees, floating or pulsing elements | Calm product. Slow loops also trigger motion sickness. |
| Mouse-tracking tilt on screenshots | Decoration that fights the product shot. |
| Bounce or overshoot | Not on a page. Springs belong to drag gestures, and the site has none. |
| Counting-up numbers, text scramble, typing effects | Gimmicks. The words should be readable at once. |
| `transition: all` | Name the properties. |
| Animating `width`, `height`, `margin`, `padding`, `top`, `left` or `box-shadow` | Use `transform`, `opacity`, `clip-path`. |
| Animated gradients, glows, blur-in text | Off-brand, see DESIGN.md. |

## Reduced motion and transparency

Reduced motion means fewer and gentler, not none.

- `prefers-reduced-motion: reduce`: drop every `translate`, `scale` and `rotate`. Keep
  opacity fades at 200ms where they explain a state (tab panels, the theme crossfade).
  Scroll entrances and demos are skipped; the page shows the final state.
- `prefers-reduced-transparency: reduce`: the nav loses its blur and gets a solid
  `--color-bg`.
- Press feedback (`scale(0.97)`) stays: it is small, local and caused by the visitor.

## Performance

- Only `transform`, `opacity` and `clip-path` animate. Color and background only on hover.
- CSS transitions for every state in the `<style>` block. WAAPI (`element.animate()`) via
  `motion.js` for entrances and demos. No motion library.
- No `will-change` by default. Add it only to an element that measurably drops frames.
- Check at 390 px on a phone, not only in a desktop browser.

## How to add motion to a page

- States (`:hover`, `:active`, `[aria-selected]`, `[data-theme]`) go in the page's single
  `<style>` block, targeting `[data-id="…"]`, as DESIGN.md describes.
- Entrances use attributes that `motion.js` reads: `data-motion="fade-up"`,
  `"fade-in"` or `"scale-in"` on an element, `data-motion-group` on a parent to stagger
  its children, `data-motion-speed="fast|base|slow"`.
- Every new animation ships with its `prefers-reduced-motion` rule in the same commit.
- Feel-check before calling it done: play it at 4× slower in the DevTools Animations
  panel, try it with reduced motion on, and look again the next day.
