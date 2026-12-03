# Designing 16x Sight with Claude Design — working guide

**Status:** the design phase closed on 3 December 2026. The record is `handoff/design-outcome.md`, the final artboards are in `handoff/`, and the spec documents were brought in line with them in step P15; this guide stays as the record of how the design was made.

How to take the files in this folder and get a complete, buildable design out of Claude Design, then hand it to Claude Code. Claude Design changes often. Where this guide describes its interface, it reflects Anthropic's published material as of December 2026 (see `../product/landscape.md` §6), so trust what you see on screen over what is written here.

## 1. What goes in

| File | Role |
|---|---|
| `design-system/README.md` | Brand book: character, the 16-cell mark, color and type rules, don'ts |
| `design-system/tokens.json` | Exact values, already in the shape the Design System type reads |
| `design-brief.md` | What the product is, who it is for, its role, the five ideas, platform rules |
| `screen-spec.md` | Every artboard by ID, with regions, content and states |
| `copy-guide.md` | Sentence patterns, vocabulary by depth, and one consistent set of sample data |

The first two build the design system. The other three are read before every design pass.

## 2. Setup

**Give Claude Design the `docs/design/` folder, not the whole project.** That folder is everything it needs. The engineering and planning documents would pull it toward implementation detail, and `CLAUDE.md` and `HANDOFF.md` are written for other agents. If you want it to have more product background, add `docs/product/PRD.md` and nothing else.

Two ways to get the folder in:

- **In Claude Design** (in the Claude app or at claude.ai/design): create a project and attach the `docs/design` folder from this directory through its import flow. If it will not take Markdown files directly, paste `design-brief.md` into the first message and attach the rest however the import flow allows.
- **From Claude Code opened in this folder**: connect Claude Design once (Anthropic's "Get started with Claude Design" help page gives the `claude mcp add` command and `/design-login`), then use `/design`. It reads the files from disk, so nothing needs uploading.

Then do these two things first:

1. **Create the design system** (prompt P0 below) and make it your default, so every later design uses it without being told.
2. **Keep one design project for the product** and one canvas per group of artboards (A, B, C, D, E, F). Use Duplicate from the title menu before any large change so you can go back.

## 3. Rules for prompting on this project

- **Point at IDs.** "Design B7 and B8 from screen-spec.md" gets better results than re-describing the screen.
- **Ask for states at the same time as the screen.** Empty, loading, unavailable, very little, very much. They are listed in section F of the spec.
- **Ask for variations on separate artboards**, three at most, and ask for a recommendation with reasons.
- **Use the sample data.** Tell it to take every name, number and sentence from `copy-guide.md`. Claude Design will otherwise invent plausible values that disagree from screen to screen.
- **Say "native macOS" every time**, and name the structure you expect: window with sidebar and unified toolbar, popover from the menu bar, sheet, Settings window. Left alone, it drifts toward web layouts.
- **Make small fixes on the canvas.** Select and edit text or move things directly, or leave a comment with "Send to Claude" ticked. Use the conversation for structural changes.
- **Check facts it could not know.** It has no way to verify real product details, so review any claim about macOS behavior or third-party apps.

## 4. The playbook

Run these in order. Each block is a prompt to paste. Review against section 5 before moving on.

### P0 — Design system

```
Create a design system named "16x Sight" from docs/design/design-system/README.md
and docs/design/design-system/tokens.json. Use the token names and values exactly
as given; do not add, rename or adjust colors.

Then add these components, each with a live preview and a short guideline:
1. SixteenCell — the 4×4 meter at 16, 32 and 64 px, in every state from
   screen-spec.md A1.
2. DepthDial — segmented 1× · 4× · 16×, with selected, hover and disabled states.
3. ActorChip — app, agent, bot, system, per the iconography section.
4. VerdictChip — pass, note, hold, stop, each with its own shape and label.
5. DestinationRow — one service at 1× and at 4×.
6. StatTile — label, number in tabular figures, 60-second sparkline.
7. ReviewCard and HoldCard — per screen-spec.md B14 and C1.
8. Buttons, text field, segmented control, toggle in macOS style.

Finish with the cover. There is no logo artwork: use the wordmark in plain type
and the 16-cell mark.
```

### P1 — The menu bar item (the signature)

```
Read docs/design/design-brief.md and screen-spec.md section A. Explore the
combined menu bar item in three directions, each on its own artboard:
(a) the 16-cell meter exactly as specified;
(b) four horizontal micro-bars carrying the same four signals;
(c) your own proposal that still reads as "16x".
For each, show it at true size in a 24 px macOS menu bar on light, dark and
tinted wallpapers, and enlarged 8×, in all eight states from A1. It must be a
single-color template image except for the held and stopped cells.
Then say which direction is most legible at true size and why. Produce A1 and
A2 for the one you recommend.
```

### P2 — Glance popover

```
Design A3, A4, A5 and both A6 artboards from screen-spec.md: the Glance popover,
360 px wide, native macOS popover anchored to the menu bar item. Dark and light.
Take all names, numbers and sentences from copy-guide.md section 8.
Benchmark the density against iStat Menus dropdowns, but lead with the status
sentence. In A3 there must be no status color anywhere.
```

### P3 — Depth study

```
Before the full screens, make one study artboard: the same single event
("Claude Code installed 38 packages from npm") shown at 1×, 4× and 16× side by
side, and a short storyboard of how a row expands in place from one depth to
the next. Follow the vocabulary-by-depth table in copy-guide.md section 2.
The three must look like one thing seen closer, not three different screens.
```

### P4 — Now and Activity

```
Design B1 to B5 from screen-spec.md as a native macOS window, 1180 × 760, with
an edge-to-edge sidebar and unified toolbar containing the depth dial.
B1, B2 and B3 in light and dark. B4 light. B5 dark. Use the timeline in
copy-guide.md section 8 as the content. Add the section F states for Activity.
```

### P5 — Agents

```
Design B6, B7 and B8. B7 is the most important screen in the product: the
story of one agent session. Give the three-lane timeline room, and show the
Files lane both with data and in its "file insights are off" form.
Add the section F states for Agents, and C5.
```

### P6 — Decisions

```
Design C1, the hold prompt, in three layout variations on separate artboards,
each in light and dark. It is a floating panel that must not take keyboard
focus and has no default button. "Keep stopped" is the most prominent choice.
Use "The hold, in full" from copy-guide.md.
Then design B14 and B15 (review queue, scopes, scope editor) and C4 (paused).
A scope should read like a guest list, not a rule table.
```

### P7 — Network and Inspect

```
Design B9 in light and dark, then B10 and B11 in dark. B10 and B11 are the 16×
level: full technical detail, mono type for machine values, but every field
still has a plain "What is this?" and the packet list has an Explain column.
Use the packet sample in copy-guide.md. Add the section F states for Network.
```

### P8 — Access

```
Design B12, B13 and B18. B18 puts one app's permissions next to what it did
with them and where it talks; "not visible" is a designed state, not an error.
Keys never show secret values, only type, name and
location. Exposure must make "this Mac only" versus "any device on your
network" obvious without relying on color. Add the section F states.
```

### P9 — System and metric dropdowns

```
Design B16 and B17, then A7a to A7f. These are the iStat-class views. Top
users are listed by actor first and expand to processes. Charts use viz-1 to
viz-4 with a second cue besides color. Tabular figures everywhere.
```

### P10 — Onboarding

```
Design D1 to D8 as one flow. Each permission is asked only after the screen
before it has shown the value. D3 mirrors the real macOS prompts with numbered
callouts; leave labeled placeholders where a system screenshot belongs.
```

### P11 — Settings and remaining moments

```
Design E1 to E6 as a standard macOS Settings window with tabs, then C2, C3
and C6. Use exact notification text from copy-guide.md section 6.
```

### P12 — Extremes

```
Take A3, B1 and B7 and show each with Liquid Glass set fully clear and fully
tinted, in light and dark, and with Increase Contrast on. Fix anything that
becomes hard to read. Then show B5 and B9 with ten thousand rows.
```

### P13 — Prototype

```
Make a clickable prototype of the core flow: menu bar item (held state) →
A4 → C1 → choose "Keep stopped" → B7 for that session → switch the depth dial
to 4× then 16× → open B10 for the held connection.
```

### P14 — Prepare the handoff

```
Audit the project for handoff. Every artboard is named "ID — Title" as in
screen-spec.md. Every color, size and radius used is a token from the design
system; list any that are not. Add a note on each artboard with: the decisions
made, anything that differs from screen-spec.md and why, and behavior that a
static frame cannot show (hover, focus, timing, what scrolls).
```

### P15 — Close the design phase

Run this one in Claude Code, in this folder, after the handoff in section 6 has saved the bundle.

```
The design phase is closing. Using the handoff bundle in docs/design/handoff/
and the notes on the artboards, fill in section 4 of HANDOFF.md: the links, the
directions chosen in P1 and P6, every token that differs from
docs/design/design-system/tokens.json, the state of each artboard group, and
every place the design departs from docs/design/screen-spec.md.
Then update tokens.json and screen-spec.md to match the approved design and
list what you changed. Do not start any build ticket.
```

## 5. Review checklist

Apply to every pass.

- **Five-second test.** Look away, look back for five seconds. Can you say whether anything needs you and who is involved?
- **Owner test.** Read every word visible at 1×. Any term a non-technical person could not act on is a defect.
- **Calm test.** On a calm screen, count elements using a status color. The answer should be zero.
- **Color-alone test.** View in grayscale. Every status and every chart series is still distinguishable.
- **Accent test.** Everything in the accent color is either an agent or bot, or the current selection.
- **Native test.** Would this pass for a first-party Mac app? No web navigation patterns, system controls where they exist.
- **Glass test.** Legible with glass fully clear and fully tinted.
- **Data test.** Names and numbers match `copy-guide.md` and agree across artboards.
- **Depth test.** 1×, 4× and 16× of the same thing feel like one thing.
- **Honesty test.** Nothing implies the app can see what it cannot (encrypted content, hidden names, permissions whose use is not visible).
- **Role test.** Nothing looks like a macOS system prompt, and nothing implies Sight granted or controls a permission.
- **No-eyes test.** No eye, camera or surveillance imagery anywhere.

## 6. Handoff to Claude Code

The design stays in Claude Design as the living source. What comes into this project is a reference copy and a record of decisions, never application code. Claude Design builds its artboards as web code, and this product is native SwiftUI and AppKit.

1. **Export the handoff.** In Claude Design choose Export, then Hand off to Claude Code, then Send to local coding agent. It packages the design files, the conversation and a README, and gives you a prompt that contains the bundle's address.
2. **Bring it into this folder.** Open this folder in Claude Code and paste that prompt, adding: "Save the bundle under `docs/design/handoff/` as reference only. Do not copy any of it into `App/` or `Packages/`."
3. **Tokens are the bridge.** `docs/design/design-system/tokens.json` is the single source for color, type, spacing and radius. If a token changed during design, that file is updated to match before anything is built. Ticket M0-06 builds the script that generates Swift constants and an asset catalog from it.
4. **Record the outcome.** Run P15. It fills in `HANDOFF.md` §4, which is what the lead agent reads to know which artboards are approved.
5. **During the build**, each UI ticket names its artboards, rebuilds them natively from the frames and the notes on them, and is compared against the frame at the same window size, in light and dark, before it closes.

## 7. Keeping design and code together later

- Anthropic describes `/design-sync` as pulling a codebase's design system into Claude Design so new designs start from real components. It is unverified whether that reads a SwiftUI component library usefully. Try it once `Packages/SightUI` has real components. If it does not, keep `tokens.json` as the shared source and update the design system from it.
- When a screen changes in code for a good reason, record it as a note on the artboard, so the design does not drift out of date without anyone knowing.
