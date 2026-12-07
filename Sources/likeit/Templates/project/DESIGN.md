# Design

How this design works, so agents and people can follow it. Read before any visual
change. The values live in [tokens.css](tokens.css); this file says how to use them.

> **To fill in:** every section marked *To fill in* is written when likeit is set up:
> from the brief for a new design, or from the existing product's code and UI.

## Source

*To fill in.* A new design, or the codebase it follows: where its theme, fonts and
components live, and whether `tokens.css` imports that CSS or copies its values. If it
copies, say how to sync them again.

## Priority order

*To fill in.* What wins when rules collide, most important first. For example:
readability, then the brand, then density.

## Colors

*To fill in.* What each color token is for: background and surfaces, text levels, lines,
the accent and when it may be used, status colors. Dark mode follows the same names.

## Typography

*To fill in.* Fonts, the type scale in use (`--text-*`), weights, line heights.

## Spacing, radius, elevation

*To fill in.* The spacing rhythm (`--space-*`), which radius goes where, when a shadow is
allowed.

## Layout

*To fill in.* Max widths, page padding, columns, how layouts adapt from 1440 to 390 px.

## Components

*To fill in.* Buttons, inputs, cards, navigation and other recurring parts: their look,
their states and the `data-id` names they use. In an existing codebase, name the
components they mirror.

## Copy

*To fill in.* Language, tone, words to use and avoid, how buttons and headings are phrased.

## Do and don't

*To fill in.* A short list of things that keep the design right, and the mistakes to avoid.

## How pages are written

Pages are plain HTML in `screens/`, one screen per file, following the likeit-canvas
skill: `data-id` on every element the user may select, inline styles with tokens,
flexbox layout, one `<style>` block for states. Screens that are replaced move to
`screens/archive/` and leave the board.
