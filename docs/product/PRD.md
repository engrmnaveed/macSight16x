# 16x Sight — Product Requirements

| | |
|---|---|
| Product | **16x Sight** — a free, open-source product, made and maintained by Muhammad Naveed. It is affiliated with 16xBrains, which shows it in its portfolio |
| Model | Open source, no paid tier, voluntary support. License: Apache-2.0 (`open-source.md` §3) |
| Platform | macOS 26 Tahoe and later, Apple silicon, direct distribution (Developer ID) |
| Status | Draft 2, 3 December 2026: renamed, vision and open-source model added. These are requirements for a product that is not built yet |
| Companion docs | `VISION.md` (read first), `open-source.md`, `landscape.md` (research and sources), `../engineering/architecture.md`, `../planning/roadmap.md`, `../design/design-brief.md` |

Requirement IDs (for example `NET-3`) are stable. The backlog and the design spec refer to them.

---

## 1. Summary

16x Sight is a Mac menu bar app that shows what the machine is doing and who is doing it. It combines three things that today live in separate tools: system vitals in the style of iStat Menus, network insight that goes down to packet level like Wireshark, and a firewall. It is built for a Mac where AI coding agents and always-on bots run commands and open connections faster than a person can follow.

It exists to close one gap in particular. macOS checks a permission at the moment it is granted and then gives little account of how that permission is used. 16x Sight is the standing watch after the grant: it shows what apps, agents and bots do with the access they were given, keeps a record to go back to, and holds the limits the person sets. macOS remains the authority and the person makes the decisions. The full statement is in `VISION.md`.

It is free and open source, so that anyone can inspect what a tool with this much visibility does.

Two ideas hold the product together:

1. **Actors, not processes.** Activity is attributed to whoever is behind it: "Claude Code, working in `acme-api`", not `node` (pid 48213).
2. **One depth dial: 1× → 4× → 16×.** Every view opens in plain language (1×), expands to names and numbers (4×), and goes down to connections and packets (16×). A non-technical person never has to leave 1×. An engineer can reach the bytes in two steps.

Control follows the same logic. Each actor gets a **scope** (what it may reach). The app decides quietly in the background, queues what is unusual for a quick review, and interrupts only when something is both new and risky.

## 2. Problem

**Machines changed faster than the tools that watch them.** Four shifts:

- **Speed.** An agent session can start dozens of short-lived processes and contact a dozen services in a minute. A per-connection allow/deny popup, the classic outbound firewall model, is hard to answer thoughtfully at that pace. The easy answers are to click Allow or to switch the tool off.
- **Delegated access.** People hand agents and bots their shells, repos, cloud credentials, mailboxes and chat accounts, then lose track of what was granted. Published incidents in 2025–2026 show prompt injection through repos, issues and web pages being used to run commands and exfiltrate credentials, and self-hosted bots left reachable from the internet (see `landscape.md` §4).
- **Attribution.** Activity Monitor shows volume without destination. A classic per-app firewall shows the program that connected, so a `curl` started by an agent can look the same as one typed by a person. Some newer tools attribute activity to agents (`landscape.md` §3).
- **Permission is checked once.** macOS asks before an app gets the camera, the disk or control of the computer. After the yes there is no built-in account on the Mac of what the app did with it; Apple documents its App Privacy Report for iPhone and iPad (`landscape.md` §2). A permission given in a hurry stays in force and out of sight, and anything started from an app that holds one shares it.

**Existing tools each focus on part of this** (details and sources in `landscape.md` §3): iStat Menus and Stats on vitals; Little Snitch, LuLu and Outbound on per-app firewalling; Flowlight on agent network tracing; ACTVT and Agent Activity Monitor on agent sessions next to hardware load; Wireshark on packets, for specialists. In our survey of December 2026 we did not find one that joins vitals, actor-level attribution, an access inventory and scoped control in a single product written for a non-specialist.

## 3. Users

| Persona | Who | What they need |
|---|---|---|
| **Builder** (primary) | Developer or technical lead running Claude Code, Codex, Cursor and MCP servers daily, often several sessions at once | Know what each session touched; set boundaries once and stop babysitting; evidence when something looks wrong |
| **Operator** | Runs an always-on bot (for example OpenClaw) on a Mac mini or laptop with access to mail, chat and files | Know it is not exposed to the network, see what it reached today, be able to stop it instantly |
| **Owner** (non-technical) | Founder, designer, family member whose Mac has agents installed by someone else or by an app | A plain answer to "is anything odd happening?" and a safe default, without learning networking |
| **Investigator** (secondary) | Security-minded engineer or consultant | Full connection and packet detail, filters, export to Wireshark |

Jobs to be done, in priority order:

1. *Tell me if everything is fine, at a glance.*
2. *Show me what this agent did while I was away.*
3. *Let me set what an agent may reach, and hold anything outside it.*
4. *Show me what has access to what, and what it did with it.*
5. *Let me go as deep as I need when something looks wrong.*
6. *Show me the machine's health and what is using it.*

## 4. Principles

1. **Quiet until it matters.** Default state is calm. Interruptions are rare, specific and worth it.
2. **Plain first, precise underneath.** Every screen works at 1×. Nothing is dumbed down: the technical truth is one step away, never hidden.
3. **Decide once, at the right level.** A scope per actor and project replaces hundreds of per-connection answers.
4. **Review, don't interrupt.** Most decisions can wait five minutes. Queue them and make clearing the queue fast.
5. **Show your reasoning.** Every flag and every block says why, in one sentence, with the signals behind it.
6. **Honest about limits.** The app says what it cannot see (encrypted content, hidden names, cloud-run agents) instead of implying full coverage.
7. **Local and private.** No account, no cloud, no telemetry by default. The app lists its own connections like anyone else's.
8. **Never the reason the Mac is slow or offline.** Tight resource budgets and a visible off switch.
9. **Stands watch, does not rule.** macOS grants permissions and the person makes decisions. Sight reports what happens after the grant and enforces only the limits the person set. It never imitates the system.
10. **Open to inspection.** Source, data files and build process are public. Nothing ships that cannot be read.
11. **Watches software, never people.** No screen contents, keystrokes, messages or browsing history, and no hidden mode.

## 5. Core concepts

| Concept | Definition |
|---|---|
| **Actor** | Who is behind activity. Kinds: **App** (person-driven; one that runs agents inside, as Cursor does, is still an app, with the mark "Agent inside", and an agent mode that is part of the app can't be told apart from it), **Agent** (acts on instructions with its own initiative: Claude Code, Codex), **Bot** (agent that runs unattended for long periods), **System** (macOS services). |
| **Session** | One run of an agent: a start, an end, a working folder, a set of child processes, and everything they did. |
| **Destination** | A service an actor talks to, shown by plain name and category first ("GitHub — code hosting"), hostname and address at 4× and deeper. |
| **Depth** | 1× Glance (sentences), 4× Detail (tables: who, where, how much), 16× Inspect (connections, protocol detail, packets). |
| **Scope** | The set of destinations an actor may reach, optionally tied to a project folder. Built from presets and learned behavior. |
| **Mode** | Global posture. **Watch**: observe only; nothing is stopped unless the person pauses an actor or sets a Stop rule. **Guard**: scopes apply, unusual things are noted or held. **Lockdown**: agents, bots and any actor with a scope get only what their scopes allow; other apps and macOS pass. |
| **Verdict** | What happened to a connection: **Pass**, **Note** (passed and queued for review), **Hold** (paused, asks the person), **Stop** (blocked). |
| **Review** | The queue of Notes and the history of Holds and Stops, cleared in batches. |
| **Grant** | Anything an actor has been given: a macOS permission, a key, a connected tool, a scope. The product shows what is done with each grant. |

## 6. Releases

**Changed on 24 December 2026** (`../decisions.md` #169): the product comes out as a train of versions, 1.0 to 1.4, and what each holds is in `../planning/roadmap.md` §2.1. The table below is the plan from before, and its rows for Alpha to 1.0 no longer hold. In §7, "When" names the area of work, not a version, and the priorities have not been brought to the versions yet.

Three rulings make 1.0 depart from a requirement of §7. None of them changes the requirement or its priority (`../decisions.md` #170, #172, #173):

- **EXP-3** is met in 1.1. On a live day, 1.0's lists offer 1× alone and say so; System has its three depths.
- **ACT-2:** 1.0 ships with the agents and apps that have been read on real installs by the day of the release, nine today. Twelve is not a condition of 1.0. Refreshing the registry between releases comes with 1.1.
- **OSS-5:** 1.0 is built from a tagged commit and signed and notarized on the owner's Mac, not in CI.

| Release | Contents | Audience |
|---|---|---|
| **Alpha** (M1) | Vitals, menu bar, System section. Works with zero permissions. | Internal |
| **Beta 1** (M2) | Network visibility in Watch mode, actors and sessions, Activity, Agents, Network at 1× and 4× | Invited builders |
| **Beta 2** (M3) | Scopes, modes, review queue, hold prompt, pause | Invited builders and operators |
| **1.0** (M4–M6) | 16× inspector and capture, access ledger, permission watch, hardening, updates | Public |
| **Later** | Decrypted inspection of opted-in agent sessions, on-device AI summaries, fan control, team scope files, map view | — |

None of these releases exists yet. The repository is public from the start, as a pre-alpha (`../decisions.md` #1).

What needs nothing from Apple is built first. Capabilities that need a paid developer account or an Apple-granted entitlement (the network filter system extension, Endpoint Security, the root helper) sit behind a provider seam, so they can be added later without reshaping the app (`../decisions.md` #4). Spike S7 decides how much of Beta 1 can be delivered before a developer account exists.

## 7. Functional requirements

Priority: **P0** required for the release named in "When"; **P1** should ship in that release; **P2** later.

### 7.1 Vitals (iStat-class)

| ID | Requirement | Pri | When |
|---|---|---|---|
| VIT-1 | CPU: total, per core, performance/efficiency split, load averages, uptime, top five consumers | P0 | M1 |
| VIT-2 | Memory: used, pressure state, app/wired/compressed, swap, top five consumers | P0 | M1 |
| VIT-3 | Disk: free and used per volume, read/write rate, top consumers by I/O; S.M.A.R.T. status (P1) | P0 | M1 |
| VIT-4 | Network: up/down rate, per interface, session totals, private IP, connectivity indicator; public IP on request only, since it needs an outside lookup; Wi-Fi name and signal (P1) | P0 | M1 |
| VIT-5 | Battery and power: charge, state, health, cycle count, time remaining, power draw; Bluetooth device batteries (P1) | P0 | M1 |
| VIT-6 | Sensors: temperatures, fan speeds, power rails where the hardware exposes them | P1 | M1 |
| VIT-7 | GPU: utilization and memory | P1 | M1 |
| VIT-8 | History for every metric at 1 hour, 24 hours, 7 days, 30 days | P0 | M1 |
| VIT-9 | Alerts on thresholds: sustained CPU, low disk, memory pressure, high temperature, connectivity lost, public IP changed | P1 | M1 |
| VIT-10 | Resource use rolled up per actor and session ("the `acme-api` session is using 3.4 cores across 12 processes") | P0 | M2 |
| VIT-11 | Fan control | P2 | Later |

Not planned: weather, clocks and calendar (present in iStat Menus, outside this product's purpose).

### 7.2 Menu bar

| ID | Requirement | Pri | When |
|---|---|---|---|
| BAR-1 | One combined item by default: the **16-cell meter** (4 rows × 4 levels: CPU, memory, network, agents) | P0 | M1 |
| BAR-2 | Optional separate items for CPU, memory, network, disk, battery, sensors and agents, each with its own dropdown | P1 | M1 |
| BAR-3 | **Glance** popover from the combined item: status sentence, vitals strip, active actors, items needing review, mode and pause controls | P0 | M1 (vitals), M2 (actors), M3 (controls) |
| BAR-4 | Customization: which rows and items, order, text or graph style, update rate | P1 | M1 |
| BAR-5 | Attention states readable without color: calm, busy, needs review, stopped something, paused, protection off | P0 | M3 |
| BAR-6 | Behaves well when macOS hides overflowing menu bar items: everything reachable from the single combined item | P0 | M1 |

### 7.3 Actors and sessions

| ID | Requirement | Pri | When |
|---|---|---|---|
| ACT-1 | Process lineage model with identity that survives PID reuse and re-parenting | P0 | M2 |
| ACT-2 | Signed, updatable registry of known agents and bots, at least twelve at launch, covering CLI agents, IDE agents, desktop assistants, bots and local model runtimes | P0 | M2 |
| ACT-3 | Sessions with working folder, repository name, host terminal or IDE, start, end and duration | P0 | M2 |
| ACT-4 | Child processes (`curl`, `git`, `npm`, `python`, MCP servers) attributed to the session that started them | P0 | M2 |
| ACT-5 | "Possible agent" detection for unknown programs that call model APIs and spawn tools, with a one-step classify sheet | P1 | M2 |
| ACT-6 | MCP servers named from the agent's configuration, read only with consent, names only | P1 | M2 |
| ACT-7 | Bot detection: unattended, long-running agents get an always-on badge and uptime | P1 | M2 |
| ACT-8 | Session summary: resources, destinations, data sent and received, new destinations, verdicts; file-access highlights when available (ACC-6) | P0 | M2 |
| ACT-9 | Optional enrichment from agent session files (title, task) with consent | P2 | Later |

### 7.4 Network visibility

| ID | Requirement | Pri | When |
|---|---|---|---|
| NET-1 | Record every TCP and UDP flow with actor, process, signing identity, endpoints, hostname when known, bytes each way, duration and verdict. The destinations of the apps on the list of browsers are shown live and never stored (the owner's ruling, 16 Dec 2026): such an app's flow outside an agent's or a bot's session is recorded without its endpoints or hostname, and its recent destinations are held in memory for ten minutes after it ends, for Network and the inspector only. The same holds for a flow of a program that could not be told from a browser in time. A browser that is not on the list is recorded like any other app. Known limit: if Sight fails to recognize a listed browser in time, addresses can still be recorded ([security and privacy](../engineering/security-privacy.md) §4) | P0 | M2 |
| NET-2 | Destination knowledge base: owner, category and a one-line plain description for common services; graceful "Not recognized", in the copy guide's words, for the rest | P0 | M2 |
| NET-3 | Activity feed in sentences, grouped so that bursts read as one line ("downloaded 38 MB from npm") | P0 | M2 |
| NET-4 | Views by actor, by destination and by category; "first seen" markers per actor and per Mac, except for destinations that are not kept: a browser's, and those of a program that could not be told from one in time (NET-1) | P0 | M2 |
| NET-5 | Hostname resolution from flow metadata first, then DNS answers and TLS server name, with the source shown at 16× | P0 | M2 |
| NET-6 | Inbound connections and listening ports (feeds ACC-3) | P1 | M2 |
| NET-7 | Say so when a name is hidden (encrypted DNS, ECH, raw IP) and explain why in one line | P0 | M2 |
| NET-8 | Geographic map of destinations | P2 | Later |

### 7.5 Scopes and protection

| ID | Requirement | Pri | When |
|---|---|---|---|
| SCP-1 | Modes: Watch, Guard, Lockdown. Switchable from the menu bar. Guard is suggested after a learning period and requires an explicit yes | P0 | M3 |
| SCP-2 | Scope presets: *Coding agent*, *Model only*, *Trusted*, *Assistant bot*, *Custom*; presets are readable lists, not black boxes | P0 | M3 |
| SCP-3 | Scopes per actor and, for agents, per project folder | P0 | M3 |
| SCP-4 | Verdict tiers Pass, Note, Hold, Stop chosen by rules first, then scope, then risk signals | P0 | M3 |
| SCP-5 | Every Note, Hold and Stop carries a one-sentence reason and the signals behind it | P0 | M3 |
| SCP-6 | Review queue with batch actions: add to scope, allow for this session, keep stopping, with undo | P0 | M3 |
| SCP-7 | Hold prompt: who, where, why, what was read or sent, three choices, a visible countdown; on timeout agents are stopped and person-driven apps pass (both configurable) | P0 | M3 |
| SCP-8 | Time-boxed grants: once, this session, one hour, always. The one-hour grant is offered in a connection's detail strip and on the review cards; the hold prompt keeps its three choices | P0 | M3 |
| SCP-9 | **Pause**: stop one actor's network, or all agents', in one click, with optional freeze of its processes | P0 | M3 |
| SCP-10 | Classic rules for power users: actor or app, host or domain or address, port, direction | P1 | M3 |
| SCP-11 | Fail-safe: one visible control turns filtering off; a plain recovery screen if the network extension fails | P0 | M3 |
| SCP-12 | Import and export of rules and scopes | P1 | M3 |
| SCP-13 | Tracker and telemetry blocklists | P2 | Later |
| SCP-14 | Scope files checked into a repo, proposed to the person for approval, never applied silently | P2 | Later |

### 7.6 Inspect (16×)

| ID | Requirement | Pri | When |
|---|---|---|---|
| INS-1 | Connection inspector: full flow record, protocol, TLS version, server name, ALPN, certificate summary, rule that decided it | P0 | M4 |
| INS-2 | On-demand capture scoped to an actor, a session, a destination or one connection, time- and size-boxed | P0 | M4 |
| INS-3 | Packet list, decoded layers and hex panes, with a plain-language "what this packet is" line | P0 | M4 |
| INS-4 | Built-in decoders: Ethernet, ARP, IPv4, IPv6, ICMP, TCP, UDP, DNS, mDNS, DHCP, TLS handshake, HTTP/1.1 in clear text; QUIC initial (P1) | P0 | M4 |
| INS-5 | Follow a conversation for clear-text protocols | P1 | M4 |
| INS-6 | Filter bar: plain chips plus an expert syntax (`actor:claude-code host:*.github.com dir:out bytes:>1MB`) | P0 | M4 |
| INS-7 | Export pcapng with per-packet process information; "Open in Wireshark" when installed | P0 | M4 |
| INS-8 | Capture safety: visible recording indicator, local storage only, caps, automatic deletion | P0 | M4 |
| INS-9 | Decrypted inspection for agent sessions the person opts in, through a local proxy scoped to that session | P2 | Later |

### 7.7 Access ledger

| ID | Requirement | Pri | When |
|---|---|---|---|
| ACC-1 | **Keys**: inventory of credential files and stores by type and location (SSH keys, cloud CLI profiles, package registry tokens, `.env` files in agent projects). Metadata only. Secret values are never read into memory beyond type detection and never stored | P0 | M5 |
| ACC-2 | **Connections**: MCP servers and connectors configured per agent, with what each can reach | P0 | M5 |
| ACC-3 | **Exposure**: programs accepting incoming connections, whether they listen on this Mac only or on the network, flagged when a bot or agent is reachable from outside | P0 | M5 |
| ACC-4 | **Startup items**: launch agents, daemons and login items, with changes made during an agent session flagged | P1 | M5 |
| ACC-5 | **Mac permissions**: covered by the permission watch in §7.8. Where use of a permission cannot be observed, a guided review with links to System Settings | P1 | M5 |
| ACC-6 | Sensitive file access by agent sessions (keys, credentials, browser profiles), correlated with network activity that follows. Requires Endpoint Security | P1 | M5 |
| ACC-7 | **Reach** summary per agent: folders, keys, services | P1 | M5 |

### 7.8 Permission watch (after the grant)

The requirement group that answers the vision most directly. Most of it depends on the Endpoint Security entitlement. Feasibility is settled in spike S6.

| ID | Requirement | Pri | When |
|---|---|---|---|
| PER-1 | **Grants timeline**: record when an app gains or loses a macOS permission, with the app's identity and the time. Source: the Endpoint Security permission-change event (macOS 15.4 and later) | P1 | M5 |
| PER-2 | **Files after the grant**: for apps with Full Disk Access or access to protected folders, show which protected locations they opened, by day. Extends ACC-6 from agents to every app | P1 | M5 |
| PER-3 | **Microphone and camera use** by app, with start time and duration (**Verify** the detection method) | P1 | M5 |
| PER-4 | **Screen capture use** by app (**Verify**) | P2 | Later |
| PER-5 | **Reach and talk**: for any app, one view joining what it has been granted with where it sends data | P1 | M5 |
| PER-6 | **Unused grants**: permissions an app holds and has not visibly used in 90 days, with a link to revoke them. Only for permission types whose use Sight can observe | P1 | M5 |
| PER-7 | **Coverage stated plainly**: for each permission type the app says whether it can see use, only the grant, or neither. Accessibility and Automation are expected to be grant-only | P0 | M5 |
| PER-8 | **Inherited access**: show agents and tools that hold a permission through the app that started them ("Claude Code can read all your files through Terminal") | P1 | M5 |

### 7.9 Explain

| ID | Requirement | Pri | When |
|---|---|---|---|
| EXP-1 | Deterministic plain-language rendering of events from templates. No model required | P0 | M2 |
| EXP-2 | "What is this?" on any destination, term, protocol or signal | P0 | M2 |
| EXP-3 | Depth dial on every list and detail view, with ⌘+ and ⌘− | P0 | M2 |
| EXP-4 | Daily digest: what agents did, what was new, what was stopped | P1 | M3 |
| EXP-5 | On-device AI summaries of sessions. Observed text is treated as untrusted and summaries can never change rules | P2 | Later |

### 7.10 Onboarding and lifecycle

| ID | Requirement | Pri | When |
|---|---|---|---|
| ONB-1 | Useful within one minute with no permissions granted: vitals and menu bar | P0 | M1 |
| ONB-2 | Network visibility enabled through a guided flow that mirrors the macOS prompts step by step, with a recovery path | P0 | M2 |
| ONB-3 | Learning period in Watch mode with a clear end and a summary of what was learned | P0 | M3 |
| ONB-4 | Deeper permissions (packet capture helper, Full Disk Access) asked only at the moment a feature needs them | P0 | M4–M5 |
| ONB-5 | Clean uninstall from inside the app: deactivate the extension, remove the helper, optionally delete data | P0 | M6 |
| ONB-6 | Signed automatic updates with release notes | P0 | M6 |

### 7.11 Open project

| ID | Requirement | Pri | When |
|---|---|---|---|
| OSS-1 | Everything that ships is in the public repository: app, extensions, helper, data files, build scripts. No closed component | P0 | Going public |
| OSS-2 | **Demo mode**: the whole interface runs from built-in sample data with no extension, helper or permission, so anyone can build, explore and contribute | P0 | M1 |
| OSS-3 | All logic packages build and pass tests with SwiftPM alone, with no Apple developer account | P0 | M0 |
| OSS-4 | The agent registry and destination knowledge base take community contributions through documented schemas validated in CI | P0 | M2 |
| OSS-5 | Releases are built in CI from a tagged commit, signed and notarized by Muhammad Naveed, with published checksums and build provenance | P0 | M6 |
| OSS-6 | Public documentation ships with the code: README, contributing guide, security policy, code of conduct, build guide, and a plain statement of limits (`open-source.md` §5 to §7) | P0 | Going public |

## 8. Non-functional requirements

Budgets are targets to validate in the M0 spikes, measured on a base-model Apple silicon Mac.

| ID | Requirement |
|---|---|
| NFR-1 | App CPU under 1% average when idle with the menu bar updating once a second; under 0.5% at a five-second rate |
| NFR-2 | App memory under 150 MB with the window closed, under 350 MB with it open on a busy day |
| NFR-3 | Verdict for a new flow in under 1 ms at the 99th percentile for cached decisions; no measurable throughput loss on allowed flows |
| NFR-4 | Network extension crash-free rate of 99.9% of sessions. If it crashes repeatedly, filtering disables itself and tells the person |
| NFR-5 | Default data retention: 30 days of flows, one year of aggregates, captures deleted after seven days; all configurable; all local. Connection records are also held under a size cap, a setting from 512 MB to 4 GB whose default follows the size of the Mac's disk: 512 MB for 256 GB, 1 GB for 512 GB, 2 GB for 1 TB, 3 GB for 2 TB, 4 GB for 4 TB and above (the owner's ruling, 16 Dec 2026) |
| NFR-6 | No outbound connections from the app except update and registry checks, each with an off switch, each visible in the app's own activity |
| NFR-7 | Accessibility: spoken labels written for every control and figure, keyboard access to every control, 4.5:1 text contrast, no meaning by color alone, Reduce Motion, Reduce Transparency and Increase Contrast respected. Trying the app with VoiceOver comes after 1.0, and until then nothing says that it was tried |
| NFR-8 | Works across the Liquid Glass appearance range, from clear to tinted, in light and dark |
| NFR-9 | English at launch, strings externalized and layouts tolerant of 40% longer text |
| NFR-10 | Observed data (host names, process names, arguments, file names) is treated as untrusted input everywhere it is displayed, stored or processed |

## 9. Non-goals

- Not a replacement for macOS security. Permissions, Gatekeeper and the system's protections stay in charge. This adds the account of what happens after a permission is granted.
- Not a tool for watching people. No capture of screen contents, keystrokes, messages or browsing history, no hidden mode, no reporting to anyone but the person at the Mac.
- No paid edition. No protection or visibility feature is reserved for payment.
- Not a sandbox and not antivirus. It observes and filters network connections. It does not confine what a process can do on disk.
- No decryption of other apps' traffic in 1.0.
- No visibility into agents that run in someone else's cloud. Only what runs on this Mac.
- No fleet management, MDM console or central reporting in 1.0.
- No Mac App Store edition while the feature set needs a system extension, a privileged helper and Endpoint Security.
- No Intel build.

## 10. Success measures

| Measure | Target |
|---|---|
| Comprehension: non-technical participants shown the Glance popover for five seconds can say whether something needs attention and who is involved | 8 of 10 |
| Time from first launch to first network insight | Under 2 minutes |
| Hold prompts per day in Guard mode, median builder | 1 or fewer |
| Time to clear a day's review queue, median | Under 60 seconds |
| People still in Guard or Lockdown 30 days after enabling it | 70% or more |
| Resource and stability budgets NFR-1 to NFR-4 | Met |
| Outside contributions merged to the registry or knowledge base in the first three months after going public | 10 or more |
| First response to a privately reported vulnerability | Within 10 days |
| The maintainer runs it daily, on working machines and projects | From Beta 1 |

## 11. Main risks

Full register in `../planning/roadmap.md` §6.

1. A content filter fails closed. If the extension crashes, new connections fail until the system has started it again, and open ones can be cut; if it hangs, new ones wait (spike S1, `../engineering/spikes/S1-network-filter.md` §7). Reliability of that one component is the top engineering risk.
2. Endpoint Security needs an entitlement Apple grants case by case, with long waits reported. ACC-6 and most of the permission watch (§7.8) depend on it.
3. Sensor and per-process metrics rely partly on undocumented interfaces that can change between macOS releases.
4. The category is moving quickly. Outbound, Flowlight and a Little Snitch 7 beta all target parts of this. The bet is on integration and comprehension, not on any single capability.
5. A tool with this much visibility is itself a target. See `../engineering/security-privacy.md`.
6. An open-source security tool can be impersonated by a fork or weakened by a careless contribution, and under Apache-2.0 a fork may go closed. Signed releases, a protected name and strict review of privileged code are the response.
7. Voluntary support may bring in little or nothing. The plan does not depend on it.

## 12. Decisions

| # | Decision | State |
|---|---|---|
| 1 | Product name | **Decided: 16x Sight.** Used publicly before a trademark check, as an accepted risk; the check is still to do (`../decisions.md` #3) |
| 2 | Model | **Decided: free and open source, voluntary support only** |
| 3 | Sequence | **Decided: design first, then build** |
| 4 | License | **Decided: Apache-2.0** for the whole repository (`open-source.md` §3) |
| 5 | When the repository opens | **Decided: public from the start**, as a pre-alpha (`../decisions.md` #1) |
| 6 | Contribution terms | **Decided: Developer Certificate of Origin** sign-off on every commit, no separate agreement (`../decisions.md` #12) |
| 7 | Minimum system | **Decided: macOS 26 and later, Apple silicon only** (`../decisions.md` #46). The first part of a smoke test on macOS 26, in a virtual machine, was run on 24 December 2026 (#188); the rest is planned before 1.0 (#169) |
| 8 | Distribution | **Decided: a signed, notarized direct download, plus build from source.** No Mac App Store edition (`../decisions.md` #46) |
| 9 | Endpoint Security entitlement request | Filed on 11 Dec 2026 (`../decisions.md` #77) and **granted by Apple on 15 Dec 2026** (#78). The permission watch depends on it, and `eslogger` is not an interim source (#70) |
| 10 | Telemetry | **Decided: none.** Optional crash reports, off by default, are the only exception to consider |
| 11 | Claims and conduct | **Decided:** a helper that gives better oversight; never claims abuse is impossible; nothing hidden; watches software, never people; no paid tier or paid labels |
| 12 | Capability order | **Decided:** what needs nothing from Apple is built first; gated capabilities sit behind a provider seam (`../decisions.md` #4) |
