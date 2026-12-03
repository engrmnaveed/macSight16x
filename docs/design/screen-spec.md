# 16x Sight — screen specification

Every artboard has an ID. Name artboards in Claude Design exactly `ID — Title` (for example `A3 — Glance, calm`) so the backlog and Claude Code can point at them. "L/D" means design both light and dark. Requirement IDs in brackets refer to `../product/PRD.md`. Wording and sample data come from `copy-guide.md`.

Shared rules for all screens:

- 1× shows sentences and service names. Host names, addresses, ports and process names start at 4×. PIDs, protocols and raw values start at 16×. One exception: an unrecognized destination shows its host name at 1×, because the name is all we know.
- Agents and bots carry the accent tint and their badge. Apps and system do not.
- A calm screen carries no status color.
- Every list has the five states in section F.

---

## A. Menu bar

### A1 — Meter states (L/D, plus tinted menu bar)

A reference sheet, not a screen. Show the 16-cell meter at true size (16 px in a 24 px bar) and enlarged 8×, for each state:

| State | Drawing | Meaning |
|---|---|---|
| Calm | Template cells, rows filled by level | Nothing needs you |
| Busy | Top rows full | High load, still nothing to decide |
| Review waiting | One agents-row cell becomes a small ring in `notice` | Notes are queued |
| Held | One agents-row cell becomes a pause shape in `warn`; pulses once | A connection is waiting for you |
| Stopped | One agents-row cell becomes an octagon in `danger` for 10 seconds, then returns to "review waiting" | Something was blocked |
| Paused | Agents row is four hollow cells | Agents' network is paused |
| Recording | A small solid dot to the right of the meter | A capture is running |
| Protection off | Whole meter at reduced opacity with a diagonal slash through the agents row | Only vitals are active |

Also show the optional value text beside the meter (for example `23%` or `↓4.2`) in `stat-bar` with tabular figures. [BAR-1, BAR-5]

### A2 — Separate items (L/D)

Each optional item in two styles, compact text and mini graph: `CPU 23%`, `MEM 61%`, `NET ↓4.2 ↑0.3`, `SSD 412 GB`, `BAT 78%`, a temperature item `58°`, and an Agents item (accent spark with a count). Show all seven together on a 13-inch menu bar to demonstrate why one combined item is the default. [BAR-2, BAR-6]

### A3 — Glance, calm (L/D)

Popover, 360 wide. Regions top to bottom:

1. **Header (56 px).** Meter at 32 px, status sentence in `heading` ("All quiet. 2 agents working."), mode pill on the right ("Guard ▾").
2. **Vitals strip (76 px).** Four equal tiles: CPU, Memory, Network, Battery (Disk on a desktop Mac). Each has a `micro` label, a `stat` number, and a 60-second sparkline. The network tile shows received and sent on two short lines. Clicking a tile opens that metric's dropdown content in place, with a back arrow.
3. **Active now.** Up to four actor rows at `size-row`: icon with kind badge, name in `body-strong`, one-line sentence in `caption` ("Working in acme-api · talking to Anthropic"), and on the right a 60-second activity sparkline. Agents and bots first. Hovering a row reveals a Pause button. A row's chevron expands it in place to 4×: its top three services with amounts.
4. **Everything else, one line.** "5 apps and macOS are also online." Expands to a short list.
5. **Footer (44 px), pinned.** "Pause agents" on the left, "Open 16x Sight" on the right.

No "Needs you" region in this state: it does not exist when empty. [BAR-3]

### A4 — Glance, needs you (L/D)

As A3, with:

- Status sentence: "One thing needs you now."
- A **Needs you** region directly under the header, above vitals: one compact hold card (who, where, one-line why, "Keep stopped" and "Allow once", countdown) and a line "3 more to review" that opens Scopes.
- The agent concerned is first in Active now with a `warn` pause glyph.

### A5 — Glance, first run (L/D)

Network visibility is not enabled yet. Header sentence: "Vitals are live." Vitals strip works. Where Active now would be: a single quiet card, "See who your Mac is talking to", one line of explanation, a "Turn on" button. No empty lists. [ONB-1]

### A6 — Glance, paused and protection off (L/D)

Two artboards. Paused: a banner under the header, "Agents are paused. Their network is stopped." with "Resume". Protection off: "Protection is off. Sight is only showing vitals." with "Turn on".

### A7a–f — Metric dropdowns (D, one L example)

One per metric, 360 wide, iStat-class density. Common structure: current value in `stat`, a history chart with a range switch (1 h, 24 h, 7 d), a breakdown, then **top users by actor**, each expandable to its processes.

| ID | Metric | Specifics |
|---|---|---|
| A7a | CPU | Per-core bars grouped performance and efficiency; user and system split; load averages; uptime |
| A7b | Memory | Pressure state as a word and a bar; app, wired, compressed; swap used |
| A7c | Network | Received and sent rates and totals; interface and Wi-Fi name; private and public address (public hidden until clicked); top actors by data |
| A7d | Disk | Each volume with free space bar; read and write rates; health status |
| A7e | Battery | Charge, state, time remaining, health, cycles, power draw; connected Bluetooth devices |
| A7f | Sensors | Temperatures grouped by area, fan speeds, power; hottest three first |

[VIT-1 to VIT-8, VIT-10]

---

## B. Main window

Window 1180 × 760. Sidebar (`size-sidebar`): Now, Activity, Agents, Network, Access, Scopes, System, with Settings reached from the app menu. Only Scopes shows a count, and only when review items wait. Toolbar: view title, time range (Now, Today, 7 days, custom), search and filter field, **depth dial** (segmented `1×  4×  16×`), Pause button.

### B1 — Now, calm (L/D)

- Status sentence in `display`: "All quiet." Second line in `body`, `ink-2`: "2 agents are working. Nothing new since 9:40."
- **Working now**: one wide row per active agent or bot. Icon and badge, name, project, time active, a sentence of what it is doing, "14 services, 2 new", and a small flow sketch: the actor on the left, its top three services on the right, line thickness by data.
- **Since you last looked**: three to five feed sentences, newest first, link to Activity.
- **Vitals**: the same four tiles as Glance plus temperature, in one row.

[Jobs 1 and 2]

### B2 — Now, needs you (L/D)

Status sentence: "One thing needs you now." The hold card sits directly under it at full width with all three choices. Everything else as B1, pushed down.

### B3 — Activity at 1× (L/D)

A feed. Groups by time: "Just now", "Earlier today", "Yesterday". Each line: actor icon, sentence, time. Bursts collapse into one line with a count ("installed 38 packages from npm"). Lines for New, Held and Stopped carry their glyph and tint. Filter chips above: All, Agents, New, Held and stopped. [NET-3, EXP-1]

### B4 — Activity at 4× (L)

The same events as a table at `size-row-compact`. Columns: Time, Actor, What happened, Destination (service name with host in `data-small` beneath), Sent, Received, Verdict. Sortable. Selecting a row opens a detail strip at the bottom.

### B5 — Activity at 16× (D)

Connections table. Columns: Time (ms), Actor, Process and PID, Remote host, Address and port, Protocol, TLS, Sent, Received, Duration, Verdict, Rule. Right-hand inspector pane (320 px) shows the selected connection (see B10). Filter bar switches to expert syntax with completion. A "Record" button starts a capture scoped to the current filter. [INS-1, INS-6]

### B6 — Agents (L/D)

Two groups: **Agents** and **Bots**. Each row: icon and badge, name, state (Working, Idle 22 min, Paused, Always on · 19 days), current project or projects, today's totals (time active, services, sent), scope name, Pause control. A "Possible agent" row appears with a `notice` chip and "Tell Sight what this is". Below, collapsed: "Apps (12)" and "macOS". [ACT-2, ACT-5, ACT-7]

### B7 — Agent session at 1× (L/D)

Header: icon, "Claude Code", kind chip, project `acme-api`, "Working for 50 min", Pause.

1. **Summary sentence.** "In this session Claude Code talked to 14 services (2 new), sent 3.4 MB, received 61 MB, and ran 212 commands."
2. **Timeline.** Horizontal, three lanes: Commands (ticks, denser where busy), Network (bars sized by data, tinted by verdict), Files (markers for sensitive reads; lane hidden with a one-line explanation when file insights are off). Hover shows the sentence for that moment. Drag to select a range and filter everything below.
3. **Talked to.** Services grouped by category, each with a check (in scope), a notice dot (new) or an octagon (stopped), and the amount.
4. **Scope card.** "Coding agent scope · 11 services allowed · new things are held." Edit.
5. **Reach card.** "Can use: 4 folders, 3 keys, 2 connected tools." Opens Access filtered to this agent.
6. **Resources.** CPU and memory for the session's process tree as two small charts.

[ACT-3, ACT-4, ACT-8, ACC-7]

### B8 — Agent session at 4× (L)

Same page with lists turned into tables: commands with time, tool and duration; destinations with host, first seen, connections, sent, received, verdict; helpers and MCP servers with what each contacted.

### B9 — Network, destinations (L/D)

A switch: By service, By actor. By service: categories as groups (Model providers, Code hosting, Package registries, Your own services, Messaging, Analytics, Unrecognized). Row: glyph, service name, owner, the actors that use it as a small icon stack, data today, first seen, status. At 4× rows gain host names, addresses, ports and connection counts. Unrecognized is always expanded and sorted newest first. [NET-2, NET-4, NET-7]

### B10 — Connection inspector at 16× (D)

For one connection, a full pane or a sheet. Top: a path diagram, Actor → process → name → address and port, with the verdict glyph on the line.

Sections: **Summary** (one sentence). **Who** (actor, session, process path, signing team, PID, parent chain). **Where** (host name, how the name was learned, address, port, owner, category, first seen for this actor and for this Mac). **How** (transport, TLS version, ALPN, certificate issuer and validity, or "name hidden" with its explanation). **How much** (sent, received, packets, duration, a rate chart). **Decision** (verdict, the rule or scope that decided, the signals that contributed, each with its weight). **Actions**: Add to scope, Stop, Record this connection, Copy as filter. [INS-1, SCP-5]

### B11 — Capture at 16× (D)

Toolbar: capture scope as a chip ("Claude Code · acme-api"), Record or Stop, elapsed time, size against the cap, Export, Open in Wireshark. Filter bar. Three panes:

1. **Packets**: No., Time, Direction arrow, Source, Destination, Protocol, Length, and an Explain column in plain words ("Asks for the address of registry.npmjs.org").
2. **Layers**: the selected packet as an expandable tree (Frame, Ethernet, IP, TCP, TLS…), each field with name, value and a "What is this?" on hover.
3. **Bytes**: hex and ASCII, with the field selected in Layers highlighted.

While recording, a `danger`-tinted dot and "Recording" sit in the toolbar. [INS-2 to INS-8]

### B12 — Access (L/D)

Summary sentence: "3 agents can use 9 keys and 6 connected tools. 1 thing is reachable from your network."

Groups:

- **Keys**: type glyph, name ("AWS credentials · default profile"), where it lives, which agents can read it, last read and by whom when file insights are on. Values are never shown.
- **Connected tools**: per agent, each MCP server or connector with what it reaches.
- **Exposure**: programs accepting incoming connections. "This Mac only" is neutral. "Any device on your network" carries `warn`.
- **Startup items**: what launches by itself, with "added during a Claude Code session" flagged.
- **Permissions**: every app that holds a macOS permission, one row each: app, permission, granted when, last used, and a coverage mark saying whether Sight can see use of that permission or only the grant. A permission unused for 90 days is flagged, with a button that opens the right pane of System Settings. Agents that hold a permission through the app that started them are listed under it ("through Terminal").

[ACC-1 to ACC-5, PER-1, PER-6 to PER-8]

### B13 — Exposure detail (L)

"OpenClaw accepts connections from any device on your network." What that means in two sentences, the port and addresses at 4×, who has connected recently, and actions: "Limit to this Mac" guidance and "Stop incoming connections".

### B14 — Scopes and review (L/D)

1. **Mode.** Three large segmented options, each with its one-line description: Watch, Guard, Lockdown.
2. **Review** (only when non-empty). Cards grouped by actor: "Claude Code reached 2 new services" with each listed, and batch actions "Add both to scope", "Allow for this session", "Stop these". An Undo bar appears after any action.
3. **Scopes.** Rows: actor, project, preset, number of services, last changed.
4. **Rules** (collapsed, for power users): classic rule table.

[SCP-1, SCP-6, SCP-10]

### B15 — Scope editor (L)

Sheet or pane. Header: actor and project. Preset picker (Coding agent, Model only, Trusted, Custom) with a sentence describing each. **May reach**: services by category with toggles, plus "Add a service or address". **Always ask**. **Never**. **When something new comes up**: Note it, Hold it, Stop it. A try-it field: "Would this be allowed?" with a live answer and reason. Change history at the bottom. [SCP-2, SCP-3]

### B16 — System (L/D)

A panel per metric: CPU, Memory, Network, Disk, Battery, Sensors, GPU. Each: current value, history chart sharing one range control, and top users **by actor**. This is the iStat-class view for people who want vitals at window size. Panels reflow from three columns to two at minimum width.

### B17 — CPU detail (D)

Per-core bars split into performance and efficiency groups, a history chart with user and system stacked, load averages, uptime, and a top-users table at 4× (actor, processes, CPU, energy impact) that expands to processes at 16×.

### B18 — Permission detail (L/D)

One app and everything it has been given. Header: app icon, name, kind. Summary sentence: "Zoom can use your microphone, camera and screen. This week it used the microphone for 3 h 10 min and talked to 9 services."

1. **Granted.** One row per permission: what it allows in plain words, granted when, last used, and the coverage mark.
2. **What it did.** A timeline of observed uses: microphone and camera sessions with durations, protected folders opened, by day.
3. **Where it talks.** The app's services from Network, so access and destinations sit side by side.
4. **Shared with.** Agents and tools that hold these permissions through this app.
5. **Not visible.** Permissions whose use cannot be observed, each with one sentence saying so.
6. **Actions.** "Revoke in System Settings" per permission, and "Set a scope" for the app.

At 4× rows gain exact times, paths and hosts. [PER-1 to PER-8]

---

## C. Moments

### C1 — Hold prompt (L/D, three layout variations)

A floating panel, 440 wide, anchored under the menu bar item. It must not take keyboard focus and has no default button, so someone typing cannot answer it by accident.

- Header on `warn-soft`: pause glyph, "Held: Claude Code wants to send data somewhere new".
- **Who**: Claude Code · acme-api · through `curl`.
- **Where**: `files.drop-example.net`, "Not recognized. No app on this Mac has contacted it before."
- **Why it was held**: up to three signals as short lines, strongest first.
- Choices: **Keep stopped** (first, most prominent), **Allow once**, **Allow for this session**. A text link "Add to scope…".
- Footer: countdown "Stops by itself in 0:24", "Pause Claude Code", "Show details" (opens a compact B10).

[SCP-7]

### C2 — Notifications

Three system banners with exact text: Needs you, Heads-up, Daily digest. See `copy-guide.md` §6.

### C3 — Daily digest (L)

A short page: one paragraph per actor, then "New today" and "Stopped today" lists, then "Open review". [EXP-4]

### C4 — Paused state (D)

The window with agents paused: toolbar Pause shows as active, a banner states what is paused and since when, agent rows show Paused, and "Resume" is one click. Include the option "Also freeze their programs".

### C5 — Classify a possible agent (L)

Sheet: "Is aider an AI agent?" Evidence in two lines (talks to a model provider, runs other tools). Choices: Agent, Bot, Just an app, Ask me later. [ACT-5]

### C6 — Protection problem (L/D)

"Network protection stopped unexpectedly." What happened, "Your internet may pause for a moment", and two buttons: "Restart protection" and "Turn off for now". [SCP-11, NFR-4]

---

## D. Onboarding (L)

| ID | Screen | Content |
|---|---|---|
| D1 | Welcome | "See what your Mac is doing, and who's doing it." The meter and the depth dial as the only illustration. Start |
| D2 | Vitals are live | A working Glance preview. "This already works. No permission needed." |
| D3 | See connections | Why a system extension is needed, in two sentences. A three-step guide that mirrors the macOS prompts with numbered callouts. "Turn on" and "Not now" |
| D4 | Learning | "For the next 7 days Sight only watches." What it learns, and that it will ask before changing anything |
| D5 | Meet your agents | Agents found so far, each with its kind to confirm |
| D6 | Done | Arrow to the menu bar item. "Sight lives here." |
| D7 | Recording helper (shown later, on first capture) | What it installs and why, how to remove it |
| D8 | File insights (shown later, from Access) | What Full Disk Access allows Sight to see and what it never stores |

[ONB-1 to ONB-4]

## E. Settings (L)

Standard Settings window with tabs.

| ID | Tab | Contents |
|---|---|---|
| E1 | General | Open at login, appearance, updates |
| E2 | Menu bar | Drag to arrange; meter rows; separate items on or off; text or graph; update rate |
| E3 | Notifications | Which of the three kinds, quiet hours, digest time |
| E4 | Protection | Mode, what happens when a hold times out (agents, apps), learning period, pause behavior |
| E5 | Privacy and data | How long to keep things, export, delete everything, and a plain list of what leaves this Mac (update checks only) |
| E6 | Advanced | Capture limits, registry updates, diagnostics, uninstall |

## F. States (one sheet per view)

For Glance, Activity, Agents, Network, Access, Scopes and System, show side by side:

1. **Empty**: fresh install, nothing recorded yet. One sentence and at most one action.
2. **Loading**: skeleton rows for under a second; never a spinner over the whole view.
3. **Unavailable**: network visibility is off or failed. Say which and offer the fix.
4. **Very little**: one item. The layout should not look broken or lonely.
5. **Very much**: ten thousand items. Show grouping, sticky headers, and how search and filters cope.
6. **Offline**: the Mac has no connection. Vitals continue. Say so once.
