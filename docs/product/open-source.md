# 16x Sight — open-source plan

How the project is run in the open. It is written for the owner (decisions in §2), for the maintainers and the agents working on the project (what to prepare and when), and as the source for the public documents on GitHub. The reasons for being open are in `VISION.md` §5.

The repository is public from the start, as a pre-alpha (`../decisions.md` #1). No version has been released yet. Where this plan describes the product, it describes what is planned.

This is not legal advice. The license and trademark points still need a qualified review. The trademark check is open (§2).

## 1. Position

Decided by the owner on 3 December 2026:

- 16x Sight is free and open source, under the **Apache License 2.0**.
- Income, if any, is voluntary support from people who value it. Otherwise the return is reputation.
- The maintainer is the first user, running it while building other products.
- It is a helper. It gives the person better oversight of their own Mac and does its best to assist. It never claims that abuse is impossible, never runs hidden, and never watches people.
- No paid tier, no telemetry, no paid labels.

Being open also helps with the product's dependence on Apple. When macOS changes an interface the product relies on, anyone affected can see the breakage and send the fix, and the public-interest case for the entitlements is easier to make.

## 2. Decisions

Numbers in the last column refer to the project's record in `../decisions.md`.

| # | Decision | State |
|---|---|---|
| 1 | When the repository opens | **Decided: public from the start**, as a pre-alpha, after a readiness pass. The rest of the going-public checklist (§14) is due by the end of M1 (#1) |
| 2 | Contribution terms | **Decided: Developer Certificate of Origin.** Every commit carries a `Signed-off-by` line (`git commit -s`). No separate contributor agreement: the license already sets the terms for contributions (#12) |
| 3 | Where it lives | **Decided for now:** under the owner's GitHub account. Moving it to an organization later is a transfer, not a rewrite (#8) |
| 4 | Funding channel | Open. Recommended: GitHub Sponsors. Until one is chosen, the README links none |
| 5 | Contacts | Security reports: **decided**, GitHub's private vulnerability reporting. A security e-mail address is published only once a monitored one exists (#14). Conduct reports: open. The contact must be monitored |
| 6 | Trademark | **Decided:** the name is used publicly before a trademark check, as an accepted risk (#3). The check is still to do. The name and the 16-cell mark are Muhammad Naveed's own (#178). Whether to register the name is open; if it is done, it is in that name |
| 7 | Copyright holder | **Decided:** "Copyright 2026 Muhammad Naveed". `NOTICE` and the README name Muhammad Naveed as its maker (#2, #177) |

## 3. License: Apache-2.0

Chosen over GPL-3.0 for the widest adoption and reuse, including in the maintainer's own later products.

What it means in practice:

- Anyone may use, change and redistribute the code, including inside closed products, as long as they keep the license and notices.
- Everyone who contributes, the maintainer included, grants users a patent license for what they contribute.
- Contributions come in under the same license unless the contributor says otherwise.
- The license does not grant any right to the name or marks (§4).

What follows from the choice:

- **A fork can go closed.** The license allows it. What protects users is the name, which a fork may not use, and signed official releases (§10). The project's standing has to come from being the version people can inspect.
- **No code from GPL projects.** LuLu, Flowlight and Wireshark are GPL-licensed. Their code cannot be copied or adapted into this repository. Learn from their documentation and behavior, never from their source while writing ours. This is a hard rule in `CLAUDE.md`.
- **Dependencies must be compatible**: MIT, BSD, ISC, Apache-2.0 and similar permissive licenses. Nothing GPL or LGPL. GRDB and Sparkle are MIT-licensed. Check every new dependency.
- **One license for the whole repository**: code, data files (`agents.json`, `destinations.json`) and documentation. Simple for contributors and for anyone reusing the data. One data file is a named exception (`../decisions.md` #45): the destinations knowledge base (M2-09) bundles the unmodified public suffix list, which is under MPL-2.0, with its license notice in `NOTICE`, and no MPL-licensed code is used.

Files to add (ticket M0-12):

- `LICENSE`: the unmodified Apache License 2.0 text, taken from apache.org. Do not retype or edit it.
- `NOTICE`: the product name, the copyright line with the legal holder from §2, and attributions that dependencies require. The app carries it and `LICENSE` in its resources, and no release is made without them (`../engineering/releasing.md` §4).
- A one-line header in every source file: `// SPDX-License-Identifier: Apache-2.0`. CI checks for it.

## 4. What is open and what is not

**Open:** all source for the app, the extensions and the helper; the data files; design tokens; build and release scripts; this planning pack; the issue tracker and discussions.

**Not open:**

- Signing certificates, notarization credentials, and the private keys that sign updates and data files.
- The name and marks. Apache-2.0 grants no trademark rights. A fork may not call itself 16x Sight. A security tool that can be impersonated is a way to attack its own users.
- Vulnerability reports, until fixed.

There is no private user data to keep closed, because none is collected.

## 5. What the public repository contains

Because the repository is public from the start (`../decisions.md` #1), "first push" below means before the first commit reaches GitHub.

| File | Purpose | Ready by |
|---|---|---|
| `README.md` | The front door. Blueprint in §6 | First push, as a pre-alpha README; to the full blueprint in M1 (M1-18) |
| `LICENSE`, `NOTICE` | The Apache-2.0 text, and the copyright and third-party notices | First push (M0-12) |
| `CONTRIBUTING.md` | How to build, test and propose a change. The lanes in §8 | First push (M0-12) |
| `SECURITY.md` | How to report a vulnerability privately, and what to expect | First push (M0-12) |
| `CODE_OF_CONDUCT.md` | Contributor Covenant, with a working contact | First push (M0-12) |
| `GOVERNANCE.md` | Who decides, and how (§12). One page | First push |
| `TRADEMARKS.md` | What forks and articles may and may not do with the name | First push |
| `CHANGELOG.md` | Human-written, per release | First release |
| `docs/` | This pack, reviewed for public readers. Index in `docs/README.md` | First push |
| `.github/` | Issue forms, pull request template, `CODEOWNERS`, workflows | M0-12 |

## 6. README blueprint

In this order. Keep it under about 250 lines and link out for depth.

Until there is a release, the README follows this blueprint only as far as the truth allows. It has the steps to build from source, since the app can be built, and [the build guide](../building-from-source.md) has them in full. It has no screenshots (§7) and no steps to install, and it says of each part whether it works today or is planned. Design mock-ups are never shown as if they were the product.

The product comes out version by version (`../decisions.md` #169; `../planning/roadmap.md` §2.1), and the README describes the version that can be downloaded: what it shows, what it does not see, and what it asks for. What a later version adds is one short list, labeled planned, with no date.

1. **Name, one-line promise, one screenshot.** "Everything your Mac does, in plain sight." The Glance popover.
2. **What it is.** Three sentences. Say "open source" and "everything stays on your Mac" here.
3. **What it shows you.** The three rings from `VISION.md` §4, as far as the version goes, one screenshot each. For 1.0 that is vitals, and who is connected to where, by app and agent.
4. **What it cannot see.** A short list from `../engineering/security-privacy.md` §3. This comes before installation on purpose. For 1.0 it begins with what a sample leaves out: short connections, the names that programs asked for, sizes, system services and other accounts. It also says that 1.0 cannot stop anything.
5. **Status.** What works today, what is planned, which macOS versions were tested. Never describe a planned feature in the present tense.
6. **Install.** Download the signed build, and how to verify it (§10).
7. **Build from source.** What works with no Apple developer account, and what needs one (§9).
8. **Permissions it asks for, and why.** One table: permission, what it enables, when it is asked, what happens if you say no.
9. **Privacy.** What is stored, where, for how long. Nothing leaves the Mac.
10. **How it works.** One diagram and a paragraph. Link to the architecture.
11. **Contributing.** Lead with the two easiest ways: add an agent, add a service.
12. **Security.** How to report. Never through a public issue.
13. **Support the project.** One line and a link. Voluntary.
14. **License and name.**
15. **Thanks.** The work this builds on or learned from: LuLu and Objective-See's tools, Stats, Wireshark, iStat Menus.

## 7. Standards for everything public

- **True today.** If the code does not do it yet, the text says "planned".
- **Limits stated.** Every page that says what the product sees also says what it does not.
- **Checkable.** A claim about behavior links to the code or the test that proves it.
- **No fear, no superlatives.** No "military-grade", "bulletproof", "total protection". The voice is the copy guide's.
- **Screenshots come from demo mode** with the sample data. Never a real machine's activity. And none is taken until the live product makes every row the sample shows (`../decisions.md` #67).
- **Kept current.** Updating public docs is part of a ticket's "done" whenever behavior changes.
- **Written for a stranger.** No internal shorthand, no names of people outside the maintainer list, nothing that only makes sense with this planning pack open.

## 8. Contributing: the lanes

| Lane | Examples | Review | Needs an Apple developer account |
|---|---|---|---|
| **Data** | A new agent fingerprint; a service for the knowledge base | One maintainer. Schema and validation run in CI | No |
| **Docs and translations** | Guides, corrections, localized strings | One maintainer | No |
| **Logic packages** | Packet decoders, vitals sources, sentence templates, parsers | One maintainer. Tests required | No |
| **Interface** | Screens and components, built against demo mode | One maintainer. Must match the approved artboard | No |
| **Privileged code** | The network filter, the helper, the Endpoint Security extension | Two maintainers, after a design discussion in an issue. Maintainers only at first | Yes |

Rules for the data lane, because it is the most valuable and the easiest to poison:

- An agent fingerprint comes from the probe tool's output on a real installation, pasted into the pull request. Never from memory or guesswork.
- A service entry needs a public source for who operates the domain.
- A label cannot be bought. No payment, sponsorship or request from a vendor changes how a service or agent is described.
- Contributed data is untrusted input until reviewed. It is signed only at release.

## 9. Building from source: what to tell people

Be direct about Apple's requirements. They are the main surprise for contributors.

- **Works for everyone:** every Swift package builds and tests with SwiftPM. The app runs in demo mode with built-in sample data, with no extension, helper or permission.
- **Needs a paid Apple developer account:** running the network filter, which requires the Network Extension capability and a Developer ID or development profile.
- **Needs Apple's approval:** the Endpoint Security extension. Its entitlement is issued per developer team on request.
- **Do not test the network filter on your main machine.** A faulty filter interrupts every app's network. Use a spare Mac or a virtual machine.

## 10. Release integrity

There is no release yet. For 1.0 this is decided (`../decisions.md` #171, #172, #179 to #182, #194). On `main` are the script that builds, signs and notarizes, the comparison of two builds, and GitHub's build to compare with ([releasing.md](../engineering/releasing.md)). The part that signs has not run with a real certificate yet, and nothing has been published:

- An official build is made from a tagged commit, by a script on the owner's Mac, signed and notarized by Muhammad Naveed, and published with its checksums, so a download can be traced to the source that produced it. The owner's credentials stay in that Mac's keychain.
- GitHub's machine builds the same tag unsigned, and the files of the two builds are compared as they were before the signature, since a signature changes the files it signs. No version is published while a file that differs has no written reason. What was compared, and what was not, is published with the build.
- A tag is used once, and a published release is not changed: a mistake is mended by a new version.
- The disk image is downloaded from GitHub Releases. The list of updates is published under the owner's own domain, and signed with a key that the owner keeps outside the repository. The data files of 1.0 are built into the app. When they are published between releases as well, from 1.1 on, they are signed with a key kept the same way.
- Pull requests from forks never run with access to secrets.
- Signing in CI, with a maintainer's approval for each release, is a later choice.
- The README says where official builds come from, and that anything else is not 16x Sight.

## 11. Security reports

- Private channel only: GitHub's private vulnerability reporting (`../decisions.md` #14). A security e-mail address is added only once a monitored one exists.
- First response within three working days. A fix or a plan within thirty.
- Coordinated disclosure, with credit to the reporter if they want it.
- Published advisories for anything that affected a release.
- No bounty unless the owner decides to fund one.
- A reporter is never asked to open a public issue.

## 12. Governance

- Muhammad Naveed maintains the project and has the final say. `VISION.md` is the tie-breaker.
- Decisions are made where people can read them: issues and discussions, not private chat.
- A change to privileged code, to the data schemas, or to the vision starts as a written proposal in an issue.
- Supporters and sponsors have no say over what the product reports.
- People who contribute well over time can be invited to become maintainers. Write down how, once it has happened once.

## 13. Funding

Voluntary support, through the channel chosen in §2. Say publicly what it pays for.

Never:

- A paid tier for any protection or visibility feature.
- Advertising, data sales, or affiliate links.
- Paid placement: a vendor paying to be recognized, labeled as trusted, or left out.

## 14. Going-public checklist

The repository is public from the start, as a pre-alpha (`../decisions.md` #1). The items marked *first push* are part of the readiness pass before the first commit reaches GitHub. The rest are due by the end of M1.

- [ ] `LICENSE` (unmodified Apache-2.0 text) and `NOTICE` present. SPDX headers on every source file. *First push.*
- [ ] No file in the repository derives from GPL-licensed code. Every dependency has a compatible license. *First push, and in every review after it.*
- [ ] `TRADEMARKS.md` written. *First push.* Name checked for conflicts: still open; the name is used publicly before the check, as an accepted risk (`../decisions.md` #3).
- [ ] History scanned for secrets and personal data. Start from a clean history if in doubt. *First push.*
- [ ] Every doc reviewed for a public reader: tone toward other products is factual, no internal notes remain. *First push.*
- [ ] A pre-alpha README that says plainly that nothing is built yet. *First push.* README written to the blueprint, with real screenshots from demo mode: by the end of M1.
- [ ] A person who has never seen the project builds it from a clean clone by following the docs.
- [ ] Security and conduct contacts tested by sending to them.
- [ ] Private vulnerability reporting on. Branch protection and `CODEOWNERS` on. *First push* (`../decisions.md` #9, #14).
- [ ] CI green from a fork, with no access to secrets.
- [ ] Ten issues labeled as good first contributions, most of them in the data lane.
- [ ] The owner has read the README and signed off. *First push, and again for the M1 README.*
