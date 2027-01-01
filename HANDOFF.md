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

Last updated: 1 January 2027.

| Area | State |
|---|---|
| **In work** | **The live wiring (M6-14).** Work resumed on 29 December 2026 after the pause of #217. Only what 1.0 needs is begun (`docs/decisions.md` #224) |
| Documentation pack | Written and reviewed for a public reader. Not yet reviewed line by line by the owner |
| Design | Closed 3 December 2026. Record in `docs/design/handoff/design-outcome.md`; spec, copy guide and tokens updated to match (P15) |
| Versions | Decided on 24 December 2026: the product comes out as a train of versions, and 1.0 needs no system extension, no helper and nothing that Apple must grant (`docs/decisions.md` #169). **No version has been released.** What 1.0 still needs is marked `Release: 1.0` in the backlog; the tickets for the release itself, M6-01 to M6-21, mostly have pieces on `main`. Roadmap §2.3 gives the checks for the sampled connections. Which version the parts that #169 does not name belong to is #170, with #186 and #195 |
| Code | As of 1 January 2027, with `main` at `2cebeaaa3`, no milestone is complete. Each ticket's state is in `docs/planning/backlog.md`. **Live and in demo mode** the meter, Glance and its four dropdowns, System, Now and the first two Settings tabs are in the app. System shows temperatures, fan speeds, the GPU and power where available. System and Glance group macOS services in one row. Help opens from the Help menu and the menu bar item's menu. **In live mode no connection is shown.** Now says "Connections aren't visible yet." **In demo mode** the sample day fills Now, Activity at 1× and 4×, Agents, Network at 1× and Glance. Apps with an agent inside have their own mark. Settings has "Privacy and data". With `--demo`, add `--demo-sampled` for the day as the sampler sees it at 1×, `--demo-first-run` for the first run or `--demo-hold` for a sample hold. An unsigned Debug build came up on macOS 26 in a virtual machine (#188) |
| Merged 24 to 26 December | The rules for browsers and sessions, stored days for the pages, Settings and the first order of a live start. Also the Help window, unsigned release and comparison builds, updater, uninstall in the packages, icon, notices and package pins. M1-36 added the app's own tests. M0-28 tests each package in a folder of its own. See decisions #181–223 and the tickets for the individual pieces |
| Merged 29 to 31 December | Some forty pull requests, 242 commits through `877b55fa8`. The sensors, sidebar and toolbar fixes, first run in demo mode, Help menus, macOS row and apps with an agent inside. The browser list and signature checks, the sampler's two limits, the lab without a filter and the hold on writing at startup. The README and build guide, first security fixes, signed half of the release script, update checks, uninstall views and build on two Macs. Decisions #224–254 give the rules |
| Merged 1 January | The recording parts behind `LiveWiring` (pull request #337), the day pages ready for live data (#338) and the signature rule in a browser's folder (#339). The notices for recording are on `main` with the pages (#255, in part). "Delete everything" passed the full build on `main` (#341). Its test helper now stops before it can commit when killed. Nothing at launch starts recording |
| Also on 1 January | LM Studio and GitHub Copilot CLI joined the registry. [The guide to adding an agent](docs/adding-an-agent.md) and the schema checks are in (M2-19). A click anywhere on an app row in System opens it (#213). The session engine handles admission after a wait and the two earlier failing streams. `Scripts/make-version-list` signs the disk image and list. The owner approved the release page in the form without a narrator (#269, line 13) |
| Small mends | The four-mark limit (#264), the lab's retries, the checks on browser counts, and the rule for unreadable runs in the daily jobs. The migration tests allow SQLite to spell an altered table differently. The release test checks for a program still running after interruption. The package check compares the lock file's digest with its manifest (M6-19) |
| Also on 1 January, vitals and connections | Silent sensors age on the corrected clock after an erase (M1-07). Reads and requests for capabilities have fifteen waking seconds each (M1-17). Glance and its dropdowns break lines across missed readings (M1-25). System allows ten waking seconds each for opening and reading history (M1-34). Stored days name apps and hosts by checked signatures (M2-41). A quit during a hold still fills in late signatures on stored process rows (M2-33 j). The heavy hour (M2-07) ran on a quiet Mac at load 2. For 10,000 connections it took 1.486 s elapsed and 1.414 s of CPU, 0.039% of one core over the hour against at most 0.05% |
| Also on 1 January, release and removal | The release script checks for Ctrl-C within a second while waiting (M6-01). Checks for updates started by a press end after two minutes (#265). In 24 of 24 tests of damaged marks the open record could be erased and recording resumed. After a restart the damaged record would not open (M6-16). The uninstall row and the change to `Scripts/check-packages` (M6-19) are still to come |
| M0, foundations | Done: the skeleton and continuous integration, the provider seam, the token pipeline, core types, logging, demo mode, local signing, the signed build for any Mac, and a faster build (M0-01, M0-02, M0-06 to M0-08, M0-12, M0-13, M0-16 to M0-19, M0-23 to M0-25, M0-27), with spikes S2, S5 and S7 (M0-04, M0-05, M0-15). Signed builds keep Xcode's output private (M0-29). Two Macs now share `Scripts/check` on GitHub (#252). The command still runs the whole build locally and includes the lab without a filter (M2-17). **Spike S1 (M0-03), the watch-only filter:** four sessions held on the test Mac, on macOS 27.2.1. The report (`docs/engineering/spikes/S1-network-filter.md`) is merged and says keep the plan, with seven changes, now in the tickets they touch. The ticket stays open, since the filter has not been run on macOS 26. **Spike S3 (M0-10), the capture path:** its first sitting was held on 23 December and the report of it is merged; the second is in the next visit. **Spike S6 (M0-14), the permission watch:** the client, the guard that holds it to notifications only, the build script, the host, the lab tool and the runbook are merged, never run. Spike S4's report (M0-09) is still to write. Tests that time themselves (M0-26): merged but for a few, with a time limit for each package's tests (#163). The longest packages start first (M0-28 a), and each package is tested in a folder that holds only what it says it needs, so one that nothing changed for can be passed by (M0-28 b, #214) |
| M1, vitals | The sampler, sources, per-process readings, history, meter, Glance, System feed, demo history, system events and app tests are on `main`. The sensors are live (#225). Old vitals use the same runs as connections (#233). The store keeps unknown gap reasons, with sleep itself left to 1.1 (#251). A7a to A7e are in Glance. A7f and separate menu bar items wait for 1.1. The 208 pt sidebar stays visible and scrolled content stops below the toolbar, seen in light and dark. The first run opens in demo mode (#242). Its check for "Privacy and data" in live Settings is on `main`. Both the tab and the first run appear in live mode with the next piece of M6-14. A second click closes Glance. The pressed look on macOS 27 waits until after 1.0 (#247) |
| M2, actors and connections | Done: the lineage resolver, the agent registry with nine entries at sequence 4, host names, the sentences, the rule for possible agents, and the first session engine (M2-04, M2-05, M2-10, M2-21, M2-23 to M2-27). M2-29 lists the disagreements in the longer runs of made-up streams. Merged in part: the sampling provider (M2-00), whole but for being started by the app; sessions (M2-06), up to the seam that gives them to the app; the connection record (M2-07): the store, the pipeline, its daily work with retention by age, the clearing of what is stored of a browser, the erase, a stored day told to Activity, to Network and to Now's lines since the last look, and one keeper of the day for the pages that say who runs, with no live source writing to it yet; names (M2-08) and the knowledge base's schema and lookup, with no services bundled (M2-09); in demo mode Activity (M2-11), Agents (M2-12, the list), Network (M2-13, at 1×, by service and by program), and Glance with agents and Now (M2-14; in live mode Now has the vitals alone); what the person says a program is (M2-28), which nothing asks live; the browsers' rule (M2-30), whole but for its piece for 1.2; and #164's conditions on the session engine (M2-39 a, b). M2-39 (e) is done and (f) is a stated limit. The three cases of (c) go with M2-35 in 1.1 (#262). Sight's file, the person's tables and the maker of this Mac's browser list are on `main`. The pipeline, store and reader use each program's signature (#226–229, #253, #259, #263). The pages can open a session from the list by its identifier and return to the list. The app has yet to use that route. M2-33 (a), (b), (i) and (j) and M2-36 (a) to (c) are done. M2-41 and M2-42 cover apps with an agent inside and the sampler's two limits |
| M3, control | Done as models with their tests: the policy and its compiler, the decision table's format, version 1, the evaluator with its caps, the holds and the review queue, policy in demo mode, and the reasons in words (M3-01 to M3-04, M3-06, M3-20, M3-21). Whether the longest decision keeps to 1 ms is still to be measured on a quiet Mac. The compiler is fed from the knowledge base, but for address blocks (M3-22). The hold prompt (M3-10) has its words, its view and its window, in demo mode (#160). **No build can stop or hold a connection** |
| M4, inspection | Done: the capture file reader and writer, and the filter language (M4-01, M4-03, M4-11, M4-12). The packet decoders (M4-02) are merged from Ethernet to UDP, with DHCP and HTTP/1.1 in clear text |
| Live recording | At each start the recording parts hold writes until the current nonempty browser list has cleared the record (#254, #256). The pages share which sessions are a browser's and start the day again when they learn of one. The services for "Delete everything" and the browser list are on `main` (M2-32, M6-16). The list stays fixed during deletion (#257). One transaction empties the record. Sight clears what it held in memory, then rebuilds the files (#258). The app calls neither service. The switch at launch is still to come (M6-14, piece 5). Glance is to show the latest look without asking for one (#266). No page may read `replaced` or `joined` until M2-29's correction lands (#201 a) |
| Built, kept aside, and not on `main` | **For later versions:** the question about a possible agent and Network's row at 4× (1.1); the look at what stands over the prompt when a click allows (M3-10, 1.2); DNS and the TLS handshake as packet layers (M4-02, 1.3), begun |
| Waits on the owner | The conduct address before release, the remaining reviews of Help and the README, the DNS record for the list of versions at the first release (#271) and both GitHub switches below. The owner put off the first signed and notarized trial (#246). Plan nothing around it until the owner raises it |
| Next, for 1.0 | **Live recording.** Start recording at launch (M6-14, piece 5) and state its measured cost (#270). Sight exceeds both CPU limits. Bring it within NFR-1 on both Macs before release (M6-23) unless the owner decides otherwise on new figures. The uninstall row (M6-03) and the processor and memory figures for agents (M2-15) wait for that switch. The owner chose a line under the row in Glance and a column in Agents (#268). **Screens.** Cite #269 in both wording changes. Lines 7–11, 19 and 22 go with uninstall. The other wording changes go together. Link the other screens to Help. Finish Help's wording with the uninstall and the proxy and VPN trial. Of M1-17's accessibility work only the roles at 1× remain for 1.0. **Release.** Complete the audits and macOS 26 smoke test, try a stranger's build and finish the README and changelog. Hold the second independent review (M6-13) once the live wiring is on `main`. Cover the signed build, the wiring, the browser list and the erase. The lab's `check` passed and ten minutes of soak ran. The full run on a quiet Mac remains (M2-17, roadmap §2.3) |
| Next, for later versions | No later work begins under #224. Before the first release that enforces anything, bound the list of versions (M6-22, #265). In 1.1 correct `replaced` and `joined` (M2-29). Also for 1.1 is the go decision for the filter extension (M2-01), which S1's report recommends and M2-02, M2-16 and the filter's half of M2-17 wait for. 1.2: a session's bounds (M2-38), before anything acts on them (#156). 1.3: DNS and the TLS handshake as packet layers (M4-02), and spike S3's second sitting. 1.4: spike S6's signed build, then its three sittings, and spike S4's report. A visit to the test Mac took place on 29 December. Roadmap §4 lists what remains for the next one (#166, no date set) |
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
| A signed run of the app on the development Mac | Agreed run by run by the owner, who answers the keychain and types every password; the lead runs the app's signed build line and the run's steps (#167). Both parts took place on 29 December. macOS asked for no permission to read the sensors (M1-07, #225) |
| Trademark check on "16x Sight" | Open. Public use accepted with that risk (`docs/decisions.md` #3) |
| Legal name of the copyright holder, for `NOTICE` and file headers | **Decided:** Muhammad Naveed (`docs/decisions.md` #2, #177) |
| GitHub organization, security and conduct contacts, funding channel | Repository is under the owner's account for now. Security reports: private vulnerability reporting is on, handled as `docs/decisions.md` #17 says. The conduct address stays a placeholder until the owner names it before 1.0 (#269, line 12). Funding channel open |
| The Developer ID certificate, the notarization credentials and the key that signs updates (needed by 1.0; M6-01, M6-02) | The certificate and notary credentials are in the owner's login keychain, untried with the script. The owner made the update key in the login keychain on 1 January 2027. macOS asked before it was used (#267). None enters the repository (#171, #181, #245, #246) |
| The host name for the list of versions, with its DNS record and GitHub Pages; and two switches on GitHub, immutable releases and `v` tags that nobody can move (needed by 1.0; M6-01, M6-02) | The owner approved publishing the address under his own domain (#180, #271). Nothing is served there yet. He will point the name to GitHub Pages with the first release. Both switches remain open (#182) |
| The artwork of the app's icon (needed by 1.0; M6-17) | **Done** on 24 December 2026 (#189) |
| The signatures of seven browsers, and WebKit's networking helper, read on the test Mac (M2-34; needed by 1.0) | **Met** on 29 December 2026. All seven and WebKit's networking process are listed (#190, #226) |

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
| App updates | **Decided: Sparkle 2**, the first dependency of the app besides GRDB (`docs/decisions.md` #171). The lead will publish the address of the list of versions and the public key together (#271). Only a release will carry both once that piece is on `main`. The disk image goes on GitHub Releases (#180). The private update key belongs in the login keychain with approval at each use (#267). The separate file trial never ran. M6-02 removes its files in a change of their own |
| Who signs a release | **Decided for 1.0:** Muhammad Naveed, on the owner's Mac, by a script, from a tag (`docs/decisions.md` #172, #179, #182). Signing in continuous integration is a later choice. GitHub may build the app without a signature, to compare with (#194) |
| The icon, and two ways the app behaves | **Decided** on 24 and 25 December 2026: the icon (`docs/decisions.md` #189); Escape does nothing in a window, as in System Settings (#192); and Activity goes by the hour on a day of addresses (#193) |
| How many agents and apps 1.0 must know | **Decided:** those read on real installs by the day of the release, nine at sequence 4; ACT-2's twelve is not a condition of 1.0 (`docs/decisions.md` #173) |
| How a browser is known | **Decided:** Sight's own signed list, the person's default browser, or an app the person added; never an app's own registration (`docs/decisions.md` #175). Seven are on Sight's own list (#190), and a new default browser's stored past is cleared without a question (#191). The recording parts now clear a browser added by an update at first start (#256). In a listed browser's folder, Sight keeps no destinations for a program with an unconfirmed signature. A program the kernel says is unsigned keeps its destinations (#259). Which can be taken off is the lead's #185 |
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
- The root `README.md` was rewritten to the blueprint on 30 December (M1-18, M6-10). Pictures from demo mode wait for the live grouping of agents (#67 c). The build guide is `docs/building-from-source.md` and the planning pack's index is `docs/README.md`.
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
