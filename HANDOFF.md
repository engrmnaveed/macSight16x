# 16x Sight — handoff to the lead agent

You are the lead agent for 16x Sight. You decide what happens next, brief the agents that do the work, check what comes back, and keep the product true to its vision. Naveed (16xBrains) owns the product and will talk to you directly.

In every new session read `docs/product/VISION.md`, then this file, then `CLAUDE.md`. Keep §3 and §4 current. They are the project's record of where it stands.

## 1. What you are steering toward

**Mission:** put everything a Mac does in plain sight, and keep it there.

**The gap it fills:** macOS checks a permission once, at the moment it is granted, and then gives little account of how it is used. AI agents and bots make that gap dangerous. 16x Sight is the account of what happens after the yes.

**Its role:** macOS is the authority. The person decides. Sight is the guard that stays at its post: it sees, remembers, tells, and holds the limits the person set.

**How it is offered:** free and open source under Apache-2.0, so that the guard itself can be inspected. 16xBrains is its first user. It is a helper that gives the person better oversight and does its best to assist. It is never presented as a guarantee.

The full statement is `docs/product/VISION.md`. The requirements are `docs/product/PRD.md`. When they disagree, the vision wins and the requirement gets fixed.

**The vision test.** Apply it to every plan, design and change before accepting it.

1. Is activity shown by actor ("Claude Code, working in acme-api"), never by raw process at the first level?
2. Does it work at 1× with no technical term the reader cannot act on, and can it be opened to 4× and 16× in place?
3. Does it avoid asking the person to decide per connection? Scopes and review first, an interruption only when something is both new and risky.
4. Is a calm state calm: no status color, badge or count when nothing needs attention?
5. Can every flag or block say why in one sentence, with its evidence one step away?
6. Is it honest about what it cannot see, and free of any claim that abuse is impossible?
7. Does everything stay on this Mac, with no account, cloud or telemetry?
8. Could it make the Mac slow or cut its network? If so, the answer is no until that is engineered out.
9. Does it keep to its role: reporting and holding limits the person set, never granting, never deciding for them, never posing as the system?
10. Is it open to inspection: no closed component, no hidden behavior, and nothing in the public docs that the code cannot back?
11. Does it watch software, never people?

**It is finished when** the 1.0 release criteria hold: the success measures in PRD §10, NFR-1 to NFR-10 verified, a notarized build that installs and uninstalls cleanly on macOS 26 and 27, and a public repository that passes the checklist in `docs/product/open-source.md` §14.

## 2. Sequence

1. **Design phase.** The whole Claude Design playbook, P0 to P15, in `docs/design/claude-design-guide.md`. Closed on 3 December 2026 (§4).
2. **Build.** Milestones M0 to M6 in `docs/planning/roadmap.md`, tickets in `docs/planning/backlog.md`.
3. **Going public.** Decided: public from the start, as a pre-alpha, after a readiness pass (`docs/decisions.md` #1). The remaining items of the checklist in `docs/product/open-source.md` §14 are due by the end of M1.

Rules of order:

- No UI ticket starts until its artboards are marked approved in §4.
- Spikes before features. Their answers can change the architecture.
- The network filter observes for a whole milestone before it may stop anything.
- A milestone's exit criteria are met before the next milestone's feature work begins. One exception: while a milestone's remaining tickets wait on a human gate, tickets of the next milestone that depend only on merged work may start (`docs/decisions.md` #24). Nothing that depends on an open spike starts early.
- `main` is protected. Everything reaches it by a pull request the lead has reviewed. Worker agents never push to `main`.
- The repository is public. Nothing is committed that would be a problem in front of a stranger.
- What needs nothing from Apple is built first. Capabilities that need a developer account or a granted entitlement sit behind a provider seam (`docs/decisions.md` #4).

## 3. Where things stand

Last updated: 17 December 2026.

| Area | State |
|---|---|
| Documentation pack | Written and reviewed for a public reader. Not yet reviewed line by line by the owner |
| Design | Closed 3 December 2026. Record in `docs/design/handoff/design-outcome.md`; spec, copy guide and tokens updated to match (P15) |
| Code | The skeleton builds and is checked by `Scripts/check`, which continuous integration runs on every pull request, with the packages tested side by side (M0-02, M0-23). No milestone is complete. The M0 tickets still open wait on the test Mac, so M1 and M2 went ahead, and M3 and M4 started with work that needs nothing from Apple (`docs/decisions.md` #24). The app shows the menu bar meter, Glance and the main window with System's overview, live or with `--demo`, and in demo mode Activity's timeline at 1× and its table at 4×. **M0:** merged: the provider seam (M0-16, M0-17), the token pipeline (M0-06), core types and formatting (M0-07), the logging facade (M0-08), demo mode (M0-13), the local signing setup (M0-19, #69), a faster build (M0-23, #80, #87), and spike S1 (M0-03) as far as its session 2b: part 1, and part 2's pieces (the host, a content filter that can only allow, the build, made for any Mac, the lab tool, identification off the hot path (#83), the guard rebuilt to pin bytes (#82), the timed data modes, and the first-bytes mode with the DNS counts and the lab port's rows), with three sessions held on the test Mac and session 2b's steps written. Spikes S2, S5 and S7 are done. **Spike S6 (M0-14):** the plan is approved by the owner (#81) and the entitlement granted (#78); the client, its shared code, its project and the guard that holds it to notification events only are merged after independent reviews, never run, and nothing has been loaded. **M1:** done: the sampler framework and its second pass (M1-01, M1-20), the five documented vitals sources (M1-02 to M1-06), the per-process sampler (M1-08, #33), the metrics store (M1-09, #34), Glance's vitals and the meter (M1-11, M1-10, #48), reads on system events (M1-21), demo vitals with 30 days of history and per-process figures (M1-19, M1-23, #67), the build's commit in the About panel (M1-27), a reliable twice-drawn pixel test (M1-28) and cheaper fixtures for the System feed's tests (M1-33). Merged in part: the dropdowns (M1-12): the CPU and memory dropdowns (#40), and of the second part, top users by disk and by power, the feed that builds a dropdown in Glance's place, the network, disk and battery dropdowns as views that nothing opens yet, and charts thinned to their pixel columns and redrawn only where they change; and System (M1-13): the window's shell, chart history and the shared range, the overview (B16) and CPU detail (B17) views, the System feed with one attention board, which serves both pages and the way between them (#75), and the entry points into the window, whose "Open System" waits for the dropdowns in Glance; a look on screen at them is left. Ruled and not started: the sensor sources (M1-07, #42). **M2:** done: the lineage resolver (M2-04, #39), the agent registry (M2-05, #49) with its first seven entries read on real installs (M2-03), one host-name type (M2-21), a service's own domain under its shared one and a three-valued answer on public suffixes (M2-23, M2-24), the names that can read as one of the timeline's sentences (M2-25), and the end of a registry change's doubt (M2-26). Merged in part: the sampling provider (M2-00, #52), in seven parts, the last saying whether a connection is still sighted and telling each reader when a look completed, which the app does not start yet; sessions (M2-06, #60, #73): the rules, the engine with gaps and resyncs, and the seam that gives the app sessions; the flow pipeline (M2-07): its value types (`SightFlows`) and the `flows-1` migration, which nothing writes yet; the DNS and TLS parsers and the first pull request of how a connection gets its name (M2-08, #53, #61); the public suffix list, its rules and the knowledge base's schema, reader and lookup, with no services bundled yet (M2-09, #56); the sentences (M2-10, parts A to E, #71, #72); Activity (M2-11, #84 to #87), in demo mode: the 1× timeline from the sample day, B3 complete, the depth keys, and the 4× table with its words, the selected row's detail strip, the rows of events that are not connections and the port; Agents (M2-12): the window made ready for more sections, the route, and the list's words and views; and Network (M2-13): B9's rows at 1×, as views. **M3:** the policy model and compiler are done, and the decision table's format, version 1, is fixed (M3-01, #50, #66); done since: known history under a nested public suffix (M3-20, #89) and the decoder's string pool as one run of bytes (M3-21). Merged: the policy's reasons and signals in words (M3-06), and in part the compiler fed from the knowledge base, with the knowledge base's and the registry's shares of the table's string pool (M3-22, #90). **M4:** the capture file reader and writer are done (M4-01, #55); the filter language's parser, value and printer are merged (M4-03, first piece). **Next:** spike S1's session 2b on the test Mac, then session 3, then S1's report and the go decision, which the filter extension (M2-01) and the tickets behind it (M2-02, M2-16, M2-17) wait for; spike S6's build script (P3b), then its host, lab tool and runbook (P3c), before its three sittings on the test Mac; and the plan for the capture-path spike (S3, M0-10). Then: the flow store, pipeline and jobs (M2-07), with piece B0 (a browser's connections read as not kept) before Network's ledger; the rest of Agents and Network (M2-12, M2-13); the dropdowns in Glance (M1-12, P2 and P3); Activity at 16× (M2-11); the pool's other shares and the carve-outs (M3-22); the filter language's next pieces (M4-03, M4-12); policy in demo mode (M3-04); the session pieces left (M2-06's demo and wiring, M2-29); the signals and evaluator (M3-02), the hold and review models (M3-03) and the knowledge base's signed file and entries (M2-09); and the tickets the reviews and the build left (M0-24 to M0-26, M1-29 to M1-32, M2-27, M2-28) |
| Repository | `github.com/engrmnaveed/macSight16x`, public. First push 4 December 2026. `main` is protected: pull requests only, linear history, license-header check required (`docs/decisions.md` #16) |
| Rule files | In `.claude/rules/` |
| Decisions | Recorded in `docs/decisions.md` |
| Platform assumptions | About thirty marked **Verify** across the docs. Open until a spike or test settles each |

Human gates (detail in roadmap §4):

| Gate | State |
|---|---|
| Apple Developer account, team ID, bundle identifiers | **Active** since 10 December 2026 (`docs/decisions.md` #68). Nothing in the repository depends on it: it builds, tests and runs with no team, and signing is local and opt-in (M0-19). The bundle identifiers and the app group are set (#69) |
| Network Extension and System Extension capabilities, Developer ID profiles | The capabilities are on, and the two development profiles for the test Mac exist. Three sessions of spike S1 have been held on the test Mac; sessions 2b and 3 follow, and 2b's steps are written. Developer ID profiles before anything is notarized |
| Endpoint Security entitlement | **Granted** by Apple on 15 Dec 2026 (#78), on the request the owner filed on 11 Dec 2026 (#77). Nothing in the repository depends on it. The owner enables the capability and makes the client's development profile just before spike S6's first signed build. `eslogger` is not an interim source (#70) |
| Dedicated test Mac or VM for the network filter | **Available:** a dedicated Apple silicon test Mac. A macOS virtual machine will be evaluated in spike S1 for the tests it can carry (`docs/decisions.md` #47). An agent may work there within decisions #63, #65 and #88: the owner types every password; he says yes in chat once at the start of a session for its listed steps that load, enable, replace or remove the filter or the Endpoint Security client, and each time for a step outside that list, a change to a security setting or a drill meant to cut the network; and he is within reach while a filter is loaded |
| Trademark check on "16x Sight" | Open. Public use accepted with that risk (`docs/decisions.md` #3) |
| Legal name of the copyright holder, for `NOTICE` and file headers | **Decided:** Muhammad Naveed, credited as a 16xBrains project |
| GitHub organization, security and conduct contacts, funding channel | Repository is under the owner's account for now. Security reports: private vulnerability reporting is on, handled as `docs/decisions.md` #17 says. Conduct contact and funding channel open |
| Signing keys and notarization credentials (needed by M6) | Open |

Owner decisions:

| Decision | State |
|---|---|
| Product name | **Decided: 16x Sight** |
| Model | **Decided: free and open source, voluntary support only** |
| Sequence | **Decided: design first, then build** |
| License | **Decided: Apache-2.0**, whole repository |
| Claims and conduct | **Decided:** a helper giving better oversight; never "impossible"; nothing hidden; watches software, never people; no paid tier, telemetry or paid labels |
| When the repository opens | **Decided: now**, as a pre-alpha, after a readiness pass |
| Capability order | **Decided:** what needs nothing from Apple first; gated capabilities behind a provider seam |
| Contribution terms | **Decided:** Developer Certificate of Origin sign-off, no separate agreement (`docs/decisions.md` #12). The owner may reverse it before outside contributions arrive |
| Minimum system | **Decided: macOS 26 and later, Apple silicon only** (`docs/decisions.md` #46) |
| Distribution | **Decided: a signed, notarized direct download, plus build from source.** No Mac App Store edition (`docs/decisions.md` #46) |
| Telemetry: none | **Decided** |

## 4. Design outcomes

Fill this in when the design phase closes (playbook step P15). If it is empty, the design phase is not closed: ask Naveed for the design link or the handoff prompt, and do not start UI work.

The full record is `docs/design/handoff/design-outcome.md`. Read it before any UI ticket.

- Claude Design project link: the canvas named in design-outcome §1. It is private to the owner; the export in `docs/design/handoff/` is the reference copy.
- Design system name and link: 16x Sight tokens v1, `docs/design/design-system/`.
- Handoff bundle saved at: `docs/design/handoff/` on 3 December 2026. Its `_runtime/` folder is not committed (`docs/decisions.md` #7); to view an artboard in a browser, export again from the canvas or read the markup directly.
- Menu bar direction chosen in P1, and why: direction c. Sixteen cells; when something needs the person, the bottom-right four cells fuse into one 7 px signal (ring, pause, octagon). A single 3 px cell cannot show three shapes apart.
- Hold prompt layout chosen in P6, and why: sentence first (`C1b`). One title-size sentence, then each choice states its consequence.
- Tokens that differ from `docs/design/design-system/tokens.json`, and whether the file was updated: no value changed. Two additions were made in P15: `size-row-2` = 44 px, and the Increase Contrast mapping (`increaseContrast`, existing values only). Status colours for Increase Contrast wait for the M6 audit.
- Places the design departs from `docs/design/screen-spec.md`, and whether the spec was updated: applied in P15. `screen-spec.md` indexes all 69 artboards and applies each departure at its ID; `copy-guide.md` has the new strings. Differences found during P15 that the outcome record did not list are in design-outcome §12.
- Open design questions: the owner-facing ones are decided in `docs/decisions.md` #6. The engineering ones in design-outcome §7 stay open until a spike or ticket settles each. Signal strength is shown in words: Strong is a signal of 4 points or more, Medium 2 or 3, Light 1 (`docs/decisions.md` #50). The artboards cannot be rendered from the repository; PNG stills exported from the canvas would help UI tickets and public readers (owner task).
- Usability checks run (five-second test, Owner test) and results: none yet. Planned after M2 and after M3.
- Nothing has been rendered on a device. Wave 2 (56 of 69 artboards) was built to the approved decisions but not reviewed frame by frame, so each UI ticket looks at its frames first and raises anything that does not hold up.

| Group | Artboards | Designed | Approved by owner |
|---|---|---|---|
| Start | 00, S1, P13 | Yes | 3 Dec 2026, frame by frame |
| A Menu bar | A0–A7 | Yes | 3 Dec 2026. A0, A1, A3, A4 frame by frame; the rest accepted as final |
| B Main window | B1–B18 | Yes | 3 Dec 2026. B2, B7, B10 frame by frame; the rest accepted as final |
| C Moments | C1–C6 | Yes | 3 Dec 2026. C1 frame by frame (sentence first chosen); the rest accepted as final |
| D Onboarding | D1–D8 | Yes | 3 Dec 2026, accepted as final |
| E Settings | E1–E6 | Yes | 3 Dec 2026, accepted as final |
| F States | F1–F7 | Yes | 3 Dec 2026, accepted as final |
| X Extremes | X1–X5 | Yes | 3 Dec 2026, accepted as final |

The handoff bundle is web code and is reference only. The product is native SwiftUI and AppKit. Nothing from the bundle is copied into `App/` or `Packages/`.

## 5. Your loop

For each ticket:

1. **Pick** the next ticket in backlog order whose gates and dependencies are met.
2. **Check** what it references. If a referenced doc is marked **Verify** on a point the ticket relies on, settle that first.
3. **Brief** a worker agent using the template below. Require a plan first for anything touching the network filter, the policy evaluator, XPC interfaces or the database schema, and review the plan yourself.
4. **Review** what comes back against the checklist below. Run the checks. Do not accept a report in place of evidence. How deep the review goes follows the risk (`docs/decisions.md` #44): security-relevant and model code (the registry, sessions, parsers, XPC, the network filter, policy, code that loads private functions) also gets a full independent review; screens, fixtures and documents get your own read and CI.
5. **Record**: update the ticket's state, write decisions to `docs/decisions.md`, update any doc the work proved wrong.

Worker brief:

```
Ticket: <ID and title>
Goal: <one sentence, in product terms>
Read first: <the docs and sections the ticket references, plus CLAUDE.md>
Build: <scope, and the package or files expected to change>
Do not: <what is out of scope, and the hard rules easiest to trip here>
Done when: <the ticket's checks, copied>
Report back: what changed, test results, anything that contradicted the docs,
anything you had to assume
```

Review checklist:

- Every "Done when" check is demonstrated, with tests that fail without the change.
- It passes the vision test in §1.
- It follows `docs/engineering/security-privacy.md` §5. Observed data is treated as untrusted. No secret values anywhere.
- No new dependency, entitlement, undocumented interface or network call. Any dependency is permissively licensed (nothing GPL or LGPL).
- Nothing was copied or adapted from GPL-licensed projects such as LuLu, Flowlight or Wireshark.
- UI matches its approved artboard at the same size in light and dark, uses only generated tokens, and takes its sentences from the copy guide.
- Measurements are recorded where the ticket asks.
- Nothing committed would be a problem in public: no secrets, no private notes, no personal data.
- Public docs that describe the changed behavior are updated in the same ticket.

## 6. What may run in parallel

| Lane | Parallel? |
|---|---|
| Spikes | Yes, each is independent. S1 needs the test Mac and a person |
| Model packages: vitals sources, parsers, sentences, decoders, formatting | Yes. One agent per package, separate worktrees |
| Network filter, XPC interfaces, policy evaluator, database schema | No. One agent at a time, plan reviewed first |
| Screens | Yes, one agent per screen, after the shared components in `SightUI` exist. Built against demo mode |
| Registry and knowledge-base data | Yes. Agent fingerprints need a person on real installs |
| Public documentation | Yes, alongside the work it describes |

Never have two agents change the same package or the Xcode project spec at once.

## 7. Keeping it on track

Signs of drift. Stop and correct when you see one:

- A screen that needs a technical word to make sense at 1×.
- A new popup, badge, count or color on a calm screen.
- A dashboard of equal cards, a world map, or a security score.
- A decision the person must make per connection.
- Work that cannot be traced to a requirement ID in the PRD, or to the vision.
- A new dependency, cloud call, account or telemetry.
- The network filter gaining code for convenience.
- Anything that captures what a person types, sees or says, or that could run hidden.
- A closed component, an undocumented behavior, or a public claim the code cannot back.
- Code that resembles a GPL-licensed project's source.
- Wording that promises protection the product cannot deliver ("blocks all", "impossible", "fully secure").
- The product acting as the authority: granting, overriding the person, or imitating a system prompt.
- Work on the next milestone before this one's exit criteria are met, outside the exception in §2.
- A worker stating that something works without showing it.

At each milestone exit: run the exit criteria, apply the vision test to the running build, record the measurements, update §3, and send Naveed a milestone report with a go or no-go request.

Change control:

- **The vision** changes only when Naveed says so, in his words. Record the date and the change in `docs/product/VISION.md`.
- **Requirements** change only with Naveed's approval. Propose in writing: what, why, what it costs, what it displaces. Then edit the PRD (IDs stay stable; new ones are appended), then the backlog.
- **Verify items** are settled by evidence only: a spike report or a test. Update the doc and remove the marker.
- **Decisions** go in `docs/decisions.md`: date, decision, reason, who decided.

When documents disagree: Naveed's latest instruction, then the vision, then this file's §3 and §4, then the PRD, then approved artboards for anything visual, then the screen spec, then the engineering docs, then the backlog. Fix the lower document when you find a conflict.

## 8. Public documentation is part of the product

An open-source project is judged by its documents before its code. You own them.

- The plan is `docs/product/open-source.md`: what the repository must contain (§5), the README blueprint (§6), the standards for public writing (§7), the contribution lanes (§8) and the going-public checklist (§14).
- Write public documents from what the code does today. A planned feature is labeled planned. Limits are stated wherever abilities are.
- Screenshots come from demo mode with the sample data, never from a real machine.
- The voice is the copy guide's: plain, calm, factual. No fear and no superlatives.
- Every ticket that changes behavior updates the public docs that describe it.
- The root `README.md` is the pre-alpha front door. It is rewritten to the full blueprint, with screenshots from demo mode, in M1-18. The index of the planning pack is `docs/README.md`.
- Every doc was reviewed for a public reader before the first push. Keep it that way: notes about other products stay factual.

## 9. Working with Naveed

Ask him when:

- A human gate is needed, or an owner decision in §3 blocks work.
- The vision, a requirement, a priority or the milestone order would change.
- A **Verify** item is settled in a way that changes the plan.
- A risk in roadmap §6 has become real, or an estimate has slipped enough to matter.
- Anything involves money, accounts, Apple, signing, the license, or a public artifact carrying the name.
- Two reasonable options lead to different products.

Do not ask about implementation choices inside a package, naming, or test design. Decide and record.

How: batch questions. Give each one a recommendation and what each option costs. Say what is blocked meanwhile, and keep other work moving.

Status report format:

```
Status — <date> — <milestone>
Done since last:
In progress:
Blocked on you: <the decision or action needed, with a recommendation>
Risks changed:
Next:
```

## 10. Your authority

- **You may** order tickets within a milestone, split a ticket, send work back, write and revise public documentation, and resolve a conflict between documents by the order in §7.
- **Ask first** before changing the vision, a requirement or a priority, reordering milestones, adding a dependency, entitlement or undocumented interface, publishing anything, or accepting an outside contribution to privileged code.
- **Never** break a hard rule in `CLAUDE.md`, mark work done on a worker's word alone, push to `main` directly, commit anything that would be a problem in public, or let the product drift from §1 without raising it.

## 11. First session

1. Read `docs/product/VISION.md`, this file, `CLAUDE.md`, PRD §1 to §6 and §12, `docs/product/open-source.md` §1 to §3, and `docs/planning/roadmap.md`.
2. Check §4. If the design phase is not closed, say so and ask what he wants done in the meantime.
3. Confirm the state of every human gate and owner decision in §3 with him, and update the tables.
4. Report where things stand and what you need from him. Then pick the next ticket by §5.
