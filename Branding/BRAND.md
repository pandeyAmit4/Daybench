# Daybench brand

## Name

**Daybench**: one word, capital D, lowercase b. Never "DayBench", "Day Bench" or "daybench" in running text. Lowercase is only for identifiers (`app.daybench.mac`, folder and file names).

A workbench is where small jobs get done, with the right tool within reach. Daybench is that for a day at a Mac. It has two halves, and the name holds both:

- **Day**: where your time went (Today, Week, AI & Code), and looking after yourself through it (Focus, Wellness).
- **Bench**: the Toolbox, small fixes for everyday Mac annoyances kept within reach.

## Lines

| Use | Line |
|---|---|
| Tagline | The everyday workbench for your Mac. |
| Promise | See your day. Fix the small stuff. |
| One sentence | Daybench is a free, open-source Mac app that shows where your day went and fixes the small things macOS makes harder than they should be. |

## Mark

A sun rising over a bench. The seven rays are the stretches of a day, morning on the left and evening on the right. Their colors match the app's activity categories, so the mark echoes the 24-hour dial on the Today screen.

| File | Use |
|---|---|
| `daybench-icon.png` | App icon, README, social previews |
| `daybench-mark.svg` | Mark on light backgrounds (dark bench) |
| `daybench-mark-dark.svg` | Mark on dark backgrounds (light bench) |

The icon is drawn in code by `Tools/MakeIcon.swift`, and the in-app mark by `DaybenchMark` in `Sources/Brand.swift`. Change them together so they stay the same shape.

- Keep clear space around the mark of at least the width of one ray.
- Don't recolor single rays, reorder them, or add or remove rays.
- Don't put the mark on a busy photo. Use the icon tile instead.
- Below 16 px, use the icon, not the bare mark.

## Colors

| Role | Hex |
|---|---|
| Ray 1, morning | `#FFBD66` |
| Ray 2 | `#FF8C73` |
| Ray 3 | `#FF73CC` |
| Ray 4, midday | `#9E80FF` |
| Ray 5 | `#6694FF` |
| Ray 6 | `#4FD6FF` |
| Ray 7, evening | `#4DEBA8` |
| Sun | `#FFF2D1` to `#FF9E6B` |
| Night (icon sky) | `#0D0D29` to `#541F45` |
| Bench on dark | `#F7F2FF` |
| Bench on light | `#1C1830` |

## Voice

Calm, plain and specific. Say what happens ("Moves 3 items to the Trash"), not how clever it is. Daybench is a helpful neighbour at the next bench, not a coach and not a salesperson. Don't use exclamation marks or guilt about screen time.
