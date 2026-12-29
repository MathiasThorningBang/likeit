# Usage data

likeit can count how the app is used. We only use it to see what to build and fix next.

It is off until you say yes. likeit asks once, the first time you open it (or once after
the update that added this, if you already used it). You can change your answer in
Settings › Usage data at any time. While it's off, nothing is sent.

Events go to [PostHog](https://posthog.com) (EU cloud) as plain HTTP requests from the
app. There is no SDK, no autocapture and no session replay. Everything that sends is in
one file, [`Sources/likeit/App/UsageData.swift`](Sources/likeit/App/UsageData.swift),
and `Tests/likeitTests/UsageDataTests.swift` checks that an event holds only what is
listed here.

## What is sent

Every event has these properties:

| Property | Example | What it is |
|---|---|---|
| `distinct_id` | `7E0C…` | A random ID for this install, made when you say yes. It isn't derived from your Mac, an account or any file. Turning usage data off deletes it; turning it on again makes a new one. |
| `timestamp` | `2026-12-01T20:15:00Z` | When it happened |
| `app_version` | `1.4` | likeit's version |
| `os_version` | `15.2` | macOS, major and minor |
| `$lib` | `likeit` | Tells PostHog which app sent it |
| `$geoip_disable` | `true` | Tells PostHog not to look up a location |
| `$process_person_profile` | `false` | Tells PostHog not to build a profile for the ID |

The events:

| Event | When | Its own property |
|---|---|---|
| `app_opened` | likeit starts, and when you say yes | none |
| `file_opened` | A file opens in a tab | `kind`: `markdown`, `html`, `board`, `image`, `code` or `other` |
| `file_edited` | A file is saved from the app, once per file per launch | `kind`, as above |
| `board_opened` | A board opens in a tab | `size`: how many nodes it has, as `0`, `1-10`, `11-50`, `51-200` or `200+` |
| `feature_used` | You add an annotation, or open a board with live frames | `feature`: `annotation` or `live_frames` |

A file's `kind` comes from a fixed list of extensions. Anything else is `other`: the
extension itself is never sent.

## What is never sent

* File, folder or project names, or paths
* Anything in your files: text, code, designs, notes, annotations
* Anything about your AI agent: prompts, usage, skills, MCP, which agent you use
* Your name, email or accounts, or anything from other tools' files
* Your IP address: PostHog sees it when the request arrives, as any server does, and the
  project is set to discard it

## The update check

Looking for a new version is not usage data and happens whether you said yes or no. It's a
plain GET with no body, and likeit adds no ID and nothing about you or your files. The server
sees your IP address, your language and a User-Agent, which differs by build. As a browser
would, likeit sends back a cookie the server has set; likeit.website and the download from
GitHub set none when this was checked.

* A downloaded app fetches `https://www.likeit.website/appcast.xml` at launch and once a
  day, with [Sparkle](https://sparkle-project.org), whose system profile is off. A new version is
  downloaded from GitHub. Settings › About › Update automatically turns the downloading
  off, not the check. The User-Agent, to likeit.website and to GitHub alike, holds likeit's
  and Sparkle's version (`likeit/1.4.1 Sparkle/2.11.1`), not macOS's.
* An app built from a clone fetches `https://www.likeit.website/latest.json` at launch and
  every 24 hours. Its User-Agent is macOS's default: likeit's build number and the versions
  of CFNetwork and Darwin (`likeit/7 CFNetwork/… Darwin/…`), which give away your macOS
  version.

## How long it is kept

Events are kept for 12 months. PostHog then deletes them in a cleanup that runs once a
month, so an event can stay up to about a month longer.

## Changing this list

A new event or property goes in `UsageData.swift`, this file and the privacy page on
likeit.website in the same change, and the changelog says so.
