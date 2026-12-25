# 16x Sight

**Everything your Mac does, in plain sight.**

> **Status: pre-alpha.** The design is finished, and the first version, 1.0, is being built. **There is nothing to download or install yet.** An app can be built from source: it shows a menu bar meter, Glance (the panel that opens from it) and the main window's System overview, with this Mac's vitals. In demo mode it shows them with sample data, and with them the Now, Activity, Agents and Network pages of a made-up day. Everything else this page describes is planned.

## What it is

16x Sight is a planned open-source menu bar app for macOS, made and maintained by Muhammad Naveed. It is affiliated with 16xBrains, which shows it in its portfolio. It is meant to show what software does on your Mac after it has been given access: how the machine is doing, who is talking to whom (with AI agents and bots as first-class actors), what each one has been granted and how it uses it, and limits you set per agent. Everything it records will stay on your Mac.

## The gap it fills

A Mac asks before it hands over something sensitive: the camera, the microphone, your files, control of the computer. It asks once. After the yes, macOS gives little account of what is done with that access.

- We found no built-in report on the Mac that says which app used a permission, when, and how much. Apple's App Privacy Report answers that question on iPhone and iPad.
- An app that may reach the internet may reach any of it. Apart from command-line tools that list raw addresses, nothing built in shows where your data goes.
- A permission granted in a hurry stays granted. Nothing reminds you it is there, or tells you it has never been used.

AI agents and always-on bots make that gap harder to live with. They act on their own initiative, run other tools, and can inherit the permissions, keys and logins of the person who started them. 16x Sight is meant to be the account of what happens after the yes. Sources are in [docs/product/landscape.md](docs/product/landscape.md) §2.

> macOS is the authority. The decision is yours. Sight is the guard that stays at its post.

Sight will not replace macOS security, grant permissions or decide for you. It is meant to see, remember, tell, and hold the limits you set.

## What is planned

Of this section, most of the vitals exist, without the temperatures. Parts of Activity exist in demo mode only: the app does not show the connections of your own Mac yet.

| Ring | What it covers |
|---|---|
| **Vitals** | CPU, memory, disk, network, battery and temperatures in the menu bar |
| **Activity** | Who is talking to whom: each connection attributed to an app, an agent, a bot or the system, down to packets on request |
| **Accountability** | What each one has been granted and how it uses it: permissions, keys, connected tools, exposure to the network, startup items. Limits per agent |

Two ideas run through all of it. Activity is shown by actor ("Claude Code, working in acme-api"), not by raw process. And lists and details open at three depths: plain sentences at 1×, names and numbers at 4×, connections and packets at 16×.

It is planned to come out version by version ([decision 169](docs/decisions.md)):

| Version | What it is planned to add |
|---|---|
| **1.0** (being built) | Vitals: the menu bar meter, Glance, the System section and history. And who is connected to where, by app and agent, with its history. It only watches, and it needs no system extension and no helper |
| **1.1** | A network extension that still only watches: connections with their names and sizes, where they can be seen. And the 4× and 16× depths of the pages that show connections, which 1.0 shows at 1× alone |
| **1.2** | Control: scopes per agent, Watch, Guard and Lockdown modes, a review queue, a hold prompt, pause |
| **1.3** | Inspection: packet recording scoped to one agent session, a packet view, export in the pcapng format Wireshark opens |
| **1.4** | Access and the permission watch: keys (names and locations only, never values), connected tools, programs reachable from the network, startup items. Permission grants and observed use where macOS gives a signal, which depends on an entitlement from Apple, granted on 15 December 2026 |

**What 1.0 will not see.** It will look at connections every few seconds, so what it shows will be a sample, and short connections can be missed. "Where" will be an address alone, without who operates it: the names that programs asked for, and how much each connection sent and received, come with 1.1. System services and other accounts will not be included, and 1.0 will not be able to stop anything.

No version has a date, and a part of one may move to a later one. The areas of work behind the versions are in the [roadmap](docs/planning/roadmap.md).

What needs nothing from Apple comes first. The network filter needs a paid Apple developer account, which the maintainer now has. So far only a test filter that can do nothing but watch has run, on a dedicated test Mac; the product's filter is not built yet. The permission watch needs the Endpoint Security entitlement, which Apple grants case by case and granted to this project on 15 December 2026; nothing that uses it has run yet. Both are planned behind a seam, so they can be added without reshaping the app, and the app should be useful without them. Nothing in the repository depends on the account: it builds, tests and runs with no team, and signing with a team is local and optional ([CONTRIBUTING.md](CONTRIBUTING.md#signing)).

The target is macOS 26 or later on Apple silicon. Its tests run on macOS 27. On macOS 26 it has had one short look so far, in a virtual machine: an unsigned development build started, and its menu bar meter, Glance and its pages came up. The rest of that smoke test is planned before 1.0 ([decision 188](docs/decisions.md)). Releases are planned as a signed, notarized direct download, beside building from source; there will be no Mac App Store edition ([decision 46](docs/decisions.md)). Details are in the [requirements](docs/product/PRD.md) and the [roadmap](docs/planning/roadmap.md).

## Commitments

- **Free and complete.** No protection or visibility feature is held back for a paid tier.
- **No telemetry.** No accounts, no advertising, no sale of data. The only network calls planned are checks for app updates and for the lists Sight uses to name agents and services, each with an off switch and each shown in the app's own activity, and a lookup of your public address made only when you ask for it.
- **Watches software, never people.** No screen contents, keystrokes, clipboard, messages or browsing history. No hidden mode: while it runs, its menu bar item is visible. It reports only to the person at the Mac.
- **A helper, not a guarantee.** It is meant to give you better oversight of your own Mac and to do its best to assist. It will miss things, it will say where, and it never claims that abuse is impossible.
- **Open to inspection.** Every component that ships will be in this repository. Support, if the project ever takes it, is voluntary and never buys influence over what the product reports.

## What it will not be able to see

Stated before the product is built, on purpose. Even when every planned version is out:

- **What was said.** Most traffic is encrypted. Sight is planned to show who talked to whom and how much, not the content.
- **Some names.** Encrypted DNS, Encrypted Client Hello and connections to bare addresses hide where a connection goes. Sight will say "name hidden".
- **What is sent to an allowed place.** Scopes narrow where data can go. They do not judge the data. An agent can still push to a repository it is allowed to reach.
- **Work done through another program** that has its own access: a browser, a cloud command-line tool with a saved login, a connected tool that runs on the provider's side.
- **Inside proxies, containers and virtual machines.** Their traffic appears as the proxy or the virtual machine.
- **Agents that run in the cloud.** Only what runs on this Mac.
- **The use of some permissions.** macOS gives no signal we know of when Accessibility or Automation is used. Sight can show that an app has the permission, not what it does with it.
- **Harm that needs no network**, such as deleting files or changing code. Sight is not a sandbox and not antivirus.
- **Intent.** Signals show that something is unusual. They do not prove it is malicious.

The full lists are in [docs/engineering/security-privacy.md](docs/engineering/security-privacy.md) §3 and [docs/product/landscape.md](docs/product/landscape.md) §5.

## Follow or help today

There is no app to download yet. You can:

- **Build it from source** by following [CONTRIBUTING.md](CONTRIBUTING.md), and run it with `--demo` to see the meter, Glance and the main window's System, Now, Activity, Agents and Network pages on sample data (`--demo --demo-no-battery` for a sample Mac without a battery, `--demo --demo-hold` for the prompt about a held connection, `--demo --demo-sampled` for the day as Sight sees it without a network extension). Demo mode shows sample data, not your Mac's, and parts that are planned for later versions, such as that prompt: no build can hold or stop a connection yet. No Apple developer account is needed.
- **Read the plans** and tell us what is wrong or unclear by opening an issue. Start with the [vision](docs/product/VISION.md), then the [requirements](docs/product/PRD.md) and the [roadmap](docs/planning/roadmap.md).
- **Watch the repository.** Work arrives as pull requests.
- **Contribute** by following [CONTRIBUTING.md](CONTRIBUTING.md). Every commit carries a Developer Certificate of Origin sign-off (`git commit -s`). Later, the easiest way to help will be adding agents and services to the lists Sight uses to name them. That path is not open yet.
- **Report a security problem privately**, as [SECURITY.md](SECURITY.md) describes. Please never in a public issue.

Everyone taking part follows the [code of conduct](CODE_OF_CONDUCT.md). How decisions are made is in [GOVERNANCE.md](GOVERNANCE.md).

## How the work is done

The product will be native: Swift 6, SwiftUI and AppKit. The maintainer sets the direction and makes the product decisions, and AI coding agents (Claude Code) do much of the writing. The instructions they follow are in [CLAUDE.md](CLAUDE.md) and [HANDOFF.md](HANDOFF.md). Every change reaches `main` through a reviewed pull request, and decisions are recorded in [docs/decisions.md](docs/decisions.md).

## Documentation

| Document | What it covers |
|---|---|
| [docs/README.md](docs/README.md) | Index of every planning and design document |
| [Vision](docs/product/VISION.md) | Why the project exists, its role, and how to decide when the plan does not say |
| [Requirements](docs/product/PRD.md) | What will be built, with requirement IDs and priorities |
| [Roadmap](docs/planning/roadmap.md) | Versions, areas of work, spikes, the steps that need a person, risks |
| [Architecture](docs/engineering/architecture.md) | Processes, packages, storage, failure handling |
| [Security and privacy](docs/engineering/security-privacy.md) | Threat model, the data it will hold, engineering rules, limits |
| [Open-source plan](docs/product/open-source.md) | How the project is run in the open |
| [Decisions](docs/decisions.md) | What has been decided, when, and by whom |
| [Design](docs/design/handoff/design-outcome.md) | The final design: a reference for the native build, not the product |

## License

Apache License 2.0. See [LICENSE](LICENSE) and [NOTICE](NOTICE). The license does not grant rights to the name "16x Sight". See [TRADEMARKS.md](TRADEMARKS.md).

## Credits

16x Sight is made and maintained by Muhammad Naveed. It is affiliated with [16xBrains](https://16xbrains.com/), which shows it in its portfolio. Copyright 2026 Muhammad Naveed.

The plans learn from public documentation and from other people's work in this space, including Apple's developer documentation and forums, Objective-See's research and tools, Wireshark, iStat Menus, Stats and LuLu. The project does not copy or adapt code from GPL-licensed projects.
