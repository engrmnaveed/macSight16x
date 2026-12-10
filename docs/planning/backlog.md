# 16x Sight — backlog

Work in order within a milestone. M0 to M2 are written as tickets. M3 to M6 are outlined and get the same treatment when the milestone before them is under way. As of 10 December 2026, M1 is well under way and M2 has started; each ticket carries its own state, and `../HANDOFF.md` §3 has the summary.

Each ticket: what to build, **Refs** (requirements, artboards, docs), and **Done when** (checks that must pass). "Test Mac" means the dedicated machine or VM, never the development machine.

---

## M0 — Foundations

**M0-01 Project skeleton.** XcodeGen `project.yml` with the app target and the package layout from `architecture.md` §3 and §4 (packages as stubs with one passing test each). SwiftFormat and SwiftLint configs. Product name and bundle identifiers as single constants.
Refs: architecture §3, §4, §12. Done when: `xcodegen generate` then a debug build succeeds; `swift test` passes in every package; lint is clean.

**M0-02 Continuous integration.** Workflow that generates the project, builds, runs all package tests and lint on macOS. Warnings are errors.
Done when: a pull request with a failing test or a warning is blocked.

**M0-03 Spike S1: network filter.** Minimal app plus content-filter system extension, watch-only, logging each flow's actor, destination and sizes. Answer every question in roadmap §3 S1 with measurements.
Refs: architecture §5, §13; landscape §2. Done when: `docs/engineering/spikes/S1-network-filter.md` exists with results on macOS 26 and 27 and a keep-or-change recommendation. Human gates: capabilities, profiles, test Mac.

**M0-04 Spike S2: sensors.** Command-line probe that lists every temperature, fan, power and GPU reading available without root, with the interface used.
Done when: `spikes/S2-sensors.md` has a table per tested Mac and a proposed list for VIT-6 and VIT-7.

**M0-05 Spike S5: menu bar meter.** Prototype status item drawing the 16-cell meter from fake data in all A1 states. Measure CPU and energy at one-second and five-second redraw.
Refs: A1; design system §3. Done when: screenshots on light, dark and tinted bars at 1× and 2× scale are in `spikes/S5-meter.md`, with the cost figures and any legibility changes requested from design.

**M0-06 Token pipeline.** `Scripts/gen-tokens` reads `docs/design/design-system/tokens.json` and writes Swift constants (colors per theme, type styles, spacing, radius, sizes) and an asset catalog into `SightUI`. Resolve `{alias}` values.
Done when: generated files compile; a test fails if generated output is stale relative to the JSON; changing one color and regenerating changes one constant.

**M0-07 Core types and formatting.** `SightCore`: typed IDs, byte sizes, rates, durations, percentages and timestamps formatted exactly as `copy-guide.md` §7.
Done when: table tests cover every example in the copy guide plus boundaries (999 KB, 1.0 MB, 9.9 MB, 10 MB).

**M0-08 Logging facade.** Wrapper over the unified log with categories per package. Dynamic values are private by default; a lint rule or test forbids public interpolation of observed strings.
Refs: security-privacy §5. Done when: the rule catches a deliberately wrong example.

**M0-09 Spike S4: Endpoint Security.** Draft the entitlement justification for the owner to file. Evaluate `eslogger` as an interim source: events available, cost, permissions.
Done when: request filed (human) and `spikes/S4-endpoint-security.md` written.

**M0-10 Spike S3: capture path.** Time-boxed comparison of path A and path B from architecture §10.
Done when: `spikes/S3-capture.md` recommends one, with a working fragment that produces a pcapng Wireshark opens.

**M0-11 Safety notes.** `Scripts/README.md`: how to set up the test Mac or VM, how to remove the filter by hand if the network breaks, how to reset extension approvals.
Done when: someone else can follow it cold.

**M0-12 Open-source scaffolding.** `CONTRIBUTING.md`, `SECURITY.md`, `CODE_OF_CONDUCT.md`, issue forms, pull request template, and `CODEOWNERS` that requires maintainer review for the filter, helper and extension paths. `LICENSE` with the unmodified Apache-2.0 text from apache.org, `NOTICE` with the copyright holder's legal name (decided: `../decisions.md` #2), and a CI check that every source file carries the SPDX header.
Refs: open-source.md §5, §8, §11; OSS-6. Done when: each file follows the plan, the contacts are placeholders clearly marked for the owner to fill, and CI runs on a pull request from a fork with no access to secrets.

**M0-13 Demo mode.** A `SightDemo` package that provides every data source the interface needs from fixtures built on the sample data in `copy-guide.md` §8, selected by a launch argument. No extension, helper or permission involved.
Refs: OSS-2, architecture §15. Done when: the app shell launches in demo mode on a Mac with nothing approved, a test proves the fixtures match the copy guide's sample tables, and every fixture record passes `contradictions(in:)` against the demo capabilities (architecture §16).

**M0-14 Spike S6: permission watch.** Using `eslogger` on the test Mac, record what is reported when permissions are granted, changed and removed, and what is not. Test reading existing grants, attributing microphone, camera and screen capture to an app, and how a program started from Terminal inherits Terminal's permissions.
Refs: PER-1 to PER-8, landscape §2, architecture §14. Done when: `spikes/S6-permission-watch.md` has a coverage table (use visible, grant only, neither) per permission type, and the PRD's PER priorities are confirmed or changed.

**M0-15 Spike S7: observation without entitlements.** A command-line probe, run as the logged-in user with no entitlement and no root, that lists what can be seen: connections per process with their details, listening sockets, permission grants, startup items. Compare each with what the content filter and Endpoint Security would give.
Refs: roadmap §3 S7, decisions #4, landscape §2, architecture §5 and §14. Done when: `spikes/S7-no-entitlement.md` has a table per data source (interface used, documented or not, what it needs from the person, what it misses, cost at a one-second and a five-second interval), a proposed provider seam, and a keep-or-change recommendation for M2.

**M0-16 Provider seam.** The protocols and records that every live data source and demo mode implement, as proposed in spike S7 §7: `ConnectionProvider` and `ProcessProvider`, the observed-connection record, connection events including gaps, and a capabilities report that states coverage per fact as data. Pure model code in `SightNet` and `SightActors` (Core). No provider is implemented here.
Refs: `spikes/S7-no-entitlement.md` §7 and §9, decisions #4 and #15, architecture §3, §5, §14, §15. Done when: the types compile under Swift 6 strict concurrency; tests cover coding round-trips and the capabilities table of each planned provider (sampling, content filter, demo); a consumer cannot read a fact the provider does not have as if it were a value; `architecture.md` describes the seam; the document corrections from S7 §9 are applied. M0-13 (demo mode) is the seam's first implementation and follows this ticket.

**M0-17 Seam follow-up.** Rename the coverage level `none` to `unavailable` (`../decisions.md` #18). Move the tests of the shared observation types into `SightCoreTests`. `ConnectionID` adopts `TypedIdentifier` from M0-07. `.claude/rules/swift.md` says that `Optional` means "there is none" and that unknown is `Observed`.
Refs: decisions #18, architecture §16. Done when: `Scripts/check` passes and no behavior has changed.

**M0-18 Sample hosts on reserved names.** The copy guide's sample data uses two made-up hosts under `.net` and `.io`, which a stranger can own: `drop-example.net` and `toolchain-example.io`. Replace them with names under the reserved `.example` domain in `copy-guide.md`, `screen-spec.md`, `design-outcome.md` (with a line saying the frames show the old names) and the `SightDemo` fixtures. The design frames are not edited.
Refs: decisions #27, architecture §15.1. Done when: no made-up host outside the reserved domains is left outside `docs/design/handoff/*.html`, and the test that checks the fixtures against the copy guide passes.

---

## M1 — Vitals

**M1-01 Sampler framework.** `MetricSource` protocol, capability reporting, a scheduler that samples at one second when observed and five seconds otherwise, in-memory ring for the last hour.
Refs: architecture §6. Done when: unit tests cover rate switching and ring overflow; idle CPU of the scheduler alone is negligible in a profile.
For M1-02 to M1-07, from its review (`../decisions.md` #28): a source reads through `sample(context:)` and takes its elapsed time from the context, never from a clock of its own; a rate is unknown on the first read and after anything came between; each source's tests run its readings through `contradictions(in:)`; a read that can block for more than a few milliseconds runs off the shared pool.

**M1-02 CPU source.** Total, per core, performance and efficiency grouping, user and system split, load averages, uptime. CPU times from `proc_pid_rusage` are in Mach time units on Apple silicon and must be converted (spike S2). Refs: VIT-1.
**M1-03 Memory source.** Used, app, wired, compressed, swap, pressure state. The machine's total reads in whole gigabytes ("8 GB", not "8.0 GB"). Refs: VIT-2.
**M1-04 Network throughput source.** Per-interface rates and totals with 64-bit counters, private address, connectivity state. Public address only on request. Refs: VIT-4.
**M1-05 Disk source.** Space per volume, read and write rates, health if S2 allows. Refs: VIT-3.
**M1-06 Battery and power source.** Charge, state, health, cycles, time remaining, draw; Bluetooth device batteries if available. Refs: VIT-5.
**M1-07 Sensor sources.** Per the S2 report, each behind capability checks. Refs: VIT-6, VIT-7.
Also waiting on the same decision (spike S2 §7), found while building M1-02 to M1-06 and listed in `../engineering/vitals/README.md`: CPU usage by kind of core, memory pressure at launch, battery cycle count and power draw, Bluetooth accessory batteries, and disk health through the NVMe S.M.A.R.T. header (which needs a small C module target in `SightVitals`).
Done when (each of M1-02 to M1-07): values agree with Activity Monitor or the relevant system tool within a stated tolerance on the test Mac; the source reports "unavailable" cleanly when its interface is missing.
From the build of M1-02 to M1-06 (`../decisions.md` #29 to #32): every source follows the rules in `../engineering/vitals/README.md`. Each was compared with its system tool on the development Mac; repeating the comparison on the test Mac is a Verify item in each source's notes. M1-04 reads the interface MIB, not the route `sysctl`. M1-06 is two sources, `battery` and `power`.
M1-07 is unblocked (`../decisions.md` #42): the owner said yes to spike S2 §7 A to D and no to E. Of the other items waiting above, A covers the battery's power draw; the rest are not among A to D.

**M1-08 Per-process sampler.** CPU, memory, disk I/O and energy per process from `libproc`, top-N by each. Processes grouped by app bundle for now (actors arrive in M2).
Refs: VIT-1, VIT-2, VIT-3, `../decisions.md` #33. Done when: the figures agree with `top -U` for the same user within the tolerance its notes state, and a person confirms the top five against Activity Monitor's "My Processes" on a loaded machine.
Scope (`../decisions.md` #33): the person's own processes, until the helper (M4). Left for later tickets by its review: the reader protocol becomes public when the helper needs it (M4); control and direction characters are taken out of a group's name where it is shown (M1-11); an app's total leaves out members that could not be read, and says so (M2).
Per-process figures are not metrics (`../decisions.md` #28): this ticket defines its own snapshot type and stream, keyed by `ProcessKey`, and keeps no per-process history ring.

**M1-09 Metrics store.** GRDB schema and migrations for metric tiers, downsampling jobs, retention.
Refs: architecture §8, NFR-5. Done when: a simulated year of data stays under the size budget set in the ticket and range queries for 1 h, 24 h, 7 d, 30 d return in under 50 ms.
Settle first, from the review of M1-01: a subscriber that falls behind loses updates with no count of how many, so the store needs a dropped count or reads the rings to fill in; and a gap of one missed slot has zero length, so nothing says how long data is missing.
Settled (`../decisions.md` #34, #35): the store reads the sampler's hour once a minute, and a gap now covers the slots it stands for. Nothing in the app opens the store yet (M1-10).

**M1-10 Menu bar meter.** Status item controller drawing the meter from live state per the S5 result, with optional value text. Redraw only on quantized change.
Refs: BAR-1, BAR-5, A1. Done when: all vitals-related states render as designed; snapshot tests cover them; cost is inside NFR-1.
The ticket that first starts the sampler in the app also opens the metrics store (M1-09) in the app's Application Support folder, off the main actor. A control that erases history must also clear the sampler's hour in memory, or say that the last hour stays until the app quits.
From the Glance popover (M1-11, `../decisions.md` #37, `../engineering/views.md` §1): the app does not show the popover yet, so this ticket hosts it. The header takes its status sentence and its second line as text, so they are composed outside `SightUI` and passed in. "Now" comes from the same clock that stamps the points, and every series is passed with the interval its source is read at, or the line cannot tell a current value from an old one. The glass rim, its radius and shadow belong to the popover's window.
Plan accepted (`../decisions.md` #43): built to spike S5's recommendations, in three pull requests: the glyph and its logic; the meter in the bar; Glance. Value text beside the meter moves to M1-15. From demo vitals (M1-19, #41): in demo mode no sampler is started and no live source is made, and "now" is the demo clock's (`DemoSession.clock.now`).
For design: the meter's cell boundaries, which are provisional, and the look of a row with no current value, which is drawn unlit; and whether the meter's rows are read aloud.

**M1-11 Glance popover, vitals.** Header with status sentence, vitals strip with sparklines, footer. First-run card in place of actors.
Refs: BAR-3, A3 (vitals regions), A5. Done when: matches the frames in light and dark; VoiceOver reads each tile as label, value, trend.
State (`../decisions.md` #37): done, as views in `SightUI` that the app does not show yet (M1-10). Where the build departs from the frames is listed in `../engineering/views.md` §6. Carried on: a String Catalog (M1-22), the sentences a tile reads out (M2-10), and whether the disk tile has a line, which waits for the owner's eye.

**M1-12 Metric dropdowns and separate items.** A7a to A7f content, reachable from the strip and from optional separate status items.
Refs: BAR-2, A2, A7. Done when: each dropdown matches its frame; separate items can be turned on and off live.
From the per-process sampler (`../decisions.md` #33): a list of processes says that it covers the person's own processes, and how many it could not read. The processor time the listed processes do not account for is one figure whose label names no owner, because it also holds the person's own short-lived processes; it can be unknown, and it is never spread over the rows.
From the sources (`../decisions.md` #32, `../engineering/vitals/README.md`): in A7b, used is not the sum of app, wired and compressed, and the difference can be below zero, so decide how the bar shows the rest; the Mac's installed memory needs a formatter that prints whole gigabytes ("8 GB"). In A7a, bars cannot be grouped by kind of core until the decision from spike S2 §7; until then they are in the kernel's order.
State (`../decisions.md` #40): first part merged, A7a and A7b, as views in `SightUI`. The second part is A7c, A7d and A7e. A7f follows M1-07, and the separate status items (A2) follow M1-10.
For design: the frames A7a, A7b and A7d print numbers in forms copy guide §7 does not have ("6 days 4 h", "14.6 GB", "2 TB"); and what a list covers sets its values in `data`, the monospaced style (`../engineering/views.md` §6.2).

**M1-13 System section.** Main window shell (sidebar, toolbar with depth dial present but only 1× and 4× meaningful here) and B16, B17.
Refs: B16, B17. Done when: panels reflow at minimum window size; charts share one range control.
From the store (M1-09): `SightUI` may import only `SightCore`, so a chart cannot take a `VitalsHistoryProvider` itself; the app passes history in. A stretch when the Mac slept is stored as a gap whose reason reads "fell behind"; decide here whether sleep gets a reason of its own before a chart explains a gap in words. A point inside a gap ends the gap (architecture §6.3, decision #36): a chart draws again from that point.
From the dropdowns (M1-12, `../decisions.md` #40): the chart's top label for memory in binary units at 1000 of a unit; a legend entry for a line that is unavailable; and `capabilities(of:)` returns `nil` both for a source that has not answered yet and for a source the provider does not have.

**M1-14 Alerts.** Threshold rules with duration, evaluated on the sampler stream, delivered as notifications with the permission asked at first use.
Refs: VIT-9. Done when: each rule type fires once on entry, not repeatedly, and clears on exit.

**M1-15 Settings: General and Menu bar.** Open at login, appearance, meter rows, separate items, update rate.
Refs: E1, E2, BAR-4.

**M1-16 Onboarding, first part.** D1, D2, D6.

**M1-17 Alpha hardening.** Measure NFR-1 and NFR-2. Accessibility pass on everything built so far. Fix what fails.
Carried here by the reviews of M1-09 and M1-20 (`../decisions.md` #34, #35): a deadline for a single read and for a single capabilities request; the bytes the store writes in a day, measured on a laptop in ordinary use, and whether a longer checkpoint interval or sealing less often is worth it; whether the store's quiet fifteen minutes after each start should be shorter, and a write at a clean quit; the **Verify** items for a late wakeup, App Nap and the monotonic clock. From the last parts of M1-20 (#36): what the reads of facts cost, since each answer that a source is available adds one; and, as **Verify** items on a real Mac, a plug and an unplug of the adapter read at the next whole second, and a refused notification registration. From M1-21 (#38): the **Verify** items V1 to V7 in `../engineering/vitals/README.md` ("To verify"), run with `SIGHT_MEASURE=events-check`: a change of network, a mount, a rename and an eject each read within a second, and ten idle minutes in the app with the same wakeups as before the watchers.
Done when: figures are recorded in `docs/engineering/measurements.md`.
Also from the review of M1-01: measure memory (NFR-2) with every source running, and cap the metrics one source may add if needed; give a read that never returns a deadline, so a hung source shows as a gap instead of nothing.
From the sources: on a Mac with 29 interfaces the network source makes about 120 metrics, and the CPU source makes three per core; if memory is tight, read only interfaces that are up or counted in the totals.
From M1-12 and M1-10 (`../decisions.md` #40, #43): the accessibility harness, which also checks that a dropdown's back button answers Command-[ and that "Load average" is read once; the Audio Graph descriptor; dash gaps under Increase Contrast; the wording "no valid reading"; the statement in `../engineering/views.md` §5.2 that a view drawn twice gives identical pixels, where a later recording differed by 1 of 255 in two light images; M1-10's **Verify** items (occlusion of a status item, the drawing handler at each display scale and with Increase Contrast, a non-activating panel becoming key from a status item click, the screen a mirrored item reports, the bar's thickness, glass in the panel, Command-Q while the panel is key); and launch time with the store's check of the whole file (`../engineering/store.md`).

**M1-18 Public README and build guide.** Write the public README to the blueprint, with screenshots from demo mode, the permissions table, the limits section and a build-from-source guide that says what works without an Apple developer account. The pre-alpha README written before the first push is the starting point; this pack's index already lives in `docs/README.md`.
Refs: open-source.md §6, §7, §9; OSS-6. Done when: someone who has never seen the project builds and runs demo mode from a clean clone by following it, and every claim in the README is true of the Alpha build.

**M1-19 Vitals in demo mode.** `SightDemo` implements the `VitalsProvider` protocol from M1-01 with the copy guide's sample vitals (§8) and a fixed hour of history that ends at the sample day's "now", so every vitals screen runs in demo mode. It does not run the sampler.
Refs: OSS-2, architecture §6 and §15.1, decisions #27 and #28. Done when: a test checks the fixtures against the copy guide's vitals line, and the app in demo mode reads no sensor or counter of the Mac it runs on.
Needs M1-20 first: facts such as uptime, core counts, installed memory and the list of volumes reach a screen through the provider, so demo mode can supply them.
Demo mode also implements `VitalsHistoryProvider` (M1-09), with fixtures for the ranges longer than an hour. M1-20 is done (#36), so this ticket can start: the facts that carry observed names can be loaded from a fixture but not encoded, so demo mode loads its facts and never writes them.
State (`../decisions.md` #41): first part merged, the hour of vitals (architecture §15.1). The second part is seven days of history (`VitalsHistoryProvider`). Per-process figures are M1-23.

**M1-20 Sampler framework, second pass.** What the five sources needed and each had to work around. (a) One shared helper for a read off the shared pool: it answers a cancelled caller at once, lets an ordinary overlapping caller wait its turn, fails fast once a call has been stuck longer than a stated time, and holds at most one thread. Lift it from the disk source and use it in the power, battery and network sources; two sources that share a reader must not block each other for good. (b) Capabilities are asked again after wake, and at a slow rate for a source that answered "unavailable", so a wrong first answer does not last the whole run; a source can say its coverage changed (a key that appears later). The sampler drops a reading that the table it has applied does not allow, so a reading can never contradict the published capabilities. (c) A source can ask for a read on a system event: the power source changed, memory pressure changed, the network path changed. (d) Facts that are not metrics (uptime, core counts, installed memory, volumes, interfaces, the adapter) reach screens and demo mode through `VitalsProvider`. (e) Consider a coverage word for a metric that is exact only after its first change (memory pressure).
Refs: architecture §6, decisions #28 and #30, `../engineering/vitals/README.md`. Done when: each of (a) to (d) has tests; a plug or unplug is read at the next whole second, so it shows at most one second plus the read's own time after the event; a source whose first read failed appears without a relaunch; M1-19 can supply every fact a vitals screen reads.
State (`../decisions.md` #35, #36): done. (a) to (d) are merged. (c) covers the battery, power and memory sources, and M1-21 adds the network and disk sources; (d) covers the facts of every source that has any. (e) is not taken up: no new coverage word.

**M1-21 Reads on system events for network and disk.** The `network` source asks for a read when the network path changes (`NWPathMonitor`), and `disk.space` when a volume appears or disappears (DiskArbitration), through the request added in M1-20 (c). Each has a watcher of its own and a measurement of what it costs.
Refs: M1-20, architecture §6. Done when: a change of the network path and a volume that is mounted or ejected are read at the next whole second; an idle watcher costs nothing that can be measured; each watcher is cancelled with its source.
State (`../decisions.md` #38): done. An interface that comes or goes outside the network path is found at the next timed read, which is why the check above names the path. The real events are **Verify** items for the test Mac (M1-17).

**M1-22 String Catalog for `SightUI`.** Give the package a default localization and a String Catalog that holds every fixed label in the views' text enums, so the interface can be translated.
Refs: `../engineering/views.md`, the copy guide. Done when: every fixed label in `SightUI` is in the catalog, and a check fails when a new one is not.
From M1-11: `swift build` with Xcode 27.2 compiles a catalog but does not add new keys to it, so say how the catalog is kept complete.
From M1-12 (`../decisions.md` #40): also the hard-coded "less than " in `SightFormatter.spokenPercent` (in `SightCore`), and the joins built in code (`VitalsText.listing` and the like).

**M1-23 Per-process figures in demo mode.** `SightDemo` serves per-process figures, so the dropdowns' top users run in demo mode.
Refs: M1-08, M1-12, architecture §15.1, `../decisions.md` #41.

---

## M2 — See

Spike S7 changes this milestone's order: a first tier that needs nothing from Apple comes before the filter. S7 §8 lists what each ticket below becomes in that tier. The tickets are rewritten when M1 is under way and the owner has approved the split.

**M2-00 Sampling connection provider.** `libproc` passes and kqueue child tracking behind the provider seam, with its capabilities report: the person's own software, addresses without names or sizes, watch-only. Its tests run every record through `contradictions(in:)`.
Refs: S7 §4, §7, §8; decisions #15. Done when: the S7 gap and fork-watch loads reproduce inside stated floors, every gap in observation is recorded as an event, and the cost is inside NFR-1.
Settle first, from what the demo provider met (M0-13): an `.ended` event carries no byte counts, so a provider has to send `.updated` before every close; and a subscriber that joins late gets no earlier history, which the store has to supply.
From the lineage resolver (M2-04, `../decisions.md` #39): a process that detaches and disclaims responsibility reads as macOS, `observed`, until process starts are seen (Endpoint Security, M5).

**M2-01 Filter extension, watch-only.** Production target from the S1 spike. Activation and deactivation flow in the app, state machine for every activation outcome. Compiled with `SIGHT_WATCH_ONLY=1`.
Refs: NET-1, ONB-2, architecture §5. Done when: a clean install on the test Mac reaches "watching" through the guided flow, and every failure path shows a specific message.
From the lineage resolver (M2-04, `../decisions.md` #39): the memory's capacity is the system's limit on processes plus the exited records the provider keeps.

**M2-02 XPC and health.** `FilterControl` and `FilterEvents` with peer validation, versioned payloads, batching, the bounded journal, health pings.
Refs: architecture §5.3, §9; security-privacy §5.4. Done when: an unsigned client is refused; killing the app and restarting it loses no events below the journal bound.

**M2-03 Probe tool and fingerprints.** `Scripts/probe` prints path, signature and parent chain for the processes it is pointed at. It never reads arguments or the environment (hard rule 5). Use it on real installs to fill `agents.json` for the launch list.
Refs: actors-and-agents §3. Done when: no `VERIFY` remains for agents installed on the team's machines; the rest are marked unverified and excluded from the shipped file. Human gate.

**M2-04 Lineage resolver.** Process identity, bounded ancestor walk, sticky attribution, fallbacks. Pure given a snapshot.
Refs: ACT-1, ACT-4, actors-and-agents §2. Done when: fixture tests cover every row of the "what makes lineage hard" table.
State (`../decisions.md` #39): done, in `SightActorsCore`. What it leaves to the components around it is noted under M2-00, M2-01, M2-06 and M2-17.

**M2-05 Registry.** Model, matcher with rule strength order, signed-file verification, bundled copy.
Refs: ACT-2. Done when: a tampered file is rejected and the bundled copy is used; name-only matches never classify an agent.

**M2-06 Sessions.** Start, end, project, host app, idle, concurrent sessions.
Refs: ACT-3, actors-and-agents §4.
From the lineage resolver (M2-04, `../decisions.md` #39): key sessions on `SessionRoot`, the identity of decision #39; resolve a process that has run `exec` before its descendants; forget a process (`AttributionMemory.forget`) once its record has left the table, since nothing can ask about it after that; add tests for a process that rejoins a session and for a cut walk whose top is its only remembered process; and a session recognized by a path rule inside another agent's session never gets a looser scope than the outer one.

**M2-07 Flow pipeline.** `FlowStart` and `FlowClose` into the store, joined to process, session, actor and destination; per-minute roll-ups.
Refs: NET-1, architecture §8. Done when: one hour of traffic-lab load is ingested with bounded memory and no dropped records.

**M2-08 Name sources.** Flow host name, DNS answer parser, TLS ClientHello parser, with the source recorded. Fuzz targets for both parsers.
Refs: NET-5, NET-7. Done when: fuzzing runs for the agreed budget without a crash; hidden names are labeled as such.

**M2-09 Destination knowledge base.** `destinations.json` schema, registrable-domain logic with a bundled public suffix list, first version covering the categories in the copy guide with at least 300 common services.
Refs: NET-2. Done when: every destination in the sample data resolves as specified; unknowns return "not recognized" without error.
Decided (`../decisions.md` #45): the public suffix list is bundled unmodified, under MPL-2.0, with its license notice in `NOTICE`. It is the one named exception to the license rule; no MPL-licensed code is used.

**M2-10 Sentences.** Burst grouping and templates for every pattern in `copy-guide.md` §3, with vocabulary by depth.
Refs: NET-3, EXP-1, EXP-2. Done when: a golden-file test reproduces the copy guide's timeline from fixture events, character for character.
From the Glance popover (M1-11, `../decisions.md` #37): the popover takes its status sentence and second line as text, composed here from the copy guide's §4 patterns. The sentences a vitals tile reads out (a value, a trend, no reading) are composed in `SightUI` for now and move here.

**M2-11 Activity.** B3, B4 and the B5 table (no capture yet). Depth dial with ⌘+ and ⌘−. Filter chips.
Refs: EXP-3.

**M2-12 Agents.** B6, B7, B8 with the Files lane in its "off" form. C5 for possible agents.
Refs: ACT-5 to ACT-8.
Settle first, from the dropdowns (M1-12, `../decisions.md` #40): a ruling on loading an app's icon from a path read from the system. Until then a neutral glyph stands for it (`../engineering/views.md` §6.2).

**M2-13 Network.** B9 and the parts of B10 available without capture.
Refs: NET-4.

**M2-14 Glance and Now with actors.** A3 complete, B1.

**M2-15 Resources by actor.** Roll per-process metrics up to sessions and actors in dropdowns and System.
Refs: VIT-10.

**M2-16 Onboarding and recovery.** D3, D4, D5. Crash-loop breaker and C6.
Refs: ONB-2, ONB-3, SCP-11, NFR-4. Done when: forcing three filter crashes in five minutes on the test Mac disables filtering and shows C6.

**M2-17 Traffic lab and soak.** `Scripts/traffic-lab` and the integration suite from actors-and-agents §9.
Done when: milestone exit criteria in roadmap §2 pass.
**Verify** (`../decisions.md` #39): on real installs, no agent starts below more than 32 processes in no session (actors-and-agents §2, the one limit).

**M2-18 Listening sockets.** Collect listening sockets per process with their bind scope. Data only; the screen is M5.
Refs: NET-6.

**M2-19 Contribution path for data.** JSON schemas for `agents.json` and `destinations.json`, validation in CI, a contributor guide for adding an agent or a service, and a review checklist (evidence from the probe tool, a public source for who operates a domain, no paid labels).
Refs: OSS-4, open-source.md §8. Done when: a pull request with a malformed or unevidenced entry fails CI or review, and a correct one can be made by following the guide alone.

---

## M3 — Control (outline)

Policy model and compiler · evaluator with table and property tests · decision table push and persistence · modes · presets · learning summary and Guard opt-in · mid-flow observation for agent flows · hold lifecycle and C1 · review queue B14 with undo · scope editor B15 · pause and freeze, C4 · notifications C2 and digest C3 · classic rules, import and export · replay-test harness on M2 recordings · remove watch-only from release configurations · Settings E3 and E4.
Refs: `policy-engine.md`, SCP-1 to SCP-12, EXP-4.
From M0-13: the connection record has no field for bytes that were attempted and held, so a held upload shows 0 sent. The hold lifecycle adds it.

## M4 — Inspect (outline)

Helper daemon and its install flow D7 · capture engine per S3, scoped to a process set · pcapng writer and reader with process information · decoders with fuzz targets · filter language (chips and expert syntax) · B11 · B10 TLS detail · export and Open in Wireshark · recording indicator in the meter · capture caps and retention.
Refs: architecture §10, INS-1 to INS-8.

## M5 — Access and permission watch (outline)

Keys inventory, metadata only, with a test that proves no value is retained · connected tools from observation and consented configuration · exposure B12 and B13 · startup items with change detection · Reach card · if entitled: Endpoint Security extension, exact lineage, sensitive-read events, the read-then-send signal, the Files lane, D8 · permission watch per the S6 report: grants timeline, files after the grant, microphone and camera use, inherited access, reach and talk, unused grants, and the coverage table · permission detail B18.
Refs: ACC-1 to ACC-7, PER-1 to PER-8, actors-and-agents §7, architecture §14.

## M6 — Release (outline)

Performance and energy audit · accessibility audit · Liquid Glass extremes and Increase Contrast · strings externalized and long-text check · Sparkle updates · registry and knowledge-base update channel with signing · in-app uninstall · help pages, including the limits page from security-privacy §3 · security review and extended fuzzing · compatibility matrix with other filters and VPNs · release pipeline: CI build from a tag, signing, notarization, checksums and build provenance · contributor experience check: a stranger builds from a clean clone · going-public checklist, if the repository is not already open.
Refs: NFR-1 to NFR-10, ONB-5, ONB-6, OSS-1, OSS-5, open-source.md §10 and §14.
