# 16x Sight design system

The brand book for 16x Sight, a 16xBrains product. Tokens live beside this file in `tokens.json`, already in the shape Claude Design's Design System type reads. This is a first system: tokens, type and rules. There is no code component library yet. The components used in the final design (the mark, the depth dial, actor and verdict chips, buttons, toggles) are drawn on artboard `00 — Foundations` in `../handoff/` (`Main.dc.html`), and the record of the design phase is `../handoff/design-outcome.md`.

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

- As a static brand mark (app icon, about screen, onboarding), show a fixed pattern: rows lit 3, 2, 4, 1 from the top. It reads as a small bar chart and is recognizable when the mark itself is 16 px wide.
- In the menu bar it is a template image: one color, taken from the system. Lit cells are solid. Unlit cells are the same color at about 22% opacity. On a tinted or colored menu bar the template cells go white and the signal keeps its color.
- **Attention states fuse four cells into one signal.** When something needs the person, the bottom-right four cells (the last two columns of the network and agents rows) merge into one 7 px glyph: a ring in `notice` when review is waiting, a pause in `warn` when a connection is held, an octagon in `danger` when something was stopped. This is the only way color enters the menu bar mark, and the shape carries the meaning without color. A single 3 px cell is too small to tell a ring, a pause and an octagon apart, and on a light bar `warn` is close to black. The pause is exactly two cell columns wide, so it stays on the pixel grid. While a signal shows, the network and agents rows show two cells each.
- Held pulses once when it appears, then holds still. Stopped shows for 10 seconds, then becomes review waiting.
- Paused: the agents row draws as four hollow cells.
- Protection off: the whole mark is dimmed, with one slash across the whole mark. A slash through one 15 × 3 px row does not read.
- Recording: a small solid dot beside the meter, in the template color. Color stays reserved for the signal.
- Minimum size 16 px. Cells are 3 px with 1 px gaps at that size. Never rotate, skew, round into dots, or add a container shape.
- **In the app icon** the mark sits on the platform's own icon shape, which is the ground macOS gives every icon and not a container of ours; at 16 px, in Finder's lists, its cells need not read one by one, since the menu bar meter is where the mark is read at that size. The icon has three looks: default is ink on paper (`cell-on` and `cell-off` on `surface-0`), dark is the same tokens' dark values, and mono is white, from which macOS makes the clear and tinted looks. `Scripts/gen-icon` draws it from `tokens.json`.
- Drawn in every state on artboards A0 (the three directions considered, with direction c chosen) and A1 (the states) in `../handoff/`.

## 4. Color

Use the tokens by role. Hex values are in `tokens.json`.

**Neutrals do the work.** `surface-0` to `surface-3` for backgrounds, `ink`, `ink-2`, `ink-3` for text, `line` for dividers, `line-strong` for control borders. A screen should be mostly neutral.

**One accent, one meaning.** `accent` is the trace color. It marks what is autonomous (agent and bot chips, their rows, their lines in charts) and what is selected or live. If something is teal, it is either an agent or the thing you have selected. Do not use it for decoration, headings or large fills.

**Accent is never a button color.** The prominent button is ink-filled: `ink` background, `surface-1` text. Other buttons are `surface-1` with a `line-strong` border, or quiet (no border). Text links in content are `ink` with an underline, so that accent keeps its one meaning. (The `usage` note on `accent` in `tokens.json` still mentions links; the rule here is the one the final design follows.)

**Status colors are for status only**, and never alone:

| Token | Meaning | Always paired with |
|---|---|---|
| `ok` | Confirmed fine. Not used on the final screens: in scope and healthy are drawn neutral (see below) | Check glyph or the word |
| `notice` | New, not yet reviewed | Dot-in-circle glyph or "New" |
| `warn` | Waiting for your decision; exposure to the network | Pause or triangle glyph and a label |
| `danger` | Stopped or broken | Octagon glyph and a label |

A calm screen has no status color on it at all. "Everything is fine" is shown by absence, plus one quiet sentence. Do not paint the interface green to say so.

- **In scope and healthy are neutral**: a check glyph and the word in `ink-3` ("In scope", "Good"). Color appears only on New, Held, Stopped and exposure, always with its glyph and word.
- **Paused is neutral**, not `warn`. Pausing is the person's own choice, so the banner and the Paused chips use the neutral chip style with a pause glyph.
- **Whole-Mac chart lines are neutral** (`ink-3`). An agent's or bot's own line may be `accent`.

**Charts** use `viz-1` to `viz-4` in that order. Two series that must be told apart also differ in stroke (solid against dashed) or carry direct labels. Sent and received data are teal and orange, which stay distinct for color-blind readers.

**Contrast.** Every text color passes 4.5:1 on all four surfaces in both themes (checked when these tokens were made). Colored text on a `*-soft` background passes too. `line-strong` passes 3:1 as a control border. If you add a color, check it the same way.

**Increase Contrast.** When the person turns on Increase Contrast in macOS, tokens are redrawn with the values of stronger existing tokens (`line` takes `line-strong`, `line-strong` takes `ink`, `ink-3` takes `ink-2`, `ink-2` takes `ink`), glass becomes opaque `surface-0`, and quiet buttons, chips, agent tiles, cards and floating panels gain outlines. The full mapping is `increaseContrast` in `tokens.json`, drawn on artboards X1 to X3. The status colors `notice`, `warn` and `danger` sit near 6:1 on light `surface-1`, under the 7:1 that setting usually targets. They have no Increase Contrast variant yet; that is decided in the M6 accessibility audit. Until then, status words beside their glyph are set at weight 600 when Increase Contrast is on.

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
| `control` | Button labels: the size of `body` at weight 500 |
| `caption` | Timestamps, units, secondary lines in rows |
| `micro` | Menu bar tags, chart axes |
| `stat-xl`, `stat` | Hero numbers on metric tiles and details |
| `stat-bar` | Numbers in the menu bar |
| `data`, `data-small` | Machine strings and table numerics |

## 6. Space, shape, material

- A 4 px grid. Use the `space-*` steps; do not invent in-between values.
- Density rises with depth. 1× rows are `size-row` tall with a sentence and room to breathe; a two-line row (a name over a sentence, as in Glance and Agents) is `size-row-2`. 4× and 16× tables use `size-row-compact`.
- Corners: `radius-md` for controls and rows, `radius-lg` for cards, `radius-xl` for popovers and sheets. Nested corners stay concentric: inner radius equals outer radius minus the padding between them. Two derived values follow from this and are not tokens: 6 px inside a segmented control (8 − 2) and 10 px for the content inside the popover (16 − 6).
- **Glass for chrome, solid for content.** The sidebar and the popover frame use the system's Liquid Glass. The main window's toolbar is solid, on `surface-0` with a hairline, as frame X2 draws it. Anything a person reads (lists, tables, numbers, the hold prompt) sits on a solid surface token. Never put body text directly on glass.
- **The popover is a glass rim around solid content.** The glass shows as a 6 px rim; everything inside it sits on `surface-0` and `surface-1`. The sidebar is glass. The hold prompt and sheets are solid.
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
- **Depth dial glyphs** are built from the mark: one cell for 1×, four cells for 4×, sixteen cells for 16×. Each step splits every cell in four, and the 16× glyph is the mark itself. Unselected glyphs are `ink-3`; the selected one is `accent`.
- **Destination categories** get simple line glyphs: model provider, code hosting, package registry, cloud storage, content delivery, messaging, analytics, unknown. Unknown is a question mark in a dashed circle, not a warning sign.
- **No pictograms for camera, screen recording or microphone.** Permissions are named in words ("Can use your microphone"), and the row's icon is the app that holds the permission. This also keeps the product clear of camera and surveillance imagery.
- Menus cannot rely on icons. macOS hides symbol images in menus by default, so every menu item must make sense as text.
- The artboards draw glyphs and app icons with stand-ins (CSS shapes and two-letter monogram tiles). The build uses SF Symbols and each app's real icon.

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

## 11. From tokens to code

`tokens.json` is the only place a value is written. `Scripts/gen-tokens` turns it into Swift constants and an asset catalog in `Packages/SightUI/Sources/SightUI/Generated/`. Nothing in that folder is edited by hand: change `tokens.json`, run `Scripts/gen-tokens`, and commit both. `Scripts/check` runs `Scripts/gen-tokens --check`, and the SightUI tests compare the generated code with `tokens.json`, so a stale generation fails either way.

| In `tokens.json` | In Swift | Notes |
|---|---|---|
| `color.tokens` | `SightColor.ink`, a SwiftUI `Color` | Loads from `Tokens.xcassets` in the package bundle and follows the theme and Increase Contrast |
| | `ColorToken.ink` | The values: `light`, `dark`, `increaseContrastLight`, `increaseContrastDark` |
| `type.groups` | `TypeStyle.bodyStrong` | `font`, `size`, `lineHeight`, `weight`, `family`. `sans` is the system font, `mono` the system monospaced font |
| `spacing.tokens` | `SightSpacing.space4` | `CGFloat` in points. A pixel in the design is a point on screen |
| `radius.tokens` | `SightRadius.radiusMd` | As above |
| `size.tokens` | `SightSize.sizeRow2` | As above |
| `stroke.tokens` | `SightStroke.strokeSparkline` | Line widths and dash lengths, as above |

Each kind also has an `all` list in the order of `tokens.json`.

**Names.** A Swift name is the token name in lower camel case: split the name at each `-`, keep the first part as it is, start every later part with a capital letter, and join them. A `.` becomes `_`. The token's kind prefix stays, so a name in Swift is easy to find in the design files.

| Token | Swift |
|---|---|
| `surface-0` | `surface0` |
| `ink-2` | `ink2` |
| `body-strong` | `bodyStrong` |
| `space-0.5` | `space0_5` |
| `radius-md` | `radiusMd` |
| `size-row-2` | `sizeRow2` |

A color set in the asset catalog has the token's name unchanged (`surface-0`). Token names are lowercase letters and digits joined by `-`, starting with a letter, at most 32 characters long. A `.` may stand only between two digits, and only in spacing, radius, size and stroke names: never in a color or a type style name. The generator stops with an error if a name breaks this, is a Swift keyword or `all`, or gives the same Swift name as another token of its kind.

**Text.** Every text from `tokens.json` that reaches a generated file is checked first. A `usage` text is one line of printable characters: no line breaks, tabs, or other control or format characters. A type group name (`Interface`) is words of ASCII letters and digits joined by single spaces or `-`, starting with a letter. The generator stops with an error that names the token or group, and its messages show any unprintable character escaped.

**Aliases.** A value written `{name}` takes the value of another token, whole or per theme, and an alias may point at another alias. Colors refer to colors. Spacing, radius, size and stroke, and the sizes in type styles, refer to any spacing, radius, size or stroke token. An alias to a token that does not exist, or a chain that comes back to itself, stops the generator with an error that names the token, and for a color the theme.

**Increase Contrast.** Each `increaseContrast` entry gives the token high-contrast variants for both themes, in its color set and in its `increaseContrast` values. An alias in an entry names the other token's standard value; an entry may also give a color of its own, as `cell-off` does (its ink at 40% opacity). An entry that leaves out a theme still gives both variants: the one for the missing theme is a copy of the standard value. A token without an entry keeps its standard value. Its color set then has no high-contrast variant, and macOS uses the standard one. The `rules` are prose for the people building views, not values, and are not generated.

**Not generated:** the `shadow` tokens, the CSS font stacks in `type.families`, and the `usage` texts, which appear only as doc comments.
