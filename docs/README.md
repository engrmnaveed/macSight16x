# 16x Sight — planning pack

**Everything your Mac does, in plain sight.**

16x Sight is an open-source Mac menu bar app by 16xBrains. It shows how the machine is doing and who is doing what on it, with AI agents and bots treated as first-class actors. It fills a gap in macOS: a permission is checked once, when it is granted, and after that little shows how it is used. 16x Sight is the account of what happens after the yes.

This file is the index to the planning pack, written 2–3 December 2026. Nothing here has been built or tested yet. Before the repository is opened to the public, this file is replaced by the public README described in `docs/product/open-source.md` §6.

Statements about macOS behavior are sourced in `docs/product/landscape.md`. Anything marked **Verify** still needs confirming on a real machine.

## The idea in six lines

- **After the grant.** macOS is the authority and you make the decisions. Sight stands watch: it sees, remembers, tells, and holds the limits you set.
- **Actors, not processes.** "Claude Code, working in acme-api", not `node` (pid 48213).
- **One depth dial, 1× · 4× · 16×.** Sentences for anyone, tables for the curious, packets for engineers. 16× is where the name comes from.
- **Scopes, not popups.** Each agent gets a short list of what it may reach. Unusual things are queued for review. Interruptions are rare.
- **Open to inspection.** Free and open source under Apache-2.0, no telemetry, nothing leaves the Mac.
- **A helper, not a guarantee.** It gives you better oversight and does its best to assist.

## What is in here

```
README.md                         This file
HANDOFF.md                        For the lead agent: vision test, sequence, current state, design outcomes
CLAUDE.md                         Project instructions Claude Code loads every session
claude-rules/                     Path-scoped rules for Claude Code. Move these into .claude/rules/

docs/product/
  VISION.md                       Start here. Mission, the gap, the role, scope, why it is open
  PRD.md                          Requirements, releases, success measures, decisions
  open-source.md                  Apache-2.0 and what follows, what the public repo contains, README blueprint, checklist
  landscape.md                    Reference products, platform facts, competitors, threat picture, with sources

docs/design/                      → for Claude Design
  claude-design-guide.md          How to run it: setup, a 16-step prompt playbook, review checklist, handoff
  design-brief.md                 What to design and the qualities to aim for
  screen-spec.md                  Every artboard by ID, with regions, content and states
  copy-guide.md                   Wording by depth, sentence patterns, one consistent sample data set
  design-system/README.md         Brand book: the name, the 16-cell mark, color, type, voice, don'ts
  design-system/tokens.json       Tokens in the shape Claude Design's Design System type reads

docs/engineering/                 → for Claude Code
  architecture.md                 Processes, packages, storage, IPC, failure handling, permission watch
  actors-and-agents.md            Attributing activity to agents, bots and sessions
  policy-engine.md                Scopes, risk signals, verdicts, holds, pause
  security-privacy.md             Threat model, data held, engineering rules, being open source

docs/planning/                    → for Claude Code
  roadmap.md                      Milestones M0–M6, spikes, human gates, risks
  backlog.md                      Tickets for M0–M2, outlines for M3–M6
```

## How to use it

**1. Decide the open items.** They are listed in `HANDOFF.md` §3 and PRD §12. Two cannot wait: the Apple Developer account capabilities, and the Endpoint Security entitlement request (Apple's lead time is outside your control, and the permission watch depends on it).

**2. Design first.** Give Claude Design the `docs/design/` folder only, not the whole project. Follow `docs/design/claude-design-guide.md`: create the design system (prompt P0), then work through P1 to P15. Start with the menu bar meter and the Glance popover. They carry the product. When the design is approved, export it with "Hand off to Claude Code" and let step P15 fill in `HANDOFF.md` §4.

**3. Build.** Open this folder in Claude Code and start the lead agent:

```
Read docs/product/VISION.md, HANDOFF.md and CLAUDE.md. You are the lead agent for this project.
Report where things stand and what you need from me before starting M0-01.
```

The lead agent works ticket by ticket from there. The six spikes in M0 come before any feature work, because their answers can change the architecture.

**4. Open it.** When there is a working app to show (recommended: end of M1), run the going-public checklist in `docs/product/open-source.md` §14.

## Things to know before you rely on this

- **The network filter is the big risk.** macOS drops connections if a content filter crashes and stalls them if it hangs. The plan keeps that component tiny, runs it watch-only for a whole milestone, and requires a separate test Mac or VM. Do not test it on your working machine.
- **The permission watch depends on Apple.** Seeing permission changes and file reads needs the Endpoint Security entitlement, which Apple grants case by case. 1.0 can ship without it, but the vision is incomplete until it arrives.
- **"Impossible" is not on offer.** The product makes abuse of a permission hard to do unnoticed and easy to stop. The docs say plainly what it cannot see, and the public materials must too.
- **The space is active.** Outbound, Flowlight, ACTVT, Little Snitch and a growing list of agent monitors each cover part of this. The bet is on putting it together, in the open, so that a non-specialist can read it.
- **Estimates are planning figures**, about five to six months to 1.0 for one engineer directing Claude Code with design support, after the design phase. Re-baseline after the spikes.
- **Color tokens were contrast-checked** (4.5:1 for all text on all surfaces, both themes). Everything else about the visual design is a starting proposal for Claude Design to explore.
