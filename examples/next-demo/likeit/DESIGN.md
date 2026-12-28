# Design

How this design works, so agents and people can follow it. Read before any visual
change. The values live in [tokens.css](tokens.css); this file says how to use them.

## Source

The design is the code. Theme: `app/globals.css` (Tailwind v4 `@theme`, shadcn/ui
variables, neutral base, `--radius: 0.625rem`). Components: `components/` and
`components/ui/`. Pages: `app/`. The code is the source of truth. HTML screens on this
board are for trying ideas before they become code.

`tokens.css` does not import that CSS, because it needs a build step. It copies the
resolved values. To sync, copy `:root` and `.dark` from `app/globals.css` with this mapping:

| shadcn variable | tokens.css |
|---|---|
| `--background` | `--color-bg` |
| `--muted` | `--color-surface` |
| `--card` | `--color-surface-raised` |
| `--foreground` | `--color-text` |
| `--muted-foreground` | `--color-text-muted` |
| `--border` | `--color-line` |
| `--primary` | `--color-accent` |
| `--primary-foreground` | `--color-on-accent` |
| `--destructive` | `--color-danger` |

The values stay in oklch. Three tokens have no shadcn variable and are derived:
`--color-text-subtle` is `--ring`'s grey, `--color-accent-hover` is `--primary` at 80 %
(the button's hover) and `--color-success`/`--color-warning` keep likeit's defaults,
since the app has no green or yellow (leave them unused until a screen needs them).
Radius follows the Tailwind scale: `--radius-sm` 6px, `--radius-md` 8px, `--radius-lg`
10px, `--radius-xl` 14px.

Fonts: Geist loads through `next/font/google` in `app/layout.tsx`. In tokens.css the
fonts are named "Geist" and "Geist Mono" with system fallbacks. No font files are in
`assets/` yet.

## Priority order

Inferred from the code, not written down by the team:

1. Readable Danish copy at the sizes in Typography.
2. shadcn components and theme variables over custom styles.
3. Density: room for tables and numbers without crowding.

## Colors

Neutral scale, no brand hue. Values from `app/globals.css`, oklch.

| Token | Light | Dark | Used for |
|---|---|---|---|
| `--background` | `oklch(1 0 0)` | `oklch(0.145 0 0)` | Page, outline button |
| `--foreground` | `oklch(0.145 0 0)` | `oklch(0.985 0 0)` | Text, headings |
| `--card` | `oklch(1 0 0)` | `oklch(0.205 0 0)` | Card surface |
| `--muted` | `oklch(0.97 0 0)` | `oklch(0.269 0 0)` | Hover fill, tab list, card footer (50%) |
| `--muted-foreground` | `oklch(0.556 0 0)` | `oklch(0.708 0 0)` | Descriptions, secondary text, placeholders |
| `--border` | `oklch(0.922 0 0)` | `oklch(1 0 0 / 10%)` | Dividers, table rows |
| `--input` | `oklch(0.922 0 0)` | `oklch(1 0 0 / 15%)` | Input border, switch off track |
| `--primary` | `oklch(0.205 0 0)` | `oklch(0.922 0 0)` | Default button, checked switch, default badge |
| `--primary-foreground` | `oklch(0.985 0 0)` | `oklch(0.205 0 0)` | Text on primary |
| `--destructive` | `oklch(0.577 0.245 27.325)` | `oklch(0.704 0.191 22.216)` | Over budget badge, invalid input |
| `--ring` | `oklch(0.708 0 0)` | `oklch(0.556 0 0)` | Focus ring at 50% |

- The accent is `--primary`: near-black in light mode, near-white in dark mode. The
  primary button inverts with the theme. Pricing check marks use it too.
- Sidebar: `--sidebar` and `--sidebar-accent` (active nav item).
- Status: `components/jobs-table.tsx` maps status to badge variants: Aktiv `default`,
  På pause `secondary`, Afsluttet `outline`, Over budget `destructive`. The code has no
  green or yellow status color.
- Dark mode: the `.dark` block is defined, but nothing in `app/`, `components/` or `lib/`
  turns it on yet. tokens.css puts the dark values under `prefers-color-scheme`.

## Typography

- Font: Geist (`--font-sans`) for all text. `--font-heading` points to it too. No mono
  font is loaded, and no `font-mono` class appears in the pages or components.
- Sizes in use (Tailwind classes):
  - Marketing title `text-4xl` (36px), `md:text-5xl` (48px). Lede `text-lg` (18px).
    Price `text-3xl` (30px).
  - Page titles and stat values `text-2xl` (24px).
  - Body `text-base` (16px): sidebar nav, table cells, stat detail, feature copy,
    mobile input text.
  - `text-sm` (14px): buttons (default size), tabs, labels, card descriptions, the table
    root, input text from `md` up.
  - `text-xs` (12px): badges, xs buttons.
- Weights: `font-medium` (500) for controls, labels, table heads and card titles.
  `font-semibold` (600) for headings and stat values.
- Headings and stat values use `tracking-tight`. Card titles use `leading-snug`.
- Rule: running text at least 16px (`--text-base`), nothing below 12px.
- How the product is built: the 16px rule holds for marketing copy, feature text, nav and
  table rows. Card descriptions, labels, buttons and tabs are 14px. Badges are 12px. Keep
  14px for controls and descriptions. Do not use it for running text.

## Spacing, radius, elevation

- Spacing: Tailwind's default 4px scale (`gap-1` to `gap-6`, `p-2` to `p-8`). The app
  does not use the `--space-*` tokens.
- Page padding: `p-4` on mobile, `md:p-8` on desktop. Sidebar: `p-4`, `md:p-6`.
- Card inner padding: `--card-spacing`, 16px by default, 12px for `size="sm"`.
- Radius: `--radius` is 10px. Tailwind's scale: sm 6px, md 8px, lg 10px, xl 14px,
  2xl 18px, 3xl 22px, 4xl 26px.
  - Buttons, inputs, tab list: `rounded-lg` (10px).
  - Tab triggers, sidebar links and logo: `rounded-md` (8px).
  - Cards: `rounded-xl` (14px).
  - Badges: `rounded-4xl` (26px, a pill at their 20px height). Switch: `rounded-full`.
  - In tokens.css: `--radius-sm` to `--radius-xl` hold sm to xl above, pills are
    `--radius-full`.
- Elevation: cards have no shadow. They use a 1px ring: `ring-1 ring-foreground/10`. The
  only shadow in the code is `shadow-sm` on the active tab of the default tab list.

## Layout

- App shell (`components/app-sidebar.tsx` plus `main`): a 240px sidebar from `md`
  (768px) beside the content. Below `md` the sidebar is a full-width bar on top.
- Main: `flex-1`, `gap-6`, one column.
- Dashboard stat cards: 1 column, `sm:grid-cols-2` (640px), `xl:grid-cols-4` (1280px).
- Marketing: content `max-w-5xl` (1024px), centered, `px-4`. Sections `py-16`, `md:py-24`.
  Feature cards `md:grid-cols-3`. CTA buttons stack below `sm`.
- Login: one card, `max-w-sm` (384px), centered.
- Settings: three stacked cards (Profil, Bureau, Notifikationer), `max-w-2xl` (672px).
  Profile and agency fields `sm:grid-cols-2`.
- Tables: the wrapper in `components/ui/table.tsx` scrolls sideways (`overflow-x-auto`)
  rather than breaking the layout.
- At 1440px: 240px sidebar, four stat cards in a row. At 390px: one column, sidebar on top.

## Components

The code uses `data-slot` on shadcn parts (for example `data-slot="button"`). The
`data-id` names in screens on this board are separate.

- **Button** (`components/ui/button.tsx`). Variants: `default`, `outline`, `secondary`,
  `ghost`, `destructive`, `link`. Sizes: `xs` (h-6), `sm` (h-7), default (h-8), `lg` (h-9),
  and icon sizes. Hover: `default` goes to 80% opacity. Press: `translate-y-px`. Focus:
  `ring-3 ring-ring/50`. Disabled: 50% opacity. `buttonVariants()` also styles links
  (`pricing-card.tsx`, marketing pages).
- **Badge** (`components/ui/badge.tsx`). Variants: `default`, `secondary`, `destructive`,
  `outline`, `ghost`, `link`. Height 20px, `text-xs`. Used for job status and "Mest valgt".
- **Card** (`components/ui/card.tsx`). `size` `default` or `sm`. Parts: `CardHeader`,
  `CardTitle` (`text-base`, medium), `CardDescription` (`text-sm`, muted), `CardAction`,
  `CardContent`, `CardFooter` (muted 50% fill, top border). Highlighted pricing card:
  `ring-2 ring-primary`.
- **Input and Label** (`components/ui/input.tsx`, `label.tsx`). Input: height 32px,
  `rounded-lg`, `border-input`, placeholder in muted text, focus `ring-3`. Label: `text-sm`,
  medium, sits above the input with `gap-2`.
- **Table** (`components/ui/table.tsx`). Head: 40px, medium. Rows: hover `bg-muted/50`.
  Numbers right-aligned with `tabular-nums` (`components/jobs-table.tsx`).
- **Tabs** (`components/ui/tabs.tsx`). Default variant: muted pill list, active tab on
  `bg-background` with `shadow-sm`. `line` variant exists but no page uses it.
- **Switch** (`components/ui/switch.tsx`). Default 32 x 18.4px, `sm` 24 x 14px. Checked:
  `bg-primary`. Unchecked: `bg-input`. Thumb 16px.
- **AppSidebar** (`components/app-sidebar.tsx`). Square "T" logo in `bg-primary`. Nav links
  mark the current page with `aria-current="page"` and `bg-sidebar-accent`. Most nav
  links point to `/dashboard` (inferred: placeholder hrefs).
- **StatCard** (`components/stat-card.tsx`). Card `size="sm"`: label, value (`text-2xl`,
  semibold, tight), detail (`text-base`, muted).
- **PricingCard** (`components/pricing-card.tsx`). Price `text-3xl`, unit in muted
  `text-base`, feature list `text-base`, CTA full width. Highlighted: `ring-2 ring-primary`
  and a "Mest valgt" badge.
- **FeatureCard** (`components/feature-card.tsx`). Card, title, muted `text-base` body.
- **JobsTable** (`components/jobs-table.tsx`). The only table in the app. Columns: job,
  client, hours, budget, status.

## Copy

- Language: Danish in all UI text. `app/layout.tsx` sets `lang="da"` and a Danish
  description, and every page is Danish. This file is in English; the product copy is
  not. (The English-UI rule in likeit's own CLAUDE.md is for the likeit app, not Tidsrum.)
- Tone: direct and practical. Speaks to the agency as "I" (plural "you"), with concrete
  numbers: "Prøv i 30 dage", "80 procent", "Uge 42, 2026".
- Headings are full sentences in sentence case: "Hold styr på timerne, før budgettet
  løber fra jer".
- Buttons: short imperative verbs, sentence case: "Log ind", "Se priser", "Vælg {plan}".
- Numbers: formatted with `Intl.NumberFormat("da-DK")` in the table (120.000 kr., 142,5 t).
  Units: "kr./måned" for prices, "%" with a space in stat cards ("83 %"), "procent" in prose.

## Do and don't

Do:

- Use the components in `components/ui/` before writing new markup.
- Use theme classes (`bg-background`, `text-muted-foreground`, `border-border`), not hex.
- Set hours and money with `tabular-nums` and Danish number formats.
- Keep the default card padding. Use `size="sm"` for stat cards.
- Show job status with the badge mapping in `jobs-table.tsx`.

Don't:

- Don't add a brand color. The accent is near-black (`--primary`).
- Don't write hex or rgb values into components.
- Don't put shadows on cards. Use the ring.
- Don't set running text below 16px. 14px is for controls and descriptions only.
- Don't write UI copy in English.
- Don't use `transition-all` in new code (see [MOTION.md](MOTION.md)).

## How pages are written

Pages are plain HTML in `screens/`, one screen per file, following the likeit-canvas
skill: `data-id` on every element the user may select, inline styles with tokens,
flexbox layout, one `<style>` block for states. Screens that are replaced move to
`screens/archive/` and leave the board.
