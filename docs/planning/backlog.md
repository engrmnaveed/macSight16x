# 16x Sight — backlog

Work in order within a milestone. M0 to M4 are written as tickets. M5 and M6 are outlined and get the same treatment when the milestone before them is under way. As of 11 December 2026, M1 and M2 are well under way, and M3 and M4 have started with work that needs nothing from Apple; each ticket carries its own state, and `../../HANDOFF.md` §3 has the summary.

Each ticket: what to build, **Refs** (requirements, artboards, docs), and **Done when** (checks that must pass). "Test Mac" means the dedicated machine or VM, never the development machine.

---

## M0 — Foundations

**M0-01 Project skeleton.** XcodeGen `project.yml` with the app target and the package layout from `architecture.md` §3 and §4 (packages as stubs with one passing test each). SwiftFormat and SwiftLint configs. Product name and bundle identifiers as single constants.
Refs: architecture §3, §4, §12. Done when: `xcodegen generate` then a debug build succeeds; `swift test` passes in every package; lint is clean.

**M0-02 Continuous integration.** Workflow that generates the project, builds, runs all package tests and lint on macOS. Warnings are errors.
Done when: a pull request with a failing test or a warning is blocked.

**M0-03 Spike S1: network filter.** Minimal app plus content-filter system extension, watch-only, logging each flow's actor, destination and sizes. Answer every question in roadmap §3 S1 with measurements.
Refs: architecture §5, §13; landscape §2. Done when: `docs/engineering/spikes/S1-network-filter.md` exists with results on macOS 26 and 27 and a keep-or-change recommendation. Human gates: capabilities, profiles, test Mac.
State: the first part is merged, in `Scripts/spikes/s1-filter/`: the host, named and identified as the app (`../decisions.md` #69), a content filter that can only allow, and its build, compile-only or signed; a compile-time guard, and `Scripts/check-watch-only`, a step of `Scripts/check` that refuses in the spike's folders every name that could stop or hold a flow (a tripwire, not a proof); the runbook's escape ladder and session 1. Waiting on the owner: the capabilities on both App IDs, the test Mac's registration and the two development profiles, then the sessions on the test Mac (roadmap §4). Next: the second part (the lab, the data modes and the stress runbook), then the report. Session 0's probe line uses `pgrep`, which the owner types himself (`../decisions.md` #64); it changes with M0-21.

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

**M0-09 Spike S4: Endpoint Security.** Draft the entitlement justification for the owner to file. `eslogger` is not evaluated: it is not a source for Sight, interim or shipped (`../decisions.md` #70).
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
Decision #70 rules `eslogger` out as a source for Sight. Whether this spike may still use it on the test Mac, as a tool whose output nothing in the product reads, or waits for the entitlement, is settled before it starts.

**M0-15 Spike S7: observation without entitlements.** A command-line probe, run as the logged-in user with no entitlement and no root, that lists what can be seen: connections per process with their details, listening sockets, permission grants, startup items. Compare each with what the content filter and Endpoint Security would give.
Refs: roadmap §3 S7, decisions #4, landscape §2, architecture §5 and §14. Done when: `spikes/S7-no-entitlement.md` has a table per data source (interface used, documented or not, what it needs from the person, what it misses, cost at a one-second and a five-second interval), a proposed provider seam, and a keep-or-change recommendation for M2.

**M0-16 Provider seam.** The protocols and records that every live data source and demo mode implement, as proposed in spike S7 §7: `ConnectionProvider` and `ProcessProvider`, the observed-connection record, connection events including gaps, and a capabilities report that states coverage per fact as data. Pure model code in `SightNet` and `SightActors` (Core). No provider is implemented here.
Refs: `spikes/S7-no-entitlement.md` §7 and §9, decisions #4 and #15, architecture §3, §5, §14, §15. Done when: the types compile under Swift 6 strict concurrency; tests cover coding round-trips and the capabilities table of each planned provider (sampling, content filter, demo); a consumer cannot read a fact the provider does not have as if it were a value; `architecture.md` describes the seam; the document corrections from S7 §9 are applied. M0-13 (demo mode) is the seam's first implementation and follows this ticket.

**M0-17 Seam follow-up.** Rename the coverage level `none` to `unavailable` (`../decisions.md` #18). Move the tests of the shared observation types into `SightCoreTests`. `ConnectionID` adopts `TypedIdentifier` from M0-07. `.claude/rules/swift.md` says that `Optional` means "there is none" and that unknown is `Observed`.
Refs: decisions #18, architecture §16. Done when: `Scripts/check` passes and no behavior has changed.

**M0-18 Sample hosts on reserved names.** The copy guide's sample data uses two made-up hosts under `.net` and `.io`, which a stranger can own: `drop-example.net` and `toolchain-example.io`. Replace them with names under the reserved `.example` domain in `copy-guide.md`, `screen-spec.md`, `design-outcome.md` (with a line saying the frames show the old names) and the `SightDemo` fixtures. The design frames are not edited.
Refs: decisions #27, architecture §15.1. Done when: no made-up host outside the reserved domains is left outside `docs/design/handoff/*.html`, and the test that checks the fixtures against the copy guide passes.

**M0-19 Local signing setup.** Signing moves from `project.yml` to `Config/Signing.xcconfig`, which applies a team only when a build asks for it on the command line (`SIGHT_SIGN=YES`, `Scripts/build-app --signed`), from a git-ignored local file. The entitlements of the app and the filter wait in `Config/Entitlements/`. Checks keep signing material out of the repository.
Refs: architecture §12, `../decisions.md` #68, #69; hard rule 7. Done when: a fresh clone builds exactly as before, ad hoc and with no team; `Scripts/check-signing-material` fails on each kind of committed signing material in its fixtures; `Scripts/check-unsigned-build` proves the built app carries no team, no profile and no entitlement beyond Debug's `get-task-allow`.
State (#69): done. Still for the maintainer: a signed build from the local file, once, to confirm it reports the team.

**M0-20 What CI shows when a package fails.** When a package's build or tests fail in continuous integration, the job prints the last lines of that package's log, and it prints the free disk space when it starts and again on failure, so a failure can be read from the job's page without running it again.
Refs: M0-02, `.github/workflows/ci.yml`, `Scripts/check`. Done when: a deliberately failing test on a branch shows its package's last log lines and both disk figures on the job's page; a passing run prints only the first figure.

**M0-21 The probe finds a program by its exact name.** `Scripts/probe` takes a program's exact name and finds the processes running it itself, so no runbook asks anyone to run `pgrep`, which this repository refuses to a coding agent (`../decisions.md` #64). This changes one of the probe's stated limits: today it never looks at the list of every process. The ticket starts with that decision. If it is taken, the probe compares each process's program name with the one given, keeps and prints nothing of any other process, and its README's limit is reworded to say exactly that. When it lands, session 0's line in spike S1's runbook (`Scripts/spikes/s1-filter/README.md`) changes to it.
Refs: M2-03, `Scripts/probe/README.md`, hard rules 4 and 5. Done when: a test starts its own process under a fixed name, the probe finds it by that name alone and prints what it prints today for it, and a name no process has finds nothing; the probe's source-rule tests still pass.

**M0-22 A spike's results checked against their schema.** A script that checks a spike's committed result files (JSON) against the spike's schema: numbers, Booleans and fixed cases only, and no field the schema does not name, so no host name, path or identifier of a Mac, an account or a team can be committed with a result. `Scripts/check` runs it on every committed result. It lands with M0-03's second part, before spike S1's first results are committed.
Refs: M0-03, roadmap §3, hard rules 4, 7 and 10. Done when: a result file with a text value, an unknown field or a case the schema does not list fails, and spike S1's first results pass.

**M0-23 Package tests in parallel jobs.** Continuous integration tests every package in one job, through `Scripts/check`, and a run takes close to half an hour (`../decisions.md` #76). Test the packages in parallel jobs, so that a run takes about as long as its slowest package, each job printing what M0-20 prints when its package fails; the build, lint and the other checks keep a job of their own.
Refs: M0-02, M0-20, `.github/workflows/ci.yml`, `Scripts/check`. Done when: each package's tests run in a job of their own, a failing package fails the run with its own last log lines on its job's page, every job is required before a pull request merges, and a run's time is recorded before and after.

**M0-24 The app's signed build for any Mac.** `Scripts/build-app --signed` names the Mac it runs on as the build's destination, and Xcode refuses a development profile that does not list the Mac a build names. Spike S1's build names no Mac (`generic/platform=macOS`, Xcode's Any Mac), so its profiles can list the test Mac alone (landscape §2). Build the signed app the same way, so that a profile that lists only the test Mac signs it.
Refs: M0-03, M0-19, `Scripts/build-app`, `Scripts/spikes/s1-filter/build`, landscape §2. Done when: the signed mode builds for the generic destination with the one architecture the product supports, `Scripts/test-build-app` pins it, and the unsigned build is unchanged.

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
M1-07 is unblocked (`../decisions.md` #42): the owner said yes to spike S2 §7 A to D and no to E. Of the other items waiting above, A covers the battery's power draw; the rest are not among A to D. Decision #59 adds the battery's cycle count, voltage and maximum capacity, read the same way as A with no private function; the first pull request of M1-07 includes them.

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
State (`../decisions.md` #48): done, in three pull requests: the glyph and its logic, the meter in the bar, and Glance. The app shows the meter, live or with `--demo`, and a click opens Glance. Carried on: the item is not shown pressed while Glance is open (M1-26); the **Verify** items of `../engineering/views.md` §6.3 and §6.4 (M1-17).

**M1-11 Glance popover, vitals.** Header with status sentence, vitals strip with sparklines, footer. First-run card in place of actors.
Refs: BAR-3, A3 (vitals regions), A5. Done when: matches the frames in light and dark; VoiceOver reads each tile as label, value, trend.
State (`../decisions.md` #37): done, as views in `SightUI`, which the app shows since M1-10 (#48). Where the build departs from the frames is listed in `../engineering/views.md` §6. Carried on: a String Catalog (M1-22), the sentences a tile reads out (M2-10), and whether the disk tile has a line, which waits for the owner's eye.

**M1-12 Metric dropdowns and separate items.** A7a to A7f content, reachable from the strip and from optional separate status items.
Refs: BAR-2, A2, A7. Done when: each dropdown matches its frame; separate items can be turned on and off live.
From the per-process sampler (`../decisions.md` #33): a list of processes says that it covers the person's own processes, and how many it could not read. The processor time the listed processes do not account for is one figure whose label names no owner, because it also holds the person's own short-lived processes; it can be unknown, and it is never spread over the rows.
From the sources (`../decisions.md` #32, `../engineering/vitals/README.md`): in A7b, used is not the sum of app, wired and compressed, and the difference can be below zero, so decide how the bar shows the rest; the Mac's installed memory needs a formatter that prints whole gigabytes ("8 GB"). In A7a, bars cannot be grouped by kind of core until the decision from spike S2 §7; until then they are in the kernel's order.
State (`../decisions.md` #40): first part merged, A7a and A7b, as views in `SightUI`. The second part is A7c, A7d and A7e. A7f follows M1-07, and the separate status items (A2) follow M1-10.
For design: the frames A7a, A7b and A7d print numbers in forms copy guide §7 does not have ("6 days 4 h", "14.6 GB", "2 TB"); and what a list covers sets its values in `data`, the monospaced style (`../engineering/views.md` §6.2).
From the owner (`../decisions.md` #58, #59): A7e's energy column reads "Power", in watts, never "Energy impact"; A7e shows the battery's cycle count, voltage and maximum capacity once M1-07 reads them. M1-10 is done (#48), so the separate status items (A2) can follow. For the second part, from Glance in the app: `onSelectTile` turns Glance's tiles into buttons; Escape goes back from a dropdown before it closes Glance; the panel is sized only when it opens; a dropdown's sources are watched through `MeterFeed.setGlanceSources`.

**M1-13 System section.** Main window shell (sidebar, toolbar with the depth dial) and B16, B17. System offers all three depths: 16× adds the PID on process rows, as B17 draws (`../decisions.md` #57).
Refs: B16, B17. Done when: panels reflow at minimum window size; charts share one range control.
From the store (M1-09): `SightUI` may import only `SightCore`, so a chart cannot take a `VitalsHistoryProvider` itself; the app passes history in. A stretch when the Mac slept is stored as a gap whose reason reads "fell behind"; sleep gets no reason of its own in this ticket (#57), and gets a ticket of its own (M1-24). A point inside a gap ends the gap (architecture §6.3, decision #36): a chart draws again from that point.
From the dropdowns (M1-12, `../decisions.md` #40): the chart's top label for memory in binary units at 1000 of a unit; a legend entry for a line that is unavailable; and `capabilities(of:)` returns `nil` both for a source that has not answered yet and for a source the provider does not have.
State (`../decisions.md` #57): first part merged, the window's shell (`../engineering/views.md` §7): an AppKit window hosting SwiftUI, the sidebar with the built sections only, the toolbar with the range control (1 h, 24 h, 7 d and 30 d, as PRD VIT-8 asks) and the depth dial, and the window's opening and closing; a follow-up moved the toolbar's controls to its trailing edge. The rest, in five pull requests: chart history and the shared range; B16; B17; the System feed, with one attention board for the meter, Glance and the window, accepted in demo mode only once M1-19's second part and M1-23 are in; the entry points ("Open System"). From the owner (#58): while the window is open Sight has a Dock icon and a menu bar; System at 1× shows the panels only, and 4× adds the table of top apps, whose rows open to their processes; the table's energy column reads "Power", in watts.
State: merged since: chart history and the range every System chart shares, with the follow-ups of its second check; the System overview view (B16); the CPU detail view (B17); and the System feed with one attention board (`../engineering/views.md` §10, §11), which fills System from the sampler, the store and the per-process sampler, live and in demo mode, while a System page can be seen. The per-process sampler runs only while the main window is open, and the feed's cost is measured against NFR-1 (views.md §11). In work: the CPU detail's feed and the navigation between the two pages. Then the entry points ("Open System"). Tickets from the feed: M1-31, M1-32.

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
From M1-12 and M1-10 (`../decisions.md` #40, #43): the accessibility harness, which also checks that a dropdown's back button answers Command-[ and that "Load average" is read once; the Audio Graph descriptor; dash gaps under Increase Contrast; the wording "no valid reading"; the statement in `../engineering/views.md` §5.2 that a view drawn twice gives identical pixels, where a later recording differed by 1 of 255 in two light images (M1-28 found the cause, a warm-up of the first GPU drawings in a new process, which views.md now records); M1-10's **Verify** items (occlusion of a status item, the drawing handler at each display scale and with Increase Contrast, a non-activating panel becoming key from a status item click, the screen a mirrored item reports, the bar's thickness, glass in the panel, Command-Q while the panel is key); and launch time with the store's check of the whole file (`../engineering/store.md`).
From M1-10 and M1-13 (`../decisions.md` #48, #57): the **Verify** items of `../engineering/views.md` §6.3, §6.4 and §7.8. Checked on screen in demo mode, in the dark appearance, on 10 December: the menu under the item on a right-click, Glance opening from a click and closing with Escape or a second click, and the sample values. Still open: the light appearance, Increase Contrast, Reduce Transparency, VoiceOver, display sleep and mirrored displays. Seen then too: the range control's accessibility frames do not match its drawn segments.
From M2-00's fourth part: NFR-1's five-second clause is tight with the meter and the sampling provider together (about 0.36 to 0.53 per cent of a core against 0.5); measure it on the test Mac, and the owner decides only if it is over. A figure for a connections view open at one second (about 1.0 to 1.3 per cent with the meter) is not in the PRD, and is for the owner. From M1-13's feed: a store read that never returns (M1-32).

**M1-18 Public README and build guide.** Write the public README to the blueprint, with screenshots from demo mode, the permissions table, the limits section and a build-from-source guide that says what works without an Apple developer account. The pre-alpha README written before the first push is the starting point; this pack's index already lives in `docs/README.md`.
Refs: open-source.md §6, §7, §9; OSS-6. Done when: someone who has never seen the project builds and runs demo mode from a clean clone by following it, and every claim in the README is true of the Alpha build.
From demo mode (`../decisions.md` #67): no screenshot is taken from demo mode until the live product makes every row the sample shows (the macOS row waits on M1-29, an agent's row on M2's grouping by actor). The release checklist carries the same line.

**M1-19 Vitals in demo mode.** `SightDemo` implements the `VitalsProvider` protocol from M1-01 with the copy guide's sample vitals (§8) and a fixed hour of history that ends at the sample day's "now", so every vitals screen runs in demo mode. It does not run the sampler.
Refs: OSS-2, architecture §6 and §15.1, decisions #27 and #28. Done when: a test checks the fixtures against the copy guide's vitals line, and the app in demo mode reads no sensor or counter of the Mac it runs on.
Needs M1-20 first: facts such as uptime, core counts, installed memory and the list of volumes reach a screen through the provider, so demo mode can supply them.
Demo mode also implements `VitalsHistoryProvider` (M1-09), with fixtures for the ranges longer than an hour. M1-20 is done (#36), so this ticket can start: the facts that carry observed names can be loaded from a fixture but not encoded, so demo mode loads its facts and never writes them.
State (`../decisions.md` #41, #67): done. The second part is merged: `DemoHistoryProvider`, 31 days recorded in the store's own layout, so 30-day charts read quarter hours as they do live, with one overnight gap when Sight was not running (architecture §15.1). Per-process figures are M1-23.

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
Refs: M1-08, M1-12, architecture §15.1, `../decisions.md` #41. M1-13's System feed is accepted in demo mode only once this ticket and M1-19's second part are in (#57).
State (`../decisions.md` #67): done. `DemoProcessUsageProvider` serves the System table as frames B16 and F7 draw it, 38 rows and 279 processes. Its macOS row and its Claude Code row are groupings the live product is ticketed to gain (M1-29, and M2's grouping by actor), listed in architecture §15.1; the memory panel's three are what the table gives.

**M1-24 Sleep as a gap reason.** A stretch when the Mac slept is stored as a gap whose reason reads "fell behind", so a chart cannot say the Mac was asleep. Give sleep a reason of its own. It changes a shared type and the database schema, so it starts with a plan.
Refs: M1-09, M1-13, architecture §6.3, `../engineering/store.md`, `../decisions.md` #57.

**M1-25 No line across a stretch nothing was read.** Glance's sparklines and the metric dropdowns' charts are drawn through `VitalSeries`, which joins two readings more than twice the source's slowest interval apart when no gap lies between them: a source that was unavailable and came back, a metric missing for a while, or a source read only while it was watched. `../engineering/store.md` §5 says a chart never draws a line across time nobody measured. Break the line there, by the store's quiet rule.
Refs: `../decisions.md` #37 (c), `../engineering/views.md` §1, `../engineering/store.md` §5. Done when: a test with readings that far apart and no gap between them draws no line across the stretch, in Glance and in a dropdown.

**M1-26 The menu bar item pressed while Glance is open.** The item shows pressed while its menu is open but not while Glance is open: seen on screen on 10 December. Glance's controller sets the highlight when it opens, so something clears it after the click.
Refs: M1-10, `../engineering/architecture.md` §7, `../engineering/views.md` §6.4. Done when: the item shows pressed while Glance is open and not after it closes, checked on screen.

**M1-27 The build's commit in the About panel.** Every build read "Version 0.0.1 (1)", so two builds could not be told apart. `Scripts/build-app` records the commit a build was made from, and whether a tracked file differed from it, and the About panel shows it. The recorded text is untrusted: only 7 to 40 hexadecimal characters count as a commit.
Refs: architecture §12. State: done.

**M1-28 A reliable twice-drawn pixel test.** The tests that a view drawn twice gives identical pixels failed now and then under load: in a new process the first GPU drawings of a view can differ from later ones by 1 of 255. Those two tests now draw into a bitmap of their own, without the GPU, and still require a difference of exactly 0; reference comparisons are unchanged.
Refs: `../engineering/views.md` §5.2. State: done.

**M1-29 Apple's own processes as one "macOS" row.** System's lists and the dropdowns' top users group processes by app bundle or one by one, so each system service is a row of its own, where the frames draw one row, macOS. Group Apple's own processes as macOS. The membership rule is planned first and marked **Verify**: programs on the sealed system volume, while apps under `/System/Applications` keep rows of their own. When it lands, the demo sample's macOS row uses the real group, not its made-up bundle (`../decisions.md` #67). Before M1 ends.
Refs: M1-08, M1-13, M1-23, architecture §15.1, `../decisions.md` #67. Done when: a fixture of system and app processes gives one macOS row with exactly the members the rule names; the demo sample's row uses the live group's identifier.

**M1-30 Kinds of core in the CPU source.** The CPU dropdown (A7a) and the CPU detail (B17) draw cores grouped by kind, with the chip's name; both are left out, because the source reports no usage by kind (`../decisions.md` #40 d, `../engineering/views.md` §10.5). The documented `sysctl` names give how many cores of each kind there are, but not which core is which, and a kind's name is in no header or Apple document (`../engineering/vitals/cpu.md` §8). Find a documented way, or bring the undocumented one to the owner as a spike S2 §7 item, since decision #42 does not cover it.
Refs: M1-02, VIT-1, A7a, B17. Done when: on a Mac with two kinds of core, usage by kind agrees with Activity Monitor within a stated tolerance and the views group the cores; where kinds are not known, nothing is drawn as if they were.

**M1-31 System's feed: fewer overviews, and no wait on the store.** About a third of the overviews the System feed builds come from per-process passes between sampler wakeups, each a full rebuild: merge a pass into the next wakeup's overview. And publish the sampler's values without waiting on a store read, so the headline figures stay live while history is read.
Refs: M1-13, NFR-1, `../engineering/views.md` §11. Done when: the overviews built per minute fall by about a third with the same figures shown, measured as M1-13 measured them; with a store read held open in a test, the headline figures still change at each wakeup.

**M1-32 A store read that never returns.** Today it stops all of System's publishing: the page stays empty or frozen, and a closed feed stays alive until the read returns. Give a history read a deadline, say on the charts that history could not be read, and let a closed feed go at once. With M1-17's deadline for a single read.
Refs: M1-09, M1-13, M1-17, `../engineering/store.md`. Done when: with a store read that never returns, the charts say so within the deadline, the headline figures keep changing (M1-31), and closing the window releases the feed.

**M1-33 Cheaper fixtures for the System feed's tests.** With the CPU detail's suites, `SightPresentation`'s tests went from 39 to 86 seconds on the hosted runner, and the feed's seven suites now allow three minutes each (`../decisions.md` #76). Make their fixtures cheaper.
Refs: M1-13, `../engineering/views.md` §11.5. Done when: the package's tests take less time on the hosted runner, measured before and after and recorded, and every rule the suites pin is still pinned (each guard broken once still fails a named test).

---

## M2 — See

Spike S7 changes this milestone's order: a first tier that needs nothing from Apple comes before the filter. S7 §8 lists what each ticket below becomes in that tier. The tickets are rewritten when M1 is under way and the owner has approved the split.

**M2-00 Sampling connection provider.** `libproc` passes and kqueue child tracking behind the provider seam, with its capabilities report: the person's own software, addresses without names or sizes, watch-only. Its tests run every record through `contradictions(in:)`.
Refs: S7 §4, §7, §8; decisions #15. Done when: the S7 gap and fork-watch loads reproduce inside stated floors, every gap in observation is recorded as an event, and the cost is inside NFR-1.
Settled (`../decisions.md` #52), from what the demo provider met (M0-13): `ended` and `exited` carry the final record, so no update has to come before a close; a subscriber that joins late gets no earlier history, which the store supplies (M2-07).
From the lineage resolver (M2-04, `../decisions.md` #39): a process that detaches and disclaims responsibility reads as macOS, `observed`, until process starts are seen (Endpoint Security, M5).
State (`../decisions.md` #52): first part merged, the stream contract, both audits and demo mode held to them (architecture §16). The rest, in five pull requests: the process table and the pure pass, in a package of its own that only the app links; the live process and signing readers; sockets and the connection provider; the fork watch; the notes. The app does not start the sampler in this ticket. What the contract leaves open is listed by ticket in architecture §16.8.
State: the second to fourth parts are merged: the pure pass, the scheduler and the seams in `SightSampling`; the live process and signing readers; sockets and the connection provider (architecture §16.9). Over a whole Mac a look costs about 0.27 per cent of a core every five seconds, and 0.80 per cent every second, the rate used only while a connections view is open. In work: the fork watch, whose exits reach subscribers the way a look's do. The last part says since when a look has been under way, so a stuck provider shows as stuck and never as quiet, and shows the counts of sockets passed over and exits dropped beside the unreadable processes.
From its plan (#52): the working directory is read for the person's own processes, as untrusted text, and arguments and environment values never are; `OffPoolReader` moves to `SightCore` in the pull request that first needs it; `AppBundle` exists twice, in `SightVitals` and `SightActorsCore`. The sampler reads the working folder of every one of the person's processes at every look, where spike S7 budgeted once per session root: the live readers' pull request measures it (#60). `actors-and-agents.md` §2's **Verify** items (start times, `exec`, re-parenting) are checked by this ticket's live tests and the traffic lab, not by the probe, which prints no process numbers or start times.

**M2-01 Filter extension, watch-only.** Production target from the S1 spike. Activation and deactivation flow in the app, state machine for every activation outcome. Compiled with `SIGHT_WATCH_ONLY=1`.
Refs: NET-1, ONB-2, architecture §5. Done when: a clean install on the test Mac reaches "watching" through the guided flow, and every failure path shows a specific message.
From the lineage resolver (M2-04, `../decisions.md` #39): the memory's capacity is the system's limit on processes plus the exited records the provider keeps.
From the stream contract (#52): after an opening that carries the moment a subscription began, every later record sent to that subscriber carries a `lastSeen` at or after it; the plan states the span of the filter's own gaps, and how the extension's times map into stream time (architecture §16.8). From the registry (#49): the check of a signature against `anchor apple generic` keeps its fixed requirement text in one file that needs only Foundation and Security, so the filter can take it later. From M2-08's second part (#61): this ticket's plan settles where the parsers and the table of recent answers run, after spike S1.

**M2-02 XPC and health.** `FilterControl` and `FilterEvents` with peer validation, versioned payloads, batching, the bounded journal, health pings.
Refs: architecture §5.3, §9; security-privacy §5.4. Done when: an unsigned client is refused; killing the app and restarting it loses no events below the journal bound.
From M2-08's second part (`../decisions.md` #61): the journal's bound is also stated in bytes.

**M2-03 Probe tool and fingerprints.** `Scripts/probe` prints path, signature and parent chain for the processes it is pointed at. It never reads arguments or the environment (hard rule 5). Use it on real installs to fill `agents.json` for the launch list.
Refs: actors-and-agents §3. Done when: no `VERIFY` remains for agents installed on the team's machines; the rest are marked unverified and excluded from the shipped file. Human gate.
State: the probe is merged (`Scripts/probe`), and so are the first entries, at sequence 2, each recognized by its code signature only: the agents Claude Code and Codex, and the apps Claude, ChatGPT, Cursor, Visual Studio Code and Ollama, one version each. Left: second versions, standalone installs of Claude Code and Codex, Copilot's runtime, Gemini CLI, LM Studio, and model hosts. Agents not verified on a real install stay out of the shipped file. PRD ACT-2 asks for at least 12 entries at launch.

**M2-04 Lineage resolver.** Process identity, bounded ancestor walk, sticky attribution, fallbacks. Pure given a snapshot.
Refs: ACT-1, ACT-4, actors-and-agents §2. Done when: fixture tests cover every row of the "what makes lineage hard" table.
State (`../decisions.md` #39): done, in `SightActorsCore`. What it leaves to the components around it is noted under M2-00, M2-01, M2-06 and M2-17.

**M2-05 Registry.** Model, matcher with rule strength order, signed-file verification, bundled copy.
Refs: ACT-2. Done when: a tampered file is rejected and the bundled copy is used; name-only matches never classify an agent.
State (`../decisions.md` #49): done, in three pull requests and two follow-ups. The bundled registry holds M2-03's first entries. An agent run by an interpreter is not recognized in schema 1; whether Sight ever reads a script's path is the owner's question.

**M2-06 Sessions.** Start, end, project, host app, idle, concurrent sessions.
Refs: ACT-3, actors-and-agents §4.
From the lineage resolver (M2-04, `../decisions.md` #39): key sessions on `SessionRoot`, the identity of decision #39; resolve a process that has run `exec` before its descendants; forget a process (`AttributionMemory.forget`) once its record has left the table, since nothing can ask about it after that; add tests for a process that rejoins a session and for a cut walk whose top is its only remembered process; and a session inside another agent's session never gets a looser scope than the outer one, whatever recognized it (#50 e).
Plan accepted (`../decisions.md` #60): five pull requests, starting once M2-00's second part is merged; the first fixes, in `SightActorsCore`, the way out of a session by `exec`, with a test of the exact case. `SessionRoot` compares agent keys byte for byte from its next change (`../engineering/policy-engine.md` §2). The last reads `agents.json` from the bundle as bytes and passes them only to the chooser with the file's compiled digest (architecture §11.1), logs the choice once, shows any outcome other than the bundled copy in words that come from the outcome, and empties the attribution memory when the registry's identity changes. Its **Verify** items join the test Mac's list, among them what form a working directory's path takes, that the program each registry entry names is the long-lived one, and whether agents hold idle model connections open.
State: merged: the host app above a session, and sessions that keep what they were in across `exec` (in `SightActorsCore`); the rules for agent sessions (`SightActorsSessions`); and the first part of the session engine, a pure value over one stream of process events (actors-and-agents §4). In work: the engine's next part. `ProjectID` lives in `SightCore`.

**M2-07 Flow pipeline.** `FlowStart` and `FlowClose` into the store, joined to process, session, actor and destination; per-minute roll-ups.
Refs: NET-1, architecture §8. Done when: one hour of traffic-lab load is ingested with bounded memory and no dropped records.
To rewrite before it starts, for the first tier (spike S7 §8): it still names `FlowStart` and asks for no dropped records. From the stream contract (`../decisions.md` #52): it merges the providers' streams, and designs a record of each look's counts of unreadable and over-limit records (architecture §16.4, §16.8).
From burst grouping (M2-10's third part): keep an actor's name and kind the same in every record; repeat a connection's first record's first-contact flags in every later record; keep a held connection's destination naming and subject unchanged while it is held; and one hold maps to one session and one destination key (policy-engine §11).

**M2-08 Name sources.** Flow host name, DNS answer parser, TLS ClientHello parser, with the source recorded. A seeded random test for each parser, in place of a fuzz target (`../decisions.md` #54).
Refs: NET-5, NET-7. Done when: each parser's seeded random test passes in every test run, and one long run of ten million inputs a parser is recorded in `../engineering/name-sources.md`; hidden names are labeled as such.
State (#53, #61): the parsers are merged. The second part, how a connection gets its name and why one is hidden, is planned in six pull requests, and the first is merged: the ClientHello parser says how many more bytes it needs at least (`../engineering/name-sources.md`). Binding a looked-up name to its address waits for spike S1.

**M2-09 Destination knowledge base.** `destinations.json` schema, registrable-domain logic with a bundled public suffix list, first version covering the categories in the copy guide with at least 300 common services.
Refs: NET-2. Done when: every real host in the sample data resolves as specified through the shipped file, the invented ones through a fixture file, and "Your own service" through the person's own label (M2-22); unknowns return "not recognized" without error.
Decided (`../decisions.md` #45): the public suffix list is bundled unmodified, under MPL-2.0, with its license notice in `NOTICE`. It is the one named exception to the license rule; no MPL-licensed code is used.
State (#56): the list is bundled, and its rules, host names, registrable domains and address classes are merged (`../engineering/destinations.md`). Merged since: the strict reader, moved to `SightCore` and shared with the agent registry; one host-name type (M2-21); and schema 1 of `destinations.json` with its reader and lookup, with no real services bundled yet. The reader refuses as a service's own domain any name with a public suffix beneath it (such a name may only be shared), and the policy compiler is to expand categories and services only through `scopeDomains(in:)` (M3-22). Next, as planned: the choice of a signed file, then the entries, each with the operator's own page as its source. Follow-ups: M2-23, M2-24; and, only if the suffix list is ever refreshed at run time, a limit on the names it marks. Open for the owner: whether the public file may class named companies' services as "often used to move data out", and whether there is a neutral "Other services" category.

**M2-10 Sentences.** Burst grouping and templates for every pattern in `copy-guide.md` §3, with vocabulary by depth.
Refs: NET-3, EXP-1, EXP-2. Done when: a golden-file test reproduces the copy guide's timeline from fixture events, character for character.
From the Glance popover (M1-11, `../decisions.md` #37): the popover takes its status sentence and second line as text, composed here from the copy guide's §4 patterns. The sentences a vitals tile reads out (a value, a trend, no reading) are composed in `SightUI` for now and move here.
Settle first (#52, #61): the copy guide's lines for what the sampling tier covers, and its word for a subscriber that fell behind (`subscriberFellBehind`, architecture §16.8). The reasons a name is hidden are in the copy guide as proposals.
State: merged: the safe name and the `Sentence` type; the input model for sentences; and burst grouping (`Packages/SightExplain`), with `Depth` and `HoldID` in `SightCore`. In work: the connection templates, which first keep a burst's first-contact flags when a connection moves with its destination unchanged, count in a held line what the connection sent before the hold, and may join two lines that share a hold. What a hold must keep fixed for the grouper is in policy-engine §11.

**M2-11 Activity.** B3, B4 and the B5 table (no capture yet). Depth dial with ⌘+ and ⌘−. Filter chips.
Refs: EXP-3.
From the owner (`../decisions.md` #62): a connection made by another account's program shows its address and no site name, and says clearly that it is another user's, here and wherever connections are listed (M2-13 too). It is for visibility only.

**M2-12 Agents.** B6, B7, B8 with the Files lane in its "off" form. C5 for possible agents.
Refs: ACT-5 to ACT-8.
Settle first, from the dropdowns (M1-12, `../decisions.md` #40): a ruling on loading an app's icon from a path read from the system. Until then a neutral glyph stands for it (`../engineering/views.md` §6.2). Sessions (#60) leave reading an app's own display name to the same ruling, which is the owner's; until then a host app is named by its bundle folder's name.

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

**M2-20 Demo of the sampling tier.** Demo mode for the tier a build from source can really run, with nothing from Apple: connections as the sampling provider sees them (the person's own processes; addresses, with no names or sizes) and its coverage stated, so that the README's screenshots show what such a build shows (`../decisions.md` #52). Before M2-11.
Refs: OSS-2, architecture §15.1 and §16.4, spike S7.

**M2-21 One host-name type.** The rule for a host name has four copies today: `HostName` in `SightNet`, the policy's `ObservedName` and `DomainName`, the name parsers' `NameSourceText`, and the registry's rule for model hosts in `SightActorsCore`, with a fifth in the name parsers' tests. Make `HostName` the one type and the one rule, in `SightCore` so that the registry can use it too, with an observed form and a stricter written form for names in rules and data files, and give "this Mac" one definition for the policy and the knowledge base (`AddressClass` and the policy's two ranges). With it, the follow-ups of the suffix rules' review: nested exceptions checked without copying every suffix, four lines of `../engineering/destinations.md`, and one more Punycode test. Before M2-09's schema and M3-01's compiler both build on two types.
Refs: `../engineering/destinations.md` §2 and §4, `../engineering/policy-engine.md` §3.1, `../engineering/name-sources.md`, `../decisions.md` #56. Review: full.
State: done. `HostName` in `SightCore` is the one rule, with an observed and a written form; the policy, the parsers and the registry use it, and "this Mac" has one definition.

**M2-22 Your own services.** A way for the person to name a service as their own, so that a host such as the sample data's `staging.acme-api.example` reads "Your own service" (copy guide §5, §8). No shipped file can know it (`../decisions.md` #56).
Refs: NET-2, M2-09.

**M2-23 A service's own domain beneath its own shared domain.** The knowledge base's reader refuses an own domain nested under another domain of the file, so a service cannot list `www.fastly.net` as its own beneath its shared `fastly.net`. Allow exactly that case in `DestinationIndex`'s nested check, decided by the domain's place in its list, never by `isShared`, which is forced true while the suffix list is not known and would make one file read or be refused by the list's state. Own under own, shared under shared and shared under own stay refused.
Refs: M2-09, `../engineering/destinations.md` §6.1. Review: lead, then a short independent check. Done when: the case reads with the suffix list known and not known, each other nesting is refused with its case, and the property tests' generators make all four.

**M2-24 "A public suffix beneath" in three values.** `PublicSuffixList.knowsPublicSuffix(beneath:)` answers no for a list that could not be used, as if it had checked. Before it gains a second caller or becomes public, it answers yes, no or not known, as `RegistrableDomain.notKnown` does.
Refs: M2-09, M3-20, `../engineering/destinations.md`. Done when: a refused list answers not known, and every caller handles all three.

**M2-25 Names that can read as one of the timeline's sentences.** The timeline's sentences are made from observed names (`../decisions.md` #72), and a name must not be able to make a line read as if Sight had said something else: that another actor did something, that something was held, stopped or allowed, or that the reader did it (hard rule 4). (a) A name that holds sentence punctuation (a comma, a full stop, a colon, a semicolon, an exclamation or a question mark, after compatibility folding) followed by a space or at its end is shown in the package's own quotation marks wherever it stands outside the package's brackets: as the actor, as the agent in an actor phrase such as "a tool … ran", and as the tool beside "through" at 16×. `python3.12`, `node.js` and `Mail.app` are not quoted; "Dr. Cleaner" and "Acme, Inc." are quoted whole. (b) A name's own quotation marks cannot imitate the package's: wherever it stands in a sentence, a name is cut before its first quotation mark of any kind and marked as cut. An apostrophe between two letters is not a quotation mark. (c) A name with a bracket never stands beside the package's own brackets or beside "through": a tool whose name holds one is named beside "through" at no depth, and when an agent's name holds one, the actor phrase leaves out the tool in brackets. An actor that stands alone as the subject is shown whole. (d) "You" is the reader's word: an actor named "You" is marked; one that only begins with the word, such as "You Need A Budget", is not. (e) A scope's owner whose name is marked, or holds a bracket, a quotation mark or (a)'s punctuation, reads "its scope". **M2-11 does not start before this is merged.**
Refs: M2-10, `../engineering/views.md` §12.2, hard rules 4 and 12. Review: full. Done when: each rule broken once fails a named test; the names the reviews found, an actor named "You", and a lead after other words as an actor, which (a) now quotes, are tests; a property over generated hostile names shows that outside the package's quotation marks and brackets a line holds no opener, verb phrase or answer of the package's other than its template's own, and states what it cannot see; a test lists real name shapes and how each reads (spared, quoted whole, cut); views.md §12.2 says what the code does, in place of its stated limits; the quotation marks and any new words are listed as proposed copy.
State: in work.

**M2-26 The doubt after a registry change ends by itself.** After a change of registry file, every chain built afresh says it may be incomplete for the rest of the attribution memory's life (`../decisions.md` #73), so a scope treats every session started after it as the stricter case (policy-engine §8.2) until Sight starts again. Start times rise down a walk, so a chain built afresh needs the doubt that comes from the change only when the top of its walk started no later than the last change, the way `began` already works. End it there, before the evaluator (M3-02) and the seam that reads sessions for the app rely on a chain's completeness.
Refs: M2-06, `../engineering/actors-and-agents.md` §2 (Memory), `../engineering/policy-engine.md` §8.2. Done when: after a change, a chain whose walk's top started later reads as complete when nothing else makes it doubtful, one whose top started no later still says it may be incomplete, and the engine and its reference model agree over the seeded streams.

---

## M3 — Control

Scopes, modes, review, the hold and pause (Beta 2). Refs for the whole milestone: `../engineering/policy-engine.md`, SCP-1 to SCP-12, EXP-4.

**Order.** Tickets marked **Startable now** need nothing from Apple, nothing from the filter and no open spike, and depend only on merged work (`../decisions.md` #24): the policy model, compiler and evaluator with their table and property tests, the hold and review models, demo mode for them, and the replay harness on synthetic recordings. Screens come next, built in demo mode, which reports that it can enforce on its own fixtures so that every M3 screen can be built and reviewed (`../decisions.md` #18 c). The filter's part comes last: it waits on M2's filter (M2-01, M2-02), spike S1, the developer account and the test Mac.

**Enforcement is a capability** (spike S7 §7 point 5, architecture §16.4). M3 cannot ship in the first tier. Everything that holds or stops a connection checks `canEnforce` first; where it is false, policy can still be written and shown as what would have happened.

**For every ticket.** Plan mode first for the policy evaluator, XPC interfaces, the database schema and the network filter; each ticket says when. Review by risk (`../decisions.md` #44): "full" is a full independent review, "lead" is the lead's read and CI. The evaluator is a pure function with no clock, global or I/O (`.claude/rules/network-filter.md`). In the filter: no I/O and no awaits in `handleNewFlow` or the data callbacks, nothing third-party, and nothing installed on a development machine (hard rules 1, 3 and 9). Host names, process names and paths are untrusted input and never become a pattern, a query or a path (hard rule 4). The hold prompt and notifications never imitate a macOS prompt, and no text says Sight blocks everything or makes misuse impossible (hard rule 12).

From M0-13: the connection record has no field for bytes that were attempted and held, so a held upload shows 0 sent. The hold lifecycle adds it (M3-03).

Exit criteria (roadmap §2): replay tests inside the hold and note targets; the integration suite green on the test Mac; the crash-loop breaker demonstrated. M3-19 runs them.

**M3-01 Policy model and compiler.** **Startable now.** Two pull requests, in `SightPolicy`, test-first.
(a) The model: the three modes; the four verdicts, each with a reason code; a scope owned by an actor and, for an agent, optionally by a project folder, with May reach, Always ask and Never entries (a category, a service, a domain, a host, an address or address range, each with an optional port) and what to do on something new (Note, Hold or Stop); classic rules (actor or app, host, domain or address, port, direction) in precedence order; time-boxed grants (once, this session, one hour, always) with their expiry; the presets as visible, editable data. Matching one entry against one destination lives here.
(b) The compiler and the decision table of policy-engine §8: a header (version, mode, thresholds, timeout defaults), each scope's sorted allow, ask and never patterns, the rules in precedence order, grants, destination classes (domain suffix to the category bits scoring needs) and paused actor keys, encoded in a compact, versioned, self-contained form with a stated size limit. Categories expand to domains from the knowledge base, which the compiler is given as an input, so it is built before M2-09 against a stand-in.
Refs: SCP-1 to SCP-3, SCP-8, SCP-10; policy-engine §1 to §3, §8; architecture §2. Done when: table tests cover each kind of entry matching and not matching, including names that only look alike (a suffix that does not start at a label, an allowed name further left in a longer one, mixed case, a trailing dot) and addresses at the edges of IPv4 and IPv6 ranges; each preset equals policy-engine §3's table; compiling one policy twice gives the same bytes; the decoder refuses a wrong version, a truncated table and one over the limit, and seeded random bytes never crash it; a category entry covers exactly the knowledge base's domains in that category; an observed name reaches matching only as `ObservedString`; the size of the table for a stated large policy is recorded.
Waits on: nothing. Plan mode first (the evaluator's input). Review: full.
State (`../decisions.md` #50, #51): (a) merged, with the plan's rulings written into policy-engine §2, §3 and §3.1. Its open points are settled: Assistant bot is a preset in SCP-2 and B15; "Documentation" is a ninth category (copy guide §5); the one-hour grant is offered in a connection's detail strip and on the review cards; a name the connecting program supplies is claimed, and can only make a verdict stricter; a project is identified as M2-06's plan says (#60).
For (b), from the reviews of (a): the table carries each entry's verdict, how claimed names, the NAT64 reading and facts that are not known count, and what each actor has already reached and its usual upload; the compiler refuses a public suffix as a domain, repeated identifiers of rules, scopes and grants, two scopes for one actor and project, a project on a scope no agent owns, a Note threshold above the Hold threshold and a hold timeout above its cap; a property test shows that a compiled category equals the knowledge base's lookup. It waits for one host-name type (M2-21).
State (`../decisions.md` #66): done. (b) is merged and the decision table's format, version 1, is fixed (policy-engine §8). What the next tickets must take from it is in policy-engine §8.7. Follow-ups: M3-20, M3-21, M3-22.

**M3-02 Signals and evaluator.** **Startable now** once M3-01 is merged. Two pull requests, in `SightPolicy`, test-first.
(a) Signals and scoring: each signal of policy-engine §4 as data, with its points and its sentence key; a signal that cannot be evaluated contributes nothing; the sum maps to Pass, Note or Hold by thresholds read from the table's header; strength as a word (Strong, Medium, Light; `../decisions.md` #6 b). The away signal reads only whether the screen is locked and how long the Mac has been idle (hard rule 11). The sensitive-read signal is defined and stays unevaluated until M5.
(b) The evaluator: `(table, flowKey, signals) → (verdict, reasonCode, ruleID)`, first match wins in policy-engine §2's order. No clock, no global, no I/O, nothing that grows. A possible agent is evaluated as the app it is until the person confirms it (actors-and-agents §5).
Refs: SCP-4, SCP-5, SCP-8; policy-engine §2, §4, §8, §10; NFR-3. Done when: table tests cover every signal alone, the mapping at each boundary (2 and 3, 5 and 6), every row of §2 and every preset, with precedence ties; property tests on seeded random tables and flows show that the same input always gives the same verdict, that adding an allow entry never turns a Pass into a Stop, and that Watch never holds, and stops only for a pause or a Stop rule (`../decisions.md` #51); a session inside another agent's session is never evaluated under a looser scope than the outer one, whatever recognized it (#50 e); one evaluation on a large table is timed in a release build and recorded, and heap blocks in use do not grow over a million evaluations.
Waits on: M3-01. Plan mode first (the policy evaluator). Review: full; this is the most heavily tested function in the product (policy-engine §8).
Settled by the plan (#50): Strong is 4 points or more, Medium 2 or 3, Light 1; the score is never shown, at any depth; the table carries what each actor has already reached and its usual upload, so the filter keeps no history; "now" and the grants waiting to be applied are inputs. Lockdown stops agents, bots and any actor with a scope, and other apps and macOS pass (#51).
From the reviews of M3-01: the floor rule lives in one function that every step uses; property tests against the model show that nothing a program supplies or hides loosens a verdict beyond the two limits policy-engine §2 states, and that a floor never ends evaluation; the plan decides a floor against a grant and in Watch, and whether a flow with no remote address waits for one; newness and every reduction of the score rest on the address or a bound name, never a claimed one; the cost of matching is measured against the proposed budget of 20 µs at the 99th percentile. A per-project scope in the filter needs the app to push each session's project into the table, and a flow that starts before that meets the agent's scope rather than its project's (#60).
From M3-01's second part (`../decisions.md` #66, policy-engine §8.7), binding: category and service entries match any class domain a name is under, never only the longest; a session not in the table gets the strictest of the agent's scopes across its projects and every pause of that agent; pick one reading of Watch and state it; reuse `TableReference` as the reference. Where usual uploads were left out of the table, no sentence quotes the stand-in zero as the actor's usual figure.

**M3-03 Hold and review models.** **Startable now** once M3-01 is merged. Two pull requests, in `SightPolicy`, with an injected clock, so the app and the filter apply the same rules.
(a) The hold lifecycle of policy-engine §6: a deadline (30 seconds by default); further holds for the same actor and destination join the one shown; holds for other destinations queue, and their countdown starts when shown, up to 60 seconds from the pause; with no app connected the timeout default applies at once; the defaults (agents and bots stopped, person-driven apps pass) are settings; each choice (Keep stopped, Allow once, Allow for this session, Add to scope) gives exactly its grant or scope change; every outcome leaves a review item that offers the other choice. The connection record gains the bytes that were attempted and held, with its coverage in each provider's table (from M0-13); it lands in `SightNet` when no M2 ticket holds that package (`../../HANDOFF.md` §6).
(b) The review queue of policy-engine §9: items grouped by actor and by destination; the batch actions (Add to scope for the actor and project, Allow for this session, Stop these, which adds to Never) as policy changes; Undo until the queue view is left; items leave the queue for history seven days after they were first seen, undecided, and at most 1,000 wait (`../decisions.md` #50).
Refs: SCP-6, SCP-7, SCP-8; policy-engine §6, §9; architecture §5.4. Done when: tests on a manual clock cover each rule above, an answer after the deadline and a second answer to the same hold; each batch action changes the policy as stated and Undo restores exactly the policy before; expiry at seven days; the queue stays bounded under a stream of notes; the new field codes and decodes, each provider's planned table states its coverage, and every existing record still passes `contradictions(in:)`.
Binding, from burst grouping (M2-10, policy-engine §11): while a connection is held, its destination naming and its subject do not change, and one hold has one actor, one session and one destination key. If the lifecycle needs otherwise, the burst grouper's held key becomes the hold alone.
Waits on: M3-01. Plan mode first for (a), which shapes `holdRequested` and `resolveHold`. Review: full.
What is known at hold time, and what "held before any data left" means exactly (design-outcome §7, engineering 1; screen-spec B10): a hold at flow start knows no size, so where the amount in "tried to send …" comes from depends on mid-flow observation (M3-17). Settled by the plan (`../decisions.md` #50): a hold at flow start reads "tried to reach {Service}"; an amount is given only for a hold in the middle of a flow, and says what already left; the certificate on a held row in B10 is a listed departure. "Allow once" is not a grant and joins at most 32 flows, and every grant ends within 24 hours of its issue. A hold never shows a name the program only claimed as its destination.

**M3-04 Policy in demo mode.** **Startable now** once M3-01 and M3-03 are merged. `SightDemo` serves the sample day's mode and scopes, the review queue of three (design-outcome §10), the 09:40 hold with its signals, and a verdict for each connection, and reports `canEnforce` on fixtures only. Nothing in it reads the Mac (architecture §15.1).
Refs: OSS-2; architecture §15.1; copy guide §5, §8; `../decisions.md` #18 c. Done when: a test checks the fixtures against the copy guide's hold and status words; the held upload no longer reads 0 sent (M3-03); every record passes `contradictions(in:)`; `Scripts/check-imports.swift` still passes.
Review: lead.
Open: the frames disagree on Codex's and Cursor's scopes (B6, C4 and C5 against B14 and F6; design-outcome §12); one is chosen before the fixtures are written.

**M3-05 Replay-test harness.** **Startable now** on synthetic recordings once M3-02 is merged. A test target that runs recorded flow logs through the evaluator and counts Holds and Notes per actor per day against the targets, so that every change of a threshold is a reviewed change of a test. Recordings build on records that already code (`ProcessSnapshot`, `ObservedConnection`).
Refs: policy-engine §4, §10; PRD §10; roadmap §2, R4. Done when: the synthetic recordings replay to a stated count of Holds and Notes, and a threshold change that moves a count fails until the expected figures are updated.
Waits on: M3-02. Tuning needs real agent sessions recorded by a person on real installs (a human gate, as for M2-03), and recordings from the filter (M2-01) for the name and upload signals, which first-tier recordings cannot carry (spike S7 §7). Review: lead.
Rules: real recordings hold host and project names and are never committed (hard rule 10); committed ones are synthetic, on reserved names.
Open: no target for Notes is defined (PRD §10 sets one for holds only), though the exit asks for both. Where real recordings are kept, and who runs them.

**M3-06 Reasons in words.** A sentence for every reason code and every signal (policy-engine §4's sentences), and the 16× detail of a decision, composed in `SightExplain` from templates in the copy guide's voice.
Refs: SCP-5, EXP-1, EXP-2; copy guide §3, §5. Done when: a test fails if a reason code or a signal has no sentence; a golden file reproduces the hold's signals (copy guide §8) and the held and stopped lines of §3 character for character; observed names go through `displayText`.
Waits on: M2-10, M3-02. Review: lead.
Open: the copy guide has no words for policy shown without enforcement (architecture §16.4) beyond F6's "Not in effect".
From the policy model (`../decisions.md` #50): under a scope that lets new destinations through, a Never entry on a name does not stop a program that avoids the name (policy-engine §3.1), and no words may suggest that it does.

**M3-07 Policy storage.** The `scope`, `scope_entry`, `rule` and `review_item` tables of architecture §8, with grants and the mode, in `SightStore`, and the verdict, rule and signals on each flow row. Every change of a scope, a rule, the mode or the filter's state writes a timeline event the person will see (security-privacy §2). Scopes and rules are also written to a JSON file on every change (architecture §8).
Refs: architecture §8; security-privacy §1, §2, §4. Done when: migration tests from the schema before; each kind of change writes one event; the JSON file follows every change and a damaged database can be rebuilt from it; all SQL is fixed text (`Scripts/check-sql.swift`).
Waits on: M2-07, which adds the flow tables in the same package and migrations. Plan mode first (database schema). Review: full.
Open: the database and the JSON file are in the person's folder, where any program the person runs can write them, while security-privacy §2 says policy changes only through the signed app. How the app tells its own changes from another program's, and whether the JSON file is ever read back without the person seeing what it changes, is for the plan.

**M3-08 Scopes, review and the scope editor.** Two pull requests, built in demo mode.
(a) B14 with F6's states: the three mode tiles, with an explicit yes before Guard (SCP-1); Review, only when not empty, with cards grouped by actor, batch actions with no primary button, and the Undo bar; "What each agent may reach"; Rules, collapsed. The sidebar's Scopes count shows only while review items wait. The policy actions other screens lead to are wired here: Add to scope and Stop in B4's detail strip, Edit on B7's scope card.
(b) B15 as a full pane: May reach as a list by category with switches and "Add a service or address"; Always ask and Never; the preset and On something new, each with its sentence; "Would this be allowed?" with an answer in words and its reason; change history with Undo on the latest. Changes apply at once.
Refs: SCP-1 to SCP-3, SCP-6, SCP-10; B4, B7, B14, B15, F6; copy guide §5. Done when: each matches its frame in light and dark, with F6's six states; VoiceOver reads each card, action and switch; the try-it answer equals the evaluator's for a table of cases, because it calls it; typed text is parsed by M3-01's model and never made into a pattern; with `canEnforce` false the scopes read "Not in effect" (F6).
Waits on: M1-13 (the window), M3-03, M3-04; (b) also M3-02. Review: lead.
Open: B14's rules are "the same scopes as a rule table", while SCP-10 and policy-engine §2 describe rules the person writes. B15 says programs on this Mac are left off the list because they never leave it, which depends on whether the filter sees loopback (architecture §13.1, **Verify** in S1).
From the owner (`../decisions.md` #51): Assistant bot is one of the presets B15 offers, which the frame does not draw (for design); the one-hour grant is offered in B4's detail strip and on the review cards. "Documentation" is a category (#50 g). Lockdown's line in the copy guide says more than Lockdown does (copy guide §5).

**M3-09 Classic rules, import and export.** Writing a classic rule (actor or app, host, domain or address, port, direction); export of rules and scopes to a JSON file with a documented, versioned schema; import of such a file, which is untrusted input: size-capped, checked against the schema, and refused whole at an unknown version.
Refs: SCP-10, SCP-12, security-privacy §5.1. Done when: export then import gives the same policy; seeded random and malformed files never crash the import and change nothing; an import writes its timeline events (M3-07).
Waits on: M3-07, M3-08; design, since no artboard draws writing a rule, import or export (roadmap §2). Review: full (it writes policy).
Open: whether an import applies at once or as a proposal the person confirms, as scope files from a repository will (SCP-14, security-privacy §2).

**M3-10 Hold prompt.** C1, sentence first: a non-activating panel 440 wide under the menu bar item, on a solid surface; the strip with the countdown, shown once; Who; the sentence; Where; up to three signals, strongest first; the three choices, each with its consequence; "Add to scope…", Pause and "Show details" (a compact B10). It never takes keyboard focus and has no default button and no Return binding (`.claude/rules/ui.md`); it looks like Sight, never like a macOS prompt.
Refs: SCP-7; C1; copy guide §5, §8; security-privacy §2. Done when: matches C1 in light and dark; typing in another app while it shows answers nothing; VoiceOver reads the sentence, the countdown and each choice with its consequence; joined, queued and timed-out holds show as M3-03 says.
Waits on: M1-10 (the status item it hangs from), M3-03, M3-04, M3-06. Review: full, because the panel is what an agent would try to answer for the person.
**Verify** on the test Mac: whether a process with Accessibility permission can click a choice; record what is found (security-privacy §2).
Open: policy-engine §6 has the prompt say "The program may give up and retry"; C1 and the copy guide do not.
Decided (`../decisions.md` #50, #51): the prompt keeps its three choices, and never shows a name the program only claimed as the destination.

**M3-11 Glance, Now and the meter with controls.** Two pull requests.
(a) The mode pill, which switches modes from the menu bar (SCP-1), and "Pause agents", in the places `../engineering/views.md` keeps for them; Glance's Needs you region with the compact hold card (A4); paused and protection off (A6); Now with a hold (B2).
(b) The meter states of BAR-5 that M1-10 does not draw, as A1's fused signal in the bottom-right four cells: needs review, held, stopped (for 10 seconds, then review waiting), paused, and protection off as one slash across the mark. Held pulses once; Reduce Motion cuts.
Refs: BAR-3, BAR-5, SCP-1, SCP-9; A1, A3, A4, A6, B2; spike S5. Done when: each matches its frame in light and dark; the Needs you region does not exist when empty; snapshot tests cover each meter state at 1× and 2× on light, dark and tinted bars, each told apart without color; VoiceOver names the state.
Waits on: M1-10, M2-14 (A3 complete and B1), M3-03, M3-04; for (b), the owner's open questions of `../decisions.md` #19 (color in the bar, how the pause is drawn, how paused cells are marked). Review: lead.
Open: B2's hold card keeps the header of the layout C1 did not choose (design-outcome §12). SCP-11 asks for one visible control that turns filtering off; no frame draws it outside C6.

**M3-12 Notifications, digest and their settings.** Three pull requests.
(a) C2's three kinds with the copy guide's text: Needs you, one at a time, through a Focus unless the person turns that off; heads-ups, grouped and held back during a Focus and quiet hours; the digest. Only the hold's banner has actions, "Keep stopped" and "Review". Settings E3. Permission is asked the first time a notification would be sent.
(b) The daily digest, C3: a 600 px note in the window with the date, the digest line, a paragraph per actor, New today and Stopped today, and Open review with its count; sent at the time set in E3.
(c) Settings E4: the modes as one-line rows; what happens when a hold times out; the learning period; whether Pause also freezes programs. Each change goes through M3-07.
Refs: EXP-4, SCP-1, SCP-7, SCP-9; C2, C3, E3, E4; copy guide §6, §10. Done when: no notification action can allow a connection; two holds at once give one Needs-you banner; heads-ups during quiet hours wait until they end; a golden file reproduces the digest from the demo day; each E4 control changes the compiled header or the hold defaults, and writes its timeline event; observed names go through `displayText`.
Waits on: M1-14 (notifications), M1-15 (Settings), M2-07, M2-10, M3-03, M3-07. Review: lead.
Open: a notification that comes through a Focus may need the time-sensitive notifications entitlement: **Verify**, and ask before adding it. The copy guide's only heads-up is about exposure (M5); the words for a Stop's quiet notice (policy-engine §1) are not written.

**M3-13 Learning period, summary and Guard.** In Watch, record which destinations each agent uses per project, with the verdict Guard would have given (policy-engine §2 step 4). At the end of the learning period (seven days by default, D4, E4) suggest Guard. On an explicit yes, each agent gets the Coding agent preset plus what it learned, shown for confirmation on one screen; nothing learned is added silently after that.
Refs: SCP-1, ONB-3; policy-engine §3; D4, E4. Done when: on fixtures, the summary lists per agent and project what was learned and what Guard would have held; no scope changes before the confirmation; afterwards a new destination never enters a scope by itself.
Waits on: M2-06, M2-07, M3-01, M3-07; design, since no artboard draws the summary or the suggestion. Review: full (it writes scopes).
Open: where the suggestion appears.

**M3-14 XPC for policy.** The calls of architecture §9 that M2-02 does not carry, in `SightIPC`: `setDecisionTable`, `setMode`, `resolveHold`, `setPaused` and `holdRequested`, with versioned payloads and M2-02's peer validation; `FlowStart` carries the verdict, reason code, rule and signals.
Refs: architecture §5.3, §9; security-privacy §5.4. Done when: every payload round-trips; an unknown version, an oversized table and a malformed payload are refused; `resolveHold` for a flow that is not held, or after its deadline, changes nothing; on the test Mac an unsigned client is refused.
Waits on: M2-02; the developer account and the test Mac for the signed checks. Plan mode first (XPC). Review: full.
From M3-01's second part (`../decisions.md` #66, policy-engine §8.4, §8.7): the connection carries the table version the filter reads, and the app sends a table in that version, or after an update every change, pauses included, is refused until the extension is replaced. The filter takes a table only if its generation is higher than the one it holds; the app keeps its counter across its own restarts, and the connection reports the generation the filter holds. The filter reads at most 4 MiB + 1 bytes and decodes off the flow path, with a budget of about 12 MB per decoded table and about 20 MB more for hostile input that passes the counts.

**M3-15 Decision table in the filter.** The filter takes the table over XPC, checks it, keeps it in its own data directory so it applies before login, and evaluates it in `handleNewFlow` through bounded actor and decision caches (architecture §5.1, §5.3). Still built with `SIGHT_WATCH_ONLY=1`: it records the verdict it would have given and passes everything.
Refs: architecture §5; policy-engine §8; NFR-3. Done when, on the test Mac: cached decisions take under 1 ms at the 99th percentile and allowed flows lose no measurable throughput; the table applies after a restart, before login; a malformed or unknown-version table is refused and the last good one kept; replacing the table never blocks `handleNewFlow`; the build still cannot return drop or pause.
Waits on: M2-01, M2-02, M3-02, M3-14, spike S1 (where the extension may write, architecture §13.4); the developer account and the test Mac. Plan mode first (network filter). Review: full, under the rules for privileged code in security-privacy §8.
Open: what the filter applies at start with no valid table. How the filter knows which project's scope applies to a session, since sessions are modeled in the app (architecture §3).
From M3-01's second part (`../decisions.md` #66): the app pushes the sessions it knows in the table, with their projects and enclosing sessions; a session the table does not hold follows policy-engine §8.2.

**M3-16 Enforcing builds.** `SIGHT_WATCH_ONLY` leaves the release configurations. The compile-time guarantee stays for every build that keeps it, and the filter's `canEnforce` follows the build.
Refs: architecture §5.5, §16.4; `../../HANDOFF.md` §2; hard rule 3. Done when: a test shows that a watch-only build cannot return drop or pause and an enforcing build can; `canEnforce` matches the build in both.
Waits on: M2's exit criteria and the owner's go at the M2 report, since the filter watches for a whole milestone first; M3-15. Plan mode first. Review: full.
Open: which configurations enforce, and how enforcement is tested on the test Mac before a release build exists.

**M3-17 Holds and mid-flow observation in the filter.** Two pull requests.
(a) Holds: the filter pauses a flow, sends `holdRequested` with actor, destination, signals and deadline, keeps active holds, applies `resolveHold`, and applies the timeout default at the deadline, or at once when the app is not connected.
(b) Mid-flow: for autonomous actors in Guard and Lockdown, a Pass or Note at flow start is a data verdict with a peek window, called again after a set number of outbound bytes, and can let more through, hold or stop. Person-driven apps are allowed outright. If the cost is too high for large downloads, outbound only (R6).
Refs: SCP-7; policy-engine §5, §6, §10; architecture §5.1, §5.3, §5.4. Done when, on the test Mac: hold then allow, hold then timeout and a filter restart with holds pending each end as M3-03 says; no hold lasts past 60 seconds from its pause; a held flow does not set off the two-second watchdog of architecture §5.4; the upload signal fires during a flow; the throughput cost is recorded against spike S1's budget.
Waits on: M3-03, M3-14, M3-15, M3-16, spike S1's measurement of data verdicts. Plan mode first. Review: full.
Rules: no I/O and no awaits in the data callbacks either; deadlines run outside the hot path.
Open: the outbound step; whether the bytes a held upload attempted can be known (M3-03).

**M3-18 Pause, freeze and the paused view.** Two pull requests.
(a) Pause: an actor, or all agents, in one click; new flows stop, observed flows stop at their next callback; no confirmation; Resume is one click; the paused state survives a restart and shows in the menu bar until cleared (policy-engine §7).
(b) C4 and freeze: the Agents view while paused, with its banner, "Also freeze their programs" (off by default), a Resume per row (`../decisions.md` #6 d), and a possible agent, apps and macOS "Not paused". Freeze suspends the person's own processes in the session from the app; other accounts' only through the helper (M4-07).
Refs: SCP-9; policy-engine §2, §7, §10; A6, C4; copy guide §5. Done when: on the test Mac, pause during an upload stops it, and the paused state survives a restart of the app and of the Mac; freeze and resume act only on processes whose key (pid and start time) is still in the session, never on a pid alone, with tests on a fake process table for one that exited and one whose pid was reused; C4 matches its frame.
Waits on: (a) M3-14, M3-15, M3-17; (b) M2-06, M2-12 (B6, whose rows C4 reuses) and (a). Plan mode first for (a). Review: full.
Open: a pid can be reused between the check of its start time and the signal; the plan states that window. Whether Pause or freeze is offered when `canEnforce` is false.

**M3-19 Integration and exit.** The integration cases of policy-engine §10 in `Tests/Integration/` on the test Mac, and the exit of roadmap §2: replay tests inside the targets (M3-05), the integration suite green, the crash-loop breaker demonstrated (M2-16).
Refs: roadmap §2, §4; policy-engine §10; NFR-3, NFR-4. Done when: each passes and its figures are in `../engineering/measurements.md`.
Waits on: the tickets above; the test Mac and a person to approve the extension; the usability sessions planned after M3 (roadmap §4). Review: lead.

**M3-20 Known history under a nested public suffix.** A registrable domain with a public suffix beneath it (`amazonaws.com`, above `s3.amazonaws.com`) is stored in the table's history as a record that covers every name under it, so it also covers names under that suffix, which are other customers'. Store the exact host for such a domain; nothing walks up from an exact host. A compiler change only: the form allows it with no version 2 (`../decisions.md` #66).
Refs: policy-engine §8.2, §8.7; M3-01, M2-09. Done when: a name whose registrable domain has a public suffix beneath it is held as that exact host, a known `amazonaws.com` covers no name under `s3.amazonaws.com`, and the golden file is unchanged.
Waits on: M2-24, since it is the second caller of the suffix list's query that M2-09's reader uses. Review: full.

**M3-21 The decoder's string pool as one run of bytes.** A valid table whose every string is referred to costs about 20 MB above its own size to decode, since each string is an allocation of its own (policy-engine §8.5). Hold the pool as one run of bytes with offsets. A change to the decoder's records, not to the form.
Refs: policy-engine §8.4, §8.5; M3-15. Done when: that table decodes within a stated figure above its size, recorded in policy-engine §8.5, and every decoder test and the golden file still pass.
Waits on: nothing. Review: full (parser).

**M3-22 The compiler fed from the knowledge base.** The compiler was built against a stand-in for the knowledge base; this ticket feeds it the real one (M2-09). Categories and services expand only through `scopeDomains(in:)`, which gives services' own domains, never shared ones, and nothing while the suffix list is not checked. A service's domain also covers another service's nested or shared domain beneath it: an entry that lets flows through is compiled with longest-match carve-outs, while an entry that stops covers everything beneath. `ServiceKey` comes from the knowledge base's key, every `CategoryKey` is covered, and "this Mac" is decided by address only.
Refs: policy-engine §8; `../engineering/destinations.md`; M3-01, M2-09. Done when: the property test that a compiled class equals the knowledge base's lookup passes with a nested own domain and a shared domain beneath a service's domain; a test runs over `CategoryKey.allCases`.
Waits on: nothing. Review: full.

## M4 — Inspect

Connection inspector, scoped capture, decoders, the filter language and pcapng export. Refs for the whole milestone: architecture §10, INS-1 to INS-8.

**Order.** Tickets marked **Startable now** need nothing from Apple, nothing from the filter and nothing from spike S3: the capture file format, the decoders over byte fixtures, the filter language and demo data. The helper and the capture engine wait on spike S3 (M0-10), which has no report yet; nothing that depends on an open spike starts early (`../decisions.md` #24).

**For every ticket.** Packet bytes, capture files, and the host names and certificate fields inside them are untrusted input (hard rule 4, NFR-10): parsers check every length before reading, never trap on input and cap what they keep. Decoders and the capture format are written from RFCs and published specifications, never from Wireshark's source or any other GPL project's (hard rule 14). Where the outline asked for fuzz targets, the check is a seeded random test that runs with every test run and names its seed when it fails, with no fuzzing toolchain (`../decisions.md` #54, security-privacy §5 item 7). The helper is our code only (hard rule 9). A recording is always visible and never captures what a person types, sees or says (hard rule 11). No text says a recording sees everything: encrypted content stays unreadable, and B11 says so (hard rule 12). Plan mode and review as in M3.

Exit criteria (roadmap §2): a capture of the traffic lab opens in Wireshark with process names; the decoders tested for the agreed time with no crashes. M4-10 runs them.

**M4-01 pcapng writer and reader.** **Startable now.** In `SightCapture`, from the pcapng specification published through the IETF: section header, interface description and enhanced packet blocks with their options, in either byte order, with the per-packet process information INS-7 asks for. The reader checks every length against what is left before reading and keeps at most a stated amount in memory.
Refs: INS-7; architecture §10; security-privacy §5.7. Done when: write then read gives the same packets and options; seeded random and truncated files, and lengths that point past the end or disagree, never crash and never read out of bounds; a file the writer makes opens in Wireshark without a warning (a person checks).
Waits on: nothing. Review: full (parser).
State (`../decisions.md` #55): done (architecture §10.1). Still for a person: open the sample files in Wireshark 4.6 (`SIGHT_PCAPNG_SAMPLES=<folder> swift test --package-path Packages/SightCapture --filter PcapngSampleFileTests` writes them) and check that each opens with no warning and a clean Expert Information, that both interfaces are named, and that each packet shows its direction, process number, comment and custom option.
The question of which published specification defines the process information Wireshark 4.6 reads from macOS captures (landscape §1) is ruled (#55): the draft defines process numbers only, and they are all M4-01 writes. Process names are decided with spike S3 and M4-08; Wireshark's source is never read (hard rule 14).

**M4-02 Decoders and conversations.** In `SightCapture`, each from its RFC, into one tree of layers whose fields carry their byte ranges, for B11's Layers and Bytes. A malformed layer shows as malformed with its bytes, and decoding stops there. Four pull requests:
(a) **Startable now.** Ethernet, ARP, IPv4, IPv6 with its extension headers, ICMP for both, TCP and UDP.
(b) DNS and mDNS, DHCP, the TLS handshake and HTTP/1.1 in clear text. DNS and the TLS ClientHello reuse M2-08's parsers in `SightNet` rather than adding second ones; DHCP and HTTP/1.1 are **startable now**.
(c) P1: the QUIC Initial packet, whose protection uses keys anyone can derive (RFC 9001), with the system's cryptography only.
(d) P1, **startable now** after (a): following a TCP conversation in clear text, with reordered, repeated and overlapping segments handled by one stated rule, in bounded memory.
Refs: INS-3 to INS-5; M2-08. Done when: byte fixtures built in the tests on documentation addresses (RFC 5737, RFC 3849) decode to their expected trees; the sample packets of RFC 9001 Appendix A decode to their published values; seeded random bytes never crash and never yield a field outside the packet; DNS compression loops and IPv6 extension chains stop at stated limits; HTTP headers and reassembled streams are capped.
Waits on: M2-08 for DNS, the ClientHello and (c). Review: full (parsers).
From M4-01 (`../decisions.md` #55), for the first pull request in `SightCapture`: make the reader's memory test by construction watertight, with a check of how much the heap grows during each block, and win back the speed at reading tiny blocks that its last round lost.
Open: in TLS 1.3 the server's certificate and the chosen ALPN are encrypted (RFC 8446 §4.3.1, §4.4.2), so a capture shows them only for TLS 1.2 and earlier, while INS-1 and the B10 frame show a certificate for TLS 1.3. HTTP/1.1 in clear text can carry credentials in headers such as `Authorization` and `Cookie`; whether Layers shows those values is a question against hard rule 5, for the owner. Which link-layer headers a capture carries (PKTAP, loopback, tunnels) depends on spike S3. No artboard shows a followed conversation.

**M4-03 Filter language.** **Startable now.** In `SightCapture`, one language for connections (B5) and packets (B11): plain chips and the expert syntax of INS-6, parsed into a value that prints back, evaluates against a connection record or a decoded packet, gives a match count, and turns into a capture scope ("Record these connections", B5, X4). "Copy as filter" builds a filter from an observed value through the same type, quoted so that a host name can never add syntax. Wildcards are matched by our own code, never by building a regular expression (hard rule 4).
Refs: INS-6; B5, B11, X4. Done when: table tests cover every key and operator; printing then parsing gives the same filter; seeded random input never crashes the parser and gets an error with its position; a filter copied from any observed name, quotes, spaces, colons and control characters included, matches exactly that name.
Waits on: nothing. Review: full (parser).
Open: the examples disagree (INS-6 writes `dir:out bytes>1MB`; B5 writes `sent:>1MB` and adds `verdict:`, `version:` and `tls:`; B11 joins terms with `or`); the plan settles one grammar, for the lead.

**M4-04 Capture in demo mode and packet explanations.** Two pull requests.
(a) **Startable now** once M4-01 and M4-02 (a) are merged: `SightDemo` serves a recording made in Swift from copy guide §8's packet list, as pcapng bytes, so B11 runs with no helper.
(b) The Explain line for each packet (INS-3), composed in `SightExplain` from the decoded layers.
Refs: OSS-2, INS-3; B11; copy guide §8; architecture §15.1. Done when: a test checks the demo list's times, directions, addresses and lengths against the guide's packet table, and its protocols once M4-02 (b) is merged; a golden file reproduces its Explain column; every decoder's top layer has a line; observed names go through `displayText`.
Waits on: (b) M2-10, M4-02 (b). Review: lead.
Open: the copy guide has sample Explain lines but no patterns; they are written into the guide first.

**M4-05 Capture view and filter bar.** Two pull requests, in demo mode.
(a) B11: the toolbar with the scope chip, the recording state and "Stop recording"; the capture filter bar with the packet count, size against the cap, Export and Open in Wireshark; Packets, Layers with "What is this?", and Bytes in hex and ASCII with the selected field highlighted; the list follows the newest packet until one is selected; "Recording shows what was sent. Encrypted data stays unreadable."
(b) The expert syntax in B5 and B11: completion for the known keys, a live match count, Return applies it (X4), and "Copy as filter".
Refs: INS-2, INS-3, INS-6, INS-8; B5, B11, X4. Done when: each matches its frame; VoiceOver reads a packet row and a field; a recording at its size cap scrolls without loading every packet; a filter that does not parse says where, in words.
Waits on: M1-13, M2-11 (B5), M4-03, M4-04. Review: lead.
From M4-01 (`../decisions.md` #55): a text value is decoded only for rows on screen; the view shows the counts of blocks skipped, sections that could not be read with a warning that another tool may show other packets, where and why reading stopped, and a text value's flags (cut, mended, bytes not shown).

**M4-06 Connection inspector: how and decision.** The B10 sections M2-13 leaves out: How (transport, TLS version, ALPN, certificate issuer and validity where they can be seen, or "name hidden" with its explanation), packets in How much, Decision (the verdict, the scope and rule that decided, the signals strongest first with their strength in words), and the actions Add to scope, Record this connection and Copy as filter. Each field's "?" explains it.
Refs: INS-1, SCP-5; B10. Done when: matches B10 with screen-spec's departures (words, never weights); a field that cannot be seen says so instead of being empty; nothing claims to show what was said.
Waits on: M2-13, M3-06, M4-02 (b), M4-03; live data on M4-08. Review: lead.
Open: TLS 1.3, under M4-02. What is known at hold time (M3-03) decides what B10 shows for a held connection.

**M4-07 Helper daemon and its install flow.** Two pull requests.
(a) The root helper in `Helper/`, registered with `SMAppService`, linking only the project's own packages, with `HelperControl` over XPC, peer validation and versioned payloads (architecture §9). It does only what spike S3 gives it, and runs only on demand.
(b) D7, shown on the first capture and never in first run, and E6's Recording helper row with Remove (ONB-4).
Refs: ONB-4; D7, E6; architecture §1, §9, §10; security-privacy §5.3, §5.4, §8. Done when, on the test Mac: it installs from D7 and removes cleanly from E6; an unsigned client is refused; it holds no listening socket and opens no file outside its own data directory and the capture output; "Not now" leaves capture unavailable and says so; D7 never imitates a macOS prompt.
Waits on: spike S3 (M0-10), which decides whether capture needs a helper at all; M1-15, M2-02; the developer account; the test Mac and a person to approve it. Plan mode first (XPC, privileged code). Review: full.
Carried: from M1-08 (`../decisions.md` #33 b), the per-process reader's protocol becomes public when the helper needs it, so lists can cover all processes; freezing other accounts' processes (M3-18).
Open: spike S2 §9 drops sensors from the helper, while architecture §1 and §9 still list `readSensors`. Whether widening per-process lists is part of M4; the outline does not name it. D7 says macOS asks for a password: **Verify** what macOS shows for an `SMAppService` daemon, and match the copy to it.

**M4-08 Capture engine.** On-demand capture on spike S3's path, scoped to an actor, a session, a destination or one connection, with the process set kept current as the session starts children (`updateProcessSet`). Packets outside the scope are never written. Time and size caps are enforced by the engine itself. Output is pcapng with process information (M4-01).
Refs: INS-2, INS-7, INS-8; architecture §9, §10. Done when, on the test Mac: a capture of a traffic-lab session holds its packets and no other program's; it stops at its caps; it stops when the app's connection to it ends, so no recording runs without its indicator (security-privacy §9); its cost is measured.
Waits on: spike S3; M4-01; M4-07 for path A, or M3-15 for path B; the developer account and the test Mac. Plan mode first. Review: full.
From M4-01 (`../decisions.md` #55): a capture Sight makes relies on none of the reader's leniencies, writes text only through `PcapngText` made from an `ObservedString`, and writes values not to copy only in new files. It carries process numbers only until process names are decided here, with spike S3: first, Apple's own blocks passed through unchanged when a capture comes from Apple's `tcpdump`; then a layout learned from bytes observed on the test Mac; then documentation on tcpdump.org.
Open: packets a child sends before `updateProcessSet` arrives (**Verify**). Code running as root must not open a path in a folder the person's programs can write; whether the app opens the file and hands it over, or the engine streams packets to the app, is for the plan. Whether a recording may be scoped to a browser or another person-driven app, given hard rule 11, is the owner's decision.

**M4-09 Recordings: storage, limits and the indicator.** Two pull requests.
(a) The `capture` table (architecture §8), files only under the app's data folder, the limits of E6 (as drawn, 100 MB or 10 minutes; the defaults are set in the build), "Keep recordings for" in E5 (seven days by default), and deletion that really deletes.
(b) A dot beside the meter while any recording runs (A1, template color; D7), and B11's recording state, following the engine's own state rather than the app's last request; no setting hides it.
Refs: INS-8, NFR-5; A1, B11, D7, E5, E6; architecture §8, §10; security-privacy §4, §9. Done when: on a manual clock, a recording past its retention is gone from disk and from the table at the next daily run; Delete removes the file; nothing is written outside the data folder; snapshot tests show the dot at 1× and 2× on light, dark and tinted bars, and a test drives the engine's state and the dot follows it.
Waits on: (a) M2-07 and M3-07 (the same package and migrations), M4-01; (b) M1-10, with M4-04 standing in until M4-08 exists. Plan mode first for (a) (schema). Review: full, because a recording that does not show would break hard rule 11.

**M4-10 Export, Open in Wireshark, and exit.** Export a recording as pcapng with per-packet process information; "Open in Wireshark" when it is installed, found through the system by an identifier confirmed on a real install, never guessed; nothing leaves the Mac. Then the M4 exit of roadmap §2.
Refs: INS-7; B11, E5; roadmap §2. Done when, on the test Mac: a capture of the traffic lab opens in Wireshark with process names; the parsers' seeded random tests run for the agreed time with no crash; figures are in `../engineering/measurements.md`; without Wireshark the button is not shown.
Waits on: M4-01, M4-05, M4-08; the test Mac. Review: lead.
Open: the time budget for those tests is not agreed.
From M4-01 (`../decisions.md` #55): an export keeps a statistics or simple packet block only once its interfaces are checked.

**M4-11 Simple and obsolete packet blocks.** The reader skips and counts simple packet blocks and the obsolete packet block, so the packets they hold do not show (architecture §10.1). Read them, under the reader's rules.
Refs: INS-7, architecture §10.1, `../decisions.md` #55. Review: full (parser).

## M5 — Access and permission watch (outline)

Keys inventory, metadata only, with a test that proves no value is retained · connected tools from observation and consented configuration · exposure B12 and B13 · startup items with change detection · Reach card · if entitled: Endpoint Security extension, exact lineage, sensitive-read events, the read-then-send signal, the Files lane, D8 · permission watch per the S6 report: grants timeline, files after the grant, microphone and camera use, inherited access, reach and talk, unused grants, and the coverage table · permission detail B18.
Refs: ACC-1 to ACC-7, PER-1 to PER-8, actors-and-agents §7, architecture §14.

## M6 — Release (outline)

Performance and energy audit · accessibility audit · Liquid Glass extremes and Increase Contrast · strings externalized and long-text check · Sparkle updates · registry and knowledge-base update channel with signing · in-app uninstall · help pages, including the limits page from security-privacy §3 · security review and extended fuzzing · compatibility matrix with other filters and VPNs · release pipeline: CI build from a tag, signing, notarization, checksums and build provenance · contributor experience check: a stranger builds from a clean clone · going-public checklist, if the repository is not already open.
Refs: NFR-1 to NFR-10, ONB-5, ONB-6, OSS-1, OSS-5, open-source.md §10 and §14.
From the signed data files (`../decisions.md` #49, #56; architecture §11.1): the release key is made with a standard RFC 8032 tool, and its raw 32-byte public key is compiled into a slot; a test verifies a committed message and its signature made with the release key, both public, so that a mistyped or wrong key fails; no placeholder ever sits in a slot, and the second slot is used only while a key is rotated. The record of data files used is kept where other programs cannot change it. Settings (E6) takes the registry's words from the chooser's outcome, never from the empty matcher's date, and shows the older `updated` day of the two data files. **Verify** on the test Mac: how CryptoKit on macOS 26 treats weak keys, and that its Unicode tables reach version 15.0.
