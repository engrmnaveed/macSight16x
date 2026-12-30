# 16x Sight — screen specification

Every artboard has an ID. The final design is in `handoff/`: one `.dc.html` file per artboard, titled `ID — Title` on the design canvas and indexed in `handoff/README.md`. "L/D" means light and dark. Requirement IDs in brackets refer to `../product/PRD.md`. Wording and sample data come from `copy-guide.md`; the artboards hold the exact wording of each screen.

This spec was brought in line with the final design on 3 December 2026 (step P15), using the record in `handoff/design-outcome.md` and the owner and lead decisions in `../decisions.md` (#5, #6).

**How to use it.** A UI ticket names its artboards. Read the section here, then look at the frames and the design notes beside them (`handoff/canvas.json`, under `annotations`) before rebuilding the screen natively in SwiftUI or AppKit. Never port the HTML or CSS. Where a frame and this spec still disagree, the frame is the approved design unless a decision in `../decisions.md` says otherwise; raise the difference in the ticket. Artboards marked "Built" below were made to the approved decisions but not reviewed frame by frame, so check them before building (decision #5).

Shared rules for all screens:

- 1× shows sentences and service names. Host names, addresses, ports and process names start at 4×. PIDs, protocols and raw values start at 16×. Two exceptions: an unrecognized destination shows its host name at 1×, because the name is all we know; and a sentence about a tool an agent ran names the tool at 1×, as the copy guide's pattern does ("A tool Claude Code ran (npx) contacted Toolchain telemetry.", §3).
- Agents and bots carry the accent tint and their badge. Apps and system do not. Accent is never a button color: the prominent button is ink-filled, and text links in content are ink with an underline.
- A calm screen carries no status color. In scope and healthy are neutral (a check glyph and the word). Color appears only on New, Held, Stopped and exposure, always with its glyph and word. Paused is neutral.
- Nothing a person reads sits on glass.
- Screens about the hold are set at 09:40; every other screen at 10:02 (`copy-guide.md` §8).
- Every action revealed on hover also has a keyboard path and a context-menu entry.
- Every list has the six states in section F.

---

## 0. Artboard index

All 69 artboards in `handoff/`, in the order of `handoff/README.md`. State is from `handoff/design-outcome.md` §5: **Approved** was reviewed frame by frame by the owner; **Built** was made to the approved decisions and awaits a visual pass; **Record** was considered and not chosen, and is not built.

| ID | Title | File | Themes | State |
|---|---|---|---|---|
| 00 | Foundations | `Main.dc.html` | L/D | Approved |
| S1 | Depth study | `S1-Depth-study.dc.html` | L | Approved |
| P13 | Core flow prototype | `P13-Core-flow-prototype.dc.html` | D, light by a theme switch | Approved |
| A0 | Menu bar item, three directions | `A0-Menu-bar-directions.dc.html` | L/D, tinted bar | Approved (direction c) |
| A1 | Meter states | `A1-Meter-states.dc.html` | L/D, tinted bar | Approved |
| A2 | Separate items | `A2-Separate-items.dc.html` | L/D | Built |
| A3 | Glance, calm | `A3-Glance-calm.dc.html` | L/D | Approved |
| A4 | Glance, needs you | `A4-Glance-needs-you.dc.html` | L/D | Approved |
| A5 | Glance, first run | `A5-Glance-first-run.dc.html` | L/D | Built |
| A6 | Glance, paused | `A6a-Glance-paused.dc.html` | L/D | Built |
| A6 | Glance, protection off | `A6b-Glance-protection-off.dc.html` | L/D | Built |
| A7a | CPU | `A7a-CPU-dropdown.dc.html` | L/D | Built |
| A7b | Memory | `A7b-Memory-dropdown.dc.html` | D | Built |
| A7c | Network | `A7c-Network-dropdown.dc.html` | D | Built |
| A7d | Disk | `A7d-Disk-dropdown.dc.html` | D | Built |
| A7e | Battery | `A7e-Battery-dropdown.dc.html` | D | Built |
| A7f | Sensors | `A7f-Sensors-dropdown.dc.html` | D | Built |
| B2 | Now, needs you | `B2-Now-needs-you.dc.html` | L/D | Approved |
| B7 | Agent session at 1× | `B7-Agent-session-1x.dc.html` | L/D | Approved |
| B10 | Connection inspector at 16× | `B10-Connection-inspector-16x.dc.html` | D | Approved |
| B1 | Now, calm | `B1-Now-calm.dc.html` | L/D | Built |
| B3 | Activity at 1× | `B3-Activity-1x.dc.html` | L/D | Built |
| B4 | Activity at 4× | `B4-Activity-4x.dc.html` | L | Built |
| B5 | Activity at 16× | `B5-Activity-16x.dc.html` | D | Built |
| B6 | Agents | `B6-Agents.dc.html` | L/D | Built |
| B8 | Agent session at 4× | `B8-Agent-session-4x.dc.html` | L | Built |
| B9 | Network, destinations | `B9-Network-destinations.dc.html` | L/D | Built |
| B11 | Capture at 16× | `B11-Capture-16x.dc.html` | D | Built |
| B12 | Access | `B12-Access.dc.html` | L/D | Built |
| B13 | Exposure detail | `B13-Exposure-detail.dc.html` | L | Built |
| B14 | Scopes and review | `B14-Scopes-and-review.dc.html` | L/D | Built |
| B15 | Scope editor | `B15-Scope-editor.dc.html` | L | Built |
| B16 | System | `B16-System.dc.html` | L/D | Built |
| B17 | CPU detail | `B17-CPU-detail.dc.html` | D | Built |
| B18 | Permission detail | `B18-Permission-detail.dc.html` | L/D | Built |
| C1 alt a | Hold prompt, by the book | `C1a-Hold-prompt.dc.html` | L/D | Record |
| C1 | Hold prompt, sentence first | `C1b-Hold-prompt.dc.html` | L/D | Approved |
| C1 alt c | Hold prompt, path | `C1c-Hold-prompt.dc.html` | L/D | Record |
| C2 | Notifications | `C2-Notifications.dc.html` | L/D | Built |
| C3 | Daily digest | `C3-Daily-digest.dc.html` | L | Built |
| C4 | Paused state | `C4-Paused.dc.html` | D | Built |
| C5 | Classify a possible agent | `C5-Classify-agent.dc.html` | L | Built |
| C6 | Protection problem | `C6-Protection-problem.dc.html` | L/D | Built |
| D1 | Welcome | `D1-Welcome.dc.html` | L | Built |
| D2 | Vitals are live | `D2-Vitals-are-live.dc.html` | L | Built |
| D3 | See connections | `D3-See-connections.dc.html` | L | Built |
| D4 | Learning | `D4-Learning.dc.html` | L | Built |
| D5 | Meet your agents | `D5-Meet-your-agents.dc.html` | L | Built |
| D6 | Done | `D6-Done.dc.html` | L | Built |
| D7 | Recording helper | `D7-Recording-helper.dc.html` | L | Built |
| D8 | File insights | `D8-File-insights.dc.html` | L | Built |
| E1 | General | `E1-General.dc.html` | L | Built |
| E2 | Menu bar | `E2-Menu-bar.dc.html` | L | Built |
| E3 | Notifications | `E3-Notifications.dc.html` | L | Built |
| E4 | Protection | `E4-Protection.dc.html` | L | Built |
| E5 | Privacy and data | `E5-Privacy-and-data.dc.html` | L | Built |
| E6 | Advanced | `E6-Advanced.dc.html` | L | Built |
| F1 | Glance states | `F1-Glance-states.dc.html` | D | Built |
| F2 | Activity states | `F2-Activity-states.dc.html` | L | Built |
| F3 | Agents states | `F3-Agents-states.dc.html` | L | Built |
| F4 | Network states | `F4-Network-states.dc.html` | L | Built |
| F5 | Access states | `F5-Access-states.dc.html` | L | Built |
| F6 | Scopes states | `F6-Scopes-states.dc.html` | L | Built |
| F7 | System states | `F7-System-states.dc.html` | L | Built |
| X1 | Glance: glass clear, tinted, Increase Contrast | `X1-Glance-extremes.dc.html` | six variants | Built |
| X2 | Now: glass clear, tinted, Increase Contrast | `X2-Window-chrome-extremes.dc.html` | six variants | Built |
| X3 | Agent session with Increase Contrast | `X3-Session-increase-contrast.dc.html` | L/D | Built |
| X4 | Activity at 16×, ten thousand rows | `X4-Activity-ten-thousand-rows.dc.html` | D | Built |
| X5 | Network, ten thousand rows | `X5-Network-ten-thousand-rows.dc.html` | L | Built |

Where a pair is marked L/D, light and dark sit side by side inside one artboard.

---

## Start here

### 00 — Foundations (L/D)

A reference sheet, not a screen. The wordmark and the 16-cell mark at 16, 32 and 64 px (brand pattern 3 · 2 · 4 · 1); the meter rows named; the depth dial selected at each depth, with its glyphs ("Glance. Sentences.", "Detail. Rows.", "Inspect. The instrument."); actor chips (App, Agent, Bot, System); verdict chips (In scope, New, Held, Stopped, Not recognized); controls (the ink-filled prominent button, a plain button, a quiet button, toggles, the mode pill, the search field); every color token by role; every type style. All values are `tokens.json` v1.

00 and S1 draw "In scope" as an `ok` chip. Every screen draws it neutral (see the shared rules); follow the screens.

### S1 — Depth study (L)

One event, "Claude Code downloaded 38 MB from npm.", at 1×, 4× and 16× side by side, and a four-step storyboard of a row opening in place from 1× to 4×.

- The 36 px sentence row never moves. Each depth adds detail under it at the same left edge.
- 4× adds Who, Tool, Service with its host, Connections, Sent, Received, When and Verdict.
- At 16×, fields that are the same for all 41 connections (process, remote host, TLS, rule) sit above the table instead of repeating in its columns. The table shows five connections, then "36 more" and the totals.
- Motion: the dial's cell splits in four, the row's bottom edge drops, and detail fades in under the sentence over about 200 ms, ease out, no bounce. From 4× to 16× it repeats. With Reduce Motion on, it cuts.

### P13 — Core flow prototype (D, light by a theme switch)

Clickable on the canvas (press Play), in five steps with a hint line and Restart: the menu bar item in the held state → Glance (A4) → the hold prompt (C1) → Keep stopped → Claude Code's session (B7), with an Undo bar → the depth dial to 4×, then 16× → Inspect on the stopped row opens the inspector (B10) → Close returns to the session.

- One list, one order, three depths. Rows change in place.
- Turning the dial closes the inspector, because the inspector is a 16× surface.
- The inspector shows each signal's strength in words: Strong, Medium, Light (decision #6b).

Prototype simplifications, not product behavior: the 10-second stopped octagon is skipped and the meter goes straight to review waiting (the product follows A1); Allow once, Allow for this session and Undo do nothing; the hold panel's focus behavior cannot be shown.

---

## A. Menu bar

### A0 — Menu bar item, three directions (L/D, plus tinted menu bar)

The record of the menu bar direction. (a) Sixteen cells, one agents-row cell changes shape, as first specified. (b) Four horizontal micro-bars. (c) Sixteen cells, where the bottom-right four fuse into one signal. Each is shown in all eight A1 states at true size on dark, light and tinted bars, and enlarged.

**Direction c is chosen** (owner, 3 Dec 2026). At true size one cell is 3 px: a ring, an octagon and a square cannot be told apart, and on a light bar `warn` is close to black, so direction a ends up relying on color. Direction b has no shape to change at all. Build direction c only.

### A1 — Meter states (L/D, plus tinted menu bar)

A reference sheet, not a screen. Shows the 16-cell meter at true size (16 px in a 24 px bar) and enlarged 8×, for each state:

| State | Drawing | Meaning |
|---|---|---|
| Calm | Template cells, rows filled by level | Nothing needs you |
| Busy | Top rows full | High load, still nothing to decide |
| Review waiting | The bottom-right four cells fuse into one 7 px ring in `notice` | Notes are queued |
| Held | The four cells fuse into one 7 px pause in `warn`; pulses once, then holds still | A connection is waiting for you |
| Stopped | The four cells fuse into one 7 px octagon in `danger` for 10 seconds, then it becomes review waiting | Something was stopped |
| Paused | Agents row is four hollow cells | Agents' network is paused |
| Recording | A small solid dot to the right of the meter, in the template color | A capture is running |
| Protection off | Whole meter dimmed, with one slash across the whole mark | Only vitals are active |

While a signal shows, the network and agents rows show two cells each, because the signal covers their last two columns. The pause is exactly two cell columns wide, so it stays on the pixel grid. On a tinted or colored bar the template cells go white and the signal keeps its color. The calm levels used in every mock-up: CPU 23% is one cell, memory 61% at normal pressure two, network two, agents three (two agents and one bot).

Also show the optional value text beside the meter (for example `23%` or `↓4.2`) in `stat-bar` with tabular figures. [BAR-1, BAR-5]

Still to check in the build: the fused signal at true size in a real menu bar at 1× and 2× scale, on light, dark and tinted bars.

### A2 — Separate items (L/D)

Each optional item in two styles, compact text and mini graph: `CPU 23%`, `MEM 61%`, `NET ↓4.2 ↑0.3`, `SSD 412 GB`, `BAT 78%`, a temperature item `58°`, and an Agents item (accent spark with a count). Show all seven together on a 13-inch menu bar (1470 points) to demonstrate why one combined item is the default; a dashed line marks where macOS 27 starts hiding items. The three-letter tags are the only all-caps in the product. The Agents item is the only accent in the bar. Reordering lives in Settings (E2). [BAR-2, BAR-6]

### A3 — Glance, calm (L/D)

Popover, 360 wide: a 6 px glass rim around solid content. Regions top to bottom:

1. **Header (56 px).** Meter at 32 px; the status sentence in `heading` ("All quiet.") with a second line in `caption`, `ink-2` ("2 agents working."); the mode pill on the right ("Guard" with a down chevron).
2. **Vitals strip (76 px).** Four equal tiles: CPU, Memory, Network, Battery (Disk on a desktop Mac). Each has a `micro` label, a `stat` number, and a 60-second sparkline in neutral ink. The network tile shows received and sent on two short lines, sent dashed. Clicking a tile opens that metric's dropdown content in place, with a back arrow.
3. **Active now.** Up to four actor rows, two lines each at `size-row-2` (44 px): icon with kind badge; the name in `body-strong` with the project beside it in `caption`, `ink-3` ("Claude Code acme-api"); below it a sentence in `caption`, `ink-2` ("Talking to Anthropic"); on the right a 60-second activity sparkline in accent. Agents and bots first. Hovering a row replaces the sparkline with a Pause button. A row's chevron expands it in place to 4×: its top three services with host and amounts received and sent, then "11 more services in Agents".
4. **Everything else, one line.** "5 apps and macOS are also online." Expands to a short list.
5. **Footer (44 px), pinned.** "Pause agents" on the left, "Open 16x Sight" on the right.

No "Needs you" region in this state: it does not exist when empty. No status color anywhere. [BAR-3]

The first version of this spec put the row on one line ("Working in acme-api · talking to Anthropic"); that truncates at 360 px, so the project sits beside the name and the sentence goes below.

**Where the app departs from the frame** (the owner's decision of 30 December 2026, M2-41; the reason is under B6). The frame's second row is Cursor in storefront-web. In the app it is Claude Code's second session, which works in storefront-web inside Cursor. Cursor is an app, so it has no row under "Active now": while it is online it is one of the apps of "Everything else", with the mark "Agent inside" beside its name. The same holds for the frames that repeat the row: A4, A6a, F1, P13 and X1.

### A4 — Glance, needs you (L/D)

As A3, set at 09:40, with:

- Status sentence: "One thing needs you now."
- A **Needs you** region directly under the header, above vitals: a compact hold card. A `warn-soft` strip with the pause glyph, "Held" and the countdown "Stops by itself in 0:24"; the sentence "Claude Code tried to send 1.2 MB to an address Sight doesn't recognize."; the host `files.drop.example`; the strongest signal as the one-line why ("12 seconds earlier it read your AWS credentials file."); "Keep stopped" (ink-filled) and "Allow once"; then a line "3 more to review" that opens Scopes.
- The agent concerned is first in Active now, its sentence "Waiting for you", with a Held chip (pause glyph, `warn`).
- Four actor rows, which puts the popover at its 640 px limit. One more row and the middle scrolls inside the fixed header and footer.

### A5 — Glance, first run (L/D)

Network visibility is not enabled yet. Header sentence: "Vitals are live." No mode pill. Vitals strip works. Where Active now would be: a single quiet block, "See who your Mac is talking to", one line of explanation ("Sight can show which apps and agents are online, and where they connect. It needs your permission first."), and a "Turn on" button. No empty lists. The footer has "Open 16x Sight" only. [ONB-1]

### A6 — Glance, paused and protection off (L/D)

Two artboards (files `A6a` and `A6b`).

- **Paused.** Status sentence "Agents are paused." with the mode pill, then a neutral banner, "Their network is stopped.", with "Resume" (ink-filled). Rows keep their place and read what they last did ("Last talked to Anthropic", "Idle for 22 min"), with a neutral Paused chip that a Resume button replaces on hover. The footer reads "Resume agents". No `warn` color: pausing is the person's own choice. Resume restores everything in one click.
- **Protection off.** The meter is dimmed with one slash. Status sentence "Protection is off.", then a banner, "Sight is only showing vitals.", with "Turn on". Below the vitals strip, one sentence instead of the agent list: "Connections, agents and scopes are not being watched." The footer has "Open 16x Sight" only.

### A7a–f — Metric dropdowns (D, one L example)

One per metric, 360 wide, iStat-class density, each under 640 px tall. Common structure: current value in `stat`, a history chart with a range switch (1 h, 24 h, 7 d), a breakdown, then **top users by actor**, each expandable to its processes. One actor is shown open; an agent's tools sit under the agent. No status color anywhere: chart series differ by dash as well as color, whole-Mac lines are neutral, and health is a neutral check with the word "Good". The footer opens the matching System view.

| ID | Metric | Specifics |
|---|---|---|
| A7a | CPU | Per-core bars grouped performance and efficiency; user and system split; load averages; uptime |
| A7b | Memory | Pressure state as a word and a bar; app, wired, compressed; swap used |
| A7c | Network | Received and sent rates and totals; interface and Wi-Fi name; private and public address (public hidden until clicked); top actors by data |
| A7d | Disk | Each volume with free space bar; read and write rates; health status |
| A7e | Battery | Charge, state, time remaining, health, cycles, power draw; connected Bluetooth devices |
| A7f | Sensors | Temperatures grouped by area, fan speeds, power; hottest three first |

[VIT-1 to VIT-8, VIT-10]

**What the build can meet yet** (M1-12; the departures are listed in `../engineering/views.md` §6). Parts of this section and of the frames need data no documented interface gives, so they are left out until a decision brings it, never drawn as zero or as "Good":

- **A7a.** No grouping by kind of core: no documented interface says which core is of which kind, so the bars are in the kernel's order (`../engineering/vitals/cpu.md` §4, §9). The kinds are not always "performance" and "efficiency" either, so copy guide §8's sample "performance cores 31%, efficiency cores 9%" does not describe every Mac; it stays as sample data. The chip's name ("Apple M4 Pro") is undocumented too: the second line is the core count.
- **A7b.** The pressure is a word without a bar: a level between the system's three needs an undocumented interface (`../engineering/vitals/memory.md` §8).
- **All.** The range switch waits for history from the metrics store (M1-13); the chart shows the last hour and says so. Top users are by app until agents (M2).
- **Later parts of M1-12.** Disk health ("Good" without a source would overclaim), battery cycles and power draw, Bluetooth devices (decision #31), the Wi-Fi name (Location permission), "top actors by data" (no per-process network source before M2), and A7f, whose sources the app reads since M1-07. A7e's "energy impact" is Activity Monitor's undocumented score; the build shows the processor's power instead.

---

## B. Main window

Window 1180 × 760. Sidebar (`size-sidebar`, glass): Now, Activity, Agents, Network, Access, Scopes, System, with Settings reached from the app menu. Only Scopes shows a count, and only when review items wait. Toolbar: view title, time range (Now, Today, 7 days, custom), search and filter field, **depth dial** (segmented `1×  4×  16×` with its glyphs), Pause button. Detail views (a session, the scope editor, exposure and permission detail) have a back button before the title.

### B1 — Now, calm (L/D)

- Status sentence in `display`: "All quiet." Second line in `body`, `ink-2`: "2 agents are working. Nothing new since 09:40."
- Below it, two columns, so nothing clips at 760 px: **Working now** on the left and **Since you last looked** on the right, as in B2.
- **Working now**: one wide row per active agent or bot. Icon and badge, name, project and time active ("acme-api · 50 min"), a sentence of what it is doing ("Talking to Anthropic."), "14 services, 2 new", and a small flow sketch: the actor on the left, its top three services on the right with what each received, line thickness by data, names only.
- **Since you last looked**: five feed sentences, newest first, with relative times, and "See all activity".
- **Vitals**: CPU, Memory, Network, Battery and CPU temperature as hairline tiles in one row.

No Scopes count, no status color, a calm meter: fine is shown by absence and one sentence. [Jobs 1 and 2]

**What the build has of it** (M2-14; the departures are listed in `../engineering/views.md` §16.4): no flow sketch in 1.0, since with no system extension nothing tells how much was received, and no CPU temperature, since macOS does not say which sensor is the CPU's. The lines take the room the sketch leaves.

**Cursor is an app** (the owner's decision of 30 December 2026, M2-41; the reason is under B6). The frame's second row, "Cursor · storefront-web · 1 h 15 min" with 6 services, is in the app Claude Code's second session, which works in storefront-web inside Cursor and has 5. Under "Since you last looked" what Cursor itself did keeps its line, "Cursor received 4.1 MB from GitHub.", with the mark of an app. The same holds for B2 and C6.

### B2 — Now, needs you (L/D)

Set at 09:40. Status sentence: "One thing needs you now." Second line: "Claude Code is held. 2 agents are working." The hold card sits directly under it at full width: a `warn-soft` strip with "Held: Claude Code wants to send data somewhere new" and "Stops by itself in 0:24"; Who, Where ("Not recognized") and Why it was held (three signals, strongest first); Keep stopped (ink-filled), Allow once, Allow for this session, the text link "Add to scope…", and Show details. No default button. Below, the same two columns as B1: Working now, with Claude Code first, a Held chip and "Tried to send 1.2 MB somewhere new.", and Since you last looked, with the hold first ("Just now"); then vitals.

### B3 — Activity at 1× (L/D)

A feed. Groups by time: "Just now", "Earlier today", "Yesterday". Each line: actor icon, sentence, time. Bursts collapse into one line ("Claude Code downloaded 38 MB from npm."), which expands to the items. Only New and Stopped lines carry color, each with its glyph and word. Set at 10:02, so the 09:40 hold reads as resolved: "Stopped: Claude Code tried to send 1.2 MB to files.drop.example. You kept it stopped." Filter chips above: All, New, Held and stopped. (The first version of this spec also had an Agents chip; the frames do not draw one.) [NET-3, EXP-1]

### B4 — Activity at 4× (L)

**Cursor is an app** (M2-41; the reason is under B6), so here and in B3 the session that starts in storefront-web at 08:47 is Claude Code's, and Cursor's own rows have the mark of an app, no project and "Allowed" as their verdict, since an app has no scope. The same holds for F2 and X4.

The same events as a table at `size-row-compact`. Columns: Time, Actor, What happened, Destination (service name with host in `data-small` beneath), Sent, Received, Verdict. Events that are not connections (a file read, a session start, a permission use) show "Not a connection" as their verdict. Sortable. Selecting a row opens a detail strip at the bottom: the event's sentence, Who, Tool, Host, Port, First seen, Sent, Received and Verdict (with a "What is this?"), and "Add to scope" and "Stop".

### B5 — Activity at 16× (D)

Connections table in mono. Columns: Time (ms), Actor, Process and PID, Remote host, Address and port, Protocol, TLS, Sent, Received, Duration, Verdict, Rule. Time and Actor stay pinned while the other ten columns scroll sideways. Right-hand inspector pane (320 px): a compact B10 for the selected connection, with "Open full inspector" and "Copy as filter". The filter bar switches to expert syntax with completion (`verdict:`, `actor:`, `process:`, `host:`, `port:`, `tls:`, `sent:>1MB`) and a match count ("13 of 2,318 connections today"). "Record these connections" starts a capture scoped to the current filter. [INS-1, INS-6]

Still to confirm in the build: that pinned columns with sideways scrolling work in a native table.

### B6 — Agents (L/D)

A status line in `heading`: "2 agents are working. 1 is idle, and 1 bot is always on." One card with two groups: **Agents** and **Bots**. Each row is two lines at `size-row-2` (44 px; decision #6a):

- icon and badge;
- name over its state, with time active folded into the state line ("Working for 50 min", "Idle 22 min · active 1 h 35 min today", "Always on · 19 days");
- project over today's totals ("14 services, 2 new · sent 3.4 MB");
- scope name over "11 services allowed";
- a 60-second sparkline;
- a visible Pause button.

OpenClaw's exposure shows as a `warn` triangle with the neutral words "Reachable from your network". A "Possible agent" row sits last in Agents with a `notice` chip, "Talks to a model provider and runs other tools." and "Tell Sight what this is". Below, collapsed: "Apps (12)" and "macOS", each with a one-line summary. [ACT-2, ACT-5, ACT-7]

Row height: the frame draws the two-line rows at 56 px. Everything in them fits at 44 px (the two text lines are 32 px; the tile, button and chip are 28, 28 and 20 px), so they use `size-row-2`. The Apps and macOS disclosure rows are one line and are drawn at 40 px, which is not a token; their content fits `size-row`. C4, C5 and F3 reuse these rows.

**Where the app departs from the frame** (the owner's decision of 30 December 2026, M2-41). The frame has Cursor as an agent, with a project and a scope.

- **Why.** Cursor is an app that runs agents inside. A person's own work in it and its agent's are one program, which Sight cannot tell apart, so a row that says what "Cursor's agent" did would claim more than Sight knows (`../engineering/actors-and-agents.md` §3). An agent that runs in Cursor and has a program of its own, as Claude Code does, can be told apart, and has its row.
- **How.** The second row is a second session of Claude Code, "storefront-web · Inside Cursor", 5 services and 810 KB sent. Under Agents and Bots comes a group the frame does not have, **Apps with an agent inside**: Cursor's row, with the mark "Agent inside" in a neutral chip, why it has it ("Claude Code is running in it. Cursor's own agent can't be told apart from the app."), and what it used itself, 1 service and 300 KB sent. The two together are what the frame's row has: 6 services and 1.1 MB. "Apps (12)" reads "Other apps (at least 6)", since the row leaves out Cursor and counts the apps the sample day has; "at least", because Sight was not running for a part of that day's night (copy guide §5). Visual Studio Code has the same mark where a day has it; the sample day does not.
- **Where else.** C4, C5 and F3 repeat the list. B14, F6 and C3 say what Cursor's scope or its day was: in the app the scope and the day in storefront-web are that session's, and an app has no scope. D5 offers Cursor among the agents to confirm; it is an app there too.

### B7 — Agent session at 1× (L/D)

Header: back to all agents; icon, "Claude Code", Agent chip, "acme-api · Working for 50 min", Pause.

1. **Summary sentence.** "In this session Claude Code talked to 14 services (2 new), sent 3.4 MB, received 61 MB, and ran 212 commands."
2. **Timeline.** "09:12 to now · drag to select a range and filter everything below". Horizontal, three lanes: Commands (density bands, denser where busy; 212 single ticks are not drawable at this width), Network (bars sized by data; in scope is neutral, and only New and Stopped carry color, each with glyph and word), Files (markers for sensitive reads, "Read your AWS credentials file"). Under the lanes: "212 commands", "14 services, 2 new", "1 sensitive read". When file insights are off, the Files lane is a dashed strip: "Sight isn't watching files. Turn on file insights to see when agents read your keys." with "Turn on". Hover shows the sentence for that moment and follows the pointer; dragging selects a range and filters everything below (neither is drawn).
3. **Talked to.** "14 services, grouped by what they are": one ledger with a category column (Model providers, Code hosting, Package registries, Your own services, Analytics, Unrecognized). Each row has its status glyph and word (a neutral check and "In scope", "New", "Stopped") and one amount ("received 6.2 MB", "sent 8 KB", "nothing was sent"). A host name appears only for the unrecognized one. Then "6 more, all in scope. Show all 14".
4. **Scope card.** "Coding agent scope", "11 services allowed · new things are held." Edit.
5. **Reach card.** "Can use: 4 folders, 3 keys, 2 connected tools." Opens Access filtered to this agent.
6. **Resources.** "Claude Code and the tools it ran": CPU and memory for the session's process tree as two small charts.

[ACT-3, ACT-4, ACT-8, ACC-7]

### B8 — Agent session at 4× (L)

The same page as B7 seen closer. The timeline shrinks to one strip with its summary line. Lists become tables in B7's order:

- **Talked to**: service with hosts beneath, first seen, connections, sent, received, verdict ("Talked to 8 of 14 services · the other 6 are in scope").
- **Commands**: time, tool, what it did, duration ("6 of 212").
- **Tools it ran and what each one contacted.**
- **Connected tools (MCP servers)**, with what each reaches.

The first version of this spec called the last two "helpers and MCP servers"; the frames use the copy-guide vocabulary. There is no Files lane at 4×.

### B9 — Network, destinations (L/D)

Summary: "Today this Mac talked to 41 services. 2 addresses Sight doesn't recognize were stopped." A switch: By service, By actor.

By service is one ledger with categories as a left column, so twelve rows fit: Model providers, Code hosting, Package registries, Your own services, Messaging, Analytics, Content delivery, Unrecognized. Content delivery is a category (decision #6c); it is drawn on X5. Row: glyph, service name, owner, the actors that use it as a small icon stack, data today, first seen, status (In scope; Allowed, for an app that has no scope; New; Stopped; Stopped by you). In scope is neutral. At 4× a row opens in place to its host names, addresses, ports and connection counts (GitHub is shown open). Unrecognized is always expanded and sorted newest first, and shows the host, because the name is all we know. Then "29 more services, all in scope or allowed. Show all 41".

The By actor view is not drawn. [NET-2, NET-4, NET-7]

### B10 — Connection inspector at 16× (D)

A 640 px pane beside the list of the session's connections ("Connections", with the actor and project, newest first). Not a sheet. Top: a path diagram, Actor → process (`curl`, PID 48213) → name (`files.drop.example`) → address and port (`203.0.113.77:443`), with the verdict glyph and word on the line; then a one-sentence summary.

Sections in two columns, so Decision stays above the fold:

- **Who**: actor, session, process path, signed by, PID, parent chain.
- **Where**: host, how the name was learned, address and port, owner, category, first seen for this actor and for this Mac.
- **How**: transport, TLS version (with "Encrypted. Sight shows who is talking and how much, not what is said."), ALPN, certificate issuer and validity, or "name hidden" with its explanation.
- **How much**: sent, received, packets, how long it was held.
- **Decision**: the verdict ("Stopped by you at 09:40:31, after Sight held it for 24 s"), the scope and rule that decided, and the signals that contributed, strongest first, each with its strength in words: Strong, Medium or Light.

Each field has a "?" that explains it ("What is a PID?"). The frame draws it at 16 px; its click target is `size-hit` (28 px). Actions are pinned at the bottom: Add to scope, Record this connection, Copy as filter. [INS-1, SCP-5]

- Signal strength is shown in words, never as numbers (decision #6b), because numbers read as a threat score. The B10 frame still shows invented weights (0.46, 0.31, 0.23) under a "Weight" heading; build the words as P13 shows them. Real strengths come from the scoring.
- Not drawn: the rate chart in How much, and the Stop action.
- Open for engineering: what is known at hold time. The frame shows a certificate and a TLS version, which means the handshake ran, and "11 · setup only" packets. "Held before any data left" needs an exact definition, and the hold copy must match it.

### B11 — Capture at 16× (D)

Toolbar: back to Activity; "Capture" with its scope as a chip ("Claude Code · acme-api"); the recording state as a dot and "Recording" in the `danger` tint, with elapsed time; "Stop recording". The capture filter bar takes the place of the time range and search, one filter at a time ("Filter, for example host:registry.npmjs.org or protocol:dns"), with the packet count, size against the cap ("1.8 MB of 100 MB"), Export and Open in Wireshark. Three panes:

1. **Packets**: No., Time, Direction arrow, Source, Destination, Protocol, Length, and an Explain column in plain words ("Asks for the address of registry.npmjs.org").
2. **Layers**: the selected packet as an expandable tree (Frame, Ethernet, IP, TCP, TLS…), each field with name, value and a "What is this?" on hover.
3. **Bytes**: hex and ASCII, with the field selected in Layers highlighted.

One line says "Recording shows what was sent. Encrypted data stays unreadable." The selection is the only accent. The packet list follows the newest packet until one is selected, and the panes scroll on their own. [INS-2 to INS-8]

### B12 — Access (L/D)

Summary sentence: "3 agents can use 9 keys and 6 connected tools. 1 thing is reachable from your network."

Under it, an in-page index (Keys, Connected tools, Exposure, Startup items, Permissions, with counts), then the sections two-up, so the Permissions table starts above the fold:

- **Keys**: "Sight never reads or shows a key's value." Name ("AWS credentials · default profile"), where it lives and the last read when file insights are on ("In your home folder · last read by Claude Code, today 09:39"), and which agents can read it as an icon stack. Values are never shown.
- **Connected tools**: per agent, each MCP server or connector with what it reaches ("github · your repositories and issues").
- **Exposure**: "Programs that accept incoming connections". "This Mac only" is neutral. "Any device on your network" carries `warn` with the triangle glyph.
- **Startup items**: what launches by itself ("14 items · 1 added this week during a Claude Code session"), the new one flagged New.
- **Permissions**: "macOS gives and takes back permissions. Sight shows who holds them and what they did with them." Columns: App, What it can do (in words, "Can use your camera"), Granted, Last used, Sight can see. The coverage mark is neutral: "Sees use" or "Grant only"; where use is not visible, Last used reads "Not visible". Sorted worth a look first: a permission unused for 90 days (Loom) first, with its sentence and "Open System Settings", which opens the right pane; then Terminal, with the agents that hold its permissions through it ("↳ Claude Code, Codex through Terminal"); then the rest.

No pictograms for camera, screen recording or microphone: permissions are named in words, and the row's icon is the app. [ACC-1 to ACC-5, PER-1, PER-6 to PER-8]

### B13 — Exposure detail (L)

"OpenClaw accepts connections from any device on your network." With chips: Bot, Open to network, Always on · 19 days. What that means in two sentences, including that Sight sees the connections that arrive, not how the router is set up. Two diagrams side by side, "This Mac only" against "Any device on your network"; the current one is marked by outline, label ("OpenClaw is here") and lines, not by color alone. "Who connected recently" (when, from, received, sent). Details: reach and port at 4×, `*:8787 TCP` at 16×. Actions:

- **Limit to this Mac** is guidance in four steps, because Sight can't change another program's settings.
- **Stop incoming connections**: "Sight stops them at the network level until you undo it. OpenClaw keeps running and can still reach out."

An Undo bar follows the action.

### B14 — Scopes and review (L/D)

1. **Mode.** Three large tiles, each with its one-line description: Watch, Guard, Lockdown. The current mode carries the selection.
2. **Review** (only when non-empty). "3 things to review when you have a minute." Cards grouped by actor: "Claude Code reached 2 new services" with each listed, and batch actions "Add both to scope", "Allow for this session", "Stop these", with no primary button. An Undo bar appears after any action ("Added PyPI to Cursor's scope."); the frame shows it as the state after an action.
3. **Scopes.** "What each agent may reach". Rows: actor, project, preset, number of services, last changed.
4. **Rules** (advanced, collapsed, for power users): "The same scopes as a rule table, for people who want one."

Cursor is an app and has no scope (M2-41; the reason is under B6). Its row under Scopes is that of Claude Code's session in storefront-web, and the Undo bar's sentence can name an agent there, never Cursor.

[SCP-1, SCP-6, SCP-10]

### B15 — Scope editor (L)

A full pane, not a sheet: changes apply at once and the change history gives undo, so nothing is modal. Header: back to all scopes; actor and project, "11 services allowed · new things are held." Sections:

- **May reach**: a guest list of service names by category, each with a switch ("Turn one off and it leaves the list."), plus "Add a service or address". A line explains that programs on this Mac, like Postgres, aren't on the list because they never leave this Mac; this is why 11 are allowed while 12 are in scope.
- **Always ask** and **Never**.
- **Preset**: Coding agent, Model only, Trusted, Custom, with a sentence describing each.
- **When something new comes up**: Note it, Hold it, Stop it, with a sentence for the chosen one.
- A try-it field: "Would this be allowed?" with a live answer in plain words and its reason.
- **Change history** at the bottom, with Undo on the latest change.

[SCP-2, SCP-3]

### B16 — System (L/D)

A panel per metric: CPU, Memory, Network, Disk, Battery, Sensors, GPU, in three columns sharing one range control (1 h, 24 h, 7 d). In each, the chart leads, the current value sits beside the title, and the top users are listed **by actor**. Below the panels, "Top users right now, by actor" as a table (actor, processes, CPU, memory, network, energy impact). Whole-Mac lines are neutral; nothing uses a status color. This is the iStat-class view for people who want vitals at window size. At the 960 px minimum width the grid goes from three columns to two; panels keep their order and the table takes a full row.

### B17 — CPU detail (D)

Per-core bars split into performance and efficiency groups (they update once a second and ease over about 200 ms), a history chart with user and system stacked (dash as the second cue) and its peak named, load averages, uptime, chip, and a top-users table at 4× (actor, processes, CPU, energy impact) that expands to processes at 16× (process, PID, threads). An agent expands to the tools it ran.

**What the build follows for B16 and B17** (`../decisions.md` #57, #58). The range control also offers 30 d, as PRD VIT-8 asks. System at 1× shows the panels only; 4× adds the table of top users, whose rows open to their processes. The energy column reads "Power", in watts: "energy impact" is Activity Monitor's undocumented score.

**What the build follows for Sensors and GPU**, here and wherever else they are drawn (A7f, B1, B2, C6). No source gives the temperature of the processor, the GPU or the enclosure, or says which side a fan is on. So the value is the hottest sensor Sight can read, "58 °C, hottest"; the rows are SSD, Battery and Other sensors; and the fans are numbered. System shows the fans' rows and the power of the processor, the memory and the Neural Engine from 4×. A figure that cannot be read is left out, not called unavailable (`../decisions.md` #42), and one line under the grid says that these figures come from parts of macOS that Apple doesn't document. Each departure from the frames has its reason in `../engineering/vitals/README.md`.

### B18 — Permission detail (L/D)

One app and everything it has been given, answering three questions: what it was given, what it did with it, where it talks. Header: back to Access; app icon, name, kind, and "Set a scope". Summary sentence: "Zoom can use your microphone, camera and screen. This week it used the microphone for 3 h 10 min and talked to 9 services."

1. **Granted.** "Given and taken back in System Settings. Sight shows what was done with them." One row per permission: what it allows in plain words, granted when, last used, the coverage mark ("Sees use" or "Grant only"), and "Revoke in System Settings".
2. **What it did.** A timeline of observed uses by day: microphone and camera sessions with durations, protected folders opened. A permission whose use is not visible is a dashed lane: "Not visible. macOS gives no signal when this permission is used."
3. **Where it talks.** The app's services from Network, so access and destinations sit side by side.
4. **Shared with.** Agents and tools that hold these permissions through this app, or "No agent or tool holds these permissions through Zoom."
5. **Not visible.** Permissions whose use cannot be observed, each with one sentence ("Sight can see that Zoom has Screen recording, not what it does with it.") and "This is a limit of what macOS reports, not an error."

There is no separate Actions section: "Set a scope" sits in the header and "Revoke in System Settings" in each row, so each action sits beside the thing it acts on. Sight never says it granted or allows anything.

At 4× rows gain exact times, paths and hosts. [PER-1 to PER-8]

---

## C. Moments

### C1 — Hold prompt, sentence first (L/D)

The approved layout is `C1b-Hold-prompt.dc.html`, "sentence first": one title-size sentence, then each choice says what happens next. The two alternatives considered, C1 alt a (by the book) and C1 alt c (a path diagram), stay in `handoff/` as the record and are not built.

A floating panel, 440 wide, anchored under the menu bar item, on a solid surface. It must not take keyboard focus and has no default button, so someone typing cannot answer it by accident (the frames cannot show this).

- A strip on `warn-soft`: pause glyph, "Held", and on the right the countdown "Stops by itself in 0:24". The countdown appears once, here.
- **Who**, on one line: icon with badge, "Claude Code", Agent chip, "acme-api · through `curl`".
- The sentence, in `title`: "Claude Code tried to send 1.2 MB to an address Sight doesn't recognize."
- **Where**: `files.drop.example`, "Not recognized. No app on this Mac other than a browser has contacted it before."
- **Why it was held**: up to three signals as short lines, strongest first: "12 seconds earlier it read your AWS credentials file", "Upload: 1.2 MB, more than this agent usually sends to a new service", "New: no app on this Mac other than a browser has contacted it before".
- Choices, full width, each with its consequence under the label:
  - **Keep stopped** (first, ink-filled): "Nothing leaves. Claude Code keeps working."
  - **Allow once**: "This upload goes through. The next one is held again."
  - **Allow for this session**: "Allowed until Claude Code stops working in acme-api."
- Footer: the text link "Add to scope…" (ink, underlined), then "Pause Claude Code" and "Show details" (opens a compact B10).

Nothing in the panel is accent except the agent. [SCP-7]

### C2 — Notifications

Three system banners with exact text: Needs you, Heads-up, Daily digest. See `copy-guide.md` §6. macOS draws the banner; the frame is a stand-in, and Sight supplies the words. Only the hold has actions, at equal weight: "Keep stopped" and "Review". Needs you comes one at a time and is shown even during a Focus. Heads-ups are grouped and held back during a Focus. The digest comes once a day, at the time set in E3.

### C3 — Daily digest (L)

A short page, a 600 px note inside the window: the date, "Today on this Mac" with the digest line, one paragraph per actor, then "New today" and "Stopped today" side by side, then "Open review" with the review count. [EXP-4]

### C4 — Paused state (D)

The Agents view with agents paused. The toolbar Pause button shows as active and reads "Resume". A neutral banner states what is paused and since when ("Agents are paused since 10:02. Their network is stopped.") with "Resume" (ink-filled), which restores everything in one click. Under it, the option "Also freeze their programs", off by default, with its explanation. Each agent and bot row reads "Paused at 10:02 · was working for 50 min", shows a neutral Paused chip, and has its own Resume button, so one agent can be resumed without the others (decision #6d). A possible agent is not paused ("Not paused. Sight pauses it once you say it is an agent."), and Apps and macOS read "Not paused".

The frame has Cursor among the paused agents. Cursor is an app (the owner's decision of 30 December 2026, M2-41; the reason is under B6), so it is not paused: the row "Paused at 10:02 · was working for 1 h 15 min" is that of Claude Code's session in storefront-web, which runs inside it. An app with an agent inside reads "Not paused", as the other apps do.

### C5 — Classify a possible agent (L)

A sheet over the Agents view: "Is aider an AI agent?" Evidence in two lines ("It talks to a model provider (Anthropic)." "It runs other tools: git, pytest."). Choices, each with its consequence, none pre-selected: Agent, Bot, Just an app, Ask me later. Escape behaves as Ask me later. [ACT-5]

### C6 — Protection problem (L/D)

The Now view. Status sentence: "Network protection stopped unexpectedly." Second line: "It stopped at 10:01, 1 min ago. Vitals are still live." Then one `danger` block with glyph and label, "Network protection isn't running": what happened, "Your internet may pause for a moment", and two buttons: "Restart protection" (ink-filled) and "Turn off for now". Vitals keep working below, and Working now says once, "Connections aren't being watched right now." No fear wording. Restart progress and the return to calm are not drawn. [SCP-11, NFR-4]

---

## D. Onboarding (L)

| ID | Screen | Content |
|---|---|---|
| D1 | Welcome | "See what your Mac is doing, and who's doing it." The mark and the depth dial as the only illustration, with one line on the dial. "Free and open source. Nothing Sight sees leaves this Mac." Start |
| D2 | Vitals are live | A working Glance preview. "This already works. No permission needed." |
| D3 | See connections | Why network protection (a system extension) is needed, in two sentences, including that macOS installs and controls it and that it can be turned off again. A three-step guide with numbered callouts and dashed placeholders where system screenshots go; it never imitates a macOS prompt. "Turn on" and "Not now" |
| D4 | Learning | "For the next 7 days Sight only watches." What it learns, and that it will ask before changing anything. A seven-day strip and the Watch mode |
| D5 | Meet your agents | Agents found so far, each with its kind to confirm (Agent, Bot, Just an app). A possible agent has nothing pre-selected and offers "Ask me later" |
| D6 | Done | The meter enlarged with its rows named, and an arrow to the real menu bar item. "Sight lives here." |
| D7 | Recording helper (shown later, on first capture) | What it installs and why, what it never does, how to remove it. "Not now" and "Install helper" |
| D8 | File insights (shown later, from Access) | What Full Disk Access allows Sight to see and what it never stores, and that macOS decides. Says plainly that this is a large grant and that Sight watches itself the same way. "Not now" and "Open System Settings" |

D1 to D6 are one flow with step dots ("Step 1 of 6"), one title and one action per screen; each permission is asked only after the screen before it has shown the value. D7 and D8 are not part of first run and carry no step dots. Back and Continue transitions are not drawn. [ONB-1 to ONB-4]

## E. Settings (L)

Standard Settings window with six toolbar tabs. Switches and mode rows are real controls.

| ID | Tab | Contents |
|---|---|---|
| E1 | General | Open at login, appearance, updates (automatic checks, version, Check now), About |
| E2 | Menu bar | A preview; drag to arrange; meter rows (the Agents row stays on while protection is on, with the reason); the value beside the meter; update rate; separate items on or off; text or graph |
| E3 | Notifications | Which of the three kinds; whether holds come through a Focus, as its own switch; quiet hours; digest time; a link to the macOS notification settings |
| E4 | Protection | Mode as compact one-line rows with the copy-guide sentences (not the large tiles of B14); what happens when a hold times out (how long to wait, then for agents and bots, then for apps); learning period; pause behavior |
| E5 | Privacy and data | How long to keep things, export, delete everything, and a plain list of what leaves this Mac: two items, app update checks and registry updates, then "Nothing else."; and what never leaves |
| E6 | Advanced | Capture limits, registry updates, components and diagnostics, the recording helper, uninstall |

E5 lists two items because E6's registry update is also a download, so "update checks only" would not be true. In 1.0, which fetches no registry, the two are the check for updates and an update the person asks for. The update host and the version numbers (`0.1.0`) are placeholders until M6 (decision #6e), and the host that the frame draws is not the address (decision #180). Not drawn: confirmations for Delete everything, Remove and Uninstall, and reordering in E2.

**What 1.0 builds of these** (`../decisions.md` #195, #196): a tab exists only when it has a row, so 1.0 is planned with General, Menu bar, Privacy and data, and Advanced for the uninstall. General gains the licenses. Menu bar has the preview, the rows and the rate, with no separate items and no value beside the meter. Privacy and data shows how long things are kept without a choice, has no export, and gains the list of browsers. The departures are in `../engineering/views.md` §17.5, §17.7 and §20.8.

## F. States (one sheet per view)

For Glance (F1), Activity (F2), Agents (F3), Network (F4), Access (F5), Scopes (F6) and System (F7), show side by side:

1. **Empty**: fresh install, nothing recorded yet. One sentence, and an action only when there is something to do. Several views have no action here, because Sight finds things by itself.
2. **Loading**: skeleton rows at their final size, for under a second; never a spinner over the whole view. What is known at once (vitals, the mode) shows straight away.
3. **Unavailable**: network visibility is off or failed (on Access, file insights are off). Say which, offer the one fix, and keep in view what can still be shown. If protection failed rather than being turned off, the sentence says so and the button reads "Restart protection" (C6).
4. **Very little**: one item, in its normal place. A closing line says the list is complete, so the layout does not look broken or lonely.
5. **Very much**: ten thousand items. Grouping, sticky group headers with counts, bursts collapsed, and a filter with match counts.
6. **Offline**: the Mac has no connection. Said once, in neutral color ("This Mac is offline. Vitals keep running."). Vitals continue.

The window views on these sheets are 620 × 400 crops of the content area.

## X. Extremes

### X1 — Glance: glass clear, tinted, Increase Contrast

A3 in six variants: dark and light, each with glass clear over a colorful wallpaper, glass tinted, and Increase Contrast. Nothing a person reads sits on glass, so only the popover rim and the menu bar change. Increase Contrast follows `increaseContrast` in `design-system/tokens.json`.

### X2 — Now: glass clear, tinted, Increase Contrast

The top of B1 in the same six variants; the sidebar is the only glass in the window. To check on device: in the mock-up, dark theme with clear glass over a bright wallpaper puts sidebar labels near 3.9:1. The system's own material should handle it.

### X3 — Agent session with Increase Contrast (L/D)

B7 with Increase Contrast, in the same layout for comparison. Bars, density bands and captions go one ink step darker. New, Stopped and the file marker's label are set at weight 600, because the status colors have no Increase Contrast variant yet (decision #6f).

### X4 — Activity at 16×, ten thousand rows (D)

B5 with 10,412 connections. Rows are grouped by minute with sticky separators and load as you scroll ("Showing 1–200"). The filter shows a live match count, and Return applies it; Record captures only what it matches. Verdicts are neutral, so the table carries no color.

### X5 — Network, ten thousand rows (L)

B9 with 10,238 destinations. Unrecognized stays open at the top, newest first. Other groups collapse to one line with a sample of names, a count, their data and their match count, and open one at a time, so the list never draws ten thousand rows at once. Matches are counted as you type and shown per group; Return narrows the list to them. This artboard introduced the **Content delivery** category ("Pictures, video and page files. Opens grouped by owner."), now accepted for every Network view (decision #6c). The frame's text also says "mostly for Safari", which no longer holds, since where a browser connects is not kept (decision #98).
