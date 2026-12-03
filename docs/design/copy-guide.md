# 16x Sight — wording and sample data

The words are part of the design. A non-technical person judges this product by whether its sentences make sense. Use these patterns and this sample data in every artboard so screens agree with each other.

## 1. Voice

- **Who did what to whom.** Actor first, everyday verb, then the service. "Claude Code sent 2.1 MB to GitHub."
- **Short.** One sentence per event. Two for an explanation.
- **Factual.** Describe, do not judge. "New for this agent", never "suspicious". Signals are stated as what was observed.
- **Calm.** No exclamation marks. No "threat", "attack", "breach", "alert" or "warning" as labels. "Stopped" and "Held" are the strongest words the product uses.
- **Direct about limits.** "Sight shows who was talking and how much, never what was said."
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

## 3. Sentence patterns

| Event | Pattern | Example |
|---|---|---|
| Session start | {Agent} started working in {project}. | Claude Code started working in acme-api. |
| Ongoing | {Actor} is talking to {Service}. | Claude Code is talking to Anthropic. |
| Sent / received | {Actor} sent {amount} to {Service}. | Claude Code sent 2.1 MB to GitHub. |
| Burst | {Actor} installed {n} packages from {Registry}. | Claude Code installed 38 packages from npm. |
| Through a helper | A tool {Agent} ran ({tool}) contacted {Service}. | A tool Claude Code ran (npx) contacted telemetry.toolchain-example.io. |
| New | New: {Actor} contacted {Service} for the first time. | New: Claude Code contacted telemetry.toolchain-example.io for the first time. |
| Held | Held: {Actor} tried to send {amount} to {Service}. Waiting for you. | Held: Claude Code tried to send 1.2 MB to files.drop-example.net. Waiting for you. |
| Stopped | Stopped: {Actor} tried to reach {Service}. It's outside its scope. | Stopped: Codex tried to reach an address Sight doesn't recognize (203.0.113.42). It's outside its scope. |
| Sensitive read | {Agent} read {thing}. | Claude Code read your AWS credentials file. |
| Exposure | {Bot} accepts connections from any device on your network. | OpenClaw accepts connections from any device on your network. |
| Permission use | {App} used your {thing} for {duration}. | Zoom used your microphone for 43 min. |
| Permission granted | {App} was given {permission}. | Raycast was given Accessibility. |
| Inherited access | {Agent} can {ability} through {app}. | Claude Code can read all your files through Terminal. |
| Unused grant | {App} can use your {thing} and hasn't in {n} days. | Loom can use your camera and hasn't in 90 days. |
| Not visible | Sight can see that {App} has {permission}, not what it does with it. | Sight can see that Raycast has Accessibility, not what it does with it. |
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

## 5. Controls and explanations

**Buttons:** Keep stopped · Allow once · Allow for this session · Add to scope · Stop · Pause · Resume · Review · Show details · Record · Stop recording · Turn on · Not now · Undo.

**Modes:**

- **Watch** — Sight watches and learns. Nothing is stopped.
- **Guard** — Agents stay within their scopes. Anything unusual is noted or held.
- **Lockdown** — Only what scopes allow gets through. Everything else is stopped.

**"What is this?" examples:**

- *Anthropic* — Anthropic runs Claude. Claude Code sends your prompts and the code it's working on here to get answers.
- *npm* — The public library of JavaScript packages. Tools download code from here when they install dependencies.
- *New* — The first time this agent has contacted this service. New isn't bad. It's worth a look.
- *Held* — Sight paused this connection before any data left. It's waiting for your decision.
- *Scope* — The list of services an agent may reach. Anything outside it is noted, held or stopped, depending on your settings.
- *Encrypted* — Sight shows who is talking and how much, not what is said.
- *Name hidden* — This connection hides the name of the site it's going to. Sight can only show the address.
- *Not visible* — macOS gives no signal when this permission is used. Sight can show that the app has it, not what the app does with it.
- *Through Terminal* — Programs started from an app share its permissions. Anything you run in Terminal can do what Terminal is allowed to do.
- *Agent* — A program that carries out tasks on its own once you've asked, including running other tools.
- *Bot* — An agent that keeps running without you, often for days.

**Empty and unavailable states:**

- Activity, empty: "Nothing yet. Activity appears here as soon as something on your Mac goes online."
- Agents, empty: "No agents found. When you run one, it appears here by itself."
- Review, empty: "Nothing to review."
- Network visibility off: "Connections aren't visible yet. Turn on network visibility to see who your Mac is talking to."
- File insights off: "Sight isn't watching files. Turn on file insights to see when agents read your keys."

## 6. Notifications

| Kind | Title | Body |
|---|---|---|
| Needs you | Claude Code is held | It tried to send 1.2 MB somewhere new. Review to allow or keep it stopped. |
| Heads-up | OpenClaw can be reached from your network | Any device on your Wi-Fi can connect to it. See what that means. |
| Digest | Today on this Mac | 3 agents, 41 services, 2 new, 1 stopped. |

At most one Needs-you banner at a time. Heads-ups are grouped. Nothing during a Focus unless it is a hold.

## 7. Numbers

- Sizes in decimal units as macOS does: KB, MB, GB. One decimal under 10, none above ("2.1 MB", "61 MB").
- Rates with "/s". Durations as "50 min", "2 h 5 min", "19 days".
- Percentages without decimals. Temperatures in the system's unit.
- Times in the system format. Relative for the last hour ("3 min ago"), clock time after.
- Tabular figures wherever a number can change.

## 8. Sample data

Illustrative values for design only. They are not measurements, and details about third-party products (ports, behaviors) are invented for the mock-ups. Project names are fictional. Unrecognized destinations use reserved example domains and a documentation-only address so no real service is implied.

**This Mac:** MacBook Pro 14-inch, Apple M4 Pro, 24 GB, macOS 27.1. Wednesday, 10:02.

**Vitals:** CPU 23% (performance cores 31%, efficiency cores 9%), load 2.41 · Memory 61% of 24 GB, pressure normal, no swap · Network ↓ 4.2 MB/s ↑ 310 KB/s on Wi-Fi "Studio-5G" · Disk 412 GB free of 994 GB · Battery 78%, 5 h 12 min left, drawing 14.2 W · CPU 58 °C · Fans 1,450 rpm · GPU 12%.

**Actors today:**

| Actor | Kind | State | Project | Active since | Services | New | Sent | Received |
|---|---|---|---|---|---|---|---|---|
| Claude Code | Agent | Working | acme-api | 09:12 | 14 | 2 | 3.4 MB | 61 MB |
| Cursor | Agent | Working | storefront-web | 08:47 | 6 | 0 | 1.1 MB | 18 MB |
| Codex | Agent | Idle 22 min | infra-scripts | 08:05 | 4 | 0 | 210 KB | 2.3 MB |
| OpenClaw | Bot | Always on · 19 days | — | — | 9 | 0 | 640 KB | 4.8 MB |
| Safari, Slack, Mail, Spotify, Xcode | Apps | — | — | — | 17 | — | 5.2 MB | 240 MB |
| macOS | System | — | — | — | 12 | — | 1.4 MB | 33 MB |

**Claude Code's services in this session:**

| Service | Category | Host (4× and deeper) | Status |
|---|---|---|---|
| Anthropic | Model provider | `api.anthropic.com` | In scope |
| GitHub | Code hosting | `github.com`, `api.github.com`, `objects.githubusercontent.com` | In scope |
| npm | Package registry | `registry.npmjs.org` | In scope |
| PyPI | Package registry | `pypi.org`, `files.pythonhosted.org` | In scope |
| Acme staging | Your own service | `staging.acme-api.example` | In scope |
| Postgres on this Mac | This Mac only | `127.0.0.1:5432` | In scope |
| Toolchain telemetry | Analytics | `telemetry.toolchain-example.io` | New · noted |
| Not recognized | Unrecognized | `files.drop-example.net` | New · held |

**Timeline, newest first:**

| Time | Sentence |
|---|---|
| 10:01 | Claude Code is talking to Anthropic. |
| 09:58 | Cursor received 4.1 MB from GitHub. |
| 09:40 | Held: Claude Code tried to send 1.2 MB to files.drop-example.net. Waiting for you. |
| 09:40 | Claude Code read your AWS credentials file. |
| 09:31 | Claude Code sent 2.1 MB to GitHub. |
| 09:26 | New: a tool Claude Code ran (npx) contacted telemetry.toolchain-example.io for the first time. |
| 09:14 | Claude Code installed 38 packages from npm. |
| 09:12 | Claude Code started working in acme-api. |
| 08:47 | Cursor started working in storefront-web. |
| 03:10 | OpenClaw checked Gmail and sent 2 messages on Telegram. |

**The hold, in full** (for C1, A4, B2):

- Who: Claude Code · acme-api · through `curl`
- Where: `files.drop-example.net` — not recognized
- Signals: "New: no app on this Mac has contacted it before" · "Upload: 1.2 MB, more than this agent usually sends to a new service" · "12 seconds earlier it read your AWS credentials file"

**Access ledger:**

- Keys (9): SSH key `id_ed25519` · AWS credentials, 2 profiles · Google Cloud login · GitHub CLI login · npm token · Docker login · `.env` in acme-api (7 names) · `.env` in storefront-web (4 names) · Kubernetes config
- Connected tools (6): Claude Code → `github`, `postgres-local` · Cursor → `figma`, `linear` · OpenClaw → Gmail, Telegram
- Exposure (3): Postgres, this Mac only · a dev server from Cursor on port 3000, this Mac only · OpenClaw on port 8787, any device on your network
- Startup items (14), 1 added this week during a Claude Code session

**Permissions** (for B12 and B18):

| App | Permission | Granted | Last used | Sight can see |
|---|---|---|---|---|
| Zoom | Microphone | 12 Mar | Today 09:02, 43 min | Use |
| Zoom | Camera | 12 Mar | Today 09:02, 43 min | Use |
| Zoom | Screen recording | 2 Apr | — | Grant only |
| Terminal | Full Disk Access | 3 Jan | Today 09:40 | Use |
| ↳ Claude Code, Codex | through Terminal | — | Claude Code read your AWS credentials file at 09:40 | Use |
| Raycast | Accessibility | 20 Feb | — | Grant only |
| Loom | Camera | 9 Jun | No use in 90 days | Use |
| Cursor | Documents folder | 8 Aug | Yesterday | Use |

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
