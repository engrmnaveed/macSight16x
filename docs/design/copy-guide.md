# 16x Sight — wording and sample data

The words are part of the design. A non-technical person judges this product by whether its sentences make sense. Use these patterns and this sample data in every artboard so screens agree with each other.

This guide holds the patterns, the vocabulary and the strings that recur. The artboards in `handoff/` hold the exact wording of every screen. Strings added from the final design on 3 December 2026 (step P15) name the artboard they come from, so they can be checked against it.

## 1. Voice

- **Who did what to whom.** Actor first, everyday verb, then the service. "Claude Code sent 2.1 MB to GitHub."
- **Short.** One sentence per event. Two for an explanation.
- **Factual.** Describe, do not judge. "New for this agent", never "suspicious". Signals are stated as what was observed.
- **Calm.** No exclamation marks. No "threat", "attack", "breach", "alert" or "warning" as labels. "Stopped" and "Held" are the strongest words the product uses.
- **Direct about limits.** "Sight shows who was talking and how much, never what was said." On a live day of 1.0 this is not true, since no amount is shown there: no screen or help page of 1.0 says “how much” (M6-12).
- **Second person for the reader, name for the product.** "Waiting for you." "Sight held this connection." The short name in sentences is "Sight", never "the Sight".
- **Never overclaim.** No "fully protected", "blocks everything" or "impossible". Say what was seen and what was done.
- **Never sound like the system.** Sight reports and holds limits. It does not "grant", "authorize" or "allow access to your Mac".
- Sentence case. Contractions are fine. Numbers as numerals.
- The base language is US English.

## 2. Vocabulary by depth

| Technical term | At 1× | At 4× | At 16× |
|---|---|---|---|
| Process | "a tool Claude Code ran" or the app's name | Tool name (`curl`) | Process name, PID, path |
| Destination host | The service's name ("GitHub"). If unrecognized: "an address Sight doesn't recognize" plus the host | Service name and host | Host, address, port |
| Connection / flow | "talked to", "connection" | Connection | Connection, flow ID |
| Bytes out / in | "sent" / "received" | Sent / Received | Sent / Received, packets |
| DNS lookup | Not shown | "looked up" | DNS query and answer |
| TLS | "encrypted" (only when relevant) | Encrypted | TLS 1.3, ALPN, certificate |
| Port | Not shown | Port | Port and service name |
| First seen | "new" | New · first seen 09:40 | First seen for actor and for Mac |
| Allowlist | "scope", "may reach" | Scope | Scope and matching rule |
| Blocked | "stopped" | Stopped | Stopped, rule, signals |
| Paused flow | "held" | Held | Held, time waited |
| Listening on all interfaces | "accepts connections from any device on your network" | Open to network · port 8787 | `*:8787` TCP |
| Listening on loopback | "this Mac only" | This Mac only · port 5432 | `127.0.0.1:5432` |
| Permission | What it allows: "can use your microphone", "can read all your files" | Permission name · granted 12 Mar | Service name, authorization value and reason |
| MCP server | "connected tool" | MCP server `github` | Command, transport, endpoint |
| System extension | "network protection" | Network protection | Extension state, version |
| Packet capture | "recording" | Recording | Capture, pcapng |

Kinds of actor are always called **app**, **agent**, **bot** and **system**. Do not introduce "process", "service" (for local things), "daemon" or "client" as labels.

Two entries in the list of agents for one product, such as an agent and its helper, have names a person can tell apart: "Example Agent" and "Example Agent helper" (`../engineering/actors-and-agents.md` §3: no two entries share a name).

## 3. Sentence patterns

| Event | Pattern | Example |
|---|---|---|
| Session start | {Agent} started working in {project}. | Claude Code started working in acme-api. |
| Ongoing | {Actor} is talking to {Service}. | Claude Code is talking to Anthropic. |
| Sent / received | {Actor} sent {amount} to {Service}. | Claude Code sent 2.1 MB to GitHub. |
| Burst | {Actor} downloaded {size} from {Registry}. | Claude Code downloaded 38 MB from npm. |
| Through a helper | A tool {Agent} ran ({tool}) contacted {Service}. | A tool Claude Code ran (npx) contacted Toolchain telemetry. |
| New | New: {Actor} contacted {Service} for the first time. | New: Claude Code contacted Toolchain telemetry for the first time. |
| Held | Held: {Actor} tried to send {amount} to {Service}. Waiting for you. | Held: Claude Code tried to send 1.2 MB to files.drop.example. Waiting for you. |
| Held, then kept stopped | Stopped: {Actor} tried to send {amount} to {Service}. You kept it stopped. | Stopped: Claude Code tried to send 1.2 MB to files.drop.example. You kept it stopped. (B3) |
| Stopped | Stopped: {Actor} tried to reach {Service}. It's outside its scope. | Stopped: Codex tried to reach an address Sight doesn't recognize (203.0.113.42). It's outside its scope. |
| Sensitive read | {Agent} read {thing}. | Claude Code read your AWS credentials file. |
| Exposure | {Bot} accepts connections from any device on your network. | OpenClaw accepts connections from any device on your network. |
| Permission use | {App} used your {thing} for {duration}. | Zoom used your microphone for 43 min. |
| Permission granted | {App} was given {permission}. | Raycast was given Accessibility. |
| Inherited access | {Agent} can {ability} through {app}. | Claude Code can read all your files through Terminal. |
| Unused grant | {App} can use your {thing} and hasn't in {n} days. | Loom can use your camera and hasn't in 90 days. |
| Not visible | Sight can see that {App} has {permission}, not what it does with it. | Sight can see that Raycast has Accessibility, not what it does with it. |
| Where an agent runs | {project} · Inside {app} | acme-api · Inside Terminal |
| An agent in an app | {Agent} is running in it. | Claude Code is running in it. |
| Several agents in an app | {Agent} and {Agent} are running in it. | Claude Code and Codex are running in it. |
| An app with its own agent | {App}'s own agent can't be told apart from the app. | Cursor's own agent can't be told apart from the app. |
| Its connections, in Network | This may include what {App}'s own agent connected to. | This may include what Cursor's own agent connected to. |
| Session summary | In this session {Agent} talked to {n} services ({m} new), sent {x}, received {y}, and ran {k} commands. | In this session Claude Code talked to 14 services (2 new), sent 3.4 MB, received 61 MB, and ran 212 commands. |

## 4. Status sentences

| State | Sentence |
|---|---|
| Calm | All quiet. |
| Calm, agents active | All quiet. 2 agents working. |
| Busy | Busy: Claude Code is using most of the CPU. |
| Review waiting | 3 things to review when you have a minute. |
| Held | One thing needs you now. |
| Stopped | Stopped 1 connection from Claude Code. |
| Paused | Agents are paused. |
| First run | Vitals are live. |
| Protection off | Protection is off. Sight is only showing vitals. |
| Failure | Network protection stopped unexpectedly. |
| Offline | This Mac is offline. |

In Glance the sentence can carry a short second line in `caption`: "2 agents working." under "All quiet." (A3), "This Mac is offline." under "All quiet." (F1). In the window it is a full sentence in `body`: "2 agents are working. Nothing new since 09:40." (B1), "Claude Code is held. 2 agents are working." (B2), "It stopped at 10:01, 1 min ago. Vitals are still live." (C6).

## 5. Controls and explanations

**Buttons:** Keep stopped · Allow once · Allow for this session · Add to scope · Stop · Pause · Resume · Review · Show details · Record · Stop recording · Turn on · Not now · Undo.

**Modes:**

- **Watch** — Sight watches and learns. Nothing is stopped unless you pause it or set a rule.
- **Guard** — Agents stay within their scopes. Anything unusual is noted or held.
- **Lockdown** — Only what scopes allow gets through. Everything else is stopped.

The Watch line is the owner's (`../decisions.md` #51): a pause and the person's own Stop rules work in Watch, and Watch never holds. Lockdown stops agents, bots and any actor the person has given a scope, and lets other apps and macOS through (#51), so its line says more than Lockdown does, and needs new words before a screen shows it. Proposed, for the owner to accept or change: "Agents, bots and anything you gave a scope get only what their scopes allow. Other apps and macOS are not stopped."

**The hold choices** each state their consequence under the label (C1):

| Choice | Consequence |
|---|---|
| Keep stopped | Nothing leaves. Claude Code keeps working. |
| Allow once | This upload goes through. The next one is held again. |
| Allow for this session | Allowed until Claude Code stops working in acme-api. |

**Status words**, in chips and table cells:

| Word | Used for | Artboards |
|---|---|---|
| In scope | Within the actor's scope. Drawn neutral | B4, B7, B8, B9 |
| Allowed | The status of an app that has no scope | B9, F4 |
| New | First contact, noted and waiting in review | B4, B7, B9 |
| Held | Waiting for the person's decision | A4, B2 |
| Stopped | Stopped by a scope or a rule | B4, B7, B9 |
| Stopped by you | Held, then kept stopped by the person | B9, B14, X5 |
| Not recognized | A destination Sight doesn't recognize | 00, B4, B8 |
| Not a connection | The verdict of an event that is not a connection (a file read, a session start) | B4 |
| Paused | An agent or bot whose network is paused. Neutral, with the pause glyph | A6, C4 |
| Not paused | Apps, macOS and possible agents while agents are paused | C4 |
| Possible agent | A program that may be an agent, until the person says what it is | B6, C5, D5 |
| Not in effect | A saved scope while network visibility is off | F6 |
| Not watched | A key's last read while file insights are off | F5 |

**Coverage marks** say what Sight can see of a permission. They are neutral, never colored:

- **Sees use**: Sight can see when the permission is used. (B12, B18)
- **Grant only**: Sight can see that the app holds the permission, not when it is used. (B12, B18) In the Last used column such a permission reads "Not visible" (B12); in B18's Granted row it reads "use is not visible to Sight".

**Signal strength.** In the inspector's Decision section the signals are listed under "Signals, strongest first", each with its strength as a word: **Strong**, **Medium** or **Light** (P13). Never a number: numbers read as a threat score (decision #6b in `../decisions.md`). Strong is a signal of 4 points or more, Medium 2 or 3, Light 1 (#50); the points are never shown.

**A name Sight can't confirm.** A connection to an address can carry names that nothing ties to that address: the word of the program that opened it, or a DNS answer. They are no evidence of where it goes. The signal for a bare address then reads "It has no name Sight can confirm, only an address" (**proposal**): there is a name, so Sight never says there is none, and it never shows that name as the destination (policy-engine §3.1).

**An agent's tools at 4×:** "Tools it ran and what each one contacted" and "Connected tools (MCP servers)" (B8). The resources heading at 1× is "Claude Code and the tools it ran" (B7). In top-users tables, an agent's process count reads "4 it ran" (B17).

**An app with an agent inside** (M2-41; no artboard draws it). An app that a known agent runs in, for as long as both run, and an app with an agent of its own have a mark beside their name, "Agent inside": neutral, with the four-point spark, never in the accent, since the app is not an agent. The app stays an **app** in every count and every sentence.

- Where the pointer rests on the mark: "An agent runs inside this app, or the app has one of its own. An agent Sight can tell apart has its own row. Everything else is shown as the app's."
- In the Agents list these apps are a group, "Apps with an agent inside", and the row for the rest reads "Other apps (6)". With none of them it reads "Apps (6)". On a day with a time that Sight did not see, the count is a lower bound and says so: "Other apps (at least 6)". The sample day (§8) is such a day, since Sight was not running from 03:25 to 07:41.

**Paused** (A6, C4):

- Glance: "Agents are paused." with "Their network is stopped." and "Resume"; rows keep their last sentence ("Last talked to Anthropic"); the footer reads "Resume agents". (A6)
- Window banner: "Agents are paused since 10:02. Their network is stopped." (C4)
- Row: "Paused at 10:02 · was working for 50 min", with its own Resume. (C4)
- Option: "Also freeze their programs", with "Pausing stops their network and leaves their programs running. Freezing stops the programs too, until you resume." (C4)
- A possible agent: "Not paused. Sight pauses it once you say it is an agent." (C4)

**Destination categories** (B9, X5): Model providers, Code hosting, Package registries, Documentation, Your own services, Messaging, Analytics, Content delivery, Unrecognized. Content delivery is described as "Pictures, video and page files. Opens grouped by owner." (X5; decision #6c). The frame adds "mostly for Safari", which no longer holds: where an app on the list of browsers connects, or a program that could not be told from one in time, is shown live and never stored (decision #98), so no category counts it, except inside an agent's or a bot's session, where it is that agent's activity and is kept and counted. Known limit: Sight can also record destinations when it misses a browser ([security and privacy](../engineering/security-privacy.md) §4). Words about what is not kept never say that its program is a browser unless Sight knows it. Documentation is the ninth, added for the Coding agent preset, which names it (decision #50); the frames do not draw it yet, for design. A service whose owner is unknown shows "Owner not known" (B9).

**This Mac only** is a class of address, not a category: it comes from the address alone, never from a name, so a connection to loopback reads "This Mac only" whatever name it carries (`../engineering/destinations.md` §4, decision #56).

**An address of a local network** (**proposals**, M6-20), with no name Sight can tie to it, says in a sentence what the address alone says, and no more:

- A link-local address: "an address on a local network (169.254.7.12)".
- A private address: "an address on a private network (192.168.1.20)".
- Neither says "a device" or "your network": the address may be this Mac's own, or a virtual machine's on it, and a private one may be a VPN's.
- Never that such an address is safe, trusted or known. An address in the range that carriers share between their customers (`100.64.0.0/10`) is neither, and reads like any other address.

**"What is this?" examples:**

- *Anthropic* — Anthropic runs Claude. Claude Code sends your prompts and the code it's working on here to get answers.
- *npm* — The public library of JavaScript packages. Tools download code from here when they install dependencies.
- *New* — The first time this agent has contacted this service. New isn't bad. It's worth a look.
- *Held* — Sight paused this connection before any data left. It's waiting for your decision.
- *Scope* — The list of services an agent may reach. Anything outside it is noted, held or stopped, depending on your settings.
- *Encrypted* — Sight shows who is talking and how much, not what is said. (Not in 1.0, which shows no amounts: M6-12.)
- *Name hidden* — Sight couldn't see which site this connection goes to. It can only show the address.
- *Not visible* — macOS gives no signal when this permission is used. Sight can show that the app has it, not what the app does with it.
- *Through Terminal* — Programs started from an app share its permissions. Anything you run in Terminal can do what Terminal is allowed to do.
- *Agent* — A program that carries out tasks on its own once you've asked, including running other tools.
- *Bot* — An agent that keeps running without you, often for days.

**Why a name is hidden** (NET-7; for the second part of M2-08, `../decisions.md` #61, accepted as proposals the owner may object to). The first reason that applies is given, in one line, and never carries text from the connection.

| Reason | When | Line |
|---|---|---|
| Encrypted Client Hello | The connection offers Encrypted Client Hello and sends no server name | It uses Encrypted Client Hello, which hides the site's name. |
| A name Sight can't read | The server name breaks the name rule | It named the site in a form Sight can't read. |
| Not a standard start | The first message is a ClientHello that breaks its format | Its encrypted connection didn't start in the standard way, so Sight read no name. |
| Too large | The first message is longer than Sight reads | Its encrypted connection started with more than Sight reads, so Sight read no name. |
| Address only | It connected to an address and named no site, and no lookup named the address | It connected to an address and didn't name the site. |
| Not encryption Sight can read | It does not start with TLS: unencrypted, encryption that starts later, or a proxy | It doesn't start with encryption Sight can read. It may be unencrypted, start encryption later, or go through a proxy. |
| Maybe QUIC | UDP to port 443 | It may use QUIC, which Sight can't read names from yet. |
| Closed first | It closed before sending anything | It closed before sending anything. |
| Start not seen | Sight did not see its first bytes | Sight didn't see this connection start, so it read no name. |
| No lookup seen | None of the above, and lookups are visible | Sight saw no lookup for this address. It may have been encrypted, or made before Sight started. |
| Lookups not visible | The same, where lookups cannot be seen | Sight can't see lookups on this Mac, so it has no name for this address. |

Not hidden, and said otherwise: a connection still waiting for its first bytes reads "Not named yet."; where names are not covered at all, an address has the last line of the table, and a page of addresses the same line said of several (“A day of addresses”, below); a name sent beside Encrypted Client Hello is shown with "It sent this name with Encrypted Client Hello, so it may stand in for the real one." Words about Encrypted Client Hello always say "may". Under "Name from" (B5, B10), a name the connection itself carried reads "Connection", beside "DNS answer" and "TLS server name". No line offers to turn network visibility on for a name: 1.0 has none to turn on.

**Empty and unavailable states:**

- Agents, below the rows or the empty state — "Sight recognizes agents by a list that comes with the app. An agent that isn't on the list isn't shown as one."
- Now, under "Since you last looked" with "See all activity" — "Sight saw too much activity to sum up here."
- Day pages while the record opens or cannot open
  - “Sight is opening its record.”
  - “This copy of Sight isn't recording.” Follow with “Another copy was already open, so this one only shows live vitals.” or “Sight couldn't tell whether another copy was open, so this one only shows live vitals.”
  - “Sight couldn't open its stored data.” Give the known cause, if any, then "Sight isn't adding to the record, but vitals are still live." The causes are “A newer version of Sight saved this record.” “The record may be damaged.”
- Day pages while writing is held
  - “Sight isn't recording new connections.” Follow with one of “It couldn't read the lists it needs to recognize agents and browsers.” “It can't use the new list of browsers yet.” “It still can't use the new list of browsers. Recording may not resume on its own.” “Sight keeps trying, but there may be gaps in the record.”
  - “Today's connections can't be shown yet.” “Sight is clearing stored data first.”
  - As known, “An agent is running that isn't listed.” “2 agents are running that aren't listed.” “Sight can't tell right now which agents are running.”

- Activity, empty: "Nothing yet. Activity appears here as soon as something on your Mac goes online."
- Agents, empty: "No agents found. When you run one, it appears here by itself." Where the card "Apps with an agent inside" stands under it on the page, the first sentence is "No agents found outside the apps below." and the second stays (the owner's decision of 30 December 2026, M2-41).
- Review, empty: "Nothing to review."
- Network visibility off: "Connections aren't visible yet. Turn on network visibility to see who your Mac is talking to."
- File insights off: "Sight isn't watching files. Turn on file insights to see when agents read your keys."
- Network visibility not yet on, in Glance: "See who your Mac is talking to", then "Sight can show which apps and agents are online, and where they connect. It needs your permission first." (A5)
- Protection off, in Glance: "Connections, agents and scopes are not being watched." (A6)
- Protection failed, in the window: "Network protection isn't running", then "Network protection quit and hasn't come back by itself. Until it's running again, Sight can't see connections or hold agents to their scopes." and, where agents are listed, "Connections aren't being watched right now." (C6)

**A vital without a value.** Each state has its own look and words, so an unknown value is never shown or read as zero (A3 tiles, and every vitals view after them). The trend is what the sparkline shows over its minute; it is read only after a value.

| State | Shown | VoiceOver |
|---|---|---|
| A value | "23%", "↓ 4.2 MB/s", "↓ <1 KB/s" (section 7) | "23%, steady"; the network tile reads "Received, 4.2 megabytes per second, rising. Sent, 310 kilobytes per second, steady." Rates are read exactly, even where the tile shows the compact form |
| Trend | — | "rising", "falling", "steady", or "no trend yet" when the minute has too few readings. It describes only the minute the sparkline draws; with no reading in that minute there is no line and nothing is said about a trend |
| Not read yet | A placeholder block at the value's size | "not read yet" |
| Unavailable | "Unavailable" | Only the cause the source gives: "not available on this Mac" (no such hardware), "not available without more access", "not available on this version of macOS"; with no cause, "not available". The help tag says the same as a sentence: "Not available on this Mac." |
| Inside a gap, the last read gave nothing, or the newest reading is older than its source's interval allows | "No reading" | "no reading right now" |
| A value that cannot be right, a share above 100% among them | "—" (section 7) | "no valid reading" |

**A figure on its way** (**proposal**; ruled on 23 December 2026). Temperatures and power are read only while someone looks, so the first figure takes some seconds. Until it comes, its place shows the block of "Not read yet", for at most 31 seconds, and after that "No reading". So a figure that is only on its way never reads "No reading". A sensor that stops while someone looks goes back to the block in the same way: its last figure is never shown as the current one.

A name read from the system (a volume, an interface, later a process) is shown without control, direction or other invisible characters. If nothing readable is left (only spaces, no-break spaces included, or characters that draw nothing), it reads "No readable name", never an empty space.

**Metric dropdowns** (A7, added with M1-12; the owner may object to any of them). Each is a fixed label beside a formatted value, so no sentence is composed from a count.

| Where | Words |
|---|---|
| Chart title | "Last hour", with the unit for sizes and rates: "Last hour · GB". The time axis ends at "now" |
| A7a | "12 cores" ("1 core") under "CPU", and no second line for a count that cannot be right, never "0 cores"; "Cores" over the bars; "User", "System"; "Load average", "Uptime" |
| A7b | "15 GB used of 24 GB" under "Memory" (§7: no decimal from 10 GB up), or "— used of 24 GB" when memory used is above installed memory, which cannot be right; "Pressure" with "Normal", "Elevated" or "High" (the system's normal, warning and critical levels; never "warning", §1), and "Not reported yet" until the system first reports a level, which can take a whole session (quiet text, not a skeleton: nothing is loading); "App", "Wired", "Compressed"; "Swap used" with "None" while no swap is set up |
| Top users | "Top users", "by app · share of CPU", "by app · memory in use" ("by app" until agents, M2; F7); under an open app, "4 more" |
| What a list covers (decision #33) | A row each: "Covers" with "Your processes" (or "All processes", once the helper can read them); "Could not be read" with the count; "Not measured yet" with the count of apps and processes that have no figure yet |
| CPU no listed process accounts for | "Not in this list" with a percentage, and the help tag "Some processes can't be measured, and some start and end between updates." It names no owner |
| A7e, while charging | "Until full", where discharging reads "Time left" (A7e) |
| A7c, the public address | "Hidden until you ask" and "Show" (A7c); if the lookup fails, "Lookup failed" with "Try again" |
| In Glance | "Back" (Command-[) returns from a dropdown to Glance; "Open System", in the footer of a dropdown, opens the main window at System: at its CPU detail from the CPU dropdown, at its overview from the others (M1-13; the footer shows once the dropdowns are swapped into Glance, M1-12's second part) |
| Energy, in A7e and System's top users | "Power", in watts. Never "Energy impact", Activity Monitor's own score, which has no unit and no documented formula (`../decisions.md` #58) |

VoiceOver reads each of these as one element, its label and then its value, in these words (A7; examples from the sample data). A value that is not read yet, unavailable, without a reading or cannot be right reads as in "A vital without a value" above.

| Element | Label | Value |
|---|---|---|
| Header, one heading | The metric's name: "CPU", "Memory" | Its value, then the second line: "23%, 12 cores"; "61%, 15 gigabytes used of 24 gigabytes", or "61%, no valid reading used of 24 gigabytes" in the dash form |
| Back button | "Back" | — |
| Chart | "CPU, last hour" | Each series with its value now and its highest point: "User, 17%, highest 44% at 9:14 AM. System, 6%, highest 12% at 9:14 AM." |
| Per-core bars | "Cores" | "12 cores, from 6% to 44%", and "2 with no reading" after it when some have none |
| User and system bar | "User and system" | "User, 17%, System, 6%" |
| Load averages | "Load average" (the label beside the values is not read again) | "2.41 over 1 minute, 2.18 over 5 minutes, 1.96 over 15 minutes"; three of the same state once ("not read yet") |
| Uptime | "Uptime" | "6 days" |
| Pressure | "Pressure" | "Normal", "Elevated" or "High"; "not reported yet" until the first report |
| Bar of installed memory | "Memory in use" | "Of 24 gigabytes: App, 9.8 gigabytes, Wired, 3.1 gigabytes, Compressed, 1.7 gigabytes" |
| App, Wired, Compressed, Swap used | The label | Its value: "9.8 gigabytes", "None" |
| Top users before the first pass | "Top users" | "not read yet" |
| A top user's row | Its name: "Xcode" | Its figure, then what its bar is a share of: "5%, 22% of CPU in use"; "3.2 gigabytes, 22% of memory in use". A figure above the Mac's own figure is read alone ("13%"): never a share above 100%. A figure that cannot be right reads "no valid reading", with no share |
| Its chevron | "Show the processes behind Xcode" or "Hide the processes behind Xcode" | — |
| A process under an open app | Its name | Its figure: "3%" |
| What a list covers, a line each | "Covers"; "Could not be read"; "Not measured yet" | "Your processes"; "214"; "37" |
| Not in this list | "Not in this list" | "7%", with the help tag's sentence as its hint |

**State sheets.** The words each view uses for its states (F1 to F7). Loading states have no sentence: skeleton rows only, for under a second. Where protection failed rather than being turned off, the sentence is "Network protection stopped unexpectedly." and the button reads "Restart protection" (F1, F2, C6). Where Sight can see agents and only possible agents cannot be found, Agents says "No agents found." with the line about possible agents under it, and not the Unavailable card (`../engineering/views.md` §14.5).

| View | State | Wording |
|---|---|---|
| Glance (F1) | Empty | Nothing yet. Activity appears here as soon as something on your Mac goes online. |
| Glance (F1) | Unavailable | Connections aren't visible yet. Turn on network visibility to see who your Mac is talking to. · Turn on |
| Glance (F1) | Very little | 1 agent working. · macOS is also online. |
| Glance (F1) | Very much | 5 more agents and 3 bots · 38 apps and macOS are also online. |
| Glance (F1) | Offline | This Mac is offline. (under "All quiet.") · rows: Waiting for a connection |
| Activity (F2) | Empty | Nothing yet. · Activity appears here as soon as something on your Mac goes online. |
| Activity (F2) | Unavailable | The network visibility sentence and Turn on, then "Earlier today what Sight can still see" |
| Activity (F2) | Very little | That's everything so far today. |
| Activity (F2) | Offline | This Mac is offline. Vitals keep running. · event: This Mac went offline. |
| Agents (F3) | Empty | No agents found. · When you run one, it appears here by itself. |
| Agents (F3) | Empty, over "Apps with an agent inside" (the owner's decision of 30 December 2026, M2-41; not in the frame) | No agents found outside the apps below. · When you run one, it appears here by itself. |
| Agents (F3) | Unavailable | Network visibility is off. · Sight finds agents by seeing which programs talk to model providers. Turn on network visibility to see the agents on this Mac. · Turn on · Vitals keep working without it. |
| Agents (F3) | Very little | 1 agent is working. · Bots and other agents appear here when they run. |
| Agents (F3) | Offline | This Mac is offline. Vitals keep running. |
| Network (F4) | Empty | Nothing yet. · Destinations appear here as soon as something on your Mac goes online. |
| Network (F4) | Unavailable | Connections aren't visible yet. · Turn on network visibility to see who your Mac is talking to. · Turn on |
| Network (F4) | Very little | This Mac has talked to 1 service so far. · More appear as apps and agents go online. |
| Network (F4) | Very much | 10,238 destinations today · Matches are counted as you type. Return narrows the list. |
| Network (F4) | Offline | This Mac is offline. Vitals keep running. |
| Access (F5) | Empty | Nothing yet. Keys, connected tools and permissions appear here as Sight finds them. |
| Access (F5) | Unavailable | The file insights sentence and Turn on; last read shows "Not watched" |
| Access (F5) | Very little | 1 agent can use 1 key. Nothing is reachable from your network. · Connected tools: None yet · Exposure: Nothing accepts incoming connections · Startup items: 14, none new this week · Permissions: 2 apps hold one |
| Access (F5) | Offline | This Mac is offline. Vitals keep running. · Access is read from this Mac, so this page stays current while you're offline. |
| Scopes (F6) | Empty | Nothing to review. · Scopes appear here when you run an agent. |
| Scopes (F6) | Unavailable | Network visibility is off. Your scopes are saved, and nothing is holding agents to them. · Turn on · scopes: Not in effect |
| Scopes (F6) | Very little | Nothing to review. · Other agents get a scope the first time they run. |
| Scopes (F6) | Offline | This Mac is offline. Vitals keep running. |
| System (F7) | Empty | Collecting. Charts fill in as the minutes pass. |
| System (F7) | Unavailable | This Mac doesn't report fan speed. Temperatures still work. · Protection is off, so top users are listed by app, not by agent. · Turn on · Top users by app |
| System (F7) | Offline | This Mac is offline. Vitals keep running. · No connection since 10:01 |

**System's Sensors and GPU panels** (B16, M1-07; `../engineering/vitals/README.md` says where they depart from the frames, and why). They name only what a source can name: never the processor, the GPU or the enclosure for a temperature, and never a side for a fan.

| Element | Words |
|---|---|
| Beside the hottest temperature | "hottest", then the fastest fan: "hottest · fans 2,350 rpm". VoiceOver reads "hottest sensor". Help tag: "The hottest of the sensors Sight can read." |
| The fans in that line | "fans 2,350 rpm", or "fan 2,350 rpm" on a Mac with one; "fans off" or "fan off" when none turns; nothing on a Mac without a fan |
| The rows | "SSD", "Battery", "Other sensors"; from 4× also "Fan 1" and "Fan 2" ("Fan" when there is one), "Processor", "Memory" and "Neural Engine". A part the Mac gives no figure of has no row |
| Under the rows, where the fans' speed cannot be read | "This Mac doesn't report fan speed. Temperatures still work." It is also what a Mac with no fan reads when it does not say that it has none: the sentence never claims that there is no fan |
| Beside each power | How long it is an average over so far: "over 5 seconds", then up to "over 30 seconds". Never more time than was read |
| A figure on its way | The block and the words of "Not read yet" above, until 31 seconds after the panel is seen or after the last figure, whichever is later. Only then "No reading", and after a minute the row is gone. When a figure stops coming, the last one stands for a few seconds first: 4 for a temperature, 12 for a power |
| Under the chart | "Read only while on screen." |
| Under the grid | "Temperatures, fan speeds, power and GPU use come from parts of macOS that Apple doesn't document. They may stop working after an update." |

**Demo mode.** Every window and the first line of the menu bar item's menu say "Demo mode: sample data and planned features". VoiceOver reads the menu bar item as "16x Sight, demo mode".

**What Sight can show in 1.0**

| Where | Words |
|---|---|
| Network, System, the network dropdown and a session's page | "Sight can't see how much each app sends or receives." |
| Agents, in place of the Bots group when the list names no bot | "Sight's list of agents has no bots, so it recognizes none." |
| Under “Not kept” for the system program that connects for web pages | "This may be a web page, so Sight doesn't keep what it was connected to." |
| Day summary, only the system web helper's places omitted (line 25, ruled by the lead after #269, line 5; the owner may reverse it) | "Some connections may be web pages. Sight doesn't keep what they were connected to, so those places aren't counted." |
| Day summary, only the web helper's and listed browsers' places omitted (line 26, ruled by the lead after #269, line 5; the owner may reverse it) | "Some connections may be web pages. Sight doesn't keep what they or the apps on your list of browsers are connected to, so those places aren't counted." |
| Under one session, counting the times in that session | "Sight may have missed connections 5 times in this session." |
| Under one session, when the day has more gaps than Sight keeps with their times (line 27, ruled by the lead after #269, line 6; the owner may reverse it) | "Sight may have missed connections in this session." |
| Under the reason a session keeps no places, the first rule that applies | "Its signature is on Sight's list of browsers.", "It's part of your default browser.", "It's part of an app on your list of browsers." |
| Adding a recognized agent to the list of browsers | "Sight knows Claude Code as an agent, so it can't be added." |
| One chart line has only recent readings | "System: Sight couldn't read its history. Only readings since 9:59 AM are shown." |
| One chart line has no readings | "Sent: Sight couldn't read its history. No readings yet." |
| Settings and Help, under “How long Sight keeps things” | "Not stored" over "What the apps on your list of browsers are connected to, unless an agent opened them. Sight holds it in memory for up to 10 min after a connection ends. If Sight doesn't recognize a browser in time, an address can still be stored." |

**The menu bar item and the main window** (M1-10, M1-13; `../decisions.md` #48, #57; `../engineering/views.md` §6.3 and §7):

| Where | Words |
|---|---|
| The item's menu | The demo mode line above (in demo mode only), then "Open 16x Sight", which opens the main window, then “Settings…”, then the line about updates where there is one, “Check for updates…” or “Update to version 1.0.1…”, then "16x Sight Help", then a separator and "Quit 16x Sight" |
| The item, for VoiceOver | "16x Sight, vitals only" (A5), or "16x Sight, demo mode"; its three actions, "Show menu", "Open 16x Sight" and "Quit 16x Sight" (**proposal**: the action "Open 16x Sight" is new in the same words as the menu item). The meter's rows are not read aloud yet |
| Glance's footer | "Open 16x Sight" |
| The window's sidebar | Named "Sections"; each row reads its section's name ("System, selected") |
| The depth dial | Named "Depth"; its segments "Glance", "Detail" and "Inspect", with artboard 00's help tags: "Glance. Sentences.", "Detail. Rows.", "Inspect. The instrument." |
| The range control | "1 h", "24 h", "7 d", "30 d"; read "1 hour", "24 hours", "7 days", "30 days"; named "Range for every chart" |
| The back button | "Back to System", read the same; it answers Command-[ |

**Proposed words that set a pattern** (24 December 2026, for the owner to accept or change). Each piece of work lists the words it proposes in `../engineering/views.md`, in its screen's section. The ones below are repeated here because more than one screen follows them. They stand in “these marks”, as they do there: a sentence moves into this guide's tables and straight quotation marks when it is accepted, together with the key that holds it, since tests hold the two to each other.

- **A list with a limit.** Where a list has more places than it may show, its button reads “Show the first 200” and never says all. The 200 are the ones the folded list would choose, not the first 200 of the order, and a line says how many more there are. There is no button to fold the list again. (Network)
- **Read less far than now, or never.** While the connections a page counts were last read more than two minutes ago, every figure is said with "at least", and one line says why: “Sight has read connections only through 08:00, so any made since then may not be counted.”, or, where they were never read, “Sight hasn't read the latest connections, so some may not be counted.” An empty list is a claim too, so the line stands under it as well (`../decisions.md` #157). (Network, the Agents list and a session's page; in the list, “At least 14 services, at least 2 new · sent at least 3.4 MB”)
- **A gap whose reason is not known** claims none (`../decisions.md` #187): “Sight wasn't looking from 3:25 AM to 7:41 AM.”, and where a page counts connections, “Sight wasn't looking from 3:25 AM to 7:41 AM, so any connections made then may not be counted.” That Sight “wasn't running” is said only of the time between two runs of Sight that the store has. (Activity, Network)
- **A day of addresses.** Where the day's sources give no names, one line says it for the whole page: “Sight can't see lookups on this Mac, so it has no names for these addresses.” (`../decisions.md` #183). Where they do not count what a connection carries either, a connection is told as a state and never as an act, since nothing shows who opened it or that anything went over it: “Sight saw this Mac connected to 214 different addresses today.”, never "connect to" or "talk to". "Different", since the list under it is by program and an address two programs were connected to stands in both rows. (Network)
- **An answer the hold prompt holds back** (`../decisions.md` #122). When what the prompt says keeps changing: “This keeps changing. You can keep it stopped now, or allow it after a second with no change.” In the step that adds to the scope: “This keeps changing. You can go back and keep it stopped, or add it after a second with no change.” The line has a place of its own above the answers, so nothing moves when it comes or goes. When the prompt was moved or hidden, or the displays changed (#160): “This may have moved or been hidden. Keep it stopped, or wait a second.”, and in that step: “This may have moved or been hidden. Add it in a second, or go back.” It says may, since macOS does not say which. (The view, its window and these words are on `main`, in demo mode.)
- **An answer that came too late** says what had happened, then what the answer did not do: “It had already stopped by itself. Nothing was allowed.”; for the other two answers, “Nothing was added.” or “Nothing new is allowed for this session.” in place of the second sentence; or “It had already gone through by itself.”
- **A change that may still apply:** “Your Add to scope didn't count, but what it added may still apply. Sight keeps trying to undo it.”, and the same for Allow for this session.
- **An answer that ends another** (M3-08, not built): “Also ends the hour you gave {Agent}, in every project.”
- **New, or not known to be.** Where Sight's record may have a hole, the signal says may: “May be new for this agent”, never the plain form.
- **A browser** (decision #98). What it did is said and where is left out: “Safari sent 2.1 MB.”; on its own row in a list, “Sight doesn't keep what browsers are connected to.” Everywhere else such a sentence is said of the apps on the list of browsers, since any other browser is kept like any app: over a list, “Sight doesn't keep what the apps on your list of browsers are connected to.” What nobody has contacted is always said with the exception, "no app on this Mac other than a browser" (section 8). For a browser that a person called an agent (`../decisions.md` #141): “Sight treats {Agent} as a browser and doesn't keep what it's connected to.”, and on the page of its session: “Sight treats {Agent} as a browser, so it doesn't keep what this session was connected to. Its times are kept, and its amounts where Sight could see them.” It says "treats as", never that the agent is a browser. Where only some places of a session were not kept: “Sight couldn't keep the addresses of 3 connections.”
- **Another account's program** (`../decisions.md` #111): “It belongs to another account on this Mac, so Sight only shows it.” Beside a total: “Another account's places aren't counted.” In a sentence, the account comes right after the name: “sync-helper, in another account on this Mac, sent 12 KB to 192.0.2.17 and received 48 KB.”
- **A session begun before today**: “Today in this session Claude Code talked to 2 services, …”, and in the list of agents, “Today: 9 services · sent 640 KB”. The list is a view of today (`../decisions.md` #133).
- **Removing Sight** (E6, section 10; ONB-5). The question and its words are on `main` in the packages, and nothing in the app opens them yet (M6-03). 1.0 has no network extension. From the version that has one, 1.1, the row's text ends with one more sentence, since in spike S1 the extension was gone only after a restart, although the system's answer to the app did not say that one was needed (`../engineering/spikes/S1-network-filter.md` §8.3): “Sight's network extension is removed when your Mac next restarts.” No text says that moving the app to the Trash removes it.

## 6. Notifications

| Kind | Title | Body | Actions |
|---|---|---|---|
| Needs you | Claude Code is held | It tried to send 1.2 MB somewhere new. Review to allow or keep it stopped. | Keep stopped · Review (C2) |
| Heads-up | OpenClaw can be reached from your network | Any device on your Wi-Fi can connect to it. See what that means. | None |
| Digest | Today on this Mac | 3 agents, 41 services, 2 new, 1 stopped. | None |

At most one Needs-you banner at a time. Heads-ups are grouped. Nothing during a Focus unless it is a hold.

## 7. Numbers

- Sizes in decimal units as macOS does: KB, MB, GB. One decimal under 10, none above ("2.1 MB", "61 MB").
- A size that rounds to 1,000 moves to the next unit ("1.0 MB", never "1000 KB"). Under 1 KB, count bytes: "1 byte", "512 bytes". Past GB the units go on as TB, PB and EB.
- Memory in binary units with the same labels, as macOS shows memory: 1 GB is 1,073,741,824 bytes, so a 24 GB Mac reads "24 GB". The Mac's installed memory is always shown as a whole number of gigabytes: an 8 GB Mac reads "8 GB", not "8.0 GB" (`../decisions.md` #32). Storage and network sizes stay decimal.
- Rates with "/s". Durations as "50 min", "2 h 5 min", "19 days".
- **Compact rates, in vitals tiles only** (A3, and every tile after it): exactly zero reads "0 KB/s", 1 to 999 bytes a second reads "<1 KB/s", and from 1 KB/s up a rate reads as above. A tile has no room for "512 bytes/s". VoiceOver reads the exact rate in every case. Everywhere else, rates under 1 KB/s count bytes.
- Whole hours drop the minutes ("1 h"). One day is "1 day". Under a minute, count seconds ("1 second", "12 seconds").
- Countdowns as a clock: "0:24", and "1:00:00" from an hour up. At zero, "0:00".
- Percentages without decimals. A share above zero that rounds to none reads "<1%", the pattern of "<1 KB/s", so a small share is never shown as none; VoiceOver reads it "less than 1%".
- Temperatures in the system's unit, in whole degrees: "58 °C", or "136 °F". A fan's speed as "2,350 rpm", and "Off" when it stands still. Power in watts: "14.2 W", "0 W"; the power of a part of the chip has beside it how long it is an average over, "over 30 seconds".
- Load averages with two decimals, as the system's own tools print them: "2.41" (A7a).
- Uptime is a duration like any other: "6 days" (A7a's frame shows "6 days 4 h"; days stand alone).
- Times in the system format. Relative for the last hour ("3 min ago"), clock time after.
- Times and dates follow the person's system format. The examples in this guide show a 24-hour setting with the day first. With the US English default, "09:40" reads "9:40 AM" and "12 Mar" reads "Mar 12".
- Under a minute ago, count seconds ("12 seconds ago"). Under a second ago, or a time slightly ahead of the clock, "Just now" ("just now" inside a sentence).
- Days as "Today", "Yesterday", then the date, with the year when it is not this year ("9 Jun 2025"). Inside a sentence, "today" and "yesterday" are lowercase ("Last checked today at 09:02").
- A value that cannot be right (negative, not a number, out of range) shows an em dash: "—". A date out of range is one outside the years 1970 to 2999 (UTC); a percentage out of range has more than 15 digits.
- Tabular figures wherever a number can change.

## 8. Sample data

Illustrative values for design only. They are not measurements, and details about third-party products (ports, behaviors) are invented for the mock-ups. Project names are fictional. Unrecognized destinations use reserved example domains and a documentation-only address so no real service is implied.

**This Mac:** MacBook Pro 14-inch, Apple M4 Pro, 24 GB, macOS 27.1. Wednesday, 10:02.

**Two clock times.** "Now" is 10:02. The hold happened at 09:40, when Sight held the upload and waited 24 seconds for a decision. Screens about the hold itself (A4, B2, C1, C2 and the start of P13) are set at 09:40, with "Stops by itself in 0:24" on the countdown. Every other screen is set at 10:02, after the person chose Keep stopped, so there the 09:40 line reads "Stopped: Claude Code tried to send 1.2 MB to files.drop.example. You kept it stopped." (B3).

**Vitals:** CPU 23% (performance cores 31%, efficiency cores 9%), load 2.41 · Memory 61% of 24 GB, pressure normal, no swap · Network ↓ 4.2 MB/s ↑ 310 KB/s on Wi-Fi "Studio-5G" · Disk 412 GB free of 994 GB · Battery 78%, 5 h 12 min left, drawing 14.2 W · Hottest sensor 58 °C (SSD 41 °C, battery 33 °C) · Fans 2,350 rpm (Fan 1 2,350 rpm, Fan 2 2,330 rpm) · Processor 6.1 W, memory 1.2 W, Neural Engine 0 W · GPU 12%.

**Vitals in detail:** CPU 12 cores, user 17%, system 6%, load averages 2.41, 2.18 and 1.96, uptime 6 days · Memory 15 GB used: app 9.8 GB, wired 3.1 GB, compressed 1.7 GB · Network private address 192.168.1.24 · Disk read 18 MB/s, write 6.0 MB/s · Volumes Macintosh HD, 412 GB free of 994 GB; Backup, external, 1.2 TB free of 2.0 TB.

The second line takes its figures from the dropdown frames (A7a to A7d), with numbers as §7 prints them. Demo mode serves both lines, except what the live product cannot show yet: usage by kind of core and the Wi-Fi network's name (`../engineering/architecture.md` §15.1). The frames say "CPU 58 °C" and "Fans 1,450 rpm" where the first line says "Hottest sensor 58 °C" and "Fans 2,350 rpm": no source can say which sensor is the processor's, and a fan turns at about 2,300 rpm or more, or not at all (`../engineering/vitals/README.md`). A test checks the demo fixtures against both lines.

**Actors today:**

| Actor | Kind | State | Project | Active since | Services | New | Sent | Received |
|---|---|---|---|---|---|---|---|---|
| Claude Code | Agent | Working | acme-api | 09:12 | 14 | 2 | 3.4 MB | 61 MB |
| Claude Code | Agent | Working | storefront-web | 08:47 | 5 | 0 | 810 KB | 8.5 MB |
| Codex | Agent | Idle 22 min | infra-scripts | 08:05 | 4 | 0 | 210 KB | 2.3 MB |
| aider | Possible agent | — | — | — | 1 | — | 45 KB | 240 KB |
| OpenClaw | Bot | Always on · 19 days | — | — | 9 | 0 | 640 KB | 4.8 MB |
| Cursor | App with an agent inside | — | — | — | 1 | — | 300 KB | 9.5 MB |
| Safari, Slack, Mail, Spotify, Xcode | Apps | — | — | — | 9 | — | 5.2 MB | 240 MB |
| macOS | System | — | — | — | 12 | — | 1.4 MB | 33 MB |

**Claude Code has two sessions, and Cursor is an app** (the owner's decision of 30 December 2026, M2-41). The session in storefront-web runs inside Cursor: its row reads "storefront-web · Inside Cursor", and Cursor has the mark "Agent inside" in Agents, in Glance's list of what else is online, and in Network by program, never an agent's row. System lists it among the apps with no mark. The frames were drawn before that. A3, B1, B6 and C4 have a row for Cursor, an agent in storefront-web with 6 services, 1.1 MB sent and 18 MB received. The two rows above add up to that row: of its 52 connections the session has 43, to Anthropic, npm and three more services, and Cursor nine, to GitHub. Both sessions of one agent count among the agents, so the status line reads "2 agents are working."

The Apps row's 9 services are those of Slack, Mail, Spotify and Xcode. Safari is a browser, so where it connected is not kept and is not counted (decision #98); its connections and their bytes are, so Sent and Received are of all five. The same holds for a connection of any program that could not be told from a browser in time; the samples have none. The frames that draw 17 (B6) are from before that decision.

**Claude Code's services in this session:**

| Service | Category | Host (4× and deeper) | Status |
|---|---|---|---|
| Anthropic | Model provider | `api.anthropic.com` | In scope |
| GitHub | Code hosting | `github.com`, `api.github.com`, `objects.githubusercontent.com` | In scope |
| npm | Package registry | `registry.npmjs.org` | In scope |
| PyPI | Package registry | `pypi.org`, `files.pythonhosted.org` | In scope |
| Acme staging | Your own service | `staging.acme-api.example` | In scope |
| Postgres on this Mac | This Mac only | `127.0.0.1:5432` | In scope |
| Toolchain telemetry | Analytics | `telemetry.toolchain.example` | New · noted |
| Not recognized | Unrecognized | `files.drop.example` | New · held |

This is the session in acme-api, the one B7 and B8 draw. The product cannot name what listens on a port of this Mac, so no screen says "Postgres on this Mac" from what Sight sees: a session's page and the destinations card both say **This Mac**, and after it "this Mac only". The row above changes together with the demo's fixture, which a test holds to it.

**Timeline, newest first:**

| Time | Sentence |
|---|---|
| 10:01 | Claude Code is talking to Anthropic. |
| 09:58 | Cursor received 4.1 MB from GitHub. |
| 09:40 | Held: Claude Code tried to send 1.2 MB to files.drop.example. Waiting for you. (On 10:02 screens: "Stopped: … You kept it stopped.") |
| 09:39 | Claude Code read your AWS credentials file. |
| 09:31 | Claude Code sent 2.1 MB to GitHub. |
| 09:26 | New: a tool Claude Code ran (npx) contacted Toolchain telemetry for the first time. |
| 09:14 | Claude Code downloaded 38 MB from npm. |
| 09:12 | Claude Code started working in acme-api. |
| 08:47 | Claude Code started working in storefront-web. |
| 03:10 | OpenClaw talked to Gmail and Telegram. |

OpenClaw's night is seen by the sampling tier, which counts no bytes, so the 03:10 row names no amount, and its two services can share one line (`../engineering/views.md` §12.4).

**The hold, in full** (for C1, A4, B2, B10 and P13):

- Sentence: "Claude Code tried to send 1.2 MB to an address Sight doesn't recognize." (C1, A4)
- Who: Claude Code · acme-api · through `curl`
- Where: `files.drop.example` — "Not recognized. No app on this Mac other than a browser has contacted it before."
- Signals, strongest first, with their strength:
  1. "12 seconds earlier it read your AWS credentials file" — Strong
  2. "Upload: 1.2 MB, more than this agent usually sends to a new service" — Medium
  3. "New: no app on this Mac other than a browser has contacted it before" — Light
- Where only one line fits (A4), it is the strongest signal: "12 seconds earlier it read your AWS credentials file."
- What an app on the list of browsers contacts is shown live and kept nowhere (decision #98), so no sentence says that no app has contacted a destination: it says "no app on this Mac other than a browser". The design frames were drawn before that and leave the words out.
- Countdown: "Stops by itself in 0:24"
- Choices and their consequences: see "The hold choices" in section 5.

**Access ledger:**

- Keys (9): SSH key `id_ed25519` · AWS credentials, 2 profiles · Google Cloud login · GitHub CLI login · npm token · Docker login · `.env` in acme-api (7 names) · `.env` in storefront-web (4 names) · Kubernetes config
- Connected tools (6): Claude Code → `github`, `postgres-local` · Cursor → `figma`, `linear` · OpenClaw → Gmail, Telegram
- Exposure (3): Postgres, this Mac only · a dev server from Cursor on port 3000, this Mac only · OpenClaw on port 8787, any device on your network
- Startup items (14), 1 added this week during a Claude Code session

**Permissions** (for B12 and B18):

| App | Permission | What it can do (B12) | Granted | Last used | Sight can see |
|---|---|---|---|---|---|
| Zoom | Microphone | Can use your microphone | 12 Mar | Today 09:02, 43 min | Sees use |
| Zoom | Camera | Can use your camera | 12 Mar | Today 09:02, 43 min | Sees use |
| Zoom | Screen recording | Can record your screen | 2 Apr | Not visible | Grant only |
| Terminal | Full Disk Access | Can read all your files | 3 Jan | Today 09:39 | Sees use |
| ↳ Claude Code, Codex | through Terminal | — | — | Claude Code read your AWS credentials file at 09:39 | Sees use |
| Raycast | Accessibility | Can control your Mac | 20 Feb | Not visible | Grant only |
| Loom | Camera | Can use your camera | 9 Jun | No use in 90 days | Sees use |
| Cursor | Documents folder | Can read your Documents folder | 8 Aug | Yesterday | Sees use |

B12 lists these worth a look first: Loom (unused for 90 days), then Terminal with the agents that hold its permissions through it, then the rest.

**A packet list sample** (for B11):

| No. | Time | Dir | Source | Destination | Protocol | Length | Explain |
|---|---|---|---|---|---|---|---|
| 1 | 0.000 | → | 192.168.1.24 | 192.168.1.1 | DNS | 78 | Asks for the address of registry.npmjs.org |
| 2 | 0.018 | ← | 192.168.1.1 | 192.168.1.24 | DNS | 142 | Answer: 104.16.3.35 and 3 others |
| 3 | 0.019 | → | 192.168.1.24 | 104.16.3.35 | TCP | 78 | Opens a connection (port 443) |
| 4 | 0.031 | ← | 104.16.3.35 | 192.168.1.24 | TCP | 74 | Server agrees to connect |
| 5 | 0.032 | → | 192.168.1.24 | 104.16.3.35 | TLS | 583 | Starts encryption, names the site: registry.npmjs.org |
| 6 | 0.047 | ← | 104.16.3.35 | 192.168.1.24 | TLS | 1,414 | Server replies and proves who it is |
| 7 | 0.049 | → | 192.168.1.24 | 104.16.3.35 | TLS | 146 | Encrypted data (request) |
| 8 | 0.102 | ← | 104.16.3.35 | 192.168.1.24 | TLS | 1,414 | Encrypted data (response) |

## 9. Onboarding

The words on D1 to D8. One title and one action per screen.

| Screen | Wording |
|---|---|
| D1 Welcome | Title: See what your Mac is doing, and who's doing it. · One dial sets how much you see: a sentence, the rows behind it, or the instrument itself. · Free and open source. Nothing Sight sees leaves this Mac. · Start |
| D2 Vitals are live | Title: Vitals are live. · This already works. No permission needed. · Click the meter in the menu bar to open it. · Under the preview: What opens from the menu bar right now. · Back · Continue |
| D3 See connections | Title: See who your Mac is talking to. · To show connections, Sight needs network protection: a system extension that macOS installs and controls. macOS asks you before it turns on, and you can turn it off again in System Settings at any time. · Steps: 1 Open System Settings — macOS tells you an extension from 16x Sight is waiting. 2 Turn on 16x Sight — In the list of extensions, switch it on and confirm it's you. 3 Choose Allow — macOS asks whether Sight may filter network content. Sight sees who is talking and how much, never what is said. · Back · Not now · Turn on |
| D4 Learning | Title: For the next 7 days Sight only watches. · It learns which services each of your agents normally uses. After that, Sight asks before it changes anything. · The Watch mode line from section 5. · Back · Continue |
| D5 Meet your agents | Title: Meet your agents. · Sight found these so far. Check that each one is what it looks like. · Each row: Agent · Bot · Just an app; a possible agent also offers Ask me later. · Back · Continue |
| D6 Done | Title: Sight lives here. · Click the meter in the menu bar any time to see who is doing what. When something needs you, its corner changes shape. · Row labels: CPU · Memory · Network · Your agents and bots · Back · Done |
| D7 Recording helper | Title: Recording needs a small helper. · What it installs: A small helper that lets recording read packets from the network. macOS asks for your password to install it. · What it never does: It never reads packets unless you are recording, and recordings never leave this Mac. · How to remove it: Settings, then Advanced, then Remove recording helper. · While a recording runs, a dot sits beside the meter. · Not now · Install helper |
| D8 File insights | Title: See when agents read your keys. · What Sight can see: When an agent reads one of your keys or opens a protected folder, and which agent it was. · What it never stores: File contents and key values. Sight keeps only the name, the place and the time. · Who decides: macOS. You turn on Full Disk Access in System Settings, and you can turn it off there at any time. · Full Disk Access is a large grant. Sight watches itself the same way it watches every other app, and its code is open to check. · Privacy & Security, then Full Disk Access, then turn on 16x Sight. · Not now · Open System Settings |

"Protected folder" on D8, and in the B18 spec, is the macOS term. It is not a claim that Sight protects anything.

## 10. Settings

The captions on E1 to E6. Values in brackets are as drawn on the artboards. They are sample values: the defaults are set in the build, and the quiet-hours default still needs confirming. The update address and version numbers are placeholders until M6 (decision #6e); the host that the frames draw is not the address (decision #180). The caption of Delete everything (E5) says what the finished act does: nothing builds it as one act yet (M2-32), and the frame has an older sentence.

**In 1.0** the words differ from these rows. `../engineering/views.md` lists the words in use and which are proposals, with General in §17.2, §17.5 and §19.2, Menu bar in §17.7, and Privacy and data in §20. What a check sends reads “Once a day. A check says which version of Sight you have, and nothing else about this Mac. The server also sees your internet address, as any server does.” Export, the registry's updates, and a choice of how long things are kept come later (`../decisions.md` #186, #195, #196).

| Tab | Setting or heading | Caption |
|---|---|---|
| E1 General | Open 16x Sight at login | It starts in the menu bar. No window opens. |
| E1 General | Appearance | Match system · Light · Dark |
| E1 General | Check for updates automatically | A check sends the app's version number and nothing else. |
| E1 General | Version (0.1.0) | Up to date. Last checked today at 09:02. · Check now |
| E1 General | About | 16x Sight is free and open source (Apache-2.0). · No account, no telemetry, no paid tier. · View source |
| E2 Menu bar | Preview | Preview. macOS hides items that don't fit, so the meter carries everything on its own. Separate items are extra. |
| E2 Menu bar | Meter rows | Drag to arrange. The Agents row stays on while protection is on, because that is where a hold shows. |
| E2 Menu bar | Value beside the meter | None · CPU % · Network rate |
| E2 Menu bar | Update every (1 second) | — |
| E2 Menu bar | Separate items | Each item: Text · Graph, and a switch |
| E3 Notifications | Needs you | A connection is held and waiting for your decision. One at a time. |
| E3 Notifications | Heads-up | Worth knowing, and it can wait. Several are grouped into one. |
| E3 Notifications | Daily digest | One summary a day: agents, services, what was new and what was stopped. |
| E3 Notifications | Show holds during a Focus | A hold comes through a Focus unless you turn this off. Nothing else does. |
| E3 Notifications | Quiet hours (22:00 to 07:00) | Heads-ups wait until quiet hours end. Holds follow the Focus setting above. |
| E3 Notifications | Send the daily digest at (18:00) | — |
| E3 Notifications | macOS shows these notifications | It controls their style, sound and where they appear. Sight only decides when to send one. · Open Notification settings |
| E4 Protection | Mode | The three mode lines from section 5 |
| E4 Protection | When a hold times out | Wait for you for (30 seconds) · Then, for agents and bots (Keep it stopped) · Then, for apps (Let it through and note it) |
| E4 Protection | Learning period (7 days) | While it learns, Sight only watches. It asks before changing anything. · Day 3 of 7 |
| E4 Protection | Pause also freezes programs | Pause stops agents' network. With this on, their programs are suspended too. |
| E4 Protection | Footer | Sight helps you keep watch. It can miss things, and it says where. |
| E5 Privacy and data | Keep activity for (30 days) · Keep recordings for (7 days) | — |
| E5 Privacy and data | Export | As open formats: JSON and pcapng. · Export… |
| E5 Privacy and data | Delete everything | Removes activity, recordings, scopes, your answers about programs and what Sight has learned from this Mac. Sight may ask about those programs again. This can't be undone. · Delete everything… |
| E5 Privacy and data | Browsers · Under “Show the list…” during deletion | You can't change this list while Sight is deleting everything. |
| E5 Privacy and data | What leaves this Mac | App update checks: The app's version number, to the project's update address. · Registry updates: A download of the public list of agents and services. Nothing about you is sent. · Nothing else. |
| E5 Privacy and data | What never leaves | Your activity · Recordings · The names of your files · Your keys. Sight notes where a key lives, never its value. · No accounts, no telemetry, no advertising. |
| E6 Advanced | Recording limits | Stop a recording at (100 MB) or after (10 min) |
| E6 Advanced | Update from the public repository | The open list Sight uses to name agents and services. Anyone can read it and propose changes. · Registry version 2026-12-01 · Update now |
| E6 Advanced | Components and diagnostics | Network protection: running · version 0.1.0 · Diagnostics stay on this Mac until you share them yourself. · Copy diagnostics · Open log folder |
| E6 Advanced | Recording helper | Installed. Used only while a recording is running. · Remove |
| E6 Advanced | Remove 16x Sight from this Mac | Removes the app, network protection (the system extension) and the recording helper, and deletes Sight's data on this Mac. · Uninstall 16x Sight… |
