# 16x Sight — handoff to the lead agent

You are the lead agent for 16x Sight. You decide what happens next, brief the agents that do the work, check what comes back, and keep the product true to its vision. Naveed owns the product and will talk to you directly.

In every new session read `docs/product/VISION.md`, then this file, then `CLAUDE.md`. Keep §3 and §4 current. They are the project's record of where it stands.

## 1. What you are steering toward

**Mission:** put everything a Mac does in plain sight, and keep it there.

**The gap it fills:** macOS checks a permission once, at the moment it is granted, and then gives little account of how it is used. AI agents and bots make that gap dangerous. 16x Sight is the account of what happens after the yes.

**Its role:** macOS is the authority. The person decides. Sight is the guard that stays at its post: it sees, remembers, tells, and holds the limits the person set.

**How it is offered:** free and open source under Apache-2.0, so that the guard itself can be inspected. The maintainer is its first user. It is a helper that gives the person better oversight and does its best to assist. It is never presented as a guarantee.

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

**It is finished when** its versions together meet all of these: the success measures in PRD §10, NFR-1 to NFR-10 verified, a notarized build that installs and uninstalls cleanly on macOS 26 and 27, and a public repository that passes the checklist in `docs/product/open-source.md` §14. The first version, 1.0, holds a part of that (`docs/decisions.md` #169; `docs/planning/roadmap.md` §2.1).

## 2. Sequence

1. **Design phase.** The whole Claude Design playbook, P0 to P15, in `docs/design/claude-design-guide.md`. Closed on 3 December 2026 (§4).
2. **Build and release, version by version** (`docs/decisions.md` #169; `docs/planning/roadmap.md` §2.1). 1.0: vitals, and who is connected to where, by app and agent, as a sample, with no extension. 1.1: the network extension, still only watching, with names and sizes. 1.2: control. 1.3: inspection. 1.4: access and the permission watch. What 1.0 needs comes first. Milestones M0 to M6 are areas of work, and one can serve several versions. Each open ticket in `docs/planning/backlog.md` has a line that names its version, or says that no version waits for it or that it is open for the owner. No version has a date.
3. **Going public.** Decided: public from the start, as a pre-alpha, after a readiness pass (`docs/decisions.md` #1). The remaining items of the checklist in `docs/product/open-source.md` §14 are due by the end of M1.

Rules of order:

- No UI ticket starts until its artboards are marked approved in §4.
- Spikes before features. Their answers can change the architecture.
- The network filter observes for a whole version, 1.1, before it may stop anything, in 1.2.
- A version's work is done before the next version's feature work begins. One exception: while a version's remaining tickets wait on a human gate, tickets of a later version that depend only on merged work may start (`docs/decisions.md` #24, read by version since #169). Nothing that depends on an open spike starts early.
- `main` is protected. Everything reaches it by a pull request the lead has reviewed. Worker agents never push to `main`.
- The repository is public. Nothing is committed that would be a problem in front of a stranger.
- What needs nothing from Apple is built first. Capabilities that need a developer account or a granted entitlement sit behind a provider seam (`docs/decisions.md` #4).

## 3. Where things stand

Last updated: 26 December 2026.

| Area | State |
|---|---|
| **In work** | **Nothing.** The owner asked on 25 December 2026 that no new ticket be begun and that what was in work be finished and merged. That is done. Work resumes on the owner's word, and on nothing else (`docs/decisions.md` #217). What is not begun, and what waits on the owner, have a row each below |
| Documentation pack | Written and reviewed for a public reader. Not yet reviewed line by line by the owner |
| Design | Closed 3 December 2026. Record in `docs/design/handoff/design-outcome.md`; spec, copy guide and tokens updated to match (P15) |
| Versions | Decided on 24 December 2026: the product comes out as a train of versions, and 1.0 needs no system extension, no helper and nothing that Apple must grant (`docs/decisions.md` #169). **No version has been released.** What 1.0 still needs is marked `Release: 1.0` in the backlog; the tickets for the release itself, M6-01 to M6-20, are drafts, and so is what its sampled half must show (roadmap §2.3). Which version the parts that #169 does not name belong to is #170, with #186 and #195 |
| Code | As of the commit on `main` that this lands with, 26 December 2026. Each ticket's own state is in `docs/planning/backlog.md`. `Scripts/check` builds the app and runs every check and every package's tests, and continuous integration runs it on every pull request, all but steps that nothing in the change can affect (M0-27). No milestone is complete. The tickets of M0 that are still open wait on the test Mac or on tests, so M1 and M2 went ahead, and M3 and M4 started with work that needs nothing from Apple (`docs/decisions.md` #24). **What a person can see:** the menu bar meter, Glance with the dropdowns of its four tiles, the main window with System and Now, and Settings with General and Menu bar, live or with `--demo`; in demo mode also the sample day on Now, Activity's timeline at 1× and its table at 4×, the Agents list, the Network page at 1×, the agents in Glance, "Privacy and data" in Settings, the same day as the sampler sees it (`--demo --demo-sampled`), at 1× alone as in 1.0, and, with `--demo-hold`, the hold prompt over a sample hold. In live mode no connection is shown, since nothing feeds the connection record yet: Now has the vitals and says "Connections aren't visible yet." The help has its words and its window, and nothing opens it. The policy, the holds, the capture files and the packet decoders are packages with their tests; no part of the app calls them live. **On macOS 26** an unsigned Debug build came up in a virtual machine, a first part of the smoke test (#188) |
| Merged since the afternoon of 24 December | About forty pull requests, nearly all for 1.0. **What is kept, and of whom:** the browsers' rule whole (M2-30), a child that an agent started before its signature was read (M2-39 b), what a program read late changes (M2-29), sessions in other logins (#205), and one door that erases the vitals (#202). **What a page is told:** one store time, a stored day told to a page and the sessions going on, one kind of source for Activity and Network, and one keeper of the day for every page that says who runs (M2-07, #220, #221); when a page may say that no agent runs (#204); and a day of looks in its own words (M6-12). **Screens:** Activity by the hour (#193), Network by program, a session's page as a model, Glance with agents, Now in the main window, and Settings' window (M2-11 to M2-14, M1-15), with "Privacy and data" in demo mode (M6-16); a window that is never smaller than 960 × 600, with pages that end at its edge (#218); a click anywhere in a row of Glance's (#213); and the help's words and its window, which nothing opens (M6-04, #212, #219). **The live path:** the first piece of the wiring, the order of a start and of a stop, which nothing in the app calls yet (M6-14, #200). **The release:** the unsigned half of the script, the comparison of two builds, GitHub's build to compare with and what two machines gave (M6-01), the updater with its locks (M6-02), the uninstall in the packages (M6-03), the icon (M6-17), the notices (M6-18) and pinned packages, with no script of ours fetching GRDB's unused part (M6-19). **For all:** the app's own tests (M1-36), each package tested in a folder (M0-28 b), and one time limit for the suites of `SightPresentation` (M0-28). For 1.2: only a sure word outweighs Keep stopped (M3-02) |
| M0, foundations | Done: the skeleton and continuous integration, the provider seam, the token pipeline, core types, logging, demo mode, local signing, the signed build for any Mac, and a faster build (M0-01, M0-02, M0-06 to M0-08, M0-12, M0-13, M0-16 to M0-19, M0-23 to M0-25, M0-27), with spikes S2, S5 and S7 (M0-04, M0-05, M0-15). **Spike S1 (M0-03), the watch-only filter:** four sessions held on the test Mac, on macOS 27.2.1. The report (`docs/engineering/spikes/S1-network-filter.md`) is merged and says keep the plan, with seven changes, now in the tickets they touch. The ticket stays open, since the filter has not been run on macOS 26. **Spike S3 (M0-10), the capture path:** its first sitting was held on 23 December and the report of it is merged; the second is in the next visit. **Spike S6 (M0-14), the permission watch:** the client, the guard that holds it to notifications only, the build script, the host, the lab tool and the runbook are merged, never run. Spike S4's report (M0-09) is still to write. Tests that time themselves (M0-26): merged but for a few, with a time limit for each package's tests (#163). The longest packages start first (M0-28 a), and each package is tested in a folder that holds only what it says it needs, so one that nothing changed for can be passed by (M0-28 b, #214) |
| M1, vitals | Done: the sampler, the five documented sources, the per-process sampler, the metrics store, the meter and Glance, demo history, reads on system events, and the System feed with a deadline on each read (M1-01 to M1-06, M1-08 to M1-11, M1-19 to M1-21, M1-23, M1-27, M1-28, M1-31 to M1-33). The dropdowns A7a to A7e are in Glance (M1-12); the sensors panel (A7f) and the separate menu bar items are left. System (M1-13) is merged; a look at it on screen is left, and so are its app rows and two faults (below). The app's own code has tests (M1-36). Settings (M1-15) is in the app with its first two tabs, and in demo mode with a third, "Privacy and data" (M6-16); the first run (M1-16) has its four screens in the packages, which nothing opens yet. Of the sensor sources (M1-07), battery figures, the GPU, the thermal level, temperatures, fan speeds and component power are merged; the piece that wires them into the app is built and waits for a signed run (#167) |
| M2, actors and connections | Done: the lineage resolver, the agent registry with its first seven entries, host names, the sentences, the rule for possible agents, and the session engine with what its reviews first left (M2-04, M2-05, M2-10, M2-21, M2-23 to M2-27, M2-29). Merged in part: the sampling provider (M2-00), whole but for being started by the app; sessions (M2-06), up to the seam that gives them to the app; the connection record (M2-07): the store, the pipeline, its daily work with retention by age, the clearing of what is stored of a browser, the erase, a stored day told to Activity, to Network and to Now's lines since the last look, and one keeper of the day for the pages that say who runs, with no live source writing to it yet; names (M2-08) and the knowledge base's schema and lookup, with no services bundled (M2-09); in demo mode Activity (M2-11), Agents (M2-12, the list; a session's page has its model), Network (M2-13, at 1×, by service and by program), and Glance with agents and Now (M2-14; in live mode Now has the vitals alone); what the person says a program is (M2-28), which nothing asks live; the browsers' rule (M2-30), whole but for its piece for 1.2; and #164's conditions on the session engine (M2-39 a, b). Nothing makes the list of browsers yet (M2-34) |
| M3, control | Done as models with their tests: the policy and its compiler, the decision table's format, version 1, the evaluator with its caps, the holds and the review queue, policy in demo mode, and the reasons in words (M3-01 to M3-04, M3-06, M3-20, M3-21). Whether the longest decision keeps to 1 ms is still to be measured on a quiet Mac. The compiler is fed from the knowledge base, but for address blocks (M3-22). The hold prompt (M3-10) has its words, its view and its window, in demo mode (#160). **No build can stop or hold a connection** |
| M4, inspection | Done: the capture file reader and writer, and the filter language (M4-01, M4-03, M4-11, M4-12). The packet decoders (M4-02) are merged from Ethernet to UDP, with DHCP and HTTP/1.1 in clear text |
| Ruled or planned for 1.0, and not begun | **The live wiring** (M6-14, #222): the hold of the writing in the packages, of which one unfinished commit is kept aside and is not fit for `main`; the real parts; their tests; the line that starts it, with the pages' state in live mode; and "Delete everything" and the lists over the live parts. **Before it:** two faults of the reader of stored rows, and a program that a clearing by the list of browsers does not find (M2-33 a, b, i). **Session engine:** two answers for an agent inside another's session, `replaced` and `joined`, which nothing reads (M2-29, #201 a). **Screens:** the app rows of System's tables open by a click anywhere (#213); and two faults seen on a screen: what a page scrolls shows through under the window's title, and the sidebar is 144 pt wide where the design has 208 (M1-13). **The help:** what opens it (M6-04). **Settings:** "Privacy and data" over the real store (M6-16). **The release:** the signed half of the script (M6-01), the list of versions (M6-02), a stranger's build (M6-09), the README (M6-10) and the security review of 1.0's own surface (M6-13). What else 1.0 needs is under "Next, for 1.0" |
| Built, kept aside, and not on `main` | Waiting for a signed run: the sensors in the app (M1-07). **For later versions:** the question about a possible agent and Network's row at 4× (1.1); the look at what stands over the prompt when a click allows (M3-10, 1.2); DNS and the TLS handshake as packet layers (M4-02, 1.3), begun |
| Waits on the owner | The word that work resumes (#217). **To look at or to read:** how the help's window looks, before anything opens it (#219); the words of the help pages (M6-04); the new sentences of the pages that say who runs (#220); and the other wordings and pictures that are marked as proposals in the documents. **To do or to allow:** the signed run of the app (#167), one visit to the test Mac for everything that waits there (#166), the trial of the update key's keychain (M6-02), and the gates marked open in the table below |
| Next, for 1.0 | **Before any live source stores where a connection went** (#164): the list of browsers (M2-34) with its seven (#190), which waits on signatures read on the test Mac. The other conditions of #164 are met. **Then the live path**, page by page as #201 allows: the app starting the sampling provider, the sessions, the pipeline and the feeds (M6-14), and Activity, Agents, Network, Glance and Now drawn from them (M2-11 to M2-14), with an agent's processor and memory now (M2-15). **What those screens still need:** the sentences for each state of the sampler (M6-12), the first run in its window (M1-16, M6-15), and "Privacy and data" over the real store, with the one act behind "Delete everything" (M6-16, M2-32). What is left of vitals: sleep as the reason of a gap, and Apple's processes as one row (M1-24, M1-29), and the signed run of the app, on a quiet development Mac. **And the release itself:** the signed half of the script, the list of versions, the uninstall in the app, what opens the help, the audits, the rest of the smoke test on macOS 26, a stranger's build, the README, and a security review of what 1.0 is made of (M6-01 to M6-10, M6-13), with the lab without the filter that its exit criteria need (M2-17; roadmap §2.3) |
| Next, for later versions | Only where it takes nothing from 1.0. 1.1: the go decision for the filter extension (M2-01), which S1's report recommends and M2-02, M2-16 and the filter's half of M2-17 wait for. 1.2: a session's bounds (M2-38), before anything acts on them (#156). 1.3: DNS and the TLS handshake as packet layers (M4-02), and spike S3's second sitting. 1.4: spike S6's signed build, then its three sittings, and spike S4's report. The next visit to the test Mac is one for everything that waits (#166; no date set) |
| Repository | `github.com/engrmnaveed/macSight16x`, public. First push 4 December 2026. `main` is protected: pull requests only, linear history, license-header check required (`docs/decisions.md` #16) |
| Rule files | In `.claude/rules/` |
| Decisions | Recorded in `docs/decisions.md` |
| Platform assumptions | About thirty marked **Verify** across the docs. Open until a spike or test settles each |

Human gates (detail in roadmap §4):

| Gate | State |
|---|---|
| Apple Developer account, team ID, bundle identifiers | **Active** since 10 December 2026 (`docs/decisions.md` #68). Nothing in the repository depends on it: it builds, tests and runs with no team, and signing is local and opt-in (M0-19). The bundle identifiers and the app group are set (#69) |
| Network Extension and System Extension capabilities, Developer ID profiles | The capabilities are on, and the two development profiles for the test Mac exist. Spike S1's four sessions used them. Developer ID profiles before a version with an extension is notarized (1.1); 1.0 has none |
| Endpoint Security entitlement | **Granted** by Apple on 15 Dec 2026 (#78), on the request the owner filed on 11 Dec 2026 (#77). Nothing in the repository depends on it. The owner enables the capability and makes the client's development profile just before spike S6's first signed build. `eslogger` is not an interim source (#70) |
| Dedicated test Mac or VM for the network filter | **Available:** a dedicated Apple silicon test Mac. A macOS virtual machine was to be evaluated in spike S1 for the tests it can carry (`docs/decisions.md` #47) and was not tried. Work there is batched into one visit (#166). An agent may work there within decisions #63, #65 and #88: the owner types every password; he says yes in chat once at the start of a session for its listed steps that load, enable, replace or remove the filter or the Endpoint Security client, and each time for a step outside that list, a change to a security setting or a drill meant to cut the network; and he is within reach while a filter is loaded |
| A signed run of the app on the development Mac | Agreed run by run by the owner, who answers the keychain and types every password; the lead runs the app's signed build line and the run's steps (#167). One is waiting for a quiet Mac: whether macOS asks for a permission when the sensors are read (M1-07) |
| Trademark check on "16x Sight" | Open. Public use accepted with that risk (`docs/decisions.md` #3) |
| Legal name of the copyright holder, for `NOTICE` and file headers | **Decided:** Muhammad Naveed (`docs/decisions.md` #2, #177) |
| GitHub organization, security and conduct contacts, funding channel | Repository is under the owner's account for now. Security reports: private vulnerability reporting is on, handled as `docs/decisions.md` #17 says. Conduct contact and funding channel open |
| The Developer ID certificate, the notarization credentials and the key that signs updates (needed by 1.0; M6-01, M6-02) | Open. The owner makes them and keeps them in a keychain file of their own, in their own macOS account; none enters the repository (#171, #172, #181) |
| The host name for the list of versions, with its DNS record and GitHub Pages; and two switches on GitHub, immutable releases and `v` tags that nobody can move (needed by 1.0; M6-01, M6-02) | Open. Where it stands is decided: under the owner's own domain (#180, #182) |
| The artwork of the app's icon (needed by 1.0; M6-17) | **Done** on 24 December 2026 (#189) |
| The signatures of seven browsers, and WebKit's networking helper, read on the test Mac (M2-34; needed by 1.0) | Open. How a browser is known is decided (#175), and so is which are on the list (#190) |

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
| Releases | **Decided:** a train of versions, 1.0 to 1.4, with no separate preview; 1.0 needs no extension, no helper and nothing that Apple must grant (`docs/decisions.md` #169) |
| Contribution terms | **Decided:** Developer Certificate of Origin sign-off, no separate agreement (`docs/decisions.md` #12). The owner may reverse it before outside contributions arrive |
| Minimum system | **Decided: macOS 26 and later, Apple silicon only** (`docs/decisions.md` #46). The app came up on macOS 26.6.2 in a virtual machine on 24 December 2026, so it stays (#188). The rest of the smoke test there is planned before 1.0 (#169, M6-08) |
| Who makes 16x Sight, and who holds its name | **Decided:** made and maintained by Muhammad Naveed, whose own the name and the 16-cell mark are; affiliated with 16xBrains, which shows it in its portfolio (`docs/decisions.md` #177, #178) |
| App updates | **Decided: Sparkle 2**, the first dependency of the app besides GRDB (`docs/decisions.md` #171). The list of versions is published under the owner's own domain, and the disk image on GitHub Releases (#180) |
| Who signs a release | **Decided for 1.0:** Muhammad Naveed, on the owner's Mac, by a script, from a tag (`docs/decisions.md` #172, #179, #182). Signing in continuous integration is a later choice. GitHub may build the app without a signature, to compare with (#194) |
| The icon, and two ways the app behaves | **Decided** on 24 and 25 December 2026: the icon (`docs/decisions.md` #189); Escape does nothing in a window, as in System Settings (#192); and Activity goes by the hour on a day of addresses (#193) |
| How many agents and apps 1.0 must know | **Decided:** those read on real installs by the day of the release, seven today; ACT-2's twelve is not a condition of 1.0 (`docs/decisions.md` #173) |
| How a browser is known | **Decided:** Sight's own signed list, the person's default browser, or an app the person added; never an app's own registration (`docs/decisions.md` #175). Seven are on Sight's own list (#190), and a new default browser's stored past is cleared without a question (#191). Which of them can be taken off is the lead's #185 |
| Whether Sight says who operates an address | **Decided: not in 1.0,** which shows the address alone. No table is made, and nothing is measured for one (`docs/decisions.md` #176) |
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
