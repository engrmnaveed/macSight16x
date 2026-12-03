# 16x Sight — roadmap and plan

How the product in `../product/PRD.md` gets built, in what order, and where a human has to step in. Tickets are in `backlog.md`.

## 1. Approach

- **Useful from the first milestone.** M1 ships a real menu bar monitor that needs no permissions. Each later milestone adds one capability end to end, from collection to screen.
- **Riskiest things first.** Seven short spikes in M0 answer the questions that could change the architecture, before any of it is built on.
- **Watch before control.** The filter observes for a whole milestone (M2) before it is allowed to stop anything (M3). Recorded sessions from M2 become the test data for M3's thresholds.
- **Design first.** The owner has chosen to complete the design pass in Claude Design (playbook P0 to P15 in `../design/claude-design-guide.md`) before feature work starts, so every UI ticket has an approved artboard to build from. Work that does not depend on screens (the entitlement request, the spikes, the project skeleton) can run alongside it.

- **Open by default.** The repository is expected to become public at the end of M1. From the first commit, everything is written as if a stranger will read it (`../product/open-source.md`).

## 2. Milestones

Estimates assume one senior engineer directing Claude Code full time and one person on design and review. They are planning figures. Re-baseline after the spikes.

| | Milestone | Outcome | Exit criteria | Estimate |
|---|---|---|---|---|
| **M0** | Foundations | Repo, project generation, CI, token pipeline, open-source scaffolding, demo mode, spikes done | Spike reports written; go or change decisions recorded; ES entitlement request filed; packages build and test with no Apple account | 1–2 weeks |
| **M1** | Vitals (Alpha) | Menu bar meter, Glance, metric dropdowns, System section, alerts; public README and build guide | VIT-1 to VIT-9 at their priorities; NFR-1 and NFR-2 measured and met; works with no permissions; going-public checklist passed if the owner has chosen to open here | 3 weeks |
| **M2** | See (Beta 1) | Network visibility in watch-only mode, actors and sessions, Activity, Agents, Network at 1× and 4×, basic 16× table | Every flow in the traffic lab attributed to the right session; one-hour soak clean; sentences match the copy guide; filter cannot drop (compile-time) | 4 weeks |
| **M3** | Control (Beta 2) | Scopes, modes, review, hold, pause, digest | Replay tests inside the hold and note targets; integration suite green on the test Mac; crash-loop breaker demonstrated | 4 weeks |
| **M4** | Inspect | Connection inspector, scoped capture, decoders, filter language, pcapng export | A capture of the traffic lab opens in Wireshark with process names; decoders fuzzed for the agreed time with no crashes | 4 weeks |
| **M5** | Access and permission watch | Ledger: keys, connected tools, exposure, startup items. Permission watch: grants, observed use, coverage, unused grants, if the entitlement has arrived | Ledger correct on three differently configured Macs; no secret value in the database, logs or memory dumps (tested); coverage table matches what S6 found | 3–4 weeks |
| **M6** | Release | Hardening, updates, uninstall, help, release provenance | NFR-1 to NFR-10 verified; notarized build installs and uninstalls cleanly on macOS 26 and 27; a stranger can build from a clean clone | 3 weeks |

Rough calendar: Alpha about one month in, Beta 1 at two, Beta 2 at three, 1.0 at five to six. M5's file insights can slip to a point release without holding 1.0 if Apple's entitlement is late.

Design: the whole playbook (P0 to P15) runs before M1's UI tickets, and its time is not included in the estimates above. The design phase closes when `HANDOFF.md` §4 is filled in and the owner has approved the artboards. If a spike later changes what a screen can show, the affected artboards go back through design before their tickets start.

## 3. Spikes (M0)

Each produces a short report in `docs/engineering/spikes/` that answers its questions with evidence and ends with "keep the plan" or "change this".

| | Question | Why it matters | Time box |
|---|---|---|---|
| **S1** | Content filter end to end on macOS 26 and 27 in watch-only mode. Activation experience. Is the audit token present for all flows (browsers, helpers)? Host name coverage. Are loopback flows seen? Do flow reports give byte counts? Cost of data verdicts on throughput. What exactly happens on crash and hang. Coexistence with another content filter. Sandbox requirement and where the extension may write | The whole product stands on this | 4 days |
| **S2** | Which temperatures, fan speeds, power and GPU figures can be read without root on current Apple silicon, per chip generation we can test | Decides VIT-6 and VIT-7 scope and whether the helper is needed earlier | 2 days |
| **S3** | Capture path A (helper, BPF, `pktap`) against path B (packet-level filter). Can A be done without private headers? Is per-process filtering in the helper practical? | Decides M4's architecture | 2 days |
| **S4** | Endpoint Security: file the entitlement request on day one. In parallel, evaluate `eslogger` as an interim source and whether it is acceptable to ship | Longest external lead time | 1 day plus waiting |
| **S5** | The 16-cell meter at true size on macOS 27 menu bars (light, dark, tinted, overflow behavior). CPU and energy cost of a one-second redraw | The signature element has to be legible and cheap | 1 day |
| **S7** | Observation without entitlements. With no developer account and nothing granted by Apple: which connections can be listed per process, with which details (remote address, host name, byte counts) and at what cost? Which permission grants, startup items and listening sockets can be read, and what does each need from the person (nothing, or Full Disk Access)? What is missed compared with the content filter | Decides what the product can show before a developer account exists, and the shape of the provider seam the gated capabilities plug into | 2 days |
| **S6** | Permission watch. Which permission changes does Endpoint Security report, and what does it miss? Can grants that existed before install be read? Can microphone, camera and screen-capture use be attributed to an app? How do programs inherit permissions from the app that started them? Run with `eslogger` until the entitlement arrives | Decides how much of PER-1 to PER-8 is real, and what the coverage table says | 2 days |

## 4. Human gates

Things Claude Code cannot do. Plan around them; do not let a ticket block silently on one.

| Gate | Who | When |
|---|---|---|
| Apple Developer Program membership, team ID, bundle identifiers | Owner | Before M0-01 |
| Enable Network Extension and System Extension capabilities on the App IDs; create Developer ID certificates and profiles | Owner | Before S1 |
| File the Endpoint Security entitlement request, with a written justification | Owner | M0, day one |
| A dedicated test Mac or macOS virtual machine for anything involving the filter | Owner | Before S1 |
| Approving the system extension, the filter and the helper in System Settings during testing | Whoever is at the test Mac | Every clean install |
| Collecting real fingerprints of installed agents with the probe tool | Engineer | M2-03 |
| Signing keys for app updates and registry files, kept outside the repository | Owner | Before M6 |
| Notarization credentials | Owner | Before M6 |
| Have the name checked for trademark conflicts; give the legal name of the copyright holder | Owner | Before the repository opens |
| GitHub organization, security and conduct contact addresses, funding channel | Owner | Before the repository opens |
| Remaining decisions in PRD §12 | Owner | Before M3 |
| Usability sessions with non-technical participants (the five-second and Owner tests) | Design | After M2 and after M3 |

## 5. Working with Claude Code

- **One ticket at a time**, taken from `backlog.md` in order unless told otherwise. Start in plan mode for any ticket that touches the filter, the policy evaluator or the database schema, and have the plan reviewed before code is written.
- **Tests come with the code.** Model packages are developed test-first with `swift test`. A ticket is not done without the acceptance checks in its entry.
- **Never test the filter on the development machine.** Build there; install and run on the test Mac.
- **Stop and ask** when a ticket would need a human gate, a new third-party dependency, a new entitlement, or a change to a requirement.
- **Spike reports and decisions are written down** in `docs/engineering/` as part of the ticket that produced them.
- **Write for the public.** Code comments, commit messages and docs are read by strangers once the repository opens. No private notes, no secrets, nothing that only makes sense inside this pack.
- **UI tickets name their artboards.** Build natively from the Claude Design frames and notes; compare at the same size in light and dark before closing.

## 6. Risks

| # | Risk | Likelihood | Impact | Response |
|---|---|---|---|---|
| R1 | The filter makes the network unreliable (crash, hang, slow verdicts) | Medium | Severe | Minimal filter code; watch-only for a full milestone; watchdog; crash-loop breaker; soak tests; dedicated test Mac |
| R2 | Endpoint Security entitlement is slow or refused | High | High | File immediately, stating the open-source, public-interest case. The permission watch, file insights and exact lineage depend on it. They are P1 so that 1.0 can ship without them, but the vision is incomplete until it arrives. Evaluate `eslogger` as an interim |
| R3 | Undocumented sensor interfaces change or are missing on new chips | Medium | Low | Capability detection; each source isolated; tiles disappear cleanly. Being open source means people on new hardware can report and fix sources quickly |
| R4 | Too many holds or notes: people turn Guard off | Medium | High | Thresholds tuned on recorded sessions; targets in PRD §10 are release criteria; learning period seeds scopes |
| R5 | Attribution gaps (missing audit tokens, proxies, containers) | Medium | Medium | Measure in S1; show "unattributed" as such; never guess an actor |
| R6 | Performance overhead on large transfers from mid-flow observation | Medium | Medium | Measure in S1; fall back to outbound-only observation |
| R7 | Competitors ship the same integration first | Medium | Medium | Lead with the two things that are hard to copy quickly: comprehension at 1× and actor-level sessions. Ship M1 and M2 early and learn from users |
| R8 | The product is itself attacked or distrusted | Low | Severe | Security rules in `security-privacy.md`; no telemetry; consider open-sourcing registry and knowledge base; disclosure policy before beta |
| R9 | Non-technical users still do not understand it | Medium | High | Usability sessions are gates, not nice-to-haves; copy guide is enforced in review |
| R10 | Name conflict | Low | Medium | "16x Sight" passed a quick search on 3 December 2026. Trademark check before public use. The name is a single constant in code |
| R11 | macOS 28 beta (June 2027) changes extension or menu bar behavior | Medium | Medium | Budget a week in summer 2027 for the beta cycle |
| R12 | Conflict with other filters or VPNs on users' machines | Medium | Medium | Test matrix in S1 and M6: Little Snitch, LuLu, a corporate filter, two common VPN clients |
| R13 | Impersonation: a fork or a look-alike download passes itself off as 16x Sight | Medium | Severe | Signed, notarized releases with published provenance; one official download location stated in the README; the name is not licensed to forks |
| R14 | A contribution weakens privileged code, poisons the registry or knowledge base, or brings in GPL-derived code | Medium | High | Two-maintainer review and a design discussion for privileged code; data contributions need evidence and are signed only at release; license check in review |
| R15 | Voluntary support brings in little | High | Low | Accepted. The plan does not depend on income |
| R16 | The product is repurposed to watch a person | Low | High | No capture of what a person types, sees or says; always visible in the menu bar; no remote reporting. Stated in the README |
