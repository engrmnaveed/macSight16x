# 16x Sight — architecture

Target: macOS 26 and later, Apple silicon, Swift 6, SwiftUI with AppKit where needed, Developer ID distribution. Items marked **Verify** are assumptions to confirm in the M0 spikes (`../planning/roadmap.md` §3). Platform sources are in `../product/landscape.md` §2.

This is the planned design. None of it is built yet, and the spikes may change it.

## 1. Processes

```
┌──────────────────────────── user session ─────────────────────────────┐
│  16x Sight.app   (menu bar item + window, opens at login)              │
│   SightUI        views, design tokens                                  │
│   SightVitals    samplers: CPU, memory, disk, network, power, sensors  │
│   SightActors    process table, lineage, agent registry, sessions      │
│   SightNet       flow model, destination knowledge base, name sources  │
│   SightPolicy    scopes, rules, risk signals → decision table          │
│   SightExplain   events → sentences                                    │
│   SightStore     SQLite: flows, events, metrics, scopes                │
└──────▲─────────────────────────────────────▲──────────────────────────┘
       │ XPC: events up, decision table down  │ XPC: capture and sensor control
┌──────┴───────────────────────┐   ┌──────────┴──────────────────────────┐
│ Network filter               │   │ Helper daemon (root) — from M4      │
│ system extension (root)      │   │  packet capture, root-only sensors, │
│  NEFilterDataProvider        │   │  freezing another user's processes  │
│  verdicts, flow events,      │   └─────────────────────────────────────┘
│  decision cache, journal     │   ┌─────────────────────────────────────┐
│  links SightActors (core),   │   │ Endpoint Security extension — M5,   │
│  SightNet (core), SightPolicy│   │ needs Apple's entitlement           │
└──────────────────────────────┘   │  exec/exit, sensitive file reads    │
                                   └─────────────────────────────────────┘
```

| Process | Runs as | Starts | Owns |
|---|---|---|---|
| App | User | At login | UI, vitals sampling, the database, session modeling, policy authoring |
| Network filter | Root, managed by the system | When the filter is enabled, including before login | Verdicts, flow events, the compiled decision table, a small journal |
| Helper daemon (M4) | Root, `SMAppService` daemon | On demand | BPF capture, sensors that need root |
| Endpoint Security extension (M5) | Root, system extension | When enabled | Process, file and permission-change events |

Through M3 there are only two processes: the app and the network filter. Keep it that way as long as possible.

The network filter, the helper and the Endpoint Security extension all need a paid Apple developer account, and Endpoint Security also needs an entitlement Apple grants on request. What needs nothing from Apple is built first. Each gated capability sits behind a provider seam, an interface the app reads from, so it can be added later without reshaping the app, and the app stays honest and useful without it (`../decisions.md` #4). Spike S7 measures what can be observed with no entitlement and proposes the shape of that seam.

## 2. Why this shape

- **The filter is the only component that can take the network down**, because a content filter fails closed (flows are dropped if the provider is missing or crashes before answering, and wait indefinitely if it hangs). So the filter contains the least code that can possibly do the job: resolve the actor, look up a verdict, emit an event. No database, no parsing beyond what a verdict needs, no dependency that is not ours.
- **The app is the system of record.** It persists everything in the user's Application Support folder. If the app is not running, the filter keeps enforcing the last decision table and writes events to a bounded journal that the app drains when it reconnects.
- **Attribution must happen in the filter**, at the moment a flow starts, because the verdict depends on the actor and because the process may be gone a moment later. The lineage resolver is therefore a small library (`SightActors` core) linked into both the filter and the app.
- **Policy is compiled.** The app turns scopes, rules and risk thresholds into a compact decision table and pushes it down. The filter evaluates it as a pure function with no I/O.

## 3. Packages

Swift packages under `Packages/`. Everything testable with `swift test` and no entitlements unless noted.

| Package | Contents | May import |
|---|---|---|
| `SightCore` | IDs, units, time, byte formatting, `Result` types, logging facade | Foundation |
| `SightIPC` | XPC protocols and Codable payloads, peer validation helpers | SightCore |
| `SightActors` | Process identity, lineage walk, registry model and matcher, session model. Split into `Core` (pure plus `libproc`) and `Sessions` (app only) | SightCore |
| `SightNet` | Flow model, endpoint parsing, registrable-domain logic, destination knowledge base, name-source tracking, TLS ClientHello and DNS answer parsers | SightCore |
| `SightPolicy` | Scope and rule model, compiler to decision table, evaluator, risk signals | SightCore, SightNet, SightActors (Core) |
| `SightVitals` | Samplers behind a `MetricSource` protocol, capability detection, downsampling | SightCore |
| `SightStore` | GRDB schema, migrations, queries, retention | SightCore and the model packages |
| `SightExplain` | Event grouping (bursts), sentence templates, vocabulary by depth | SightCore and the model packages |
| `SightCapture` | pcapng reader and writer, decoders, filter language | SightCore, SightNet |
| `SightUI` | Generated tokens, components, charts | SwiftUI, SightCore |
| `SightDemo` | Fixture data sources built on the copy guide's sample data, so the interface runs with no extension or permission | SightCore and the model packages |

Rules: model packages never import SwiftUI or AppKit. The filter target links only `SightCore`, `SightIPC`, `SightActors` (Core), `SightNet` and `SightPolicy`. Third-party dependencies: GRDB.swift (app only) and Sparkle (app only). Nothing third-party in the filter or the helper. Both dependencies are MIT-licensed. Every dependency's license has to fit the project's (`../product/open-source.md` §3).

## 4. Repository layout

```
project.yml                    XcodeGen spec (source of truth for the Xcode project)
App/                           App target: entry point, scenes, menu bar controller
Extensions/NetworkFilter/      NEFilterDataProvider system extension
Extensions/EndpointSecurity/   (M5)
Helper/                        Root daemon (M4)
Packages/                      Swift packages listed above
Resources/Registry/            agents.json, destinations.json (bundled, signed)
Scripts/                       gen-tokens, probe, traffic-lab, release
Tests/Integration/             Tests that need a real filter (run on the test Mac)
docs/                          This pack
```

The Xcode project is generated with XcodeGen so that targets, entitlements and build settings live in a text file Claude Code can edit and review.

## 5. The network filter

Based on Apple's flow-level content filter. Apple's "Filtering Network Traffic" sample (SimpleFirewall) is the reference for activation, the filter manager and XPC naming. **Verify** it is still published and current for the macOS 27 SDK.

### 5.1 Hot path: `handleNewFlow`

Synchronous, no awaits, no allocation beyond small value types.

1. Read the flow's audit token. Derive the process key `(pid, pidversion)`.
2. Look up the process key in the actor cache. On a miss, resolve lineage now (`actors-and-agents.md` §2) and cache it.
3. Build the lookup key: actor scope ID, destination (host name if the flow has one, else address), port, protocol, direction.
4. Look up the decision cache. On a miss, evaluate the decision table and cache the result.
5. Return the verdict:
   - **Pass** for a person-driven app or system actor: allow outright.
   - **Pass** or **Note** for an autonomous actor in Guard or Lockdown: allow, but keep the flow under observation with a data verdict and a peek window, so upload volume can be measured and the flow can still be cut (see `policy-engine.md` §5).
   - **Hold**: pause the flow, send a hold request to the app, start the timeout.
   - **Stop**: drop.
6. Append a `FlowStart` record to a lock-protected ring buffer. A timer flushes the ring to the app every 250 ms.

Byte counts for flows that were allowed outright come from the provider's flow reports at close. **Verify** that report statistics are delivered reliably on macOS 26 and 27.

### 5.2 Names

A destination's name comes from, in order: the flow's own remote host name; a recent DNS answer observed for that address; the server name in the TLS ClientHello (peeking the first outbound bytes). The source is recorded with the flow and shown at 16×. If none is available the flow is recorded as "name hidden".

### 5.3 State the filter keeps

- The current decision table and mode, persisted to its own data directory so enforcement works before login.
- Actor cache and decision cache, both bounded LRU.
- Active holds with deadlines.
- Paused actor keys.
- A journal of unsent events, bounded (default 50,000 records, oldest dropped, with a counter so the app can say "some activity was not recorded").

### 5.4 Failure handling

| Failure | Effect | Handling |
|---|---|---|
| Filter crashes | Unresolved flows drop; the system relaunches it | The app counts restarts. Three within five minutes: the app disables the filter configuration, shows C6, and records diagnostics |
| Filter hangs | Flows wait | Watchdog thread in the filter: if a verdict has been pending more than two seconds, exit. A crash recovers; a hang does not |
| App not running | No UI for holds | Holds resolve by the timeout default at once. Events go to the journal |
| App cannot reach filter | Stale UI | Health ping every five seconds; banner after three misses |
| Replacing the filter on update | Brief network interruption has been reported | Update the extension only with the person's consent and never during a capture or hold |

### 5.5 Development safety

- Build setting `SIGHT_WATCH_ONLY=1` compiles the filter so it cannot return drop or pause. All builds through M2 use it.
- Test the filter on a dedicated Mac or a macOS virtual machine, not on the machine running Claude Code. A faulty filter cuts off every app, including the coding agent.
- Document the manual escape in `Scripts/README.md`: remove the filter in System Settings under Network, or run `systemextensionsctl` to uninstall.

## 6. Vitals

Each metric is a `MetricSource` with `capabilities()` and `sample()`. Sources degrade without failing: a missing sensor means the tile is absent, not broken.

| Metric | Source | Notes |
|---|---|---|
| CPU total and per core | Mach host processor info | Core type from `sysctl` performance levels |
| Memory | Mach VM statistics, `sysctl` | Pressure from the kernel's pressure level |
| Per-process CPU, memory, disk I/O, energy | `libproc` resource usage | Summed per session and actor (VIT-10) |
| Disk space and I/O | Volume resource values, IOKit block storage statistics | S.M.A.R.T. through IOKit. **Verify** |
| Network throughput | Interface counters (64-bit route sysctl) | Per-actor data comes from flows once the filter is on |
| Battery and power | IOKit power sources and battery registry entry | |
| Temperatures, fans, power rails | SMC and HID sensor services | Undocumented. Isolated in one file per source, behind capability checks. **Verify** per chip generation in spike S2 |
| GPU | IOKit accelerator statistics | **Verify** |
| Wi-Fi name | CoreWLAN | Needs Location permission. Ask only if the person turns the Wi-Fi name on |
| Public address | An outside lookup | Off by default. Performed only on request and shown in the app's own activity |

Sampling: one second while any vitals UI is visible or the menu bar shows live values, five seconds otherwise. Storage tiers: one-second samples for an hour (in memory), one-minute for seven days, fifteen-minute for a year.

## 7. Menu bar and windows

- `NSStatusItem` with a template `NSImage` drawn from the meter state. Redraw only when the quantized state changes (each row has five levels), not on every sample.
- Glance is an `NSPopover` hosting SwiftUI. The hold prompt is a non-activating `NSPanel`.
- The main window and Settings are SwiftUI scenes. Tables at 4× and 16× use `Table` or `NSTableView` with stable identity and paging from the store; never load an unbounded result into memory.
- Depth is view state held per section and passed through the environment. ⌘+ and ⌘− change it.

## 8. Storage

SQLite through GRDB, WAL mode, in the user's Application Support folder. One writer (a store actor), many readers.

| Table | Purpose |
|---|---|
| `process` | pid, pidversion, start time, path, name, signing ID, team ID, parent at start, actor, session |
| `actor` | kind, registry key, display name, overrides set by the person |
| `session` | actor, root process, project path and name, host app, start, end |
| `destination` | host, registrable domain, knowledge-base key, category, owner, first seen |
| `flow` | start, end, process, session, actor, destination, address, port, protocol, direction, name source, bytes each way, verdict, rule, risk, signals, TLS summary |
| `flow_minute` | Per-minute roll-up by actor, session and destination |
| `event` | The timeline: session start and end, bursts, new, held, stopped, sensitive reads, exposure findings |
| `scope`, `scope_entry`, `rule` | Policy as authored |
| `review_item` | Notes and resolved holds |
| `metric_1m`, `metric_15m`, `metric_session_1m` | Vitals history |
| `access_item`, `access_use` | Ledger entries and observed uses (metadata only) |
| `capture` | Capture sessions and file locations |

Retention runs daily (NFR-5). Scopes and rules are also exported to a JSON file on every change, so policy survives a damaged database.

## 9. IPC

All XPC. Both ends verify the other's code signature (team ID and signing identifier) before exchanging anything. Payloads are `Codable` structs with explicit version numbers.

| Interface | Direction | Calls |
|---|---|---|
| `FilterControl` | App → filter | `setDecisionTable(version, data)`, `setMode`, `resolveHold(flowID, verdict, grant)`, `setPaused(actorKeys)`, `drainJournal`, `ping` |
| `FilterEvents` | Filter → app | `flowsStarted([FlowStart])`, `flowsClosed([FlowClose])`, `holdRequested(Hold)`, `health(Health)` |
| `HelperControl` (M4) | App → helper | `startCapture(spec)`, `updateProcessSet`, `stopCapture`, `readSensors`, `freeze(pids)`, `unfreeze(pids)` |

## 10. Capture (M4)

Decision for spike S3. Two candidate paths:

- **A. Helper with BPF on the `pktap` pseudo-interface.** Standard capture, standard pcapng, and each packet arrives tagged with its process, so the helper can keep only packets from the session's process set. Needs the root helper. Either through the system `libpcap` or by running the system `tcpdump` and reading its pcapng stream. **Verify** which is workable without private headers.
- **B. Packet-level content filter in the existing extension**, joined to flows by address and port for attribution. No helper, but packets pass through our extension while it is on, and it does not see what never becomes a flow.

Recommendation going in: A, because it gives true parity with Wireshark and Wireshark 4.6 reads the process information in the file. B is the fallback.

Either way: captures are scoped to a process set, time- and size-capped, written only under the app's data folder, listed in the `capture` table, and deleted after seven days by default. Decoders are pure Swift, bounds-checked and fuzz-tested, because they parse hostile input.

## 11. Updates and data files

- App updates: Sparkle 2 with EdDSA-signed appcast.
- `agents.json` and `destinations.json`: bundled, and optionally refreshed from a 16xBrains host. Each file is signed with a key whose public half is compiled into the app. An update that fails verification is ignored and the bundled copy stays.
- Both checks can be turned off and both appear in the app's own activity.

## 12. Build, signing, release

- Xcode 27, Swift 6 language mode with strict concurrency, warnings as errors in CI.
- `xcodegen generate` produces the project. Packages build and test with SwiftPM alone.
- CI builds everything and runs package tests. Tests that need a live filter run on the test Mac (they cannot be approved unattended).
- Signing identities, provisioning profiles and notarization credentials never enter the repository. See the human gates in `../planning/roadmap.md` §4.

## 13. Open technical questions

1. Does the flow-level filter see loopback connections? Needed for "this Mac only" entries and for agents talking to local servers. **Verify** in S1.
2. Can two content filters coexist (ours and Little Snitch, LuLu or a corporate filter) without conflict? **Verify** in S1.
3. How reliable is the audit token across browsers and helper processes on macOS 27, given the Firefox report on macOS 15?
4. Must the filter extension be sandboxed, and if so where may it keep its journal? **Verify** in S1.
5. More than one logged-in user: the filter is system-wide. First version supports one active user and labels the rest "other users on this Mac".

## 14. Permission watch (M5)

Requirements PER-1 to PER-8. What can be observed is settled by spike S6. Sources and their limits are in `../product/landscape.md` §2.

| Signal | Source | Notes |
|---|---|---|
| A permission is granted, changed or removed | Endpoint Security permission-change event, macOS 15.4 and later | Needs the entitlement. Reports changes from the moment the extension is running. Direct edits to the permissions database are reported not to produce an event |
| Grants that existed before install | Reading the permissions database with Full Disk Access | Reported blocked on macOS 27. **Verify** in S6. If unavailable, the ledger starts at install and says so |
| Protected files opened | Endpoint Security file events, limited to a watch list of protected locations | Mute everything outside the list to keep volume low |
| Microphone and camera in use, and by which app | Device-in-use state plus attribution | **Verify** the attribution method in S6 |
| Screen capture | **Verify** in S6 | Expected to be grant-only at first |
| Accessibility, Automation, Input Monitoring | No known signal for use | Grant only. Shown as such in the coverage table |
| Inherited access | Process lineage plus the responsible app's grants | Reuses `SightActors`. **Verify** the inheritance rules in S6 |
| Network after the grant | Already recorded by the filter | Joined to grants per app (PER-5) |

Rules:

- Coverage is data, not prose. One table in code says, per permission type, whether use is visible, grant-only or not visible. The interface, the help pages and the README all read from it, so they cannot disagree.
- Record that a permission was used, when and for how long. Never record what was captured.
- This is a second system extension with its own failure modes. It only observes. It must never be able to block.

## 15. Open-source build

Requirements OSS-1 to OSS-6. The plan is `../product/open-source.md`.

- **Demo mode.** `SightDemo` implements the same protocols as the live data sources. A launch argument selects it. Screens are developed and screenshotted against it. It is also the only mode available to a contributor without an Apple developer account.
- **What builds where.** Every package builds and tests with SwiftPM alone. The app target builds unsigned for demo mode. The filter, helper and Endpoint Security targets need the maintainers' signing setup and are excluded from the default scheme.
- **Releases.** Built by CI from a tagged commit, signed and notarized, published with checksums and build provenance. The release job runs in a protected environment that needs a maintainer's approval.
- **Pull requests from forks** run build, tests and lint with no access to secrets.
- **Data files** are validated against their schemas in CI and signed only in the release job.
