# 16x Sight — roadmap and plan

How the product in `../product/PRD.md` gets built, in what order, and where a human has to step in. Tickets are in `backlog.md`. Decisions referred to by number are in `../decisions.md`.

As of 24 December 2026 the design is finished, M1 and M2 are well under way, and M3 and M4 have started with work that needs nothing from Apple. No milestone is complete. The app builds and launches, and shows the menu bar meter, Glance with the dropdowns of its four tiles, and the main window with System, live for vitals or in demo mode (M1-10, M1-12, M1-13); in demo mode it also shows Activity's timeline (M2-11), the Agents list (M2-12) and the Network page (M2-13). The policy evaluator, the holds and the review queue are merged as models, and the hold prompt as a view; nothing in the app calls them yet (M3-02, M3-03, M3-10). Spike S1, the watch-only filter, has its report, from four sessions on the test Mac on macOS 27.2.1: keep the plan, with seven changes. Its ticket stays open, since macOS 26 has not been run (M0-03). Apple granted the Endpoint Security entitlement on 15 Dec 2026 (decision #78); everything of spike S6 up to its runbook is merged and has not run (M0-14). Spike S3's first sitting was held on 23 December 2026, and the second one's steps are merged (M0-10).

## 1. Approach

- **Useful from the first milestone.** M1 ships a real menu bar monitor that needs no permissions. Each later milestone adds one capability end to end, from collection to screen.
- **Riskiest things first.** Seven short spikes in M0 answer the questions that could change the architecture, before any of it is built on.
- **Watch before control.** The filter observes for a whole milestone (M2) before it is allowed to stop anything (M3). Recorded sessions from M2 become the test data for M3's thresholds.
- **Design first.** The owner chose to complete the design pass in Claude Design (playbook P0 to P15 in `../design/claude-design-guide.md`) before feature work, so every UI ticket has an approved artboard to build from. That pass closed on 3 December 2026 (decision #5). The final design is in `../design/handoff/`.
- **Nothing from Apple first.** What works without a paid developer account or an Apple-granted entitlement is built and shipped first. The network filter, Endpoint Security and the root helper sit behind a provider seam, so they can be added later without reshaping the app (decision #4). Spike S7 decides what M2 can show before a developer account exists.
- **Open by default.** The repository is public from the start, as a pre-alpha (decision #1). The rest of the going-public checklist in `../product/open-source.md` §14 is due by the end of M1. Everything is written for a stranger to read.

## 2. Milestones

Estimates assume one senior engineer directing Claude Code full time and one person on design and review. They are planning figures. Re-baseline after the spikes.

| | Milestone | Outcome | Exit criteria | Estimate |
|---|---|---|---|---|
| **M0** | Foundations | Repo, project generation, CI, token pipeline, open-source scaffolding, demo mode, spikes done | Spike reports written; go or change decisions recorded; ES entitlement request filed; packages build and test with no Apple account | 1–2 weeks |
| **M1** | Vitals (Alpha) | Menu bar meter, Glance, metric dropdowns, System section, alerts; public README and build guide | VIT-1 to VIT-9 at their priorities; NFR-1 and NFR-2 measured and met; works with no permissions; going-public checklist passed if the owner has chosen to open here | 3 weeks |
| **M2** | See (Beta 1) | Network visibility in watch-only mode, actors and sessions, Activity, Agents, Network at 1× and 4×, basic 16× table | Every flow in the traffic lab attributed to the right session; one-hour soak clean; sentences match the copy guide; filter cannot drop (compile-time) | 4 weeks |
| **M3** | Control (Beta 2) | Scopes, modes, review, hold, pause, digest | Replay tests inside the hold and note targets; integration suite green on the test Mac; crash-loop breaker demonstrated | 4 weeks |
| **M4** | Inspect | Connection inspector, scoped capture, decoders, filter language, pcapng export | A capture of the traffic lab opens in Wireshark with process names; decoders fuzzed for the agreed time with no crashes | 4 weeks |
| **M5** | Access and permission watch | Ledger: keys, connected tools, exposure, startup items. Permission watch: grants, observed use, coverage, unused grants, with the Endpoint Security entitlement Apple granted on 15 Dec 2026 (decision #78) | Ledger correct on three differently configured Macs; no secret value in the database, logs or memory dumps (tested); coverage table matches what S6 found | 3–4 weeks |
| **M6** | Release | Hardening, updates, uninstall, help, release provenance | NFR-1 to NFR-10 verified; notarized build installs and uninstalls cleanly on macOS 26 and 27; a stranger can build from a clean clone | 3 weeks |

Rough calendar: Alpha about one month in, Beta 1 at two, Beta 2 at three, 1.0 at five to six. Apple's entitlement no longer holds M5 back (it was granted on 15 Dec 2026, decision #78); M5's file insights can still slip to a point release without holding 1.0.

Design: the whole playbook (P0 to P15) runs before M1's UI tickets, and its time is not included in the estimates above. The design phase closed on 3 December 2026, when the owner accepted the handoff as final (decision #5; record in `../../HANDOFF.md` §4). If a spike later changes what a screen can show, the affected artboards go back through design before their tickets start.

## 3. Spikes (M0)

Each produces a short report in `docs/engineering/spikes/` that answers its questions with evidence and ends with "keep the plan" or "change this".

| | Question | Why it matters | Time box |
|---|---|---|---|
| **S1** | Content filter end to end on macOS 26 and 27 in watch-only mode. Activation experience. Is the audit token present for all flows (browsers, helpers)? Host name coverage. Are loopback flows seen? Do flow reports give byte counts? Cost of data verdicts on throughput. What exactly happens on crash and hang. Coexistence with another content filter. Sandbox requirement and where the extension may write. The [report](../engineering/spikes/S1-network-filter.md) answers for macOS 27.2.1 and says keep the plan, with seven changes. Still open are macOS 26, another filter beside it, the sandbox requirement, and the cases that decide whether a connection's own name may let anything through (decision #151) | The whole product stands on this | 4 days |
| **S2** | Which temperatures, fan speeds, power and GPU figures can be read without root on current Apple silicon, per chip generation we can test | Decides VIT-6 and VIT-7 scope and whether the helper is needed earlier | 2 days |
| **S3** | Capture path A (helper, BPF, `pktap`) against path B (packet-level filter). Can A be done without private headers? Is per-process filtering in the helper practical? The plan is approved (decision #100). The first sitting was held on 23 December 2026: macOS names a program for nearly all of the lab's packets, in blocks of Apple's own tool and not in the published header, and how many of the names are right is open. The second sitting is in the next visit to the test Mac (§4) | Decides M4's architecture | 2 days |
| **S4** | Endpoint Security: the entitlement request was filed on 11 Dec 2026 (decision #77), and Apple granted it on 15 Dec 2026 (decision #78). `eslogger` is not an interim source: its manual page says it is not API (decision #70). The spike report is still to write | Longest external lead time | Filed 11 Dec; granted 15 Dec |
| **S5** | The 16-cell meter at true size on macOS 27 menu bars (light, dark, tinted, overflow behavior). CPU and energy cost of a one-second redraw | The signature element has to be legible and cheap | 1 day |
| **S7** | Observation without entitlements. With no developer account and nothing granted by Apple: which connections can be listed per process, with which details (remote address, host name, byte counts) and at what cost? Which permission grants, startup items and listening sockets can be read, and what does each need from the person (nothing, or Full Disk Access)? What is missed compared with the content filter | Decides what the product can show before a developer account exists, and the shape of the provider seam the gated capabilities plug into | 2 days |
| **S6** | Permission watch. Which permission changes does Endpoint Security report, and what does it miss? Can grants that existed before install be read? Can microphone, camera and screen-capture use be attributed to an app? How do programs inherit permissions from the app that started them? `eslogger` is ruled out (decision #70), so it runs on a listen-only client of the project's own. The entitlement is granted (decision #78) and the plan approved (decision #81). The client, the guard that holds it to notifications only, the build script, the host, the lab tool and the runbook are merged, after independent reviews, and have not run; a signed build comes next, then three sittings on the test Mac | Decides how much of PER-1 to PER-8 is real, and what the coverage table says | 2 days |

## 4. Human gates

Things Claude Code cannot do. Plan around them; do not let a ticket block silently on one.

| Gate | Who | When |
|---|---|---|
| Apple Developer Program membership, team ID, bundle identifiers | Owner | Done: the membership is active (decision #68). The bundle identifiers and the app group are set (decision #69). Nothing in the repository depends on the account: it builds, tests and runs with no team, and signing is local (M0-19) |
| Enable Network Extension and System Extension capabilities on the App IDs; register the test Mac; create the development profiles, then Developer ID profiles | Owner | The capabilities, the test Mac's registration and the two development profiles before S1's first session on the test Mac; Developer ID profiles before anything is notarized |
| File the Endpoint Security entitlement request, with a written justification | Owner | Done on 11 Dec 2026 (decision #77), with the justification drafted under M0-09. Apple granted it on 15 Dec 2026 (decision #78) |
| A dedicated test Mac or macOS virtual machine for anything involving the filter | Owner | Done: a dedicated Apple silicon test Mac is available (decision #47). A macOS virtual machine will be evaluated in S1 for the tests it can carry. The filter never runs on a development machine |
| On the test Mac: every password; a yes in chat, once at the start of a session, for that session's listed steps that load, enable, replace or remove the filter or the Endpoint Security client, which an agent on that Mac then carries out; a yes each time for a step outside that list, a change to a security setting, or a drill meant to cut the network (decisions #63, #65, #88). The agent installs Wireshark there, on the owner's yes given in advance (decision #102). A step of a removal ladder that is taken to get out of trouble is the owner's (decision #153) | Owner | Every session there; the owner is within reach while a filter is loaded |
| Approving the system extension, the filter and the helper in System Settings during testing | The owner, or an agent on the test Mac after his yes to that step (decision #65) | Every clean install |
| Collecting real fingerprints of installed agents with the probe tool | Engineer | M2-03. Also the browsers' signatures, before spike S6's third sitting and for the list of decision #98 (M2-34), and how the interpreters that apps ship are signed (M2-36) |
| A signed run of the app, to see whether macOS asks for a permission when the sensors are read | The owner agrees to hold it, answers the keychain and types every password; the lead runs the app's signed build line and the run's steps (decision #167) | On a quiet development Mac first, then its second part on the test Mac. Before M1-07's last piece, which wires the sensors into the app, is merged |
| The next visit to the test Mac, one for everything that waits (decision #166): a restart by the owner, and a look whether the capture interface `pktap0`, left behind by spike S3's first sitting, is gone; that spike's second sitting (`Scripts/spikes/s3-capture/SITTING-2.md`), about 65 minutes, in which the owner starts every capture; the second part of the signed run | Owner, with an agent on that Mac for the listed steps | After the signed run on the development Mac. No date is set |
| Signing keys for app updates and registry files, kept outside the repository | Owner | Before M6 |
| Notarization credentials | Owner | Before M6 |
| Have the name checked for trademark conflicts | Owner | Open. The name is used publicly before the check, as an accepted risk (decision #3) |
| Legal name of the copyright holder | Owner | Done: "Copyright 2026 Muhammad Naveed" (decision #2) |
| GitHub organization, security and conduct contact addresses, funding channel | Owner | The repository is under the owner's account for now (decision #8). Security reports go through GitHub's private vulnerability reporting (decision #14). The conduct contact is due by the end of M1 (decision #1). Funding channel open |
| Remaining decisions in PRD §12 | Owner | Minimum system and distribution are decided (decision #46). The Endpoint Security request (row 9) was filed on 11 Dec 2026 (decision #77) and granted by Apple on 15 Dec 2026 (decision #78) |
| Usability sessions with non-technical participants (the five-second and Owner tests) | Design | After M2 and after M3 |

## 5. Working with Claude Code

- **One ticket at a time**, taken from `backlog.md` in order unless told otherwise. Start in plan mode for any ticket that touches the filter, the policy evaluator or the database schema, and have the plan reviewed before code is written.
- **Tests come with the code.** Model packages are developed test-first with `swift test`. A ticket is not done without the acceptance checks in its entry.
- **Never test the filter on the development machine.** Build there; install and run on the test Mac.
- **Stop and ask** when a ticket would need a human gate, a new third-party dependency, a new entitlement, or a change to a requirement.
- **Spike reports and decisions are written down** in `docs/engineering/` as part of the ticket that produced them.
- **Write for the public.** The repository is public, so code comments, commit messages and docs are read by strangers. No private notes, no secrets, nothing that only makes sense inside this pack.
- **UI tickets name their artboards.** Build natively from the Claude Design frames and notes; compare at the same size in light and dark before closing.

## 6. Risks

| # | Risk | Likelihood | Impact | Response |
|---|---|---|---|---|
| R1 | The filter makes the network unreliable (crash, hang, slow verdicts) | Medium | Severe | Minimal filter code; watch-only for a full milestone; watchdog; crash-loop breaker; soak tests; dedicated test Mac |
| R2 | Endpoint Security entitlement is slow or refused | Resolved | High | Filed on 11 Dec 2026, stating the open-source, public-interest case (decision #77), and granted by Apple on 15 Dec 2026 (decision #78). The permission watch, file insights and exact lineage depend on it; they stay P1, so that 1.0 can ship without them. There is no interim source: `eslogger` is ruled out (decision #70) |
| R3 | Undocumented sensor interfaces change or are missing on new chips | Medium | Low | Capability detection; each source isolated; tiles disappear cleanly. Being open source means people on new hardware can report and fix sources quickly |
| R4 | Too many holds or notes: people turn Guard off | Medium | High | Thresholds tuned on recorded sessions; targets in PRD §10 are release criteria; learning period seeds scopes |
| R5 | Attribution gaps (missing audit tokens, proxies, containers) | Medium | Medium | Measure in S1; show "unattributed" as such; never guess an actor |
| R6 | Performance overhead on large transfers from mid-flow observation | Medium | Medium | Measure in S1; fall back to outbound-only observation |
| R7 | Competitors ship the same integration first | Medium | Medium | Lead with the two things that are hard to copy quickly: comprehension at 1× and actor-level sessions. Ship M1 and M2 early and learn from users |
| R8 | The product is itself attacked or distrusted | Low | Severe | Security rules in `security-privacy.md`; no telemetry; registry and knowledge base open like the rest of the repository, with reviewed contributions; private vulnerability reporting from the start (decision #14) |
| R9 | Non-technical users still do not understand it | Medium | High | Usability sessions are gates, not nice-to-haves; copy guide is enforced in review |
| R10 | Name conflict | Low | Medium | "16x Sight" passed a quick search on 3 December 2026. The name is used publicly before a trademark check, as an accepted risk (decision #3); the check is still to do. The name is a single constant in code |
| R11 | macOS 28 beta (June 2027) changes extension or menu bar behavior | Medium | Medium | Budget a week in summer 2027 for the beta cycle |
| R12 | Conflict with other filters or VPNs on users' machines | Medium | Medium | Test matrix in S1 and M6: Little Snitch, LuLu, a corporate filter, two common VPN clients |
| R13 | Impersonation: a fork or a look-alike download passes itself off as 16x Sight | Medium | Severe | Signed, notarized releases with published provenance; one official download location stated in the README; the name is not licensed to forks |
| R14 | A contribution weakens privileged code, poisons the registry or knowledge base, or brings in GPL-derived code | Medium | High | Two-maintainer review and a design discussion for privileged code; data contributions need evidence and are signed only at release; license check in review |
| R15 | Voluntary support brings in little | High | Low | Accepted. The plan does not depend on income |
| R16 | The product is repurposed to watch a person | Low | High | No capture of what a person types, sees or says; always visible in the menu bar; no remote reporting. Stated in the README |
