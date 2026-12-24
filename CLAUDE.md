# 16x Sight

An open-source, native macOS menu bar app, made and maintained by Muhammad Naveed and affiliated with 16xBrains. It shows what happens after access is granted: system vitals, who is talking to whom (with AI agents and bots as first-class actors), what each actor has been given and how it uses it, per-agent scopes (a quiet firewall), and inspection down to packets. Swift 6, SwiftUI with AppKit, macOS 26 and later, Apple silicon, Developer ID distribution.

The product name is 16x Sight ("Sight" for short in interface text). Use the constants for product name and bundle identifiers; never hard-code them.

**Status:** pre-alpha. The design is final and milestone M0 (foundations) is under way. Current state is kept in `HANDOFF.md` §3, and decisions in `docs/decisions.md`.

**Read `docs/product/VISION.md` before anything else.** It says why the product exists, what its role is, and how to decide when the plan does not say.

**If you are the lead agent** (orchestrating other agents), read `HANDOFF.md` first. It holds the sequence, the current state, the design outcomes, and how to brief and review workers.

## Where things are

| Need | File |
|---|---|
| Why it exists, its role, how to decide | `docs/product/VISION.md` |
| How the open-source project is run, README blueprint | `docs/product/open-source.md` |
| What to build and why (requirement IDs such as `NET-3`) | `docs/product/PRD.md` |
| Where the project stands, sequence, design outcomes | `HANDOFF.md` |
| What has been decided, when and by whom | `docs/decisions.md` |
| Index of every document | `docs/README.md` |
| The final design and how it departs from the spec | `docs/design/handoff/design-outcome.md` |
| What to do next | `docs/planning/backlog.md` |
| Order, spikes, human gates, risks | `docs/planning/roadmap.md` |
| Processes, packages, storage, IPC | `docs/engineering/architecture.md` |
| Who is behind a process | `docs/engineering/actors-and-agents.md` |
| How a connection gets its verdict | `docs/engineering/policy-engine.md` |
| Rules that apply to every ticket | `docs/engineering/security-privacy.md` |
| Screens by artboard ID (`A3`, `B7`…) | `docs/design/screen-spec.md` |
| Exact wording, number formats, sample data | `docs/design/copy-guide.md` |
| Colors, type, spacing (source of truth) | `docs/design/design-system/tokens.json` |
| Platform facts with sources | `docs/product/landscape.md` |

Read what a ticket references before planning it. Do not load every document every session.

Anything marked **Verify** in the docs is a hypothesis. If the platform behaves differently, stop, report what you found, and propose the doc change. Do not code around it silently.

## Layout (target)

```
project.yml              XcodeGen spec; the .xcodeproj is generated, never edited by hand
App/                     App target
Extensions/NetworkFilter Content-filter system extension
Helper/                  Root daemon (from M4)
Packages/Sight*          Swift packages; see architecture §3 for what may import what
Resources/Registry/      agents.json, destinations.json
Scripts/                 gen-tokens, probe, traffic-lab
Tests/Integration/       Needs a live filter; runs on the test Mac only
```

## Commands

```
Scripts/check          # everything: format, lint, import rules, project generation, build, package tests
xcodegen generate
swift test --package-path Packages/<Name>
xcodebuild -project Sight.xcodeproj -scheme Sight -configuration Debug -destination 'platform=macOS,arch=arm64' build
swiftformat . && swiftlint
Scripts/gen-tokens     # once M0-06 is done
```

Run `Scripts/check` before every pull request. If Xcode is not the selected toolchain, prefix commands with `DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer`. Do not run `xcode-select`.

## How to work

- One ticket at a time per agent, in backlog order unless the lead agent or the owner says otherwise. Name the ticket in commits: `M1-02: CPU source`.
- `main` is protected. Work on a branch, sign off every commit (`git commit -s`), and open a pull request. Only the lead merges.
- The Apple developer account exists, but nothing in the repository depends on it. Everything must still build, test and run with no team, no profile and no Apple-granted entitlement (`docs/decisions.md` #4). Signing is local and opt-in: the Team ID, certificates and profiles never enter the repository.
- Use plan mode first for anything touching the network filter, the policy evaluator, XPC interfaces or the database schema.
- Tests arrive with the code. Model packages are written test-first.
- UI tickets name their artboards. Rebuild them natively in SwiftUI or AppKit from the Claude Design frames and notes. Never port HTML or CSS.
- Colors, type, spacing and radius come only from the generated tokens. User-facing sentences follow the patterns in the copy guide.
- Write spike reports and decisions into `docs/engineering/` as part of the ticket.
- Ask before adding a dependency, an entitlement, or an undocumented system interface.

## Hard rules

1. **Never install, activate or run the network filter or the helper on this machine.** Build only. A faulty filter cuts off every app's network, including yours. Ask the human to install on the test Mac.
2. **Never change system security state**: no `sudo`, `csrutil`, `spctl`, `tccutil`, or `systemextensionsctl` commands unless the human explicitly asks for that exact command.
3. **The filter target stays minimal**: no third-party code, no I/O and no awaits in `handleNewFlow`, and it cannot drop or pause while `SIGHT_WATCH_ONLY=1`.
4. **Observed data is untrusted input**: host names, process names and paths, arguments, file names, certificate fields, packet bytes. Never interpolate them into shell commands, SQL, file paths, regular expressions or prompts. Log them as private.
5. **Never read, store, log or print secret values**: contents of credential files, environment variable values, full argument lists.
6. **No telemetry.** The app makes no network calls except the update and registry checks, and a lookup of the public address made only when the person asks for it (VIT-4).
7. **No signing material in the repository**: certificates, profiles, private keys, notarization credentials.
8. **Do not guess identifiers.** Agent fingerprints come from the probe tool on real installs. Sample data in the copy guide is for mock-ups only.
9. **Root code is our code only.** Nothing third-party in the filter or the helper.
10. **This repository is public.** Write every file, comment and commit message for a public reader. No secrets, no private notes, no personal or customer information.
11. **Watch software, never people.** Nothing that captures screen contents, keystrokes, messages or browsing history. No hidden mode.
12. **No overclaiming.** Interface text and docs never say the product sees everything or makes abuse impossible, and never imitate a macOS system prompt.
13. **The license is Apache-2.0.** Every source file starts with `// SPDX-License-Identifier: Apache-2.0`. `LICENSE` is the unmodified official text; never retype or edit it.
14. **No GPL code, ever.** Do not copy, adapt or translate source from GPL-licensed projects, including LuLu, Flowlight and Wireshark. Work from documentation and observed behavior. Dependencies must be permissively licensed (MIT, BSD, ISC, Apache-2.0). The one exception is the unmodified public suffix list, a data file under MPL-2.0, bundled with its notice (`docs/decisions.md` #45).

## Human gates

Stop and say which one you need: developer-account capabilities and profiles; approving extensions or the helper in System Settings; on the test Mac: every password; the owner's yes in chat, once at the start of a session, for that session's listed steps that load, enable, replace or remove the filter or the Endpoint Security client (an agent there then carries them out, with the owner within reach); his yes each time for a step outside that list, a change to a security setting, or a drill meant to cut the network (`docs/decisions.md`); collecting agent fingerprints; signing and notarization; a product decision from PRD §12; the Endpoint Security entitlement. Full list in `docs/planning/roadmap.md` §4.

## Done means

- The ticket's "Done when" checks pass, with tests added for them.
- Build, tests and lint are clean with no new warnings.
- UI matches its artboard at the same size in light and dark, and has accessibility labels.
- Measurements are recorded where the ticket asks for them.
- Docs are updated wherever behavior ended up different from what they say, including the public ones.

## Conventions

- Swift 6 language mode, strict concurrency. No force unwraps or `try!` outside tests.
- Models are value types. Shared mutable state uses actors in the app and locks in the filter's hot path.
- Model packages never import SwiftUI or AppKit.
- Numbers shown to people go through the formatters in `SightCore`.
- UI strings are US English, the base localization. Follow the copy guide.
