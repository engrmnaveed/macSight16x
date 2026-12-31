# 16x Sight — documentation

**Everything your Mac does, in plain sight.**

16x Sight is a planned open-source Mac menu bar app, made and maintained by Muhammad Naveed. It is affiliated with 16xBrains, which shows it in its portfolio. It is meant to show how the machine is doing and who is doing what on it, with AI agents and bots treated as first-class actors. It fills a gap in macOS: a permission is checked once, when it is granted, and after that little shows how it is used. 16x Sight is meant to be the account of what happens after the yes.

This folder holds the project's plans and design. They were written on 2 and 3 December 2026, and the design phase closed on 3 December 2026 ([decisions](decisions.md) #5). **Most of what is described here is not built yet.** For what exists today, start at the [front page](../README.md).

Statements about macOS behavior are sourced in [product/landscape.md](product/landscape.md). Anything marked **Verify** is a hypothesis that still needs confirming on a real machine.

## The idea in six lines

- **After the grant.** macOS is the authority and you make the decisions. Sight stands watch: it sees, remembers, tells, and holds the limits you set.
- **Actors, not processes.** "Claude Code, working in acme-api", not `node` (pid 48213).
- **One depth dial, 1× · 4× · 16×.** Sentences for anyone, tables for the curious, packets for engineers. 16× is where the name comes from.
- **Scopes, not popups.** Each agent gets a short list of what it may reach. Unusual things are queued for review. Interruptions are rare.
- **Open to inspection.** Free and open source under Apache-2.0, no telemetry, nothing leaves the Mac.
- **A helper, not a guarantee.** It gives you better oversight and does its best to assist.

## Where to start

| If you want to | Read |
|---|---|
| Understand why the project exists and how it decides | [product/VISION.md](product/VISION.md) |
| See what will be built, and in what order | [product/PRD.md](product/PRD.md), then [planning/roadmap.md](planning/roadmap.md) |
| Know what has been decided, when and by whom | [decisions.md](decisions.md) |
| Look at the final design | [design/handoff/design-outcome.md](design/handoff/design-outcome.md) |
| Build the app and run it | [building-from-source.md](building-from-source.md) |
| Add or correct an agent, bot or app | [adding-an-agent.md](adding-an-agent.md) |
| Help | [CONTRIBUTING.md](../CONTRIBUTING.md) |

## What is in here

At the repository root:

| File | What it is |
|---|---|
| [README.md](../README.md) | The front page: what exists today, what is planned, what it will not be able to see |
| [HANDOFF.md](../HANDOFF.md) | For the lead agent: the vision test, sequence, current state, design outcomes |
| [CLAUDE.md](../CLAUDE.md) | Project instructions Claude Code loads every session, including the hard rules |
| [.claude/rules/](../.claude/rules/) | Path-scoped rules for Claude Code: the network filter, Swift, the interface |

In `docs/`:

| File | What it is |
|---|---|
| [building-from-source.md](building-from-source.md) | The build guide, for somebody who has never seen the project: build the app, run it in demo mode and on your own Mac's figures, what to do when a step fails, how to remove it, and what works without an Apple developer account |
| [adding-an-agent.md](adding-an-agent.md) | Read a signature, prepare a registry entry and check the evidence in review |
| [decisions.md](decisions.md) | The record of decisions: date, decision, reason, who decided |
| **product/** | |
| [VISION.md](product/VISION.md) | Start here. Mission, the gap, the role, scope, why it is open |
| [PRD.md](product/PRD.md) | Requirements, releases, success measures, decisions |
| [open-source.md](product/open-source.md) | Apache-2.0 and what follows, what the public repository contains, README blueprint, going-public checklist |
| [landscape.md](product/landscape.md) | Reference products, platform facts, products in or near this space, the threat picture, with sources |
| **design/** | |
| [handoff/](design/handoff/) | The final design, exported from Claude Design: 69 artboards as web markup, for reference only. [design-outcome.md](design/handoff/design-outcome.md) is the record of what was chosen; [README.md](design/handoff/README.md) indexes the artboards |
| [screen-spec.md](design/screen-spec.md) | Every artboard by ID, with regions, content and states |
| [copy-guide.md](design/copy-guide.md) | Wording by depth, sentence patterns, one consistent sample data set |
| [help-pages.md](design/help-pages.md) | The help pages word for word, each sentence with the part of Sight it waits for |
| [design-system/README.md](design/design-system/README.md) | Brand book: the name, the 16-cell mark, color, type, voice, don'ts |
| [design-system/tokens.json](design/design-system/tokens.json) | Design tokens: the source of truth for color, type, spacing and radius |
| [design-brief.md](design/design-brief.md) | What was to be designed and the qualities to aim for |
| [claude-design-guide.md](design/claude-design-guide.md) | How the design phase was run: setup, the prompt playbook P0 to P15, review checklist, handoff |
| **engineering/** | |
| [architecture.md](engineering/architecture.md) | Processes, packages, storage, IPC, failure handling, permission watch |
| [actors-and-agents.md](engineering/actors-and-agents.md) | Attributing activity to agents, bots and sessions |
| [destinations.md](engineering/destinations.md) | Naming where a connection goes: the bundled public suffix list, host names, registrable domains, this Mac from the address, and the knowledge base of services (schema 1 of `destinations.json`, its reader and lookup) |
| [filter-language.md](engineering/filter-language.md) | The one filter language for connections and packets: its grammar, keys and values, the printed form and what makes two filters the same, limits and cost, errors with their proposed words, "Copy as filter", the strict reader of address text, how a filter is put to a record with three answers and what the match count says, what a recording started from a filter may take in and what is refused, what a filter reads of a packet and what a packet never gives away, and what the next pieces add |
| [name-sources.md](engineering/name-sources.md) | Reading a destination's name from DNS answers and TLS ClientHellos: the two parsers, their limits, what they cannot see, and how they are tested |
| [policy-engine.md](engineering/policy-engine.md) | Scopes, risk signals, verdicts, holds, pause |
| [releasing.md](engineering/releasing.md) | How a version's app is built from its commit, what it must be, the list of its files, and how anybody can compare a build with it |
| [security-privacy.md](engineering/security-privacy.md) | Threat model, data held, engineering rules, being open source, what a determined program can still do |
| [store.md](engineering/store.md) | The metrics store: tiers and retention, tables, intake from the sampler, a wrong clock, what a crash loses, size and read times |
| [updates.md](engineering/updates.md) | How the app updates itself: the library it uses, why that release, how its archive is pinned and how the pin is moved, what it adds to the app, the settings that hold it, when it starts and what a request says |
| [views.md](engineering/views.md) | The interface's input model, the rules its views keep (unknown is never zero, lines break at gaps), accessibility, sizes that are not tokens, and how a view is checked against its frame |
| `engineering/spikes/` | Reports from the M0 spikes, added as each one is done |
| [engineering/vitals/](engineering/vitals/README.md) | The vitals sources: the rules each follows, what is left out and why, and one notes file per source with its interfaces, comparisons and costs |
| **planning/** | |
| [roadmap.md](planning/roadmap.md) | Versions 1.0 to 1.4, milestones M0 to M6, spikes, human gates, risks |
| [backlog.md](planning/backlog.md) | Tickets for M0 to M4 and for the release of 1.0, outlines for M5 and the rest of M6. Each open ticket names its version, or says that no version waits for it or that it is open for the owner |

## How the work is done

The maintainer sets the direction and makes the product decisions. AI coding agents (Claude Code) do much of the writing. A lead agent reads the vision, [HANDOFF.md](../HANDOFF.md) and [CLAUDE.md](../CLAUDE.md), takes tickets from the [backlog](planning/backlog.md) in order, briefs a worker agent for each, and reviews the result before merging it. Every change reaches `main` through a reviewed pull request, and every commit carries a `Signed-off-by` line ([decisions](decisions.md) #9, #12). The instructions the agents follow are in this repository, so anyone can read how the work is directed.

Where things stand:

- **Design:** closed on 3 December 2026. The handoff in [design/handoff/](design/handoff/) is the final design ([decisions](decisions.md) #5).
- **Versions:** none is released. The product is planned as a train of versions, 1.0 to 1.4 ([decisions](decisions.md) #169; [roadmap](planning/roadmap.md) §2.1). 1.0 only watches, and needs no system extension, no helper and nothing that Apple must grant.
- **Build:** no milestone is complete. M1 (vitals) and M2 (see) are well under way, and M3 and M4 have started with work that needs nothing from Apple. Of the M0 spikes that need the test Mac, S1 (the network filter) has [its report](engineering/spikes/S1-network-filter.md) for macOS 27.2.1, with macOS 26 still to run; where the others stand is in [HANDOFF.md](../HANDOFF.md) §3.
- **Repository:** public from the start, as a pre-alpha ([decisions](decisions.md) #1). The rest of the going-public checklist in [open-source.md](product/open-source.md) §14 is due by the end of M1.

## Things to know before you rely on this

- **The network filter is the big risk.** macOS drops connections if a content filter crashes and stalls them if it hangs. The plan leaves it out of 1.0, keeps it tiny, runs it watch-only for a whole version (1.1) before it may stop anything, and requires a separate test Mac or virtual machine. Do not test it on your working machine.
- **Some capabilities depend on Apple.** The network filter needs a paid Apple developer account, which the maintainer now has; nothing in the repository depends on it ([decisions](decisions.md) #68). Seeing permission changes and file reads needs the Endpoint Security entitlement, which Apple grants case by case and granted to the project on 15 December 2026 ([decisions](decisions.md) #78). What needs nothing from Apple is built first, and the rest sits behind a provider seam ([decisions](decisions.md) #4). 1.0 ships without either. The vision is incomplete until the permission watch is built on Endpoint Security, which is planned for 1.4.
- **"Impossible" is not on offer.** The product is meant to make abuse of a permission hard to do unnoticed and easy to stop. The docs say plainly what it cannot see, and the public materials must too.
- **The space is active.** Outbound, Flowlight, ACTVT, Little Snitch and a growing list of agent monitors each cover part of this ([landscape](product/landscape.md) §3). The bet is on putting it together, in the open, so that a non-specialist can read it.
- **No version has a date.** The estimates in the roadmap are planning figures from before the versions, one for each area of work.
- **1.0 shows a sample.** It is planned to look at connections every few seconds, so it can miss short ones. It gives addresses alone: not the names that programs asked for, not who operates an address ([decisions](decisions.md) #176), and no sizes. It does not cover system services or other accounts ([roadmap](planning/roadmap.md) §2.1).
- **macOS 26 is the minimum, and the app has had one short look on it.** Its tests run on macOS 27. On 24 December 2026 an unsigned debug build started on macOS 26.6.2, in a virtual machine, and its meter, Glance and pages came up. The sources that read the hardware, the keyboard alone, VoiceOver and a signed build have not been tried there. The rest of the smoke test is planned before 1.0 ([decisions](decisions.md) #46, #169, #188).
- **The design is reference, not code.** The handoff is web markup. The product is rebuilt natively in SwiftUI and AppKit, and nothing from the handoff is copied into the app. The color tokens were contrast-checked when they were made (4.5:1 for all text on all surfaces, both themes; see the [brand book](design/design-system/README.md)).
