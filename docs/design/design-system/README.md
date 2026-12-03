# 16x Sight design system

The brand book for 16x Sight, a 16xBrains product. Tokens live beside this file in `tokens.json`, already in the shape Claude Design's Design System type reads. This is a first system: tokens, type and rules, no component library yet. Components come out of the first design passes and are added then.

## 1. What the brand is

16xBrains presents itself as senior engineering whose work is proven with numbers. 16x Sight carries that into a product: an instrument you can trust because it shows its numbers and its reasoning.

**Promise:** everything your Mac does, in plain sight. The project holds itself to the same standard: it is open source, so the guard can be inspected too.

**Role:** macOS is the authority and the person makes the decisions. Sight stands watch and helps. It gives better oversight, never a guarantee. Nothing in the brand should make it look like the system, or like the one in charge.

**Character:** a calm instrument. Precise, quiet, a little warm. Closer to a well-made measuring tool than to a security console.

**It is not:** alarming, hacker-styled, playful, or decorated. No shields, padlocks, radar sweeps, matrix green, glowing gradients or mascots.

## 2. Name and wordmark

- The product is written **16x Sight**. Lowercase letter `x`, one space, capital `S`.
- The company is **16xBrains**. No space.
- Never `16X`, `16 x`, `Sixteen X` or `16×Sight`.
- The multiplication sign `×` is reserved for depth levels inside the product: **1×, 4×, 16×**. The letter `x` is for the name. Do not mix them.
- Wordmark: `16x` in the mono family at weight 500, `Sight` in the sans family at weight 600, same size, baseline aligned, a thin space between. On a single line only.
- In interface text the short name is **Sight**, without "the": "Sight held this connection."
- Four related words are available for describing what the product does, in help and marketing text: *oversight* (the person's own watch over their software), *insight* (understanding what you see), *hindsight* (going back over what happened), *foresight* (noticing early) and *in plain sight* (the promise). They are not feature names. "Oversight" in particular is never used as a name: another Mac security tool is called OverSight. Sections of the app keep plain names: Now, Activity, Agents, Network, Access, Scopes, System.
- There is no supplied logo artwork yet. Until there is, use the wordmark in plain type and the 16-cell mark below. Do not invent a logo.

## 3. The 16-cell mark

A 4 × 4 grid of square cells. Sixteen cells, which is where the name shows up in the product.

It is both the brand mark and a working meter:

| Row (top to bottom) | Meaning | How it fills, left to right |
|---|---|---|
| 1 | CPU | One cell per 25% of total load |
| 2 | Memory | One or two cells in normal pressure by share used, three in warning, four in critical |
| 3 | Network | Throughput against the recent peak, on a log scale |
| 4 | Agents | One cell per active agent or bot, four meaning four or more |

Rules:

- As a static brand mark (app icon, about screen, onboarding), show a fixed pattern: rows lit 3, 2, 4, 1 from the top. It reads as a small bar chart and is recognizable at 16 px.
- In the menu bar it is a template image: one color, taken from the system. Lit cells are solid. Unlit cells are the same color at about 22% opacity.
- Color enters the menu bar mark in two cases only: a `warn` cell in the agents row when something waits for a decision, a `danger` cell when something was stopped. Each also changes shape (see iconography) so it reads without color.
- Paused: the agents row draws as four hollow cells.
- Minimum size 16 px. Cells are 3 px with 1 px gaps at that size. Never rotate, skew, round into dots, or add a container shape.

## 4. Color

Use the tokens by role. Hex values are in `tokens.json`.

**Neutrals do the work.** `surface-0` to `surface-3` for backgrounds, `ink`, `ink-2`, `ink-3` for text, `line` for dividers, `line-strong` for control borders. A screen should be mostly neutral.

**One accent, one meaning.** `accent` is the trace color. It marks what is autonomous (agent and bot chips, their rows, their lines in charts) and what is selected or live. If something is teal, it is either an agent or the thing you have selected. Do not use it for decoration, headings or large fills.

**Status colors are for status only**, and never alone:

| Token | Meaning | Always paired with |
|---|---|---|
| `ok` | In scope, allowed, healthy | Check glyph or the word |
| `notice` | New, not yet reviewed | Dot-in-circle glyph or "New" |
| `warn` | Waiting for your decision | Pause or triangle glyph and a label |
| `danger` | Stopped or broken | Octagon glyph and a label |

A calm screen has no status color on it at all. "Everything is fine" is shown by absence, plus one quiet sentence. Do not paint the interface green to say so.

**Charts** use `viz-1` to `viz-4` in that order. Two series that must be told apart also differ in stroke (solid against dashed) or carry direct labels. Sent and received data are teal and orange, which stay distinct for color-blind readers.

**Contrast.** Every text color passes 4.5:1 on all four surfaces in both themes (checked when these tokens were made). Colored text on a `*-soft` background passes too. `line-strong` passes 3:1 as a control border. If you add a color, check it the same way.

## 5. Typography

- **Sans** (`sans` family): the system font, SF Pro on a Mac. This is a native Mac app and should read as one. Inter is the fallback when designing on another platform.
- **Mono** (`mono` family): SF Mono, for anything a machine produced and a person might copy: host names, addresses, ports, paths, byte counts in tables, hex.
- **Numbers that change use tabular figures**, always. A menu bar value that shifts width every second is a defect.
- Body text is 13 px, the macOS standard. Do not go below 10 px anywhere, and use 10 px only for menu bar labels and chart axes.
- Sentence case everywhere, including buttons, headings and menu items. No all-caps labels except the three-letter menu bar tags `CPU`, `MEM`, `NET`, `SSD`, `BAT`.
- Hierarchy comes from size and weight, not color.

| Style | Use |
|---|---|
| `display` | The status sentence on Now; onboarding titles |
| `title` | View titles |
| `heading` | Card and section headings |
| `body`, `body-strong` | Everything else; actor names are `body-strong` |
| `caption` | Timestamps, units, secondary lines in rows |
| `micro` | Menu bar tags, chart axes |
| `stat-xl`, `stat` | Hero numbers on metric tiles and details |
| `stat-bar` | Numbers in the menu bar |
| `data`, `data-small` | Machine strings and table numerics |

## 6. Space, shape, material

- A 4 px grid. Use the `space-*` steps; do not invent in-between values.
- Density rises with depth. 1× rows are `size-row` tall with a sentence and room to breathe. 4× and 16× tables use `size-row-compact`.
- Corners: `radius-md` for controls and rows, `radius-lg` for cards, `radius-xl` for popovers and sheets. Nested corners stay concentric: inner radius equals outer radius minus the padding between them.
- **Glass for chrome, solid for content.** The sidebar, toolbar and popover frame use the system's Liquid Glass. Anything a person reads (lists, tables, numbers, the hold prompt) sits on a solid surface token. Never put body text directly on glass.
- macOS lets people set glass from clear to fully tinted. Design every chrome area at both ends and check that nothing depends on seeing through it.
- Shadows are for things that float: `shadow-2` on popovers and sheets. Cards separate from the background by surface color and `line`, with `shadow-1` in the light theme only.
- Cards are for grouping, not for decoration. No card inside a card. No colored left border on cards.

## 7. Iconography

- SF Symbols for standard actions and objects. Regular weight, matched to text size.
- **Actor kinds** each have one glyph, used everywhere, so kind is never told by color alone:

| Kind | Glyph idea | Tint |
|---|---|---|
| App (person-driven) | The app's own icon | None |
| Agent | The host app's icon with a small four-point spark badge | `accent` |
| Bot | The same with a small loop badge (it runs on its own, continuously) | `accent` |
| System | Gear | None |

- **Verdicts** each have one shape: Pass is a check, Note is a dot in a circle, Hold is a pause, Stop is an octagon.
- **Destination categories** get simple line glyphs: model provider, code hosting, package registry, cloud storage, messaging, analytics, unknown. Unknown is a question mark in a dashed circle, not a warning sign.
- Menus cannot rely on icons. macOS hides symbol images in menus by default, so every menu item must make sense as text.

## 8. Motion

- Live values ease to their new value over about 200 ms. No bounce, no overshoot.
- The menu bar meter updates once a second by default with a short cross-fade per cell.
- An attention state pulses once when it appears, then holds still. Nothing blinks continuously.
- Depth changes (1× to 4× to 16×) expand in place: the row grows into its detail. It should feel like zooming into the same thing, not navigating away.
- With Reduce Motion on, everything cuts instead of animating.

## 9. Voice

Full rules and sample strings are in `../copy-guide.md`. In short:

- Say who did what to whom, in that order, in one sentence. "Claude Code sent 2.1 MB to GitHub."
- Use everyday verbs: talked to, sent, received, read, started, was stopped.
- State facts and let people judge. "New for this agent" and not "suspicious".
- Never use fear to get attention. No "threat", "attack", "breach" or "danger" unless the app has stopped something and is saying exactly what.
- Technical terms appear at 4× and deeper, always with a "What is this?" explanation on hand.

## 10. Do not

- Blue-to-purple gradients, glow effects, glassmorphism on content, neon on black.
- Eyes, eyeballs, cameras or any surveillance imagery. The name is about what the person can see, not about being watched.
- Emoji as icons.
- Dashboards made of equal cards with one big number each. Lead with the sentence, then the evidence.
- A world map or globe as the main view.
- Red and green as the only difference between two states.
- Web habits in a Mac app: hamburger menus, floating action buttons, toast stacks, breadcrumb trails, page-style scrolling inside a popover.
