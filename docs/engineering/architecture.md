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

The network filter, the helper and the Endpoint Security extension all need a paid Apple developer account, and Endpoint Security also needs an entitlement Apple grants on request. What needs nothing from Apple is built first. Each gated capability sits behind a provider seam, an interface the app reads from, so it can be added later without reshaping the app, and the app stays honest and useful without it (`../decisions.md` #4). Spike S7 measured what can be observed with no entitlement (`spikes/S7-no-entitlement.md`). The seam is described in §16.

## 2. Why this shape

- **The filter is the only component that can take the network down**, because a content filter fails closed (flows are dropped if the provider is missing or crashes before answering, and wait indefinitely if it hangs). So the filter contains the least code that can possibly do the job: resolve the actor, look up a verdict, emit an event. No database, no parsing beyond what a verdict needs, no dependency that is not ours.
- **The app is the system of record.** It persists everything in the user's Application Support folder. If the app is not running, the filter keeps enforcing the last decision table and writes events to a bounded journal that the app drains when it reconnects.
- **Attribution must happen in the filter**, at the moment a flow starts, because the verdict depends on the actor and because the process may be gone a moment later. The lineage resolver is therefore a small library (`SightActors` core) linked into both the filter and the app.
- **Policy is compiled.** The app turns scopes, rules and risk thresholds into a compact decision table and pushes it down. The filter evaluates it as a pure function with no I/O.

## 3. Packages

Swift packages under `Packages/`. Everything testable with `swift test` and no entitlements unless noted.

| Package | Contents | May import |
|---|---|---|
| `SightCore` | IDs, units, time, byte formatting, `Result` types, logging facade, the words the provider seam shares (§16), the strict reader for data files (`DataFileReader`: strict JSON with each kind's limits passed in, and its structural refusals; §11.1), the depth type (`Depth`: 1×, 4×, 16×). It holds the one host-name rule (`HostName`, destinations.md §2), which the registry, the network code and the policy all use | Foundation |
| `SightIPC` | XPC protocols and Codable payloads, peer validation helpers | SightCore |
| `SightActors` | The process side of the provider seam (§16), process identity, lineage walk, registry model and matcher, session model. Split into `Core` (pure plus `libproc`) and `Sessions` (app only: sessions, and the signature check and choice of copy for signed data files, §11.1, with CryptoKit) | SightCore |
| `SightNet` | The connection side of the provider seam (§16), flow model, endpoint parsing, registrable-domain logic, destination knowledge base, name-source tracking, TLS ClientHello and DNS answer parsers | SightCore |
| `SightPolicy` | Scope and rule model, compiler to decision table, evaluator, risk signals | SightCore, SightNet, SightActors (Core) |
| `SightVitals` | Samplers behind a `MetricSource` protocol, capability detection, the history read protocol (`VitalsHistoryProvider`) | SightCore |
| `SightStore` | GRDB schema, migrations, queries, retention | SightCore and the model packages |
| `SightExplain` | Event grouping (bursts), sentence templates, vocabulary by depth | SightCore and the model packages |
| `SightCapture` | pcapng reader and writer, decoders, filter language | SightCore, SightNet |
| `SightUI` | Generated tokens, components, charts | SwiftUI, SightCore |
| `SightDemo` | Fixture providers (§6.4, §16) built on the copy guide's sample data, so the interface runs with no extension or permission | SightCore and the model packages |
| `SightPresentation` | What the app shows, worked out from the vitals: the menu bar meter's quantizer, presenter and feed, Glance's feed (`GlanceFeed`), when Glance opens and closes (`GlanceToggle`) and where it hangs (`GlancePlacement`), the activation policy while Sight's windows are open (`WindowPresence`, M1-13), the app's vitals wiring (`VitalsWiring`) and the mapping from the sampler's words to the views' (`VitalsMapping`) (M1-10). No interface framework, and only the app imports it. It imports neither SightDemo nor SightStore: what it needs of them, the app passes in as values and closures | SightCore, SightVitals, SightExplain, SightUI. Its tests may also import SightDemo |
| `SightSampling` | The sampling provider (M2-00, §16): the seams behind which it reads processes, signatures, sockets, the fork watch's notices and the clock, and its pure pass, scheduler and gap rules. Only the app imports it; the filter never links it, and demo mode may not import it. Two targets: `SightSampling`, the seams and the pure code, and `SightSamplingLive`, the live readers behind the seams (M2-00's third part on), the only code in the package that calls the system. The live target depends on the pure one, never the other way round, so the compiler keeps the pure code from calling a live reader; `Scripts/check-imports.swift` holds the pure target to Foundation and the modules on the right, and to none of the system calls Foundation reaches, and the live target to Darwin, Dispatch, Security, Synchronization and the pure target besides (§16.9) | SightCore, SightNet, SightActors (Core); `SightSamplingLive` also SightSampling |

Rules: model packages never import SwiftUI or AppKit. The filter target links only `SightCore`, `SightIPC`, `SightActors` (Core), `SightNet` and `SightPolicy`. Third-party dependencies: GRDB.swift (SightStore only, pinned to one release in `Package.resolved`; `Scripts/check-imports.swift` checks it) and Sparkle (app only). Nothing third-party in the filter or the helper. Both dependencies are MIT-licensed. Every dependency's license has to fit the project's (`../product/open-source.md` §3).

## 4. Repository layout

```
project.yml                    XcodeGen spec (source of truth for the Xcode project)
App/                           App target: entry point, scenes, menu bar controller
Extensions/NetworkFilter/      NEFilterDataProvider system extension
Extensions/EndpointSecurity/   (M5)
Helper/                        Root daemon (M4)
Packages/                      Swift packages listed above
Resources/Registry/            agents.json, destinations.json (bundled, signed); public_suffix_list.dat (bundled only)
Scripts/                       gen-tokens, probe, traffic-lab, release
Tests/Integration/             Tests that need a real filter (run on the test Mac)
docs/                          This pack
```

The Xcode project is generated with XcodeGen so that targets, entitlements and build settings live in a text file Claude Code can edit and review.

## 5. The network filter

Based on Apple's flow-level content filter. Apple's "Filtering Network Traffic" sample (SimpleFirewall) is the reference for activation, the filter manager and XPC naming. **Verify** it is still published and current for the macOS 27 SDK.

### 5.1 Hot path: `handleNewFlow`

Synchronous, no awaits, no allocation beyond small value types.

1. Read the flow's audit token. Derive the process key: the pid and the process's start time (§16.7), with the token's pid version kept as a check. **Verify** in S1 that the start time can be read here without blocking.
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

A destination's name comes from, in order: the flow's own remote host name; a recent DNS answer observed for that address; the server name in the TLS ClientHello (peeking the first outbound bytes). The source is recorded with the flow and shown at 16×. If none is available the flow is recorded as "name hidden". A server name sent beside Encrypted Client Hello is either the real destination (the client only signals support) or a public cover name (a real encrypted hello). Real ECH is designed to be hard to tell apart from that signal (a GREASE extension) for an observer that does not know the server's ECH configuration and keeps state for each connection only; the RFC leaves some differences out of scope, among them the configuration id and the outer server name. The name is chosen using the flow's own name and the DNS answers seen, and where it cannot be told, the words say "may". The DNS answer and ClientHello parsers are in `SightNet`, and `name-sources.md` describes them.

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

Each source of vitals is a `MetricSource` with `capabilities()` and `sample(context:)`. Sources degrade without failing: a missing sensor means the tile is absent, not broken. The framework they plug into is in §6.1 to §6.5.

| Metric | Source | Notes |
|---|---|---|
| CPU total and per core | Mach host processor info | `sysctl` performance levels give how many cores of each kind there are, not which core is which, and no documented interface does. Usage by kind of core waits on a decision ([vitals/cpu.md](vitals/cpu.md)) |
| Memory | Mach VM statistics, `sysctl` | Used as Activity Monitor counts it (`../decisions.md` #32). Pressure from the dispatch memory-pressure source, which reports changes only, so it is unknown until the first change ([vitals/memory.md](vitals/memory.md)) |
| Per-process CPU, memory, disk I/O, energy | `libproc` resource usage | The person's own processes, until the helper (M4); every list states its scope and how many processes could not be read (`../decisions.md` #33, [vitals/processes.md](vitals/processes.md)). Summed per session and actor (VIT-10) |
| Disk space and I/O | The kernel's mount table and volume resource values; IOKit block storage statistics | Two sources, `disk.space` and `disk.io`. Volumes that are not local are listed but never asked anything. Health (S.M.A.R.T.) answers through IOKit's NVMe plug-in without root, but waits on a decision ([vitals/disk.md](vitals/disk.md)) |
| Network throughput | Interface counters from the interface MIB `sysctl` (`ifmib(4)`). The route `sysctl`'s are wrapped at 32 bits and rounded down to 1 KiB for a process without a private entitlement (`../decisions.md` #29). **Verify** on each macOS release | Per-actor data comes from flows once the filter is on. Nothing documented gives network bytes per process (spike S7 §4.2). Notes in [vitals/network.md](vitals/network.md) |
| Battery and power | IOKit power sources, documented keys only | Two sources, `battery` and `power` (`../decisions.md` #31). The battery's registry entry adds cycle count, power draw, voltage and maximum capacity, allowed by `../decisions.md` #42 and #59 and read from M1-07 on ([vitals/battery.md](vitals/battery.md)) |
| Temperatures, fans, power rails | SMC and HID sensor services | Undocumented. Isolated in one file per source, behind capability checks. **Verify** per chip generation in spike S2 |
| GPU | IOKit accelerator statistics | **Verify** |
| Wi-Fi name | CoreWLAN | Needs Location permission. Ask only if the person turns the Wi-Fi name on |
| Public address | An outside lookup | Off by default. Performed only on request and shown in the app's own activity |

Sampling: one second for a source someone is looking at, five seconds otherwise; a source can ask for a slower rule of its own (§6.3). Storage tiers: one-second samples for an hour (in memory, §6.4); in the database, one-minute for 48 hours, fifteen-minute for 31 days and hourly for a year, each configurable ([store.md](store.md)).

### 6.1 Sources, metrics and readings

Built in M1-01, in `SightVitals`, with Foundation and `SightCore` only. No source is built there: M1-02 to M1-07 each add one. Demo mode adds none: it implements `VitalsProvider` itself, from fixtures, and runs no source (M1-19, §15.1). Nothing in the framework reads the Mac.

```swift
public protocol MetricSource: Sendable {
    var id: MetricSourceID { get }
    func connect(_ requests: SourceRequests) async // optional: the default does nothing
    func capabilities() async -> SourceCapabilities
    func sample(context: SampleContext) async throws(SampleFailure) -> MetricReadings
    func readFacts() async throws(SampleFailure) -> (any VitalsFacts)? // optional: the default has none (§6.4)
}

public struct SampleContext: Sendable, Codable, Equatable {
    public let time: Date               // when this read began: the sample's date
    public let sincePrevious: Duration? // since the previous successful read began; nil when none in this run
    public let isContinuous: Bool       // nothing came between the two reads
    public var continuousElapsed: Duration? { get } // sincePrevious when continuous, otherwise nil
}

public typealias MetricReadings = [MetricID: Observed<Double>]
```

- **A metric** is one number that changes over time. A `MetricID` is a `MetricName`, our own constant such as `cpu.usage`, and, where there are several of a kind, a `MetricInstance`: an index (a core, a fan) or a name the system reported (an interface, a volume, a sensor). A reported name is an `ObservedString` (§16.6), so a key is never made by joining untrusted text into a string.
- **Names are constants by construction.** A `MetricName` or `MetricSourceID` is made from a `StaticString` or a string literal, as log text is (decision #23); decoding restores one through an initializer that is not public. They do not adopt `TypedIdentifier`, whose public `init(rawValue:)` would let a source build a name from any string. A dictionary keyed by one codes as a list, so `SourceCapabilities` codes its coverage as an object keyed by the name's text.
- **A reading** is an `Observed<Double>` in the metric's unit: the same vocabulary as the provider seam (§16.3). A reading the source did not get this time is `.unknown(.notReported)`, never a zero, a default or the previous value. A metric the source cannot know on this Mac is left out.
- **Rates.** A source that turns a counter into a rate keeps its own previous counter and divides the change by the context's `continuousElapsed`, measured on the sampler's monotonic clock. On the first read, or when something came between the two reads (a missed or failed slot, a late wakeup, time when the source was not read or was unavailable, a restart), that rate is `.unknown(.notReported)`: never an average across the hole. A source needs no clock of its own, so tests and demo mode can drive it.
- **A state** such as memory pressure or the thermal level is a small whole number whose meaning the metric's name documents. Text that does not change from one second to the next (an interface's address, a volume's name) is not a metric: it is one of the source's facts (§6.4).
- **Per-process figures are not metrics.** The per-process sampler (M1-08) has its own snapshot type and stream and does not go through `MetricReadings` or the rings: a process is a `ProcessKey`, processes come and go, and thousands of rings would pass NFR-2.
- **A sample** is what one read returned, with the source and the time the read began: `MetricSample`. The sampler adds both; a source returns only its readings.
- **A source can ask something of the sampler between reads** (M1-20). At the start of every run, before the run's first request to a source, the sampler hands it a `SourceRequests` through `connect(_:)`. It has three calls: `capabilitiesChanged()`, what the source can tell has changed, so ask again (§6.2); `readSoon()`, something the source watches has changed, so read it at the next whole second (§6.3); and `factsChanged()`, a read or an event showed that the source's facts may have changed, so read them again (§6.4). Any thread may call them and they return at once, because they only leave a note under a lock; calls made before the sampler has acted count as one, and however many come, they wake the sampler at most once a second (§6.3). The value holds no reference to the sampler, so keeping it keeps nothing alive. When the run ends it is dead: a call does nothing, then or in a later run, and the next run hands the source a new one. A source that keeps it declares its `connect(_:)` as `async`, as the protocol does: Swift otherwise prefers the protocol's default when the method is called on the source's own type from asynchronous code.
- **A source can watch for system events** (M1-20): battery and power watch the documented power source notifications, memory its pressure source, network its path monitor and disk space the disks and volumes, through DiskArbitration (M1-21) ([vitals/README.md](vitals/README.md), rule 16). A watcher lives as long as its source, and its registrations end when it goes; there is no `disconnect()`, and nothing at the end of a run waits for a source. Its handler does nothing but call `readSoon()` or `capabilitiesChanged()` on the run's requests, under the bounds above: it reads nothing, logs no observed text, and allocates nothing that grows. An event that may change the facts as well as what a read sees, a change of network path or a disk event, asks for the read and the facts in one call (`readSoonWithFacts()`, internal to the package), which leaves both in one note under one lock: the sampler takes them in the same pass, so the facts are never left a second behind the read's request.
- `sample(context:)` is never called twice at once for the same source. **A read that can block** for more than a few milliseconds (spike S2 measured 39 to 78 ms for sensor reads) does that work off the shared cooperative pool, through the framework's `OffPoolReader` (M1-20), so it does not hold a thread other tasks are waiting for. Reads through one reader take turns on a queue of its own. A cancelled caller is answered at once. Once a read has been stuck for a second, the callers behind it fail instead of waiting, so a call that never returns holds one thread and nothing else. Sources that ask the same service share a reader ([vitals/disk.md](vitals/disk.md) §3).

### 6.2 Capabilities

`SourceCapabilities` is what one source can tell on this Mac now, as data, in the words of the seam (§16.4).

| Field | Meaning |
|---|---|
| `unavailableReason` | `nil` when the source can read. Otherwise `hardwareAbsent` (no battery on a desktop, no fans) or `interfaceMissing` (the interface it reads is not on this Mac or this version of macOS) |
| `coverage` | A `Coverage` for each metric name the source produces. A name it leaves out is `unavailable` |
| `rule` | How often it asks to be read (§6.3) |

- **Unavailable is clean.** The sampler never calls `sample(context:)` on a source that reports itself unavailable, keeps no sample for it, and publishes its capabilities so that screens leave its tiles out.
- **A source can lose its interface while running.** `sample(context:)` then throws `SampleFailure.unavailable`, and the sampler stops reading it and publishes the new capabilities. `SampleFailure.readFailed` is one failed read: a gap, and the next slot tries again. Every request is numbered, so an older answer never replaces a newer one.
- **A source is asked again without a restart** (M1-20), so an answer given once does not stand for the rest of the run. The sampler asks:
  - **every source when a run starts**, each on its own. The run does not wait for the answers (§6.3);
  - **a source that is unavailable, or whose last read failed, every 60 seconds**, on the whole minutes of the run (`VitalsSampler.unavailableRecheck`). A battery, a drive or an interface that turns up later is found within a minute and read at the next whole second (below), and so is a source that came back after it gave up;
  - **every source after a wakeup that came more than 5 seconds late** (`VitalsSampler.lateWake`): the Mac slept or the process was held, and hardware may have come or gone meanwhile. Five seconds is the slowest standard rate, so a wakeup that late has lost a slot of every source on the standard rule. Lateness is measured against the wakeup the sampler had planned, not against the moment the Mac went to sleep, so a sleep is caught only when it lasts more than five seconds beyond the time that was left to that wakeup. With the app's sources that time is at most a second while anything is watched and at most five seconds otherwise. While the only sources being read are on slow rules, such as battery and power at one read a minute when nobody is watching, it can be up to a minute, and if no source is read at all, up to an hour. A sleep that is not caught loses nothing but this request: a source whose answer changed meanwhile is found by its next read or its next request. **Verify** on the test Mac that waking from sleep is seen this way, and whether App Nap makes ordinary wakeups late ([vitals/README.md](vitals/README.md));
  - **a source that says so**, with `SourceRequests.capabilitiesChanged()` (§6.1): a read showed a key its table leaves out;
  - **a source one of whose readings was dropped** (below), at most once a minute;
  - **when the app asks**: `refreshCapabilities()` for every source and `refreshCapabilities(of:)` for one, for a change the sampler cannot see. Their requests are the run's, made like any other, and each answer is applied as it arrives. A call returns once its requests have been answered, or once the run has stopped, or once its caller is cancelled, whichever comes first, so a source that does not answer holds back no other source's answer. Outside a run the calls ask nothing and return at once: requests are tasks of a run, and a run asks every source when it starts.
- **A source an answer takes from not read to read is read at the next whole second** (M1-20), within a run, rather than at its next slot, which can be a minute away: a battery found after an attach notification, or a source back at the minute's request. It is an extra read (§6.3), under the same bound of one read a second. A run's first answer needs none, since a source is read at once when it first answers.
- **Requests cannot pile up.** However many reasons come up, the app's refresh calls included, at most one request to a source is under way and at most one more is remembered to follow it: a thousand calls of `capabilitiesChanged()` in a row are one request, and a refresh made while a request is under way is answered by the one that follows it. No source is asked twice in one whole second of the run: a request asked for in the second in which the previous request to that source started waits for the next second, and the sampler sleeps until then. So a source that says its capabilities changed from inside every request is asked once a second, not as fast as it can answer. The requests are tasks of the run. An answer that comes after the run was stopped is neither applied nor published. What one request costs each source is in §6.5.
- **A request has no deadline yet** (M1-17). One that never returns holds back only its own source's answers. A refresh call waiting for it returns when the run is stopped, but `run()` itself returns only once the request has, as for a read (§6.3).
- **The table comes before the readings.** A source's capabilities are published, as `capabilitiesChanged`, before any reading made under them. Until a source has answered for the first time, `capabilities(of:)` gives `nil` for it, which is how a subscriber tells "not answered yet" from "unavailable". In a later run the table from the run before stands until the new answer arrives, and nothing is read meanwhile.
- **Readings cannot claim more than the table**, and the sampler sees to it. When a read ends, its readings are held to the table applied at that moment: a value for a metric the table says the source cannot know is left out, and so is `notCovered` for a metric it covers. The rest of the sample is recorded and published. A sample that comes back after its source became unavailable is dropped whole, and is no sign that the source is well: the source is still asked again at the minute. So no sample the sampler records or publishes contradicts the table applied when its read ended, and that table was published before it. A subscriber that keeps up never receives readings that contradict the last table it received; one that has fallen more than 1,024 updates behind may have lost a `capabilitiesChanged` with the other updates it lost (§6.4), and should read `capabilities(of:)` again rather than rely on the last table it saw. The source is asked again, since it is out of step with its own table, and the number of readings dropped is logged, with the source's name private, when the drop leads to that request: at most once a minute for each source, not on every read. `contradictions(in:)` lists the same disagreements for tests: each source's tests run its readings through it, as providers do (§16.4), so a source that depends on the sampler to drop readings is caught there.

### 6.3 Scheduling

`VitalsSampler` is an actor that reads each source on its own schedule and keeps what they return. The app starts it with `run()` in a task and stops it by cancelling the task. One run at a time: a run started while another is still ending waits for it, so stopping and starting again at once works.

- **Watched or not.** The app tells the sampler which sources someone is looking at (`setAttention`): a vitals view that shows them is open, or the menu bar shows their live values. A watched source is read every second, any other every five seconds. Which views count is the app's decision: the menu bar meter watches CPU, memory and network while it can be seen, and nothing while the displays sleep or the session is switched out ([views.md](views.md) §6.3); while Glance is open, the source of its fourth tile too, the battery or disk space ([views.md](views.md) §6.4).
- **A slower rule of its own.** A source states the intervals it wants in its capabilities as a `SamplingRule`, for example component power from spike S2 §6: every five seconds while watched, not at all otherwise. Intervals are whole seconds, never shorter than the standard rule (one second watched, five otherwise), so no source can take the app past NFR-1 by asking, and never longer than an hour, so no rule, however made or decoded, can overflow the schedule.
- **One grid.** Every read falls on a slot: a whole number of its source's intervals after the moment the run started. Every interval is a whole number of seconds, so sources due at the same second are read on one wakeup, and the process wakes only when a read is due: once a second while anything is watched, once every five seconds otherwise. The slow request to a source that is unavailable or failing (§6.2) falls on the whole minutes of the same grid, so it shares a wakeup with the reads of every source on the standard rule; it adds a wakeup a minute only when no such source is being read.
- **A read on an event** (M1-20). A source that calls `readSoon()` is read once outside its slots, at the next whole second of the run, so an event shows at most a second, plus the read's own time, after it happened. The source's own slots stay where they were, and the extra read does not break the line between reads: the next read's context says how much time passed. A source is read at most once in any whole second: an extra read that falls on one of its own slots is that slot's read, and one asked for in a second in which the source was already read waits for the next. One asked for while a read of the source is running waits for the second after that read ends, since the running read may have looked before the change. A source that is not read now (unavailable, or on a rule that reads it only while watched) is not read for it. An extra read that fails is a gap, `sourceFailed`, from its second to the source's next slot.
- **A storm of events costs at most a wakeup a second.** The first note after a quiet time wakes the sampler at once, and it takes the notes; from then on it keeps the line quiet. While notes keep coming, it takes them once a second, at the pass it makes at each whole second, and arms the line again only once a pass finds none. A note that wakes it in a second in which it already took the notes is left for the next second's pass. So however many calls come, the source is read at most once a second and the notes are taken at most once a second: after the first wakeup, and at most one more if the first took a whole burst, a storm wakes the sampler once a second. A note that leads to nothing due at the next second costs one more pass then, to look. What a storm costs is in §6.5.
- **Switching rate** loses and repeats nothing. When a source's interval changes, its next read is the first slot of the new interval that comes after its last read and not before the change. From five seconds to one, the next read comes within a second; back again, at the next five-second slot. No slot is read twice, and no slot of the interval in force is skipped. A change of rate does not break the line between two reads: the next read's context says how much time passed.
- **Slow reads.** A source is never read twice at once. A slot that comes while its read is still running is skipped, and the skipped slots are recorded as one gap, `fellBehind`, when the read ends. Each read runs in its own task, so other sources keep their schedule.
- **No deadline yet.** While a read hangs, nothing is published for that source; the other sources keep their schedule. After a cancel, `run()` returns only when the reads, the requests for capabilities and the facts reads in progress have returned. A read made through `OffPoolReader` (§6.1) returns at once when it is cancelled, though its call may still be stuck, and the time its source went without a sample is recorded as a gap; a later run reads the source again once the call has returned. A deadline for reads is a follow-up.
- **A run does not wait for every source to answer** (M1-20). Each source is read from the moment its own capabilities have arrived, and the others are asked meanwhile, so a `capabilities()` call that never returns holds only its own source. A run's first answer counts from the run's start: the source's first read is made at once, however long the answer took, and it has no gap for the time before.
- **Failed reads** are a gap, `sourceFailed`.
- **Late wakeups**, when the Mac was asleep or the process did not get to run, skip the slots that passed and record them as a gap, `notRunning`. The sampler never reads several times to catch up. After a wakeup more than five seconds late it also asks every source again what it can tell; §6.2 says which sleeps that catches. A source's first read in a run has nothing before it to miss, so it is never late.
- **Restarts.** When a run starts after another, each source the previous run was reading gets a gap, `notRunning`, from its last sample to the new start, so a chart does not draw a line across the time the sampler was stopped.
- **Gaps** are the seam's `ObservationGap` with a `GapReason` (§16.5). **A gap covers the slots it stands for.** It runs from the start of the first slot that has no reading to the start of the slot after the last, at the interval in force: one failed read, or one slot skipped, on a five-second rule is a gap five seconds long, and three slots lost to a late wakeup are a gap of three intervals. The gap of a failed extra read (below) covers the rest of the slot it fell in: from its second to the source's next slot. A gap is never of zero length. **The end of a gap is where the next read was due when the gap was recorded**, so gaps that follow one another touch. A read that comes sooner ends the gap there: one a source asked for (below), or one after a change of rate. A consumer treats the first point inside a gap as the gap's end; the gap already published is not rewritten. Gaps of a source with the same reason merge when nothing came between them: no sample, and no time when the source was not read. A source that is not read because nobody is watching it, or because it is unavailable, has no gap for that time: it was not asked.
- **Time** comes from an injected `VitalsClock`: a monotonic clock to schedule by and to measure the time between reads, and the Mac's clock for the date on samples. The app uses `ContinuousClock`, which keeps counting while the Mac sleeps, so sleep shows as a gap. Tests use a manual clock and are exact.

### 6.4 The last hour in memory

The meter (M1-10), the vitals views, alerts (M1-14) and the metrics store (M1-09) read vitals through the `VitalsProvider` protocol, not through `VitalsSampler`, which is generic over its clock: capabilities, `latestSample(of:)`, `metrics(of:)`, `latest(of:)`, `points(of:since:)`, `points(of:last:)`, `gaps(of:since:)`, `facts(_:)`, `updates()` and `setAttention(_:)`. `VitalsSampler` implements it from live sources. Demo mode (M1-19) implements it directly, with a fixed hour of history that ends at the sample day's "now" (§15.1).

- **Facts** (M1-20) are what a source can tell that is not a number changing over time: the processor's cores and boot time (`CPUFacts`), physical memory (`MemoryFacts`), the battery and adapter (`PowerFacts`), the volumes (`DiskSpaceFacts`), the drives (`DiskIOFacts`), and the network interfaces with their kinds and addresses (`NetworkFacts`). Each source has one type, conforming to `VitalsFacts`, and gives it from `MetricSource.readFacts()`. Each list in them is kept in an order its type states, whatever order the system listed it in: volumes by their instances, drives and interfaces by their names, an interface's addresses by their text. So the same list read in another order is the same facts, and consumers get one order. The sampler reads a source's facts after each answer that says it is available, and when the source says they changed (`SourceRequests.factsChanged()`: an adapter, a volume, a drive or an interface came or went, an interface went up or down, the interfaces' kinds were answered, the network path changed, or a disk or volume came, went or was renamed), and keeps them. `facts(_:)` is a lookup that never touches the system. `.factsChanged(source)` is published when facts are first read, when they change, when the first read finds that the source has none (from `notReported` to `notCovered`, so a screen waiting for an answer has it), and when they are forgotten because the source became unavailable, after the table that says so. A read that finds the same facts, or again none, publishes nothing. Any other change of the answer comes with a change of availability, which `capabilitiesChanged` says.
- **Facts are read under the rules of §6.2**: every read is a task of the run, one read of a source's facts is under way and one more remembered, a source's facts are read at most once a second, and answers are numbered so an older one never replaces a newer. A read that never returns holds back only its own source's facts. A read that fails leaves the facts the run has. While the last facts read of an available source in this run, since the source was last unavailable, has not worked, its facts are read again on the whole minutes of the run, with the slow requests of §6.2, until a read works; a read counts once it has ended, so a source whose reads return costs no wakeup at the minute. A read that failed before the source was lost is forgotten with its facts: once the source is back, the read made then is the one that counts. A read that comes after the run was stopped, for a source that is unavailable by then, or that began before the source was last unavailable, is dropped, even when the source is back by the time it comes: the source's facts are read again once it is. A source that is not read, because it is unavailable, has its facts read neither on its own request nor on a refresh. `refreshFacts()` and `refreshFacts(of:)` read them again, and return as the refresh calls of §6.2 do. The answer is `notReported` until the first read, and `notCovered` for no such source, an unavailable one, or one without such facts. Facts are kept from one run to the next, as the table is (§6.2): when a run starts, `facts(_:)` gives what the previous run read until the new run has read the source's facts, or until an answer says the source is unavailable.
- **Facts hold observed text and addresses.** They stay in memory, print redacted, never enter a metric name, the rings or the metrics store. `VitalsFacts` requires `Decodable`, so demo mode can load them from its fixtures, and not `Encodable`: nothing in the app writes facts out, and whatever writes a fixture lives in the tests. The facts types added with the sampler's facts (`DiskSpaceFacts`, `DiskIOFacts`, `NetworkFacts`) are decodable only. A value that changes every second is not a fact: the boot time is, and whoever shows the uptime works it out.
- **One ring per metric.** A ring holds a metric's points (a date and a reading), oldest first. It keeps the points newer than an hour before the newest one, and at most 3,600 of them: an hour at one second. Appending to a full ring drops its oldest point. The ring grows as it fills, so a metric read every five seconds uses a fifth of the space.
- **Points stay in time order.** A point that is not later than the newest one replaces every point at or after its time. When the Mac's clock is set back, the points from the time that repeats are dropped rather than kept out of order.
- **Reading a window** (`points(of:since:)`, `points(of:last:)`) walks back from the newest point, so it costs only the points it returns. `latest(of:)` is one lookup. Every read returns only the last hour, counted back from now, even when nothing new was recorded.
- **Metrics that stop appearing**, such as an interface that went away, are dropped once their newest point is an hour old; the sampler looks for them once a minute. Gaps are kept per source for the same hour. `metrics(of:)` lists the metrics of a source that have points in the last hour, so a reader that comes by once a minute, as the metrics store does, also finds a metric that appeared and went away between two visits. A metric belongs to the source that first recorded it.
- **Size, computed rather than measured.** A point is 24 bytes, so a metric read every second for an hour takes about 84 KB of points, and a hundred such metrics about 8.4 MB. The dictionaries and keys that hold the rings come on top and are not counted here; the whole app's memory is measured against NFR-2 once every source exists.
- **Updates.** `updates()` returns a new stream of samples, gaps, capability changes and changes of facts. A subscriber that falls more than 1,024 updates behind loses the oldest of them; the rings still hold the points.
- Downsampling for the stored tiers belongs to M1-09.

### 6.5 Cost of the sampler

Measured in M1-01 on 4 December 2026 on one Mac (Apple silicon, macOS 27.2.1, release build, other work running), after the review round: the sampler alone, reading seven stand-in sources that return fixed readings and call nothing. CPU time and wakeups are the test process's own, from `proc_pid_rusage`, whose CPU times are Mach time units converted with `mach_timebase_info`. Each run lasted three minutes after six seconds to settle. The ranges cover three passes: two with 20 readings per source, one with none.

| Run | Share of one core | Interrupt wakeups per second | Reads per source in 3 min (passes with readings) |
|---|---|---|---|
| Test process idle, no sampler | 0.0002–0.0003% | 0.01 | — |
| Sampler, every source watched (1 s) | 0.031–0.047% | 1.00–1.01 | 181 |
| Sampler, nothing watched (5 s) | 0.0070–0.0094% | 0.20–0.22 | 36 |

- **The scheduler's cost is negligible**: at most 0.047% of a core at one second, about a twentieth of what NFR-1 allows the whole app, and 0.0094% at five seconds, under a fiftieth. Each wakeup costs about 0.3 to 0.5 ms of CPU for all seven sources together.
- **One wakeup per due second**, as designed (§6.3): sources due at the same second share it.
- **Readings add a little.** In this round, the passes with 140 readings a second cost about 0.015% of a core more at one second than the pass with none, and about 0.002% more at five seconds. An earlier round, on the code before the review, measured no difference within its spread.
- **Wakeups** are `ri_interrupt_wkups`. The package idle wakeups (`ri_pkg_idle_wkups`) were 0.00 to 0.01 a second in every run; whether they are also counted as interrupt wakeups is not documented, and does not change these figures.
- What the sources themselves cost is theirs to measure (M1-02 to M1-07); spike S2 §4.7 has the sensors.

**Measured again in M1-20 (b)**, on 4 December 2026, on the same kind of Mac, after the sampler began to ask sources again and to hold readings to their tables. The code before (`main`) and after were run side by side in two rounds, each a pass with 20 readings per source:

- Every source watched: 0.0193% and 0.0399% of a core before, 0.0206% and 0.0469% after. Nothing watched: 0.0038% and 0.0084% before, 0.0040% and 0.0093% after. Wakeups were unchanged, 1.00 to 1.01 and 0.21 to 0.23 a second.
- So the sampler stays within the M1-01 figures above. In each round the new code cost a little more than the old, 7% and 18%; the same code varied twice as much from one round to the next, so the difference is within noise, though some of it may be real: every reading is now checked against its source's table.
- **One request for capabilities** costs each source at most 0.085 ms of CPU (the battery and power sources, which read the power sources once; `disk.io` 0.08 ms, `network` 0.03 ms, the others under 0.01 ms), and at most 0.32 ms for a source's first request. At one a minute, which a Mac without a battery now pays for as long as the app runs, that is under 0.0002% of a core. To reproduce: `SIGHT_MEASURE=asks`, filter `CapabilityAskCostTests`.

**A storm of `readSoon()` calls** (M1-20 (c)), measured on 9 December 2026 on the same kind of Mac, release build, one source, 60 seconds per run. A thread of the test makes the calls in bursts every ten milliseconds; it is measured alone too, so the sampler's share can be told from its own:

| Run | Share of one core | Interrupt wakeups per second | Reads per second |
|---|---|---|---|
| Source watched (read every second), no calls | 0.0297% | 1.00 | 1.00 |
| Source not watched, 1,000 calls a second | 0.1118% | 83.81 | 0.99 |
| The 1,000 calls alone, no sampler | 0.0894% | 83.28 | — |
| Source not watched, 100,000 calls a second | 0.4988% | 83.61 | 1.00 |
| The 100,000 calls alone, no sampler | 0.4682% | 82.71 | — |

- **The sampler's share of a storm is what a watched source costs**: 0.022% of a core and 0.5 wakeups a second more than the calls alone at a thousand calls a second, 0.031% and 0.9 at a hundred thousand, against 0.030% and 1.00 for a source read every second. The source is read once a second in both.
- **One call costs 11 ns of CPU**: a lock and a set insertion. A hundred thousand calls a second cost the caller about 0.1% of a core, which is the caller's, not the sampler's. To reproduce: `SIGHT_MEASURE=readsoon`, filter `ReadSoonCostTests`.

**Event watchers left alone** (M1-21), measured on 10 December 2026 on the same kind of Mac, release build, in two passes of four runs, each run 60 seconds after five seconds to settle, with nothing mounted, ejected or changed on the Mac meanwhile. The path monitor and the DiskArbitration session are the system's own, each with the handler its watcher runs ([vitals/network.md](vitals/network.md) §2, [vitals/disk.md](vitals/disk.md) §9) and a count added. Figures are for the test process alone; the range covers the two passes:

| Run | Share of one core | Interrupt wakeups per second | Callbacks at start, and when | Callbacks while left alone |
|---|---|---|---|---|
| Nothing | 0.0002–0.0003% | 0.03 | — | — |
| Path monitor | 0.0002–0.0005% | 0.03 | 1, at 0.9 to 3.1 ms | 0 |
| DiskArbitration session | 0.0002–0.0004% | 0.03 | 30, from 0.8 to 3.6 ms | 0 |
| Both | 0.0002–0.0005% | 0.03 | 31, from 0.3 to 2.9 ms | 0 |

- **A watcher left alone costs nothing that can be measured.** No callback came in a minute, the wakeups were those of the process doing nothing, and the CPU share was that of nothing within its spread: in the second pass all four runs read 0.0002%.
- **The start costs one burst.** The monitor calls once, as its header says. The session called 30 times within four milliseconds of opening and never after; the header does not say that a new session calls back for the disks already there, and the count depends on the Mac. The burst comes as the source is first connected. When it fits within one whole second of the run, as these did, in at most four milliseconds, it costs at most one read and one facts read more than the run's first, at the next whole second (§6.3); one that spread over more seconds could cost one more of each for every further second it touched.
- **What a stopped watch leaves** for the rest of the process is its emptied context, 48 bytes (`malloc_size`); the app makes one. That path watchers made and let go are released is checked by the ordinary tests (`NetworkPathWatcherTests`), not by this measurement.
- To reproduce (about five minutes): `SIGHT_MEASURE=events`, filter `EventWatcherCostTests`, release build.

To reproduce (about ten minutes per pass; `SIGHT_MEASURE_SECONDS` and `SIGHT_MEASURE_METRICS` change the length and the readings per source):

```
SIGHT_MEASURE=sampler swift test -c release -Xswiftc -enable-testing \
    --package-path Packages/SightVitals --filter VitalsSamplerCostTests
```

## 7. Menu bar and windows

- **The status item, as built (M1-10).** One `NSStatusItem` of variable length showing one template `NSImage` and no title. `StatusItemController` is the only code that touches it, as the only `MeterDisplay`. The image's drawing handler draws unflipped, at the image's origin and at its context's own scale, through `MeterGlyph`, so the cells sit on the device pixel grid at 1× and 2× (spike S5 §1). `MeterPresenter` gives the item an image only when the quantized picture, Increase Contrast or the spoken label changed: never the same picture again, not even the same image object (S5 measured that as costly as a new one), and never on a change of the bar's appearance, which a template image takes from the system. It keeps one image per picture, at most 32. The spoken label is set only with an image. Nothing animates: a new picture cuts in. The picture is worked out once per sampler wakeup, not once per source, by `MeterFeed` ([views.md](views.md) §6.3). While the displays sleep or the session is switched out, the item is not touched and the meter's sources are not watched; the latest picture is shown once it can be seen again.
- **The menu.** A right-click or a Control-click opens it: in demo mode its first line says the data is sample data, then "Open 16x Sight", which opens the main window (M1-13), then Quit. A plain click opens Glance (below). VoiceOver and keyboard users have the item's two actions, "Show menu" and "Quit 16x Sight" (`StatusItemText`); its label is A5's "16x Sight, vitals only", or "16x Sight, demo mode".
- **Glance, as built (M1-10).** A borderless, non-activating `NSPanel` (`GlancePanel`), not an `NSPopover`: a popover draws its own arrow and frame, and cannot take Glance's 6 pt glass rim, `radius-xl` corners, or Increase Contrast's opaque rim with an outline; a non-activating panel becomes the key window, so it takes Escape and the keyboard, without making the app active, and the person's app stays in front. It holds an `NSHostingView` with `GlanceChrome` around `GlanceVitalsView`; the window is clear and draws the system's shadow. A plain click on the item, or its press from VoiceOver or the keyboard, opens it 6 pt under the item, centered, inside the visible frame of the display the click came from, with the item shown pressed; a second click, Escape, a click elsewhere (the panel loses key), the item's menu, a change of Space or of the displays, and the displays sleeping close it. `GlanceController` reports those to `GlanceToggle` (`SightPresentation`), which decides, so the decision is tested without a window. Command-Q quits while the panel is key. It has no title bar, no icon and no button of the system's, and hangs from Sight's own item: it does not look like or pass for a system prompt. Nothing animates. While open, `GlanceFeed` builds its model once a second from the same provider as the meter. [views.md](views.md) §6.4 has the rest, and what a person must still verify.
- **Starting and quitting.** At launch the app makes `VitalsWiring`, live or demo (§15.1), then the item, the presenter, the feed and Glance's controller, which builds nothing until Glance opens. Live, the sampler runs in a task of its own and the history store is opened off the main actor ([store.md](store.md)). At quit the app answers "later", stops the feed, cancels the sampler and the store and waits for them to end, the store closed, for at most two seconds, then quits.
- On macOS 27 AppKit mirrors the item to every display's menu bar, so one update costs more with more displays (S5 §5); **Verify** the cost on one display.
- The hold prompt is a non-activating `NSPanel` too.
- **The main window, as built (M1-13, first part).** An AppKit `NSWindow` hosting SwiftUI, where this section first said a SwiftUI scene (a lead's ruling on M1-13). `MainWindowController` owns one titled, resizable window with full-size content; its content is `MainWindowView` (`SightUI`, a `NavigationSplitView`) in an `NSHostingController` whose `sceneBridgingOptions` bridge the SwiftUI toolbar items, title and subtitle into the window's own. Everything inside the window is SwiftUI. Why AppKit: the window opens from AppKit (the status item's menu, Glance's panel, the app opened again while it runs), switches the app's activation policy as it opens and closes, and keeps its frame; a SwiftUI `Window` scene can be opened from AppKit only through a captured `OpenWindowAction`. Glance made the same call (decision #43 b). Toolbar bridging is a **Verify** item, so the toolbar's items are SwiftUI views that do not depend on how they are hosted, and an `NSToolbar` holding them in hosting views can replace the bridging without changing them ([views.md](views.md) §7.7). The window never opens at launch; while it is open Sight is a regular app with a Dock icon and a menu bar, and when it closes it goes back to the menu bar only (`WindowPresence`, `SightPresentation`). Command-W closes it and never quits; on close it releases its content. [views.md](views.md) §7 has the rest, and what a person must still verify.
- Settings is a SwiftUI scene, built with E1 to E6; until then its menu item and Command-, are left out. Tables at 4× and 16× use `Table` or `NSTableView` with stable identity and paging from the store; never load an unbounded result into memory.
- Depth is view state held per section (`MainWindowState`, which the app keeps for the run) and passed to a section's content through the environment (`\.sightDepth`). M2-11 binds ⌘+ and ⌘− to its `deepen()` and `shallow()`.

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
| `metric_series`, `metric_1m_recent`, `metric_1m`, `metric_15m`, `metric_1h`, `metric_gap`, `metric_progress` | Vitals history (M1-09, [store.md](store.md)) |
| `metric_session_1m` | Per-session roll-up (M2, VIT-10) |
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

- **A. Helper with BPF on the `pktap` pseudo-interface.** Standard capture, standard pcapng, and each packet arrives tagged with its process, so the helper can keep only packets from the session's process set. The process names in such a file are in additions the pcapng draft does not define (§10.1). Needs the root helper. Either through the system `libpcap` or by running the system `tcpdump` and reading its pcapng stream. **Verify** which is workable without private headers.
- **B. Packet-level content filter in the existing extension**, joined to flows by address and port for attribution. No helper, but packets pass through our extension while it is on, and it does not see what never becomes a flow.

Recommendation going in: A, because it gives true parity with Wireshark and Wireshark 4.6 reads the process information in the file. B is the fallback.

Either way: captures are scoped to a process set, time- and size-capped, written only under the app's data folder, listed in the `capture` table, and deleted after seven days by default. Decoders are pure Swift, bounds-checked and fuzz-tested, because they parse hostile input.

### 10.1 Capture file format as built (M4-01)

`SightCapture` reads and writes pcapng as the IETF draft "PCAP Now Generic (pcapng) Capture File Format" (draft-ietf-opsawg-pcapng-06) describes it, with link types from the IETF draft "Link-Layer Types for PCAP-related Capture File Formats" (draft-ietf-opsawg-pcaplinktype-18). No other implementation was read and no sample file was used; the tests build their files in code. One principle runs through it: what the reader accepts, it keeps as it was in the file, and the writer can write it back.

- **Blocks.** Section headers, interface descriptions and enhanced packets are read and written with every option the draft gives them, in either byte order, with timestamps in the unit each interface states (`if_tsresol`, `if_tsoffset`). Every other block is skipped by its length, unread, and counted. A caller may ask for the bodies of named types to be kept, and the writer writes a kept body back as it is; the reader never keeps a type the writer may not write (decryption secrets, the obsolete packet block, the types it writes itself, the types the draft reserves). Simple packet blocks and obsolete packet blocks are skipped and counted, so their packets do not show; reading them is not part of M4-01.
- **Sections of other versions.** A 1.2 section is read as 1.0, as the draft asks. A section of another version is passed over block by block, by each block's own checked length, until the next section header at a block boundary; if a block cannot be passed over, reading stops with `unreadableSection`. The length the section's header states is never used to skip it: a length that lies could hide a real section that follows, or make Sight read a section header placed inside a packet's data, while a reader that walks the blocks shows the packet.
- **Text** (`PcapngText`). A text option keeps its value's bytes as read. The text is made when asked for, from the bytes before the first zero byte, whole characters at a time, for as long as it stays within 4,096 bytes; a byte that is not UTF-8 shows as a three-byte replacement character, so as few as 1,365 such bytes fill it. `isCut` says the text stands for fewer than all the bytes before the first zero byte; `isMended` says some of the bytes it stands for are not UTF-8; `hasBytesNotShown` says the text is cut, or a byte other than zero follows the first zero byte. Text a caller gives for a new file is refused if it holds a zero character or is longer than 4,096 bytes, so everything written reads back the same.
- **Raw bytes** (`PcapngBytes`): packet data, option values, kept bodies, MAC and EUI addresses, hashes and verdicts. Printing, interpolating, dumping or reflecting them gives only their count; the bytes are reached through `untrusted`. Text prints only its length.
- **The reader is strict where readers could differ.** It refuses a block whose length is below its fixed fields, not a multiple of four, past the end of the file, over the size limit or different at its end; a block that would make its section longer than the section's header states, or a section that ends shorter; a packet whose data runs past its block or that names an interface its section has not described; an option that runs past its block, has the wrong length for its code, or repeats where the draft allows one; bytes after the end-of-options marker; and a section of another version it cannot walk. Each refusal is a fixed case of `PcapngReadError` that carries nothing from the file. The reader stops at the first and keeps the blocks before it, so a capture cut short still shows what it has.
- **Leniencies.** What the reader accepts that the draft frowns on, what Sight shows, and what a rewrite does. A capture Sight makes itself must not rely on any of them (a note for the capture engine's ticket, M4-08).

  | Accepted | What Sight shows | What a rewrite does |
  |---|---|---|
  | Padding that is not zero; an interface's reserved field that is not zero | Nothing | Writes zeros |
  | No end-of-options marker | Nothing | Writes the marker |
  | A stated section length; version 1.2 | Checked, not kept; 1.2 as 1.0 | Writes 1.0 with no length stated |
  | Text that is not UTF-8 | Replacement characters, `isMended` | The bytes as they were |
  | Text with bytes after a zero byte, or longer than the text can show | The text up to the zero or the cut; `hasBytesNotShown`, `isCut` | The bytes as they were |
  | An original length below the captured length | Both lengths as stated | Both as they were |
  | A captured length above the interface's snapshot length | Every byte kept | As it was |
  | `if_speed` with `if_txspeed` or `if_rxspeed`, or equal transmit and receive speeds | Each as stated | Each as it was |
  | An IPv6 prefix over 128; reserved bits in `epb_flags` | As stated | As it was |
  | `if_tzone` and `if_filter` of any length; unknown and local option codes | Raw options in `others` | As they were |
  | Custom options that say not to copy them, in a section header, an interface or a packet; custom blocks of type 0x40000BAD | Marked `isLeftOutOfRewrites` | Left out |
  | Other blocks kept on request (statistics, name resolution, a copyable custom block) | Their bodies, unread | Copied whole, with whatever options are inside them, those that say not to copy them included |
  | Other blocks not kept | Skipped and counted | Nothing: a skipped block has no body to write |

- **What a person reading a capture in Sight may not see.** Blocks skipped unread, counted by kind in the reader's `report.skipped`: simple packet blocks and obsolete packet blocks (packets Sight does not show), name resolution, interface statistics, decryption secrets, custom blocks, local-use and any other type. Sections of another version, counted with their bytes. Text past a zero byte or past what the text can show, and bytes that are not UTF-8 (the flags above). The content of padding and of the interface's reserved field. The meaning of custom data, which shows as bytes or text only. Everything after a refusal, and a crafted file can show its first packets in Sight while another reader shows more. The capture view (M4-05) must show these counts, the flags and where reading stopped.
- **The report** (`PcapngReader.report`), counts and fixed reasons only, exact:
  - `skipped` counts a block by its kind when, and only when, the reader skipped it unread and returned it as skipped.
  - `unreadableSections` counts each section header of a version the reader does not read; a section header the reader refuses (its framing, its byte-order magic or a negative stated length) is not counted there, only in `stop`.
  - `unreadableSectionBytes` counts the bytes of those headers and of every block walked in their sections.
  - `stop` gives the offset of the block that could not be read, or of the end for a section that ends shorter than its header states, and the fixed reason.
- **Values not to copy.** A rewrite leaves out a custom option of code 19372 or 19373 read from a section header, an interface or a packet, and a custom block of type 0x40000BAD read from a file; the reader reports them, marked `isLeftOutOfRewrites` (the draft, section 3.5.1). A block Sight keeps without reading it is copied whole, with whatever options are inside it. A caller who makes a value not to copy for a new file gets it written, and it reads back marked `isLeftOutOfRewrites`.
- **Decryption secrets.** A decryption secrets block's bytes can pass through the reader's read-ahead buffer. They are overwritten with zeros when the block's type is read, before any other check that could stop reading, from the block's start to the end of the buffer when its length could not frame it; and the whole buffer is overwritten with zeros when reading stops, at the end, at an error, or when the reader is let go. They are never parsed, kept, returned or written. Bytes given to the reader in memory are the caller's, and the reader does not copy them.
- **Limits** (`PcapngLimits`). A block read or written whole is at most 1 MiB; a block has at most 512 options and a section at most 4,096 interfaces; a file is read 256 KiB at a time and never loaded whole.
- **Memory.** By construction, the reader's own buffers take at most 1,425,408 bytes (`readerBufferBytes`): the 256 KiB read-ahead, the buffer for one block of at most 1 MiB, and a 64 KiB interface table reserved whole, each as the allocator rounds it up, by at most 16 KiB. Each block the reader returns keeps no more of the file than its own length. A test adds these up after every block of the worst files (the largest packets, blocks full of text that is not UTF-8, and sections of the most interfaces with a packet of the largest size), with no measurement of the process. Measured, the process's peak footprint while one reader reads one of those files once, in a process of its own, was about 4.5 MiB in twenty such processes a file (below); the highest seen in any run, the independent review's included, was 4,751,384 bytes. Read a thousand times over in one process, with nothing giving memory back in between, the footprint rose to about 7.8 MB above its start and then fell again: it levels off, so this is the allocator and not memory the reader keeps. Both figures are above the figure by construction because the allocator keeps memory a reader has given back for a while before it reuses or returns it. The stated ceiling, with margin, is 8 MiB (`readerMemoryBytes`); the cost test fails above it, on the fresh read and on ten more reads in the same process, each measured from the footprint just before it.
- **The writer** refuses only what its own reader would refuse or read back differently, and works out a block's whole length before it copies a byte, so a block too large is refused untouched. It writes version 1.0 sections with their length not stated, because it streams; zero padding; and an end-of-options marker after any option. It appends to the caller's buffer, so a capture is written in pieces.
- **Process information.** The draft defines `epb_processid_threadid`, a process and a thread number for each packet, and nothing for a process's name. The macOS `tcpdump` manual says a capture on `pktap` is saved as pcapng with each packet's process name, ID and UUID and its effective process, but no Apple document found gives the layout and the draft does not define it, so it is not built (hard rule 14). Custom options, options the package does not interpret and other blocks pass through unchanged, so a layout that is published later needs no change to the public types. Until then our own export carries process numbers only, which does not meet the M4 exit's "opens in Wireshark with process names". Open for the lead: the link-type registry's entry for `LINKTYPE_PKTAP` (258) refers to a description of the PKTAP header on tcpdump.org, not read for this ticket, which would carry the information inside each packet; or a published description of Apple's pcapng additions.
- **Tests.** A file built by hand for each refusal and each leniency, and both independent reviews' cases; extreme values in every length field; a valid file cut at every offset; the reader's buffers added up on the worst files; a secrets block's bytes checked byte by byte in the read buffer; a seeded test of 10,000 inputs a run that changes valid files (edited lengths, flipped bits, cuts, spliced blocks, text at and around the 4,096-byte limit, values not to copy, secrets blocks), checks the report's counts against the blocks returned, names its seed when one fails, and fails if fewer than 70% of its inputs reach a packet or fewer than 85% are compared after a rewrite (seeds 0 to 9,999 reach 80% and 95%); and a seeded test of blocks a caller might build, each of which the writer refuses or its reader reads back the same. Each length check, and each rule above, was broken once in the source and a test failed.
- **Costs**, in a release build on the development Mac (`PcapngCostTests` reproduces them). The peak is the process's footprint above where it started, while it reads the file once, in a process that does nothing else; the highest of twenty such processes a file, in two runs.

  | File | Read | Peak |
  |---|---|---|
  | 1,048,576 packets of 1,000 bytes with flags and a process (1.1 GB) | 0.47 s, about 2,200 MiB/s | 0.36 MiB |
  | 256 packets of the largest size a block holds (256 MiB) | 0.02 s | 4.41 MiB |
  | 256 blocks of 512 comments of bytes that are not UTF-8 (256 MiB) | 0.03 s, about 9,900 MiB/s | 2.80 MiB |
  | 16 sections of 4,096 interfaces and a packet of the largest size (30 MiB) | 0.03 s, about 1,100 MiB/s | 4.50 MiB |

  Writing the first file encodes in 0.28 s and takes 0.40 s with the disk.

## 11. Updates and data files

- App updates: Sparkle 2 with EdDSA-signed appcast.
- `agents.json` and `destinations.json`: bundled, and optionally refreshed from a 16xBrains host. A refreshed file is signed with a key whose public half is compiled into the app; the bundled copy is checked against a digest compiled into the app. An update that fails verification is ignored and the bundled copy stays.
- Both checks can be turned off and both appear in the app's own activity.
- The public suffix list (M2-09) is bundled only: never refreshed and never signed. Its digest is compiled into the app, and a newer list arrives with a newer release ([destinations.md](destinations.md) §1.4).

### 11.1 Signed data files as built (M2-05)

The signature check and the choice of copy are in `SightActorsSessions`, which only the app links, so the network filter gains no cryptography and reads no file. They read nothing from disk or the network: the app passes in the bytes. Where a refreshed file comes from, and where the app keeps what it has used, are M6's. The code works for any kind of signed data file (`SignedDataFile`); today there is one, the agent registry, kind `agents`.

**The bundled copy.** A file among the app's resources is not checked when the app runs the way its executable is, so the app is built with the SHA-256 digest of each data file it bundles. The digests are written by hand in one list, `CompiledDigests` in `SightActorsSessions`, as `shasum -a 256` prints them: nothing is generated at build time, and no key is needed, so a build from source works. The chooser takes the bundled copy's bytes and the file's entry in that list (`DataFileChooser.choose(_:bundledBytes:compiledDigest:refreshed:accepted:)`, the only way in from outside the module: the form that took bytes and a digest paired by the caller, and the hashing helper, are internal, so no caller can vouch for a copy by hashing it itself), checks the copy's size (the kind's limit: 256 KiB for the registry), then its digest, then reads it whole with the strict reader. If any of these fails, no copy is used, not even a refreshed one that would verify, because the app itself is not whole: the registry's matcher then recognizes nothing (`AgentMatcher.empty`), and the outcome says so. An entry whose digest is not 64 lower-case hex digits matches no bytes, so it has the same outcome.

**Keeping file and digest in step.** `Scripts/check` runs `Scripts/check-digests.swift`. It reads the list in `CompiledDigests.swift`, computes the SHA-256 digest of each file listed, and fails when a file and its entry differ, saying which command prints the right value. It also refuses a mention of the name `CompiledDigest` that it cannot read as an entry (each entry is written `CompiledDigest(file: "…", sha256: "…")` with both values as plain text; `CompiledDigest.init(`, a space before the parenthesis, a typealias and a type annotation are refused, and comments, strings and the type's own declaration are not mentions), a digest that is not 64 lower-case hex digits, a path outside `Resources/` or with a `..`, a file that is a symbolic link or has one among its folders, a file listed twice and an empty list. It reads `project.yml` too, and refuses any file under `Resources/Registry/` that it bundles (by the file's own path, in a folder it names, or in a folder above) that has no entry in the list, unless the file is in the one allow-list at the top of the script: today only the public suffix list, whose digest its own reader will check, and which gets an entry when that lands. Like the SQL and logging checks, it first runs on fixtures of deliberate mistakes. So a release never ships a bundled copy that fails its digest. When a bundled file changes, the same commit changes its digest: run `shasum -a 256 <file>` from the repository's root and write the 64 hex digits it prints as the file's `sha256`. A new bundled file gets a new entry in the list. Every change to a bundled data file also raises its `sequence`, in the same commit as the file and its compiled digest; otherwise two different bundled files would share a sequence, and a signed refresh at that sequence would be refused (`refreshedSameSequenceAsBundled`).

**The bundled registry.** `Resources/Registry/agents.json` is a schema 1 file of sequence 2 that lists only the first entries read from real installs (M2-03, actors-and-agents §3), so a live build recognizes those and no other agent. Its bytes are what the digest is taken over, so it is written one way: UTF-8 with no byte order mark; one field a line, in the schema's order (`schema`, `kind`, `sequence`, `updated`, `agents`, and in an entry and a rule the order of actors-and-agents §3); each object and each item of a list on lines of its own, entries in the order of their keys; two spaces of indent for each level; a space after each colon; an empty list written `[]`; line feeds only, and one after the closing brace. `.gitattributes` keeps every tool from changing its line endings. `project.yml` copies it into the app's resources, where a build puts it at `Contents/Resources/agents.json`, byte for byte. The app reads it at launch from M2-06 on.

**A refreshed copy** comes with a detached Ed25519 signature of 64 bytes, made only by the release job (§15). The signed message is these bytes, in this order, with nothing added:

```text
data-file-signature-v1   the label, 22 bytes of ASCII
0x00
agents                   the kind, as the file's own "kind" field writes it, in ASCII
0x00
the file's bytes, exactly as served
```

For the registry the message starts with these 30 bytes, in hexadecimal: `64 61 74 61 2d 66 69 6c 65 2d 73 69 67 6e 61 74 75 72 65 2d 76 31 00 61 67 65 6e 74 73 00`. The label names no product, so it never changes with one. Neither the label nor a kind holds a zero byte, so the message has one reading, and a file signed as one kind (a later `destinations`, say) never verifies as another. The checks, in order, each before the next:

1. The size, before anything else.
2. The signature, against each compiled key, with CryptoKit (`Curve25519.Signing`), before anything parses the file. A signature of any length but 64 bytes, over other bytes, by another key or for another kind does not verify.
3. The strict reader (actors-and-agents §3): the whole file, or nothing. Its structural pass is `SightCore`'s `DataFileReader`, the one strict JSON reader every kind of data file shares, given that kind's limits; the kind's own reader then checks its fields.
4. The sequence. It must be higher than the bundled copy's: another file with the bundled copy's sequence is refused, and the bundled copy itself, offered again, is just the bundled copy. It must not be lower than the newest file of its kind used before, and with that same sequence it must be that same file, byte for byte.

If any of these fails, the bundled copy is used.

**Rollback, and what the guard does not cover.** The guard rests on a record of what was used. `AcceptedDataFiles` holds, for each kind apart, the identity of the newest file used, bundled or refreshed: its sequence and the SHA-256 digest of its bytes. The chooser takes it and gives it back, changed only for its own kind: the copy in use becomes the newest if its sequence is higher. While the record is kept, a refreshed file older than it, or another file with its sequence, is refused; so once an app update has brought sequence 7, a signed sequence 6 is refused, even after the app is put back to an older build. What the guard does not cover:

- If the record is lost, an older signed file that is still newer than the bundled copy can be used again, and so can another signed file with a sequence already used. Nothing keeps the record between launches yet (M6).
- An app put back to an older build uses that build's older bundled copy: the bundled copy is never refused for being older than the record.
- A record, or a signed file, with a very large sequence (the reader takes up to eighteen digits) makes every later refreshed file older than it, so every later refresh is refused and the app keeps to its bundled copy, which only an app update moves forward.

For M6: the record is security-relevant. It must be kept where other programs cannot change it.

**Keys.** Two compiled-in slots (`DataFileKeys`), so that a new key can ship in one release and the old one be retired in a later one. Both are empty until the owner supplies the public key, a human gate before M6 (`../planning/roadmap.md` §4): until then no refreshed file is ever used, and the outcome says `refreshedNoKey`. A slot counts as empty unless it holds a sound key (`DataFileKeys.isSound`): 32 bytes that are not 32 zero bytes nor any other of the fourteen encodings of a point of small order on the curve (eight canonical, six not), and whose y coordinate is below the field prime 2^255 − 19 (RFC 8032, §5.1.3), and that CryptoKit then accepts. The fourteen are public constants of the curve, worked out from its equation (RFC 8032, §5.1) and counted as in H. de Valence, "It's 255:19AM. Do you know what your validation criteria are?" (2020); the test vectors of "Taming the many EdDSAs" (Chalkias, Garillot and Nikolaenko, SSR 2020) use two of them as public keys. Sight refuses them itself because CryptoKit does not: on macOS 27.2 it accepts all fourteen as public keys, and with some of them a signature anyone can make (R of small order, S zero) verifies, so a slot holding one, such as a placeholder of zero bytes, would let anyone sign a file. **Verify** on the test Mac how CryptoKit on macOS 26 treats these values; the rule holds either way. No private key, seed or test key is ever committed: tests make key pairs in memory and throw them away. CryptoKit verifies standard Ed25519 signatures (RFC 8032; checked in development against the RFC's first test vector), so the release job may sign with any tool that follows it. Comparisons of digests and signatures are CryptoKit's own.

**Outcomes.** The choice is one case of `DataFileOutcome`, a fixed list that carries nothing from either copy; a reader's refusal inside it is a case of the reader's own list (`RegistryRefusal`).

| Case | Copy in use | When |
|---|---|---|
| `bundled` | Bundled | No refreshed copy was offered, or the one offered is the bundled copy itself |
| `refreshed` | Refreshed | Every check above passed |
| `refreshedTooLarge` | Bundled | The refreshed copy is over the size limit |
| `refreshedNoKey` | Bundled | This build has no usable public key |
| `refreshedNotVerified` | Bundled | The signature does not verify |
| `refreshedInvalid(rule)` | Bundled | The signature verified and the reader refused the file |
| `refreshedOlderThanBundled` | Bundled | Its sequence is lower than the bundled copy's |
| `refreshedSameSequenceAsBundled` | Bundled | It has the bundled copy's sequence and other bytes |
| `refreshedOlderThanAccepted` | Bundled | Its sequence is lower than the newest used before |
| `refreshedSameSequenceAsAccepted` | Bundled | It has the newest used sequence and other bytes |
| `bundledTooLarge` | None | The bundled copy is over the size limit |
| `bundledDigestMismatch` | None | The bundled copy does not match the compiled digest |
| `bundledInvalid(rule)` | None | The reader refused the bundled copy |

The app logs a choice once, as one line of fixed text: the kind and the case, such as `Data file agents: refreshedNotVerified`, at the notice level, or the error level when no copy is in use. What a person is told belongs to the copy guide: never that a file was tampered with, and never that every agent is recognized.

## 12. Build, signing, release

- Xcode 27, Swift 6 language mode with strict concurrency, warnings as errors in CI.
- `xcodegen generate` produces the project. Packages build and test with SwiftPM alone.
- `Scripts/build-app` builds the Debug app and records the commit it was made from: it passes `SIGHT_BUILD_COMMIT` (the short hash of `HEAD`) and `SIGHT_BUILD_MODIFIED` (`1` when a tracked file differs from it) to `xcodebuild` as build settings, worked out by `Scripts/build-settings`, which `Scripts/check` also uses. They expand into two keys of `App/Info.plist` (`SightBuildCommit`, `SightBuildModified`), which Xcode merges the generated keys into. The app reads them in one place (`AboutPanel`) and `AboutText` in SightExplain decides what the About panel's version line shows; the plist is untrusted, so a commit counts only when it is 7 to 40 characters of `0-9` and `a-f`. There is no script phase (user script sandboxing stays on) and no generated file. A build without the settings leaves both empty, and the panel shows the plain version.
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
| Grants that existed before install | Reading the permissions database with Full Disk Access | On macOS 27.2 the per-user database is no longer at its classic path. It sits in a protected system container, and opening it or the system database is refused to a program without Full Disk Access (spike S7 §4.7). Whether Full Disk Access reaches either file: **Verify** in S6 on the test Mac. If unavailable, the ledger starts at install and says so |
| Protected files opened | Endpoint Security file events, limited to a watch list of protected locations | Mute everything outside the list to keep volume low |
| Microphone and camera in use, and by which app | Device-in-use state plus attribution | CoreAudio lists the processes attached to the audio system and says for each pid whether audio input is running, with no permission and no entitlement (spike S7 §4.7). The matching camera property says a camera is in use, not by whom. **Verify** both, and the attribution method, in S6 |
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

- **Demo mode.** `SightDemo` implements the same protocols as the live data sources: the provider seam in §16. It is the seam's first implementation (M0-13). A launch argument selects it. Screens are developed and screenshotted against it. It is also the only mode available to a contributor without an Apple developer account. As built, below.
- **What builds where.** Every package builds and tests with SwiftPM alone. The app target builds unsigned for demo mode. The filter, helper and Endpoint Security targets need the maintainers' signing setup and are excluded from the default scheme.
- **Releases.** Built by CI from a tagged commit, signed and notarized, published with checksums and build provenance. The release job runs in a protected environment that needs a maintainer's approval.
- **Pull requests from forks** run build, tests and lint with no access to secrets.
- **Data files** are validated against their schemas in CI and signed only in the release job.

### 15.1 Demo mode as built (M0-13, M1-19)

- **Starting it.** The launch argument is `--demo`, held in one constant, `DemoMode.launchArgument`. From a shell: `open -a "16x Sight" --args --demo`. In Xcode: add `--demo` to the scheme's run arguments. Without the argument the app reads this Mac's vitals live (M1-10); connections and processes have no live provider until M2.
- **What it serves.** `DemoScenario` is the copy guide's sample day (§8): the actors, their processes, their connections, the services those reach and the amounts. `DemoConnectionProvider` and `DemoProcessProvider` play it through the seam (§16) and report the demo capabilities. Both accept attention and change nothing for it. A test reads the guide's "Actors today" and "Claude Code's services" tables and checks the fixtures against them, every record the providers emit passes `contradictions(in:)`, and a stream made at any moment of the sample day, each change's moment and half a second either side, passes the stream audits (§16.2).
- **Time.** The caller passes the moment the guide calls "now" (Wednesday, 10:02); nothing in `SightDemo` reads a clock or anything about the Mac. The app passes Wednesday 2 December 2026 at 10:02 in the person's time zone, so clock times read as the guide writes them. In demo mode "now" is the demo clock's time (`DemoSession.clock.now`): screens take it from there, never from the system clock.
- **The stream.** Demo time moves only on a `DemoClock` that the caller drives, and only forward, so a demo stream's times never go back. Demo mode has exact times and no looks (§16.2). A stream starts with its opening, what is open at the clock's time, each record with its first sighting and the clock's time as its last, ended by the `resynchronized` marker; then it reports each change once the clock reaches it, and stays open after the last one. A connection is reported twice: when it appears, with nothing carried yet, and once more with its counts: in its end, which carries its final record, or a few seconds in for one still open at 10:02. A process is reported when it starts, and at its exit with its final record. The whole day is fewer events than one subscriber's buffer holds (§16.2), so a demo stream never falls behind. `DemoSession` holds the scenario, the clock and the providers; its clock waits at midnight of the sample day until `start()` plays the day up to 10:02. A consumer that subscribes before `start()` receives the whole day, as a store that had been running would hold it; one that subscribes after receives what is open at 10:02. Nothing happens after 10:02, so screens match the guide.
- **Where the app keeps it.** `AppDelegate.demo` holds the `DemoSession`, and the menu says the data is sample data (decision #18). Until a store and screens exist, the app calls `start()` at launch.
- **What it does not invent.** Who is behind each process, and which service each connection reaches, are stated as data (`DemoActor`, `DemoDestination`), because the sample agents have no fingerprints. Executable paths, signing identities and working folders are `notReported`. Names and hosts come from the guide; services it counts but does not name are "Sample service" on reserved `.example` names. Permissions, the access ledger and the hold's verdict wait for their own models.
- **Vitals (M1-19).** `DemoVitalsProvider` implements `VitalsProvider` (§6.4) from fixtures; `DemoSession.vitals` holds it, on the session's clock. It runs no sampler and no source.
  - **Demo mode covers exactly what the live product covers on the Mac it describes**, an Apple silicon laptop on battery. The README's screenshots come from demo mode and every claim there must be true of the build, so demo mode never shows a figure the live app could not show. Each source's table is the live source's table on that Mac: a test builds the live tables as the sources do and compares (`DemoVitalsCoverageTests`), so when a live source gains or loses a metric, demo mode follows in the same ticket. So demo mode leaves out what the copy guide shows but no live source gives: usage by kind of core, the Wi-Fi network's name, power draw, temperatures, fans and the GPU. The battery's current is covered, as the live source covers it on such a Mac, but has no reading, because the sign the system gives it while discharging is still to be verified ([vitals/battery.md](vitals/battery.md)).
  - **The hour** ends at the sample day's "now", 10:02. Each source is read on a grid that ends there, at its rule's interval while watched, as if someone watched it all hour: every second for `cpu`, `memory`, `network` and `disk.io` (3,600 reads each), every 5 seconds for `battery` and `power`, every 10 seconds for `disk.space`. The capabilities carry the live rules, so a view that judges from a source's interval whether a value is current ([views.md](views.md) §1) agrees with the grid. The values at 10:02 are the copy guide's two vitals lines (§8, the second taken from the dropdown frames), which a test rebuilds through `SightFormatter` and compares character for character. The hour before is made up: straight lines between fixed points that follow the guide's timeline, with a ripple from a fixed integer hash that is zero at 10:02. Figures that depend on each other agree at every read: usage is user plus system and the cores' mean, a total is the sum of what it counts, a counter steps by its rate, used space is total less free, and used, free and cached memory add up to the installed memory plus a purgeable share of it (0.3 to 0.6%), never to less than installed memory, as live memory does ([vitals/memory.md](vitals/memory.md) §3). Nothing is random, nothing reads a clock, and nothing calls a function such as a sine whose last bits can differ between system libraries, so every run on every Mac gives the same numbers. The hour has no gaps. Each source is listed once and each metric under one source: a test checks the tables for that, and `DemoVitals` keeps the first of a repeat, so that every way of reading the hour agrees.
  - **Demo time.** Every read answers from the demo clock's time, under the sampler's rule (§6.4): the reads the clock has reached that are less than an hour old. Before the clock reaches the hour nothing has been read; at 10:02 the whole hour is there; moved past 10:02, nothing new is read and the hour slides away. Capabilities and facts are the same at every time, so `updates()` carries only samples: each read later than the clock's time when the stream was made, once the clock reaches it. A subscriber that falls more than 1,024 updates behind loses the oldest, as with the sampler, so one that subscribes before `start()` keeps at least the newest 1,024 reads of the hour. A date that is not a number asks for no points, as it does of the sampler; one that is infinite is before every read or after every one. `setAttention` is accepted and changes nothing. A subscriber that stops listening is fed nothing more: no read is built for it, even one the clock has already passed.
  - **Facts** come from Swift tables, as every SightDemo fixture does, and are never encoded: 12 cores, 8 and 4 of the two kinds; booted 6 days 4 hours before "now"; 24 GB; Wi-Fi `en0` at 192.168.1.24, and loopback; the startup volume and an external one, with their two drives; a battery, and no adapter connected.
  - **It reads nothing of the Mac**, and two checks hold it to that. The tests pin exact values that anything read from a Mac would change, and run in CI on another Mac. `Scripts/check-imports.swift` reads SightDemo's own code with its comments taken out and refuses, in it: an import of a system module other than Foundation and Synchronization; the name of `MetricSource` or of any type SightVitals declares as a source or a sampler, wherever it stands, even in a string; and, because `import Foundation` brings the system with it, `ProcessInfo`, `FileManager`, `FileHandle`, `Process`, `Host`, `UserDefaults`, the `sysctl`, `host_`, `mach_` and `proc_` calls, `getifaddrs`, `getloadavg`, `gethostname`, `uname` and `getenv`, the clock (`Date()`, `Date.now`, `ContinuousClock`, `SuspendingClock`, `CFAbsoluteTimeGetCurrent`, `gettimeofday` and `clock_gettime`), and the person's time zone, locale and calendar (`TimeZone.current`, `Locale.current`, `Calendar.current`, `autoupdatingCurrent`, and a `.current` with nothing before the dot), found in code and not in a string's text. It does not see a reader that SightVitals declares through a typealias in another package, with an attribute before the type (such as `@MainActor`), through an extension or through a protocol that inherits from a reader protocol; an implicit `.now`, which is also the sample day's own name; an implicit `.current` straight after a keyword such as `return`; or a read made through something a caller passes in. In demo mode the app starts no sampler, makes no live source and opens no store: `VitalsWiring` is given the demo provider and the demo clock's "now", and never calls the source factory or the store session it holds for live mode (`VitalsWiringTests`), Glance opened and closed or not (`GlanceAttentionTests`).
  - **Not yet:** history older than the hour (`VitalsHistoryProvider`, M1-19's second part), and per-process figures.

## 16. Provider seam

Decisions #4 and #15 in `../decisions.md`. Built in M0-16 from the proposal in `spikes/S7-no-entitlement.md` §7.

A **provider** is anything that tells the app about connections or processes. Three are planned: the sampling provider that needs nothing from Apple (M2-00), the app-side client of the content filter (M2-01), and demo fixtures (M0-13). The store, the sentences and every screen read the same records from the same two protocols and do not know which provider is running. Each provider says what it covers, as data.

The seam is pure model code: value types, Foundation only, no system calls. No provider is implemented in these packages.

### 16.1 Where the types live

| Module | Types |
|---|---|
| `SightCore`, one file per type | The words both protocols share: `Coverage`, `Observed`, `UnknownReason`, `ObservedString`, `ProcessKey`, `ObservationGap`, `GapReason`, `Attention`, and `ProviderStream`, which holds the stream contract's buffer limit |
| `SightNet` | `ConnectionProvider`, `ObservedConnection`, `ConnectionEvent`, `ProviderCapabilities`, `ConnectionStreamAudit` and the small types they are made of. `Attention` is also reachable here under the same name, so code that imports only `SightNet` still finds it |
| `SightActors` (Core) | `ProcessProvider`, `ObservedProcess`, `ProcessEvent`, `ProcessCapabilities`, `ProcessStreamAudit` and the small types they are made of |

S7 put `ProcessKey` in `SightActors`. A connection record names its process, and `SightNet` may not import `SightActors` (§3), so the key sits in `SightCore` with the other shared words. `Attention` moved there from `SightNet` in M2-00, when the process provider took it too. The import rules are unchanged.

The sampling provider gets a package of its own that may call `libproc` and kqueue. The filter's provider is an app-side wrapper around `FilterEvents` (§9). The filter target does not change: still minimal, still our code only.

### 16.2 The two protocols

```swift
public protocol ConnectionProvider: Sendable {
    func capabilities() async -> ProviderCapabilities
    func events() -> AsyncStream<ConnectionEvent>
    func setConnectionAttention(_ attention: Attention) async
}

public protocol ProcessProvider: Sendable {
    func capabilities() async -> ProcessCapabilities
    func events() -> AsyncStream<ProcessEvent>
    func setProcessAttention(_ attention: Attention) async
}
```

- **Any shape can conform**: an actor that looks on a timer, a class that is fed by XPC callbacks, a plain value that replays fixtures. Tests keep one of each. One object may serve both seams: `capabilities()` and `events()` differ by their result, and attention by its name.
- **Each call to `events()` returns a new stream.** It starts with its opening, `appeared` for everything the provider knows to be open or running ended by the `resynchronized` marker, then reports changes.
- **The stream does not fail.** A provider that stops, falls behind or loses its source reports a gap (§16.5).
- **Ask the provider what it covers.** `capabilities()` is what the running provider can do now, which can be less than its planned table: a filter built watch-only cannot enforce, and a sampler reports the interval it is using.
- **Attention.** Each seam says whether someone is looking at it and which processes matter most (agent session roots). A sampling provider looks more often and watches those processes for children. A provider that is told about every connection or process as it happens ignores it. Both protocols take it (M2-00): with the content filter on, processes are still sampled, and the sampler still needs the focus processes. Decision #18 (e) left the process provider without it until M2-00 showed that need. Attention takes effect from the provider's next look, never in the middle of one, and so does the interval its capabilities report. The two methods have different names so that a provider serving both seams can tell them apart: it keeps what each asked for and looks at the two combined (`Attention.combined(with:)`: watched when either is, with the focus of both), so one caller cannot lower what the other asked for.
- **Not a stored or wire form.** `ConnectionEvent` and `ProcessEvent` code for tests and for moving events inside the app. They carry no version, so a store or an XPC payload wraps them in a versioned form of its own (M2-02, M2-07) and never keeps them raw. Encoding refuses a record that does not match its event, as decoding does.

**The stream contract.** Every stream from either protocol keeps these rules, written on the protocols, where a builder reads them in full. `ConnectionStreamAudit` and `ProcessStreamAudit` check them: pure types that read a recorded stream, one event at a time, with the capabilities of the provider that sent it (and, for processes, the account the person's processes run as). Demo mode's tests run its streams through them from every moment of the sample day, and the tests of the sampling provider (M2-00) and of the filter's client (M2-01) are to do the same. Each rule has a test with a stream that breaks it. Both audits treat a stream's start as inside its opening until the marker, and a resync the same way: inside such a run the time rule does not apply, ancestry is checked across all of it whatever its moments, and later events are held to the latest moment it carried. Each audit also says whether a run is still under way (`isInsideRun`), and `finish()` reports one as `brokenResync(.runNotEnded)` where the stream must have ended it: the provider tests, demo mode's tests and the sampler's generated worlds call it after every delivery that must have completed a run. A stream its subscriber cut in the middle of a run is not a breach by itself.

- **Time never goes back, by construction.** As the store keeps its own time within a run ([store.md](store.md) §7), a provider stamps every event from a clock that cannot go back: a base, the wall-clock time read once when the provider object starts and shared by both seams of one object, plus the time elapsed since then on `ContinuousClock`, the monotonic clock that counts through sleep. On this platform that is the clock store.md §7 names (`CLOCK_MONOTONIC_RAW`), so stream time and store time advance together. It never reads the wall clock again, so a wall clock set back or forward during a run does not move a stream, and the store maps stream time to its own as it does for the sampler (M2-07). Outside an opening and a resync, the moments a stream reports never go back: an `appeared`, `updated` or `changed` reports its record's `lastSeen`, an `ended` or `exited` its end, and a gap its start and then its end. Demo mode's clock only moves forward, so its streams keep this. For the sampler's property tests (M2-00, second pull request), "a clock set back" means the stream's times do not move. `ObservationGap` refuses a span that ends before it starts, rather than putting it in order. A process's start time, in its `ProcessKey`, is the kernel's wall-clock value: it identifies the process and is never compared with stream time.
- **Looks.** A provider that looks at intervals (`interval` is not `nil`) stamps every event of one look with that look's one time, the moment the look began, exits included. A subscription to such a provider begins at a look, never in the middle of one. Within a look, a process's event comes before those of its descendants: the `changed` of an `exec` before the children it started, and a parent's exit before its children's. A consumer that applies a look in order then always has a process's own news before it handles its descendants, and the lineage resolver can resolve a process before them (decision #39 (e)). A provider with exact times (`interval` is `nil`: demo mode, later the filter) has no looks: outside an opening or a resync, its events that share a moment are not ordered by ancestry. An opening is not a look: it is a run, like a resync (below).
- **The opening.** A stream starts with `appeared` for everything the provider holds open (a record waiting over the limit is not open), each as it stands: with the `firstSeen` it was first given and its own last sighting. An opening, like a resync, restates what is known, and ends with the same marker, `resynchronized`. A record the latest completed look read carries that look's time; one it did not read (its key could not be read, a list cut at its cap left it out, or its process's sockets were not read whole) keeps its older sighting. A provider with exact times gives each record its own last sighting. For a provider that looks at intervals the opening is its latest completed look, sent at once and not held for the next look. An opening lists a process after every ancestor of it that it also lists, whatever their moments: ancestor order, not time order. Every event after the marker reports a moment no earlier than the latest the opening carried. "One moment" is a rule for a look, never for an opening or a resync. A subscriber that joins late gets no earlier history; the store holds that (M2-07). (A lead's ruling on M2-00's second pull request; giving providers with exact times their own sightings also settles the opening question raised for M2-01, a later final record's `lastSeen` going back.)
- **One life per identifier.** A connection is reported `appeared`, then `updated` each time a fact changes, then `ended` once. A process is reported `appeared`, then `changed`, then `exited` once. Nothing comes for one before it appeared or after it ended (an `appeared` after its end does not bring it back), a connection identifier is never used again, and a pid goes to a new process only after the process that held it has exited. A connection's `process` is the process that opened or accepted it and stays as first reported: when that process lets go of a socket another process still holds, as after a fork, the connection continues under the same identifier, with its first sighting.
- **The end carries the final record.** `ended` carries the connection's last record with `end` set, and `exited` the process's with `exit` set, so the last sighting and the filter's closing byte counts cannot be lost and no update has to come first.
- **No heartbeats.** `updated` and `changed` are sent only when a fact other than `lastSeen` changes.
- **Records.** `firstSeen` ≤ `lastSeen` ≤ the end in every record, and `lastSeen` never moves back. What a record says at first sight stays: `firstSeen`, `firstSeenIsStart`, `source`, `process`, `transport` and `direction` for a connection (a connection's direction is fixed at first sight); `firstSeen`, `source` and `parent` for a process. Every record names its provider and passes `contradictions(in:)` against the provider's capabilities.
- **A process that can no longer be read.** Its new connections are missing from the stream, and it is counted in `unreadableProcesses` (§16.4). A connection already reported for it stays open, its facts ageing: the provider claims no close it did not see, and ends it, not exactly, at the look that finds the connection or its process gone. A process counts as refused when any read of its sockets at a look was refused or is not supported, even if others were read: the look then uses nothing of it, reporting none of its new connections and ending none of its open ones, since what it could not read may be a connection still open or the listener that tells a connection's direction. A process read only up to a cap is kept the same way but not counted as refused; the span after that look is a gap (`fellBehind`). A process whose owner could not be read, and one that has left the person's scope while it holds reported connections (as after an exec into a program that runs as another account), are kept the same way and counted in `unreadableProcesses`: their connections stay open, ageing, and end, not exactly, when the look finds them or the process gone. (Settled in M2-00's second part; the last sentence by the lead's ruling on its review.)
- **A limit on what is open.** A stream holds at most `ProviderStream.openRecordLimit` open records, 8,190, so that a resync always fits one buffer. Over the limit, a record waits. While a stream holds `ProviderStream.openRecordLimit` open records, a record that would be new is not reported. It is reported later, as `appeared`, if it is still open when one that was reported has ended: for a provider that looks at intervals, at the look after the one that reports the end, since a look admits only into the room left after the look before it; at once for one with exact times; oldest first by first sighting; stamped with the moment it is admitted, which is its `lastSeen`. Admitting only into that room lets a look send its exits and its reports in ancestor order, interleaved, without the stream ever holding more than the limit at any point inside the look (settled in M2-00's second part). A record that ended while it waited is never reported, open or ended. The count over the limit is how many are open and not reported at the latest look (now, for a provider with exact times): a present figure, not a running total. The counts are `connectionsOverLimit` and `processesOverLimit`. A record admitted late carries the admitting moment; a record restated inside a resync carries what is known, which may be earlier.
- **Gaps** are sent once observing has resumed, so their end is exact (§16.5). A gap whose reason is not `subscriberFellBehind` says the provider itself lost the span, as when a look overran or hit a cap, or the filter's journal overflowed: the stream simply continues, and what was open before it stays open. For a provider that looks at intervals, such a gap runs from the time of the last look that completed to the time of the look that follows the lost span. A look is late, and the span before it lost for that reason, only if it began more than a quarter of its slot's interval after its slot, and more than that interval and its quarter after the look before it began (or after the provider was turned on). So no gap for lateness covers a span no longer than the interval and its tolerance (a gap for a cap, for being turned off or for a source that failed may be shorter), and no look begins more than that after the later of the look before and the change of attention that set its slot without one. A provider's intervals are nested: the shorter divides the longer (for the sampler, one second and five), so that however attention changes back and forth, a span with no look and no gap stays within the longer interval and its tolerance; with intervals that do not divide, such as three seconds and five, it could reach their least common multiple and a tolerance (the lead's ruling on the third check of M2-00's second part). A look that hit a cap but sent its events counts as completed: the gap starts at the time of the last look whose events were sent, capped or not. No gap starts before the end of the gap before it.
- **A subscriber that falls behind.** A provider holds at most `ProviderStream.bufferLimit`, 8,192 events, for one subscriber that has not read them. "Delivered" means returned to the subscriber from the stream; a provider holds the buffer itself, as a stream made with `AsyncStream(unfolding:)` lets it. When that buffer is full, everything not yet delivered to the subscriber is discarded, never the oldest alone, so it is never handed an update whose `appeared` was lost. The gap and the resync are produced when the subscriber next asks, so they always fit. It then receives three things:
  1. A gap with the reason `subscriberFellBehind`, from the moment of the last event it was given (or the stream's start) to the moment the resync describes. It covers the provider's own gaps inside the lost span. That is intended: it is what that subscriber knows.
  2. The resync: `appeared` for every record open at that moment, as it stands then, which reads as an update; and `ended` or `exited` with the final record of something the subscriber held that closed in the lost span. Nothing else. The provider first decides what fits (every open record, then final records while the resync stays within `ProviderStream.openRecordLimit` records in all), then sends all of it in ancestor order, exits and reports together, for every provider: a parent's exit before its child's report. Its records restate what is known, so the moments they report may come before the gap's end, never after it.
  3. `resynchronized`, the marker that ends the resync.

  Whatever the subscriber held open before that gap that the resync neither reported again nor ended ended inside the gap: its end is not known more exactly than the gap, and a connection's final counts are not known. The store records such an end as inside the gap, with unknown counts, and never makes one up from stale counts. A subscriber that falls behind again during a resync voids it: a new gap, from the end of the one before, and a new resync from the beginning. Only a resync that reaches its marker counts.
- **Two streams, no order between them.** Nothing orders the connection stream against the process stream. A consumer joins them on `ProcessKey` (M2-07).

The audits follow at most `ProcessStreamAudit.ancestorLimit` (1,024) parent links when they check the order of ancestors, so that their cost per event stays fixed on a long chain; the contract itself has no such limit. A violation of the time rule or of the resync's says which part broke: `timeWentBack` and `brokenResync` each carry a fixed cause (`TimeCause`, `ResyncCause`).

### 16.3 Unknown is a case, not a value

A fact a provider may not have is an `Observed` value: `.known(value)` or `.unknown(reason)`. There is no default, no zero and no empty string to fall back on, and code that wants the value has to handle the other case.

| Reason | Meaning | What the person reads (wording belongs to the copy guide) |
|---|---|---|
| `notCovered` | The provider cannot know this kind of fact | "Not available yet" |
| `notReported` | The provider knows this kind of fact but did not get it for this record | "Name hidden", "unattributed" |

The two reasons are different statements and need different sentences (S7 §4.3).

What a connection record holds:

| Field | Type | Unknown when |
|---|---|---|
| `id`, `source`, `transport` | Plain values | Never |
| `process` | `Observed<ProcessKey>` | The system reports no process for the flow |
| `local`, `remote` | `Observed<Endpoint>` | The system has not reported the endpoint |
| `direction` | `Observed<Direction>` | Not in any planned provider. The sampling provider infers it |
| `hostName` | `Observed<ObservedHostName>`: the name and the source it came from (§5.2) | Always in the sampling provider. In the filter, when the flow carries no name |
| `bytes` | `Observed<ByteCounts>` | Always in the sampling provider |
| `firstSeen`, `lastSeen` | `Date` | Never. They are sightings, and always true |
| `firstSeenIsStart` | `Bool` | False when sampled: a first sighting is not a start |
| `end` | `ConnectionEnd?`: a time, and whether it is the moment the connection closed | `nil` while the connection is open |

Rules:

- **`Optional` means "there is none".** A connection that has not ended has no end. A signature with no team has no team identifier. Not knowing is always `Observed.unknown`.
- **"First seen" is not "started".** Sentences and durations use start and end times only where `firstSeenIsStart` and `ConnectionEnd.isExact` say they are exact.
- **Coding keeps the rule.** A fact codes as `{"known": …}` or `{"unknown": "notCovered"}`. A record with a fact missing does not decode. In the store an unknown is a NULL with its reason, never a zero (M2-07).

### 16.4 Coverage is data

The rule set for the permission watch (§14) applies to every provider. One table in code says what each provider knows. Screens, help pages and the README read that table, so they cannot disagree.

| Coverage | Meaning |
|---|---|
| `exact` | The system reports it. One record can still lack it, and then says `notReported` |
| `sampled` | Seen only if it was there when the provider looked |
| `inferred` | Worked out from other facts. May be wrong |
| `unavailable` | The provider cannot know it |

`ProviderCapabilities` holds: the provider, a `ProcessScope` (the person's own processes only, or all), two counts, a `Coverage` for each `ConnectionFact`, the name sources it has, its interval (`nil` when it is told about every connection as it happens), `canEnforce`, and what it needs the person to approve. The coverage is a struct with one field per fact, so a provider cannot leave a fact out.

The two counts are `Observed<UInt32>`: never below zero, and never a zero standing in for "not counted".

- `unreadableProcesses`: the processes it could not use at its latest look: those of its scope it tried to read and was refused, those whose owner could not be read, and those that have left its scope while they hold connections it reported. A process that exited before it could be read is not counted. A process counts as refused when any read of its sockets was refused or is not supported, even if others were read; one read only up to a cap does not. Their new connections are missing from the stream, so the interface says "Could not be read" with this count beside "Covers" (copy guide, decision #33). It is `notReported` before the first look, and `notCovered` for a provider that reads no process (the filter, demo mode). One sampled Mac in spike S7 refused none of the person's own processes (§4.1), which is no reason to assume none.
- `connectionsOverLimit`: how many open connections wait over `ProviderStream.openRecordLimit`, not reported, at the latest look (now, for a provider with exact times): a present figure, not a running total. They are admitted later if still open (§16.2). `notReported` until it has counted; demo mode's is 0.

Not settled here: a record of each look's counts for the store, so that a past moment can say how many could not be read, as each vitals snapshot does (decision #33). Its design is M2-07's; no event carries the counts yet.

The planned tables, in `ProviderCapabilities+Planned.swift`:

| | Sampling | Content filter | Demo |
|---|---|---|---|
| Based on | Measured in S7 | Apple's SDK headers. **Verify** in S1 | Fixtures |
| Scope | The person's own processes | All processes | All processes |
| Existence | Sampled | Exact (loopback: **Verify**) | Exact |
| Process | Exact | Exact (empty tokens are reported for some flows: **Verify**) | Exact |
| Remote address | Exact | Exact | Exact |
| Host name | Unavailable | Exact (share of flows with a name: **Verify**) | Exact |
| Bytes | Unavailable | Exact (reliable delivery of reports: **Verify**) | Exact |
| Start and end | Sampled | Exact | Exact |
| Direction | Inferred | Exact | Exact |
| Name sources | None, so no DNS | The flow, DNS answers, TLS ClientHello (**Verify**) | All three |
| Interval | 5 s in the background, 1 s while watched | — | — |
| Can enforce | No | Yes. No in a watch-only build (§5.5) | Yes, on fixture data only |
| Needs from the person | Nothing | Approve the system extension, allow the filter | Nothing |

`ProcessCapabilities` has the same shape with two coverage tables, one for the person's own processes and one for everyone else's, because the sampling scanner can read less about other accounts: no working directory (S7 §4.9). The responsible process is `unavailable` in the first tier (decision #15). It counts `processesOverLimit` as the connection side counts `connectionsOverLimit`. It has no count of processes it could not read: the process list reads every account's processes, and each record says, fact by fact, what was not read.

`contradictions(in:)` on each capabilities type lists the facts where a record claims more than its provider's table allows: a value for a fact the table says is `unavailable`, an exact start from a sampled provider, a name from a source the provider does not have. A provider's tests run its records through it (M0-13, M2-00).

Enforcement is a capability, not a provider. Everything in M3 that holds or stops a connection checks `canEnforce` first. Where it is false, policy can still be authored and shown as "would have been held".

### 16.5 Gaps

`ConnectionEvent` and `ProcessEvent` each have a `gap` case that carries an `ObservationGap`: two times and a reason. It says "things may have been missed between these two times". It is stored and shown as "not observed", never as silence.

| Reason | When |
|---|---|
| `notRunning` | The provider was not running |
| `switchedOff` | The person turned it off |
| `fellBehind` | It could not keep up and dropped records: a look that overran or hit a cap, or the filter's journal overflowing (§5.3). The stream continues; no resync follows |
| `sourceFailed` | What it reads from stopped answering: the filter crashed, or the connection to it was lost |
| `subscriberFellBehind` | The provider kept observing, but one subscriber fell more than `ProviderStream.bufferLimit` events behind and lost what it had not read. Always followed by a resync (§16.2), and the only reason that is (`GapReason.startsResync`) |

Sampling between two looks is not a gap. It is what `sampled` coverage means.

A connection or process provider sends a gap once observing has resumed, so its `to` is where observing resumed and is exact (§16.2). Vitals differ: there a gap's `to` is where observing was expected to resume when the gap was recorded, a source may be read again sooner when it asks for a read (§6.3), its first observation after `from` then ends the gap, and a consumer treats it so. In both, a gap already published is not rewritten, and a gap's end is never before its start: `ObservationGap` refuses such a span.

### 16.6 Untrusted text

Host names, process names, paths and signing identifiers are `ObservedString`, not `String` (hard rule 4, `security-privacy.md` §5).

- The text is reached only through a property named `untrusted`.
- Interpolating or printing an `ObservedString`, or a record that contains one, gives a fixed placeholder and never the text. The type has no description that prints it.
- Text longer than 4,096 UTF-8 bytes is cut and marked `isTruncated`.
- Stripping control and direction-override characters for display is a separate step, not part of the seam.

### 16.7 Process identity

`ProcessKey` is the pid and the start time, which every provider can produce through documented calls for every process (S7 §4.9). The start time is kept as whole microseconds, exactly as the system reports it, so two providers that see the same process make equal keys. Not decided here: where the filter carries the audit token's pid version as an extra check. That waits for S1 and the filter's provider.

### 16.8 Left to later tickets

What the stream contract leaves open, by the ticket that settles it:

- **Settled in M2-00's third pull request (the live readers, §16.9):** a reading of `gone` means the process has exited, and a zombie reads `gone` at every read; `refused` means its key could not be read, and a process read in part is identified, with each fact it could not read `notReported`. A listed process whose key cannot be read is still not reported, its earlier record kept as it was, and counted in `LookCounts.unidentifiedProcesses`, which no capability carries: the live reader met none on the development Mac (0 of 1,111), as S7 met none, so `ProcessCapabilities` gains no count until the test Mac shows one. A running process missing from a list cut at its cap is kept the same way, and in an opening keeps its older sighting, after its ancestors (§16.2); the list is read into room for the system's limit on processes, so it is not cut while that limit holds.
- **M2-00, fourth pull request (sockets and the provider):** the provider drives the signing queue: at each look it plans checks with `SigningOrder` (the focus from attention, the socket holders from that look's sockets), passes `SigningQueue.signatures()` as the findings' signatures, and has the queue forget what `LookOutcome.released` lets go. It sets the budget from the proposal in §16.9, which is the lead's figure to confirm. Its timer follows the scheduler's rules: begin only at or after `nextDue()`, a due time at or before now is now, sleep on `ContinuousClock` until the start plus the due time with the wait clamped at zero, re-read `nextDue()` after every change of attention, `switchOn` and `endLook`, pass `beginLook` the time just read, and keep the timer's leeway under the tolerance. At one second the process scan alone takes NFR-1's whole budget (§16.9), so the measurement asks for the cheaper per-second pass the plan held back, such as reading other accounts' keys, and every path, only at the five-second grid: a decision for the lead before that pull request.
- **M2-05's model:** `SigningIdentity` has no form for code with no signature, so such a program reads as signature `notReported`. Native code on Apple silicon must be signed, but translated code need not be.
- **M2-00, fifth pull request (the fork watch):** events from the fork watch are stamped at or after the look emitted before them, and never inside a look; whether an `exec` is reported as an immediate `changed`; what to do with a child seen before its parent's `exec` is noticed. The sampler's own gap starts at its last completed look (`GapRules`): once the fork watch sends events between looks, a gap must start no earlier than the latest of them, and the pass needs a way in for what the fork watch saw. It reads a new child with `ProcessReader.readProcess(_:)` and a watched process's children with `readChildren(of:)`, as built (§16.9).
- **M2-01 and M2-02 (the filter's client and XPC):** how the extension's timestamps and journaled events, including those from before the client started or before a restart, map into stream time; what becomes of updates or closes left after a journal overflow for flows whose start was dropped; that after `sourceFailed` what was open stays open until the client ends it, not exactly; and an exact close inside an earlier gap, which the filter may learn of only after a gap that covers its time (under the contract as written its moment goes back, and the audit flags it).
- **M2-07 (the store):** merging providers (with the filter on it supplies connections, the sampler can stay on for what the filter does not cover, and each row keeps its `source`); a record of the unreadable and over-limit counts per look (§16.4).
- **M2-10 and M2-11 (sentences and activity):** a connection of a process that can no longer be read shows how old its last sighting is, since it can stay open, ageing, for a long time.
- **Copy guide:** the word for the reason `subscriberFellBehind`, and every sentence the person reads about coverage.
- **The other areas.** Permission grants, microphone use and startup items get the same pattern (one provider each, the same capabilities report) when their tickets arrive.

### 16.9 The sampling provider as built (M2-00, second and third parts)

The package `SightSampling` (§3) holds the sampling provider's seams, the pure code between them (second part), and the live process and signing readers behind two of the seams (third part). The socket reader, the subscriber buffers and the provider itself are the fourth part, and the fork watch the fifth. The package has two targets, so that the compiler holds the boundary: `SightSampling`, the seams, the pass, the scheduler, the gap rules and the rules the live readers follow, and `SightSamplingLive`, the live readers, which depends on it, never the other way round. Pure code cannot call a live reader or reach the system through one, and the types the live readers share with the pure rules are `package`, so nothing outside the package sees them. `Scripts/check-imports.swift` restates the import rule per target, on code with its comments and strings taken out:

- **`SightSampling`** imports Foundation, `SightCore`, `SightNet` and `SightActorsCore` only, and uses none of what `import Foundation` reaches that reads the Mac, its clock or chance: demo mode's list, the process, kqueue and name calls, threads, queues and timers, `time(`, `getrusage`, `UUID()`, random numbers and `arc4random`, `Data(contentsOf:)` and other file reads, and C functions declared by hand.
- **`SightSamplingLive`** may import Darwin, Dispatch, Security, Synchronization and `SightSampling` as well. It never reads arguments or environment values (`KERN_PROCARGS2`, `getenv`, `environ`, `ProcessInfo`), never calls `task_name_for_pid`, `task_read_for_pid`, `task_for_pid`, the responsible-process call, `sysctlbyname` or `sysctlnametomib`, and never declares a C function by hand or looks one up by its name (`@_silgen_name`, `@_cdecl`, `dlsym`, `dlopen`). It calls `sysctl` only in one file, `KernelValue.swift`, whose one call takes an enumeration of the two names it may read (a process's record, the limit on processes): that file calls it once, writes no number but zero, and names no `CTL_` or `KERN_` constant but those two names' four, so no number can spell `KERN_PROCARGS2`.

Each list is proved on a fixture the check must refuse line for line (the pure target, the live target, the wrapper). The check fails if a target's folder does not exist or holds no Swift file, if the wrapper does not exist, or if the sources hold a folder that is neither target, rather than pass having scanned nothing, and proves each on a path that must fail. What spelling cannot catch is said in the script's header: a name built at run time, arithmetic on the allowed constants in the wrapper, and a C function reached through a module or type the lists do not name; there the compiler's boundary and review hold.

- **Seams**, each returning plain values and saying in its result what it could not read and why (`ReadFailure`: refused, gone, not supported): `ProcessReader` (the process list with each process's facts, one process, a process's children), `SigningReader` (who signed a process's program, with the path it was read for), `SocketReader` (a process's sockets, whole, up to a cap, or not at all), `ForkWatch` (start and stop watching a process, take its notices), and `SamplingClock` (the wall clock, read once, and the continuous clock).
- **Time.** `StreamTime` is the wall-clock time read once at the start plus the continuous time elapsed since. The stream's times never move when the wall clock is set; a process's start time in its key still comes from the wall clock, and is only compared with other start times.
- **The schedule** (`LookScheduler`). Looks fall on a grid of whole multiples of the interval from the start: five seconds, one while either seam is watched. Each seam's attention is kept apart and the two are combined; a change takes effect from the next look. One that comes before the slot then due moves it, to the first slot of the new interval after the last look's slot and not before the change, without a gap. One that comes at or after the slot then due leaves that slot due, with its interval: the look is due at once, and is late or not as any look is, so a change never erases lateness (the lead's rulings on the review of M2-00's second part and on its second check). A look that begins within a quarter of its slot's interval after the slot is on time (`GapRules.wakeTolerance`): timers coalesce, and the provider's timer is to ask for less leeway than that. A look later than that is late only if it also began more than its slot's interval and that quarter after the look before it began (§16.2): a look that follows a late one closely has lost nothing. A look that overran moves the next to the first slot after its end on the grid of the slot then due, or starts it at once if that is still within the tolerance; the look that follows says the span was lost. A change of attention after such an overrun, at or after the time the next look was due, leaves that look due then, which is now: it does not put the look off to the grid of the new interval (the third check's F1). A look begins only at or after it is due: a begin before `nextDue()`, or while a look is under way, is refused (`beginLook` gives `nil`) and changes nothing, since a look's time stamps what it reads and an early look would leave the span after it with no gap (the third check's F2). A look's own slot, from which the next is counted, is the later of the slot it was due for and the last slot of its own interval at or before its begin: a look in a slot kept under another interval is then not followed at once by a second whole read (the third check's F3). Being turned off and on is told to it the same way.
- **The provider's own gaps** (`GapRules`). A lost span gets one reason, the first that applies: `switchedOff`, `sourceFailed` (a look whose process list failed, which sends nothing and does not complete), `fellBehind` (a look overran or hit a cap), `notRunning` (a late wakeup). It runs from the last completed look, a capped one included, to the look that follows, and is sent first at that look on each stream that lost something: a socket cap costs the connection stream a gap, not the process stream. A provider's first look sends no gap.
- **The pass** (`SamplingState.look(at:causes:found:)`) stamps every event of a look with the look's one moment, the time it began, and lists a look's process events with ancestors first, exits included, and the old holder of a pid before the new one (`AncestorOrder`). A look says of each process it knew: read again (with the facts of this look; a fact it could not read is `notReported`, which is a change), gone (its pid unlisted in a whole list, gone to another key, or exited while read: an exit, not exact), or not read (its pid listed but its key unreadable, or the list cut at a cap: nothing claimed). The parent and the first sighting stay as first reported; a parent that would make a loop is not kept. A key the stream has reported as exited is never reported again: read alive after a reading that said it was gone, it is counted (`LookCounts.processesReadAfterExit`) and its record held in the table, until a look's list shows its pid free or held by another key. No exit is let go in a look that cannot tell whether that process is still there (its pid listed but unreadable, or a list cut at its cap). A signature is used only for the program it was read for: the findings carry, with each signature, the path it was read for (`SignatureReading`), and a process whose path is another, or could not be read, reports its signature as not known. Records are held to the provider's tables before they are sent. A look whose moment is not after the last completed look's is not a look: it changes nothing.
- **Connections.** One connection is one process's holding of one connected socket: the system's handle, the transport and both endpoints. A socket several processes hold is one connection, under the holder that reports it already or else the one that started first. When that holder lets go (it is gone, or read whole without the socket) while another is seen holding the socket, the connection continues under the other, the one that started first: it neither ends nor begins again, and its record, `process` and first sighting included, stays as first reported (the lead's ruling on the review of M2-00's second part). A connection ends only when a look could tell: while a process known to hold its socket (seen holding it, and not read since: refused, not supported, not reached or cut at a cap) is not read, the connection is kept under it, its record unchanged and ageing, and it ends at the first look that read every such process and found none holding it (the lead's ruling on the second check). Its direction is inferred once, at first sight, from the listeners of the same process (`DirectionRule`). A connection is ended, not exactly, by the look that reads its process whole without it, or finds its process gone.
- **Over the limit.** One admitted set per provider: the state holds what each stream has reported and what waits. A look admits into the room left after the look before it, oldest first by first sighting, ancestors first among equals. A waiting record that ends is dropped. The provider holds the parents waiting processes name in its table (`ProcessTableState.hold(_:)`), so the chain the stream's subscribers know stays whole until those processes are admitted.
- **What it keeps of processes** is a `ProcessTableState` fed with its own events: what the lineage resolver reads, the parent links a look's order follows, and the keys a look lets go (`LookOutcome.released`) for the attribution memory to forget.
- **Openings and capabilities.** `processOpening()` and `connectionOpening()` give a new subscriber the latest completed look as it stands, at once, ended by the `resynchronized` marker; before the first look, the marker alone. Each record carries its own last sighting, an older one for what that look could not read, and processes come in ancestor order whatever their moments (§16.2). The capabilities carry the interval in force and the latest look's counts, which are `notReported` before the first look.
- **Tests.** Table tests for each rule run every stream through both audits. Property tests drive 200 generated worlds of 40 looks each through the scheduler and the pass (processes that fork, exec and exit, reused pids, refused and vanishing reads, sockets shared after a fork, overruns, caps, attention changes, records over a small limit, a wall clock set back and forward, timers that fire early, late within the tolerance or later, and changes of attention after a slot before its look): every look passes both audits, equals a plain statement of the rules written in the tests, and reports no fact the world did not hold; an early begin is refused and changes nothing; and with no change of attention since a look began, the next is not due before the first slot after it.

The live readers (third part). Their rules are pure code tested on scripted calls (`ProcessRead`, `SigningRead`, `SigningBook`, `SigningOrder`); the calls themselves are in `SightSamplingLive`. Live tests, tagged `live`, read only the test process, its parent chain and processes they start (`/bin/sleep`, `/bin/sh`), assert shapes and relations, and print nothing they read; each rule below was broken once in the source and a test failed.

- **The process reader** (`LiveProcessReader`): every process of every account, with its key, parent, owner, program's path and short name, and the person's own processes' working folder; one process; a process's children. The list is read with `proc_listpids` into room for the system's limit on processes (`KERN_MAXPROC`), so it is not cut while that limit holds; a list that fills its room, and fills twice that room when read again, is cut, never whole. A list that does not hold the reader's own process, an empty one among them, is a failed read (`notSupported`): read as whole it would end every process, so the look that gets it sends nothing and the span becomes a `sourceFailed` gap. A process's first record, with its key, comes from `proc_pidinfo` `PROC_PIDTBSDINFO`, which the system gives for the person's own processes, and only where it refuses that from `sysctl` `KERN_PROC_PID`; its path from `proc_pidpath`; its working folder from `PROC_PIDVNODEPATHINFO`, for the person's processes only; its second record, which confirms the first, from `PROC_PIDTBSDINFO` again or else `PROC_PIDT_SHORTBSDINFO`; children from `proc_listchildpids`, between two confirmations that the pid is still the process's.
  - **Gone only when the process has exited:** no process on the pid (for `sysctl`, a success that writes nothing), a record that says zombie (`SZOMB`) or working its way out (`P_WEXIT`, `PROC_FLAG_INEXIT`), or a second record with another start time. A zombie reads `gone` at every read: `sysctl` still finds its record while the other calls find no process, and the rule does not depend on which answers. A call other than the records that fails leaves only that fact unknown.
  - **Refused only when the key could not be read** (`EPERM` or `EACCES` from the record; any other error is not supported). A process read in part is identified, and each fact it could not read is `notReported`: nothing counts it, since its record says fact by fact what was not read.
  - **The owner is read with the key**, in the same record, so a process identified always has a known owner.
  - **The parent's key is read inside the span its child's two records bracket**: if both records name the same parent pid, the parent lived throughout and its key is the one read; otherwise, or if the parent had exited or could not be read, the parent is `notReported`. That rests on a process whose parent exits being given to pid 1 at once (**Verify** in actors-and-agents §2; seen in a live test). A scan reads every first record highest pid first, so a parent, which usually has a lower pid, is read after its child's first record and its key is taken from there; one read before its child, or not listed, is read again just before the child's second record. Each key is read once a scan.
  - **A program replaced during the read** shows as a change of owner or short name between the two records, and leaves the path and the working folder `notReported` for that look.
  - **Observed text** is decoded as UTF-8 or else `notReported`, and wrapped in `ObservedString`. Short names are cut to 15 bytes: `sysctl` gives 16 and the `proc_pidinfo` records 15, so two records of one process compare equal whichever calls gave them; a name that long keeps what came before a character it splits.
  - **A stated limit:** the second record gives a start time only where the system gives the long record, for the person's own processes: none for another account's process, nor for one of the person's whose pid passes to another account's process between its two records. Without it, a change of owner or parent pid between the two records is checked on the full record, which has the start time, so such a reuse reads gone rather than as an exec (the lead's ruling on the review of the third part). What remains: a pid handed to a new process of the same account, with the same parent pid, goes unseen. That look reports the old process alive, with the new short name as if it ran another program (its path and folder not reported); the next look reads the new key and ends the old process there. The span is not one read but most of a scan, since a list reads every first record before any second: a review measured a median of 7.7 ms and at most 10.1 ms between a process's two records. The kernel hands out pids in turn, so the pid would have to come round, some 99,900 new processes, within that span (**Verify**).
- **The signing reader** (`LiveSigningReader`): who signed the program one process runs, found by pid (`SecCodeCopyGuestWithAttributes`), never by opening a path. **What one check covers:** the kernel's status of the running code (whether what runs still matches the code directory it started with), and the file at the running code's path, matched to that code by its code directory's hash; the requirement is evaluated on that file's certificates, and the identifiers and flags are read from the same file. It is the signature of the file on disk that the running code matches, not a reading of the process's memory. One `SecCodeCheckValidity` call against the fixed requirement: success is `anchoredToApple`, `errSecCSReqFailed` is `validWithoutAppleAnchor` (the signature is checked before the requirement), a failure of the signature itself, or running code the kernel no longer holds valid, is `invalid`, a missing process is `gone`, and anything else was not checked, a file that no longer matches the running code among them (`errSecCSStaticCodeChanged`, as when an app is updated in place while it runs: the anchor was not checked, so it is never a checked `invalid`). The check does no network work (`kSecCSNoNetworkAccess`): without it, validation may check revocation and notarization online, which hard rule 6 does not allow. Identifiers and flags come from `SecCodeCopySigningInformation`. The requirement literal and these calls are in one file, `SightSamplingLive/AppleAnchorCheck.swift`, that imports Foundation and Security only, so the filter can take it later (M2-01). `Scripts/check-signing.swift`, a step of `Scripts/check`, refuses `SecRequirementCreateWithString` in any other file (the probe's one call, from its own constant, is the one other place), anything but the literal `"anchor apple generic"` at that call, a second call, and the other calls that make a requirement from text or data, and proves each on a fixture.
  - **The path rule** (the lead's ruling on the second check, Q8): the path a signature is read for is the process reader's own text, from the same `proc_pidpath` call decoded the same way, read before the signature and again after it. A program replaced, or a pid handed on, in between gives no signature. So the pass uses a signature exactly when the process still runs the program it was read for; a path from the Security framework, which can differ (symlinks, firmlinks, `/private`), would make every signature not known.
- **The signing queue and its book** (`SigningQueue`, `SigningBook`, `SigningOrder`, `SigningBudget`). The queue reads one signature at a time on a serial queue of its own, never on the caller, so never on the pass's actor. A look hands it the processes it wants checked, which replace whatever was planned and not yet begun: most urgent first (focus processes and their descendants, then processes that hold a socket, then their ancestors, then the rest), the rest cut to the budget's `rest` and all to its `total`, with the budget's `holders` kept for the holders of sockets and their ancestors as far as they want checks: the focus takes the rest of the total first, so a flood of new descendants of the focus cannot starve them (the lead's ruling on the review of the third part). The pass never waits for it: each look takes every signature known, so a record does not flap between known and not reported, and one read between two looks is reported at the next. A check that never returns stops later checks and costs one thread; nothing waits behind it, so it needs no deadline, which is why the queue is not `OffPoolReader` and that type stays where it is. The book keeps each signature with the path it was read for; a look that reads another path for the process drops it and wants a new one; a check that was refused or not supported, a file on disk that no longer matches the running code among them, is wanted again at the twelfth plan after the one that made it (`SigningBook.retryAfter`: a minute at five seconds, twelve seconds at one), if the process still runs that program, since such a failure may pass and is never kept for the process's life; and it forgets the processes the table lets go.
- **Cost** (`SIGHT_MEASURE=scan-cost` and `SIGHT_MEASURE=signing`, `SamplingCostTests`, release build, on an Apple silicon development Mac with about 1,110 processes, about 795 of them the person's; CPU of the test process from `getrusage(2)`, wakeups from `proc_pid_rusage`). It prints counts and times only.

  | What | Figure |
  |---|---|
  | One scan, back to back (200) | 8.2 ms of CPU; wall median 8.3 ms, 90th percentile 9.2 ms. Without the working folders 6.5 ms: their 792 reads, at about 1 µs each, and their text cost about 1.8 ms of CPU a scan |
  | Calls a scan | 1,125 first records at 3.5 µs on average (the 320 of other accounts at about 10 µs through `sysctl`, the rest at about 0.3 µs), 1,111 paths at 1.9 µs, 1,111 second records at 0.6 µs, one list at 47 µs |
  | A scan every 5 s, for 60 s | 10.1 ms of CPU a scan, **0.22% of a core**, 0.20 interrupt wakeups a second |
  | A scan every 1 s, for 60 s | 9.8 ms of CPU a scan, **1.0% of a core**, 1.0 interrupt wakeup a second |
  | The test process idle | 0.0004% of a core, 0.03 wakeups a second |
  | What one scan read | 1,111 listed, the list whole; all identified, none refused or not supported; 2 paths and 1 parent not reported; 792 working folders read. `KERN_MAXPROC` was 12,000: room for the list is about 48 KB |
  | Signatures, the launch queue | All 1,112 processes with a path checked in 1.57 s of wall time and 0.73 s of CPU, 0.66 ms a check; 1,112 read, none gone or refused. 1,104 anchored to Apple, 7 valid but not anchored, and 1 whose file on disk no longer matched the running program (`errSecCSStaticCodeChanged`, an app updated in place while it ran), which this run counted as invalid and the reader now reads as not checked; 911 part of macOS, every one anchored; 6 ad hoc; 185 naming a team |
  | Signatures, each check warm (1,112) | Identity alone and identity with the validity check alike: 0.48 ms of CPU; wall median 0.83 ms, 95th percentile 1.5 ms; the slowest identity alone took 0.74 s once |

  Before the key came from `PROC_PIDTBSDINFO` where the system allows it, a scan read three `sysctl` records a process and cost 39 ms of CPU back to back, 0.95% of a core at 5 s and 4.6% at 1 s. Against NFR-1: at five seconds the process scan takes under half of the 0.5% budget; at one second it takes the whole 1% by itself, before sockets (S7 measured 0.67% for them). The plan builds a cheaper per-second pass only if the measurement asks for one: it does (§16.8). **Proposed signing budget** (`SigningBudget.proposed(for:)`, the lead's figure to confirm): for each second of a look's interval, one check of the rest, two kept for the holders of sockets and their ancestors, and four in all, so about 0.07% of a core for the rest and at most about 0.26% in all, at every interval; the launch queue's rest then clears about one process a second, some 18 minutes for a Mac like this one, the focus processes, the holders of sockets and their ancestors first.

  To reproduce: `SIGHT_MEASURE=scan-cost swift test -c release -Xswiftc -enable-testing --package-path Packages/SightSampling --filter SamplingCostTests` (about four minutes; `SIGHT_MEASURE_SECONDS` sets each run at an interval), and the same with `SIGHT_MEASURE=signing` (seconds).
- **Verify items seen on the development Mac** (macOS 27.2, the tests running as an ordinary account, not root), by the live tests on every run and by the measurement once: both start-time calls give the same microseconds (all 777 processes both could read); a parent's start time is strictly earlier than its child's (the test's chain and its children); `exec` keeps the start time; a process whose parent exits has pid 1 as its parent by the time the parent is a zombie; Apple's own programs pass `anchor apple generic` (pid 1, `/bin/sleep`, and all 911 programs that are part of macOS); one validity call tells valid but not anchored from anchored (the measurement counted both, and a review's count of the validity call's statuses over every process gave 1,111 successes, 8 failed requirements and 1 `errSecCSStaticCodeChanged`). A genuinely invalid running signature has not been seen: the one the measurement counted as invalid was a file changed on disk under a running app, now read as not checked. A running program's file replaced on disk, as a review saw it: for an app updated in place while it ran, the validity call gave `errSecCSStaticCodeChanged`; for a copy renamed over, finding the code by pid failed (`errSecCSBadObjectFormat`); for a copy removed, it failed with `ENOENT` and `proc_pidpath` failed too. All three read as not checked, never invalid. Still to see on the test Mac: macOS 26 and a second logged-in user.
