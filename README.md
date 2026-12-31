# 16x Sight

**Everything your Mac does, in plain sight.**

> **Status: pre-alpha.** Version 1.0 is being built. **There is nothing to download yet**, but you can [build the app from source](docs/building-from-source.md), with no Apple developer account. Today it shows your Mac's vitals. Who is connected to where can be seen in demo mode only, on sample data.

## What it is

16x Sight is an open-source menu bar app for macOS. It is being made to show what the software on your Mac does after you have given it access, with AI agents and bots shown as clearly as apps. What it records stays on your Mac.

16x Sight is made and maintained by Muhammad Naveed. It is affiliated with 16xBrains, which shows it in its portfolio.

## The gap it fills

A Mac asks before it hands over something sensitive: the camera, the microphone, your files, control of the computer. It asks once. After the yes, macOS gives little account of what is done with that access.

- We found no built-in report on the Mac that says which app used a permission, when, and how much. Apple's App Privacy Report answers that question on iPhone and iPad.
- An app that may reach the internet may reach any of it. Apart from command-line tools that list raw addresses, nothing built in shows where your data goes.
- A permission granted in a hurry stays granted. Nothing reminds you it is there, or tells you it has never been used.

AI agents and always-on bots make that gap harder to live with. They act on their own initiative, run other tools, and can inherit the permissions, keys and logins of the person who started them. 16x Sight is meant to be the account of what happens after the yes. Sources are in [docs/product/landscape.md](docs/product/landscape.md) §2.

> macOS is the authority. The decision is yours. Sight is the guard that stays at its post.

## What it shows

Version 1.0 is to have two parts. It only watches.

| Part | What 1.0 is to show | Today, in a build from source |
|---|---|---|
| **Vitals** | CPU, memory, disk, network and battery: a small meter in the menu bar, a panel that opens from it (Glance), and a window with their history | Works, with your own Mac's figures |
| **Connections** | Which apps and agents are connected, and to which addresses, now and on earlier days | In demo mode only. For your own Mac, the pages say that connections aren't visible yet |

Connections are to be shown by who is behind them. What a tool does that an agent started is to be shown as the agent's, where Sight can tell: "Claude Code, working in acme-api", and not only the name of a process. It cannot always tell, as the next part says.

**The agents Sight recognizes** are on a list that comes with the app. An agent that is not on the list is not shown as one. An entry is made only from a real installation, never from a guess. The three agents are Claude Code, Codex and GitHub Copilot CLI. The six apps are ChatGPT, Claude, Cursor, LM Studio, Ollama and Visual Studio Code.

There are no pictures here yet. We will show some once the app can show for a real Mac everything that is in them.

## What it cannot see

This comes before how to get the app, on purpose.

**What 1.0 will leave out.** It will look at connections every few seconds, so what it shows is a sample.

- **Short connections.** One that opens and closes between two looks can be missed.
- **Some of what an agent started.** Sight will work out who started a program from what is running when it looks. If the one that started it has already ended, the program can be shown without its agent.
- **Names.** It will show the address a program is connected to. It will not show the name the program asked for, such as that of a website, or who operates the address.
- **Amounts.** It will not show how much was sent or received over a connection, or by any one app. The network figures are for the whole Mac.
- **Other accounts.** Connections of programs in other accounts on the Mac are not included. Many of macOS's own services run in such accounts.
- **Permissions.** It will not show which permissions your apps have, or what they do with them.
- **Times it did not look.** While Sight is not running, or the Mac sleeps, it sees nothing.
- **What was said.** 1.0 will not read what goes over a connection.
- **Work done through another program** that has access of its own, such as a browser that is open already. 1.0 will show the other program and not the agent, or nothing at all.
- **Agents that run in the cloud.** It will see only what runs on this Mac.
- **Intent.** It will show that a program is connected to an address, and not why.
- **It cannot stop anything.** 1.0 will not block, hold or pause a connection, a program or an agent.

Sight is not antivirus and not a sandbox. A program can delete files or change code without any connection at all. Longer lists, which also speak of later versions, are in [security and privacy](docs/engineering/security-privacy.md) §3 and [landscape](docs/product/landscape.md) §5.

## Status

- **Works today, in a build from source:** the meter, Glance with its details, the System section with history, the vitals in the Now section, and settings for how the app looks and starts.
- **In demo mode only:** the pages for connections and agents, on a made-up day.
- **Tested on:** macOS 27, where all tests run. On macOS 26 a development build was started once, in a virtual machine, and its main screens came up. More of that is to be done before 1.0.
- **Needs:** macOS 26 or later, on a Mac with Apple silicon.

**Planned for later versions.** None has a date, and a part may move from one version to another.

- **1.1:** a network extension that still only watches, and adds the names and sizes of connections where they can be seen.
- **1.2:** control: limits for each agent, and a way to hold, stop or pause.
- **1.3:** inspection: recording an agent's packets, and a view of them.
- **1.4:** access: what each app and agent has been given, and its use where macOS gives a signal.

The [roadmap](docs/planning/roadmap.md) has the details, and [the record of decisions](docs/decisions.md) has the reasons.

## Install

There is nothing to install yet, and no official build of 16x Sight exists. If you find an app to download under that name today, it is not from this project.

Version 1.0 is to be a disk image, signed and notarized by Muhammad Naveed. The one place for it will be [this repository's Releases page](https://github.com/engrmnaveed/macSight16x/releases). It is to come with its checksums, and with a comparison to a build that one of GitHub's machines makes from the same source. How that comparison works is in [releasing.md](docs/engineering/releasing.md). There will be no Mac App Store edition.

## Build from source

You need a Mac with Apple silicon, Xcode 27 or later, and [Homebrew](https://brew.sh) for one tool. You do not need an Apple developer account.

```bash
brew install xcodegen
git clone https://github.com/engrmnaveed/macSight16x.git
cd macSight16x
Scripts/build-app
```

Then start it in demo mode, with sample data:

```bash
open ".build/DerivedData/Build/Products/Debug/16x Sight.app" --args --demo
```

No window opens. Look for the small grid of cells in the menu bar, and click it. To see your own Mac's vitals, quit the app and open it again without `--args --demo`.

Demo mode shows sample data, not your Mac's. It also shows parts that are planned for later versions, such as a connection that was stopped: no build can stop one.

**[The build guide](docs/building-from-source.md)** has every step, what you should see, what to do when a step fails, how to remove it all again, and what does need an Apple developer account: only parts that are planned for later versions.

## What it asks of your Mac

| | Today, and planned for 1.0 |
|---|---|
| **macOS permissions** | None. Sight does not ask for files, the screen, the microphone, Accessibility or notifications |
| **An administrator's password** | Not needed to run it |
| **System extension, helper with system rights** | None |
| **Opening at login** | Off until you turn it on, in Settings under General |

Later versions will need more. The network extension of 1.1, for example, will run only after you have approved it in System Settings.

## Privacy

**What is stored today:** your Mac's vitals, the choices you make in Settings, and where the window was and which section it showed. The vitals are kept by the minute for 2 days, by the quarter of an hour for 31 days, and by the hour for a year. They are in your own Library folder, in files that only your account can open. Sight does not encrypt them. If FileVault is on, they are encrypted with the rest of the disk. Demo mode stores nothing of the sample day, only where the window was.

**What 1.0 is to store besides:**

- **For 30 days:** each connection Sight saw: which program, where that program is on your Mac and who signed it, which address, and when. When a program was first and last connected to an address, counted from the last time. The folder that each agent's session ran in, and the app it was started from.
- **For 31 days:** how many connections each program had, minute by minute, and to which addresses. Where the program of each agent's session is on your Mac.
- **For a year:** how many connections each program had, hour by hour, and never an address. Agents' sessions: which agent, when, and who signed its program. When Sight was looking, and when it was not.
- **Until you change it:** which apps you added to the list of browsers.
- **Also after you delete everything:** when you did that, and a count of how many changes Sight has ever recorded.

Sight is to clear what is past its time once a day, while it runs. So things stay longer if it seldom runs. Of the apps on your list of browsers it is to store that they were connected, and when, but not to which address, unless an agent opened them. The full table is in [security and privacy](docs/engineering/security-privacy.md) §4.

**What leaves your Mac:** nothing that Sight records. An app built from source makes no network request of its own. Version 1.0 is to make two kinds: a check for updates, which you can turn off, and the download of an update when you ask for it.

## How it works

```mermaid
flowchart LR
    mac["macOS"] -->|"at short intervals"| vitals["Vitals"]
    mac -. "every few seconds,<br>not joined yet" .-> looks["Connections"]
    vitals --> record[("Record<br>on this Mac")]
    looks -.-> record
    vitals --> screens["Meter, Glance<br>and window"]
    record --> screens
```

Sight is one ordinary app that runs as you. At short intervals it asks macOS for figures, keeps them in a database on your Mac, and draws them. The part that looks at connections is built and tested, and the app does not start it yet. The code is Swift 6, with SwiftUI and AppKit, in small packages that can each be tested alone. [The architecture](docs/engineering/architecture.md) describes them.

## Our commitments

- **Free and complete.** No protection or visibility feature is held back for a paid tier.
- **No telemetry.** No accounts, no advertising, no sale of data.
- **Watches software, never people.** No screen contents, keystrokes, clipboard, messages or browsing history. No hidden mode: while it runs, its menu bar item is there. It reports only to the person at the Mac.
- **A helper, not a guarantee.** It is meant to give you better oversight of your own Mac. It will miss things, and it says where. It never claims that abuse is impossible.
- **Open to inspection.** All of Sight's own code is in this repository, with its data files and its build scripts. The app also uses two open-source libraries from other projects, each pinned to one release: GRDB, which is built from its source, and Sparkle, which comes as the finished archive that its makers publish. Support, if the project ever takes it, is voluntary and never buys influence over what Sight reports.

## Contributing

The two easiest ways to help need no code:

- **[Tell us about an agent](https://github.com/engrmnaveed/macSight16x/issues/new?template=agent.yml)** that Sight should recognize.
- **[Tell us about a service](https://github.com/engrmnaveed/macSight16x/issues/new?template=service.yml)** that a later version should know by name.

Adding them to the lists yourself is planned, and not open yet. It also helps to build the app and tell us where [the guide](docs/building-from-source.md) failed you, or to read the [vision](docs/product/VISION.md) and say what is wrong or unclear.

For code, start with [CONTRIBUTING.md](CONTRIBUTING.md). Every commit carries a sign-off (`git commit -s`). Everyone taking part follows the [code of conduct](CODE_OF_CONDUCT.md), and [GOVERNANCE.md](GOVERNANCE.md) says how decisions are made.

The maintainer sets the direction and makes the product decisions, and AI coding agents (Claude Code) do much of the writing. The instructions they follow are in [CLAUDE.md](CLAUDE.md) and [HANDOFF.md](HANDOFF.md). Every change reaches `main` through a reviewed pull request. All plans and design documents are listed in [docs/README.md](docs/README.md).

## Security

Please report a security problem privately, as [SECURITY.md](SECURITY.md) describes, and never in a public issue.

## License and name

Apache License 2.0. See [LICENSE](LICENSE) and [NOTICE](NOTICE). Copyright 2026 Muhammad Naveed. The license does not grant rights to the name "16x Sight": see [TRADEMARKS.md](TRADEMARKS.md).

## Credits

16x Sight is made and maintained by Muhammad Naveed. It is affiliated with [16xBrains](https://16xbrains.com/), which shows it in its portfolio.

The app contains [GRDB](https://github.com/groue/GRDB.swift) and [Sparkle](https://github.com/sparkle-project/Sparkle). The plans learn from public documentation and from other people's work, including Apple's developer documentation and forums, Objective-See's research and tools, Wireshark, iStat Menus, Stats and LuLu. The project does not copy or adapt code from GPL-licensed projects.
