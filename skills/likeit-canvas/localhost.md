# Localhost projects

The board shows a running app: every page is a live frame on the dev server, kept
current by its hot reload while you edit the code. You work in the project as usual
(components, Tailwind classes, shadcn/ui). The board is how the user sees every page and
viewport at once, follows along while you work and points at things with annotations.

The user doesn't edit styles on these frames. There's no `tokens.css` or `data-id`
convention here; follow the project's own conventions and its CLAUDE.md or AGENTS.md.

## Before you start

- The dev server must run. Check with `curl -s -o /dev/null -w "%{http_code}" http://localhost:3000/`.
  If it doesn't, start it in the background (`pnpm dev`, or what `package.json` says)
  or ask the user to. Until it answers, the board shows a "No dev server" banner with the
  command and the frames say "Not running"; then they load by themselves.
- Use the port the board's URLs use. The app reads it from `next dev -p <port>` in
  `package.json`, else 3000.
- Suggest adding `.design/` to the project's `.gitignore`: it holds the board's
  selection and annotation state, not code.

## Signing in

If the app needs a login, the user has two ways, and the session is kept like in a browser:

- **▾ on a page's label › Sign in…** opens that page in a small window that may use the
  internet. Use it when the login leaves this Mac: a hosted auth service called from the
  browser (hosted Supabase, Microsoft Entra), a redirect to a provider, a popup. When the
  window closes, the frames on that host load again, signed in.
- **In a frame** (double-click it), when the sign-in goes through the dev server (a server
  action or route handler) or a local auth server. Leave the frame (Esc) and the other
  frames on that host load again. Signing out works the same way.

Another board that is already open follows when it's reloaded (context menu). Use
`localhost` in every URL: `localhost` and `127.0.0.1` have separate cookies.

What doesn't work, so say it instead of trying to get around it:

- **Sessions in localStorage** (supabase-js's `createClient` by default, MSAL with
  `localStorage`): the window and the frames don't share it, so signing in there doesn't
  sign the frames in. Sessions in cookies work (`@supabase/ssr` uses cookies).
- **Google sign-in**: Google refuses it in embedded web views (`disallowed_useragent`).
  Don't change or fake the user agent; offer another way to sign in, such as e-mail and
  password for a test user.
- **A link in an email** opens in the user's browser, not in likeit.
- **A login that needs a service worker**: they are off in the sign-in window, so an app that
  waits for one before it renders (Mock Service Worker) shows no login page there. Turn the
  mock off, or sign in inside a frame.

The frames themselves reach nothing but this Mac.

## The board

The user makes it with File › Board from Next.js Project… (or + › Board from Next.js
Project…). It reads the static routes, and per route makes a `group` labeled with the route,
the chosen viewports side by side inside it. If there's no board yet and the user asks you
to show the app, or one needs more pages, write or extend `<project>/<project>.canvas`, next
to `package.json`, the same way: every static route, in the viewports they asked for (all
three when they don't say).

```json
{
	"nodes": [
		{ "id": "group-pricing", "type": "group", "label": "/pricing",
		  "x": 0, "y": 0, "width": 2838, "height": 1104 },
		{ "id": "page-pricing", "type": "link", "url": "http://localhost:3000/pricing",
		  "x": 40, "y": 40, "width": 1440, "height": 900 },
		{ "id": "page-pricing-tablet", "type": "link", "url": "http://localhost:3000/pricing",
		  "x": 1560, "y": 40, "width": 768, "height": 1024 },
		{ "id": "page-pricing-mobile", "type": "link", "url": "http://localhost:3000/pricing",
		  "x": 2408, "y": 40, "width": 390, "height": 844 }
	],
	"edges": []
}
```

- Routes: `app/**/page.tsx` (or `src/app`). Drop `(group)` folders from the path, skip
  `_private` and `@slot` folders. A dynamic route (`[id]`) needs a real value
  (`/jobs/42`); add it only with one, ideally one that exists in the seed data.
- Group label = the route, exactly (`/pricing`). The app then labels the frames inside by
  viewport (Desktop, Tablet, Mobile) and the user can add or remove viewports with ▾.
- A page with a single viewport needs no group.
- New pages go to the right of the last group, 240 px apart, at the same `y`.
- Node `height` is the viewport height (what `100vh` means in the page). The app shows
  the whole page however long it is, without changing the file, and moves what's below
  out of the way. So don't make nodes taller to fit content.
- Only `localhost` and `127.0.0.1` URLs with a port become live frames. Other projects
  (Vite, Remix, plain React) work the same way; only the route scan is Next-specific.

The user can hide a viewport for the whole board with the Desktop / Tablet / Mobile
buttons; that's display only and not in the file. The app also highlights the frame the
user has open in their browser ("In browser").

## Annotations

An annotation on a live frame has the page's `route`, `file` (the page file behind the
route, from the app's route scan) and `element`:

- `components` runs from the page down to the element, server components included, for
  example `PricingPage › PricingCard › Card › CardFooter › LinkComponent`. The element is
  usually in the **last component that is the project's own**: here `PricingCard`, in
  `components/pricing-card.tsx`. Library parts (`Card`, `CardFooter` from
  `components/ui/`, Next's `LinkComponent`) tell you what the element is, not where to
  change it. Prefer changing the usage over the shared `ui/` component, unless the
  annotation is about every instance.
- `text` is the element's visible text: grep for it to land on the line. Several matches:
  pick the one inside the component from `components`, and use `classes` to tell them apart.
- `classes` are its rendered classes, useful to tell two similar elements apart.
- `selector` is a DOM path; it changes with the markup, so use it only as a last resort.

Fix it in the code. The frame updates through hot reload, the pin follows its element,
and then you mark the annotation resolved (see SKILL.md). An annotation about one viewport
("on mobile …") is fixed with that breakpoint's classes (`md:`, `lg:`), not by changing
all sizes.

## Checking your work

Headless Chrome against the dev server, every viewport the board shows: use the block under
"Checking your work" in SKILL.md, with `url` set to the page
(`http://localhost:3000/pricing`) and `for size in 1440,900 768,1024 390,844`.

Read the images. A screenshot shows one window height; for the rest of a long page,
raise the height (`1440,3000`), keeping in mind that `100vh` sections grow with it. The board itself is the user's view; you don't need to open it after
each change.
