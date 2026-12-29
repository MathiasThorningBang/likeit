# Motion

How things move in this design. Read before adding or changing a transition, animation
or scroll effect. Builds on [DESIGN.md](DESIGN.md).

The app is a tool people sit in all day, so almost nothing moves. The values come from
what is built: `HomeView.motion` (`timingCurve(0.23, 1, 0.32, 1, duration: 0.2)`),
the SwiftUI `.easeOut(duration: 0.1…0.18)` on hovers and toggles, and the 150 ms
`--ease-out` transitions on menus and toasts in `Web/` and `screens/`. `--duration-slow`
and the entrance rules below are the template's defaults: the app has no scroll
entrances, so they only matter for a screen that explains something.

## The gate

Before anything moves, answer two questions. If either has no answer, it doesn't animate.

**1. How often will someone see it?**

| Frequency | Examples | Motion budget |
|---|---|---|
| Every interaction | Buttons, links, tabs, toggles | Near-invisible feedback, `--duration-fast` |
| Once per visit | A hero or section entrance | One short entrance, then still |
| Once, on purpose | A product demo, an onboarding moment | The only place with room for delight |

**2. What is it for?** Name one: *feedback*, *state change*, *spatial consistency* or
*explanation*. "It looks nice" is not on the list.

## Tokens

| Token | Value | Use |
|---|---|---|
| `--ease-out` | `cubic-bezier(0.23, 1, 0.32, 1)` | Entrances, presses, exits |
| `--ease-in-out` | `cubic-bezier(0.77, 0, 0.175, 1)` | Something moving across the screen |
| `--duration-fast` | `150ms` | Press, hover, menus, toasts (`menu-in`) |
| `--duration-base` | `200ms` | Home cards on hover (`HomeView.motion`), small reveals |
| `--duration-slow` | `480ms` | Entrances on scroll |
| `--stagger` | `60ms` | Between siblings that enter together |

- Never `ease-in` and never `linear` on UI. The one exception is a loading spinner
  (`upd-spin`, 800 ms linear), which only turns while an update downloads.
- Interaction stays under 300ms. Only entrances and demos may be longer.
- Enter from `scale(0.95)` and `opacity: 0`, never from `scale(0)`.
- [motion.js](motion.js) has the same values as these tokens in [tokens.css](tokens.css).
  Change both together; the Motion tab in likeit warns when they differ.

## What moves

- **Press:** `transform: scale(0.97)` on `:active`, `transition: transform var(--duration-fast) var(--ease-out)`.
- **Hover:** color, background or opacity only, inside `@media (hover: hover) and (pointer: fine)`.
- **Focus:** appears instantly. Never animate focus.
- **Entrances:** fade up 16px in `--duration-slow`, once, when 20% is in view. Siblings
  stagger, at most six. Never re-run when scrolling back.

- **An `.html` tab's size (Desktop, Tablet, Mobile):** the frame moves to its new size in 280 ms on
  the sidebar's curve (`cubic-bezier(0.32, 0.72, 0, 1)`) while a picture of the old page fades over
  the new one, laid out once. Reduced motion keeps the fade only (`PageTabView`).

## Never

- `transition: all`. Name the properties.
- Animating `width`, `height`, `margin`, `padding`, `top`, `left` or `box-shadow`. Use
  `transform`, `opacity` and `clip-path`.

## Reduced motion

`prefers-reduced-motion: reduce` drops every translate, scale and rotate and skips
entrances; the page shows its final state. Opacity fades that explain a state may stay.
Every new animation ships with its reduced-motion rule.

## How to add motion to a page

- States (`:hover`, `:active`, `:focus-visible`, `:disabled`) go in the page's one `<style>` block,
  targeting `[data-id="…"]`.
- Entrances use the attributes [motion.js](motion.js) reads: `data-motion="fade-up"`,
  `"fade-in"` or `"scale-in"`, `data-motion-group` on a parent to stagger its children,
  `data-motion-speed="fast|base|slow"`.
- On a likeit board entrances are skipped, so frames show the final state.
