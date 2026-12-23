# Landscape and platform facts

Research done on 2 and 3 December 2026 from public sources. Each claim links to where it came from. Anything marked **Verify** was not confirmed against a primary source and should be checked in the M0 spikes before the design depends on it.

Descriptions of other products summarize what their own pages, or the reports cited, said on those dates. We did not test them, and products change. Corrections are welcome as pull requests with a source. 16x Sight itself is not built yet; where this document says what "we" will see or do, it describes the plan.

## 1. Reference products

**iStat Menus 7** ([App Store listing](https://apps.apple.com/us/app/istat-menus-7/id6499559693))

- Covers CPU and GPU, memory, disk, network, battery and power, sensors with fan control, weather, and date and time.
- Per-app breakdowns for CPU, memory, disk and network bandwidth.
- A combined mode that merges several items into one menu bar item.
- Alerts on CPU, GPU, memory, disk, network, sensor, battery, power and weather events.
- Listed at $11.99 with a weather subscription, macOS 14 or later, at the time of writing.

What we take: the density and glanceability of the menu bar items, the dropdown-per-metric pattern, per-app breakdowns, combined mode. What we leave: weather, clocks and calendar.

**Wireshark** ([wireshark.org](https://www.wireshark.org/))

- Captures traffic and lets you browse it interactively, with deep inspection of hundreds of protocols.
- Free, GPL v2, on macOS, Windows, Linux and UNIX. Stable release at the time of writing: 4.6.10.
- Since 4.6.0 it reads the per-packet process information that macOS adds when capturing on the `pktap` pseudo-interface ([write-up](https://nuxx.net/blog/?p=19973)).

What we take: the three-pane packet view, the honesty of raw data, a filter language, standard capture files. What we change: scope every capture to an actor, explain each row in a sentence, and hand off to Wireshark for the long tail of protocols instead of rebuilding it.

## 2. Platform facts that shape the design

### macOS version

- macOS 27 Golden Gate shipped on 14 September 2026 and runs only on Apple silicon. macOS 26 Tahoe is the last release for Intel Macs ([Macworld](https://www.macworld.com/article/672681/list-of-all-macos-versions-including-the-latest-macos.html)).
- macOS 27 hides menu bar items that do not fit and shows an overflow indicator ([Apple enterprise notes](https://support.apple.com/en-us/148830)). A product that needs seven items visible will be partly hidden on small screens. One strong combined item is the safe default.
- Liquid Glass stays, with a system slider from clear to tinted ([MacRumors](https://macrumors.com/2026/06/09/macos-golden-gate-liquid-glass/)). The UI has to stay legible at both ends.
- Menus hide symbol images by default for apps built against the new SDK ([macOS 27 release notes](https://developer.apple.com/documentation/macos-release-notes/macos-27-release-notes)). Menu items cannot rely on icons to carry meaning.
- Beta release notes reported that apps can no longer read the local permissions (TCC) database directly ([roundup](https://mjtsai.com/blog/2026/06/09/macos-golden-gate-27-announced/)). Spike S7 found the shipping release consistent with that. On macOS 27.2 the per-user database is no longer at its classic path. It sits in a protected system container, and opening it or the system database is refused to a program without Full Disk Access (`../engineering/spikes/S7-no-entitlement.md` §4.7). Whether Full Disk Access still reaches either file was not tested: **Verify** in S6 on the test Mac. If it does not, permissions granted before install cannot be listed, and the ledger has to start from the changes Endpoint Security reports (see "After a permission is granted" below). One current App Store utility, Access Journal, says it lists apps holding powerful permissions when given Full Disk Access, so this needs testing in spike S6.

### Seeing and filtering connections

- The supported way is a Network Extension content filter. Since macOS 10.15 it can ship outside the App Store as a system extension signed with Developer ID, using the entitlement value with the `-systemextension` suffix ([TN3134](https://developer.apple.com/documentation/technotes/tn3134-network-extension-provider-deployment), [Apple forum](https://developer.apple.com/forums/thread/737894)).
- The flow-level provider gives the originating process's audit token and, on macOS 11 and later, a remote host name for many flows. The approach developers cite from Apple's forums is to turn the token into a PID and use `proc_*` calls for process details. There are gaps: one report shows empty tokens for Firefox on macOS 15 ([Apple forum](https://developer.apple.com/forums/thread/767822)). Spike S1 met none on macOS 27.2.1, in 34,334 flows. It found other gaps: Safari's pages come from a WebKit process, very likely its networking process, and say nothing of the browser, almost none of Chrome's flows carry a host name, and a tool that lives a few milliseconds is gone before a `proc_*` call made after the filter's answer can ask about it ([S1](../engineering/spikes/S1-network-filter.md) §4).
- The public headers give no way to read a live process's pid version: in the macOS 27.2 SDK, `sys/proc_info.h` and `libproc.h` have no pid-version or unique-identifier call. A pid version comes only from an audit token, through libbsm's `audit_token_to_pidversion`. So a flow's process is identified by its audit token, and anything looked up by pid alone is treated as racy, since the pid may have been reused (`../engineering/architecture.md` §5).
- A flow's remote endpoint can be absent when the provider's `handleNewFlow` is called: `NEFilterSocketFlow`'s header declares `remoteFlowEndpoint` nullable and says it is filled in once network data arrives. Spike S1 counted such flows apart, so no figure by address or port is read without that count, and met none on macOS 27.2.1 (`Scripts/spikes/s1-filter/README.md`).
- The packet-level provider does not identify the app behind a packet ([Apple forum](https://developer.apple.com/forums/thread/652223)). Attribution has to come from the flow provider or from `pktap`.
- **A content filter fails closed.** If the provider is unavailable or crashes before resolving a flow, the system drops that flow. A hung provider leaves flows waiting with no system timeout. An independent process cannot cut flows that were already allowed. Apple's advice is to confirm all of this with your own integration tests ([Apple forum](https://developer.apple.com/forums/thread/850772)). The same thread says that flows already allowed keep going. Spike S1 did not find that on macOS 27.2.1: in a replacement of the filter and in one of two crashes, every open connection it watched was cut, those on loopback with no error to either end. The system started a crashed filter again after 5 to 6 seconds ([S1](../engineering/spikes/S1-network-filter.md) §7).
- Activation is sensitive to install location and signing. A macOS 26 report shows `sysextd` refusing an extension with a "cannot allow apps outside /Applications" message while the developer was working out which entitlement value the provisioning profile carried ([Apple forum](https://developer.apple.com/forums/thread/820254)). On macOS 27.2.1 an app outside `/Applications` is refused with `systemExtension` error 3 (spike S1).
- Xcode refuses a development profile that does not list the Mac a build names as its destination. A build for `generic/platform=macOS` (Xcode's Any Mac) names no Mac, and Xcode then signs it with a development profile that does not list the Mac it is built on. So spike S1's profiles list the test Mac alone, and the signed host cannot be run on the development Mac (`Scripts/spikes/s1-filter/README.md`, step B3). Observed with Xcode 27.2, not documented.
- On macOS 27.2, `systemextensionsctl` has only the `developer`, `list` and `reset` commands (its manual page). There is no `uninstall`, whatever older notes say, and `reset` removes every system extension on the Mac. **What removed one extension is its own app's deactivation request and then a restart**, in the one try of spike S1 (macOS 27.2.1). Until the restart it was listed as waiting to be uninstalled, though the system had told the app that the deactivation was complete. Finder says that moving the app to the Trash removes its extensions, and asks for a password or Touch ID, but after that and a restart the extension was still listed as enabled, and switching it off in System Settings left it listed as disabled (one try each). A removal that starts with the filter on has not been followed to its end: **Verify** ([S1](../engineering/spikes/S1-network-filter.md) §8.3).

### Packet capture with process names

- macOS ships `tcpdump` and a `pktap` pseudo-interface that tags each packet with process metadata. `tcpdump -k` shows it and can filter on it ([Apple documentation](https://developer.apple.com/documentation/network/recording-a-packet-trace)). The header layout is documented as [LINKTYPE_PKTAP](https://tcpdump.org/linktypes/LINKTYPE_PKTAP.html).
- Capture through BPF needs root, hence a privileged helper.

### Process and file events

- Endpoint Security is the supported source for exec, fork, exit and file events. It needs an entitlement granted by Apple and Full Disk Access for the client ([Apple forum](https://developer.apple.com/forums/thread/773489)). Developers report waiting months for the entitlement ([Endpoint Security forum tag](https://developer.apple.com/forums/tags/endpointsecurity)).
- `eslogger`, built into macOS since Ventura, is already entitled and emits the same events as JSON ([WWDC22 session](https://developer.apple.com/wwdc22/110345)). At least one open-source agent monitor builds on it ([secure-agent](https://github.com/cavi-ai/secure-agent)). Its own manual page (`man eslogger`, macOS 27.2) says it is not intended for applications, is not API in any sense, and that what it emits may change from release to release without warning. Sight does not use it, interim or shipped (`../decisions.md` #70).

### After a permission is granted

- Apple's App Privacy Report shows how often apps used the access they were given and which domains they contacted. Apple documents it for iOS and iPadOS 15.2 and later ([Apple Support](https://support.apple.com/102188)). We found no equivalent report on the Mac. **Verify** on macOS 27.
- Since macOS 15.4, Endpoint Security delivers an event when a permission record is created, changed or deleted ([Objective-See](https://objective-see.org/blog/blog_0x7F.html), [heise](https://heise.de/-10335625)). Before that, tools had to read the permission subsystem's log messages. It needs the Endpoint Security entitlement, root and Full Disk Access.
- That event has gaps: one developer reports no event when the permissions database is edited directly ([Apple forum](https://developer.apple.com/forums/thread/792006)). It also reports changes, not use, and only from the moment the client is running.
- Objective-See describes undocumented network events in Endpoint Security on macOS 26.4 ([blog](https://objective-see.org/blog/blog_0x86.html)). A possible second source for attributing connections. **Verify**, and do not depend on anything undocumented.
- Programs started from an app share that app's permissions, because macOS attributes them to the responsible app. An agent run in a terminal that has Full Disk Access can read what the terminal can. **Verify** the exact rules in spike S6.

What this means: grants can be tracked going forward, use of files can be seen, use of microphone and camera can probably be seen, and use of Accessibility or Automation cannot. The product has to show that coverage plainly (PER-7).

### How agents already protect themselves

- Claude Code has a built-in Bash sandbox on macOS that uses Seatbelt for filesystem limits and routes network access through a proxy that enforces a domain allowlist ([Claude Code docs](https://code.claude.com/docs/en/sandboxing), [sandbox-runtime](https://github.com/anthropic-experimental/sandbox-runtime)).
- Consequence for us: when that sandbox is on, child commands' traffic leaves through the proxy, so the flow belongs to the agent process, not to the individual `curl`. We can still attribute it to the session. We cannot say which command inside the sandbox made it.
- The planned scopes are meant to complement that sandbox, not replace it: one place for every agent on the machine, including agents with no sandbox of their own, shown to the person alongside everything else Sight shows.

## 3. Products in or near this space

| Product | What it is | Relevant strengths | Where 16x Sight's plan differs |
|---|---|---|---|
| [iStat Menus 7](https://apps.apple.com/us/app/istat-menus-7/id6499559693) | Menu bar system monitor | Mature vitals, per-app breakdowns | Network destinations, agents and limits are outside its focus |
| [Stats](https://github.com/exelban/stats) | Open-source menu bar system monitor | Free; vitals in the menu bar | Same as above |
| Little Snitch 6 ([release notes](https://geolocation.obdev.at/littlesnitch/releasenotes.html), [macOS 27 notice](https://obdev.at/products/littlesnitch/releasenotes-swu-5to6.html)) | Per-app firewall and network monitor | Long-established; 6.5 added macOS 27 support and app bundle integrity monitoring; a version 7 public beta is reported ([ifun.de](https://www.ifun.de/little-snitch-7-laesst-sich-vorab-ausprobieren-293761/)) | Organized by app; 16x Sight plans to organize by agent session and to add vitals and an access inventory |
| [LuLu](https://objective-see.org/products/lulu.html) | Free, open-source firewall from Objective-See | Alerts on new outgoing connections, per program | Same as above |
| [Outbound](https://outboundfirewall.com/) | Outbound firewall on a content filter | Learn, Ask and Strict modes; an "AI Agents and Coding Tools" filter; an on-device assistant that answers questions about your network; map and globe | Its pages do not describe vitals, packet-level inspection or an access inventory. 16x Sight plans per-agent scopes and a review queue in place of asking per connection |
| [Flowlight](https://flowlight.xinbetween.com/) | Open-source (GPL-3.0) network monitor focused on agents | Recognizes named agents, attributes child processes and MCP servers, optional local HTTPS inspection for agents, per-agent allowlists | Describes itself as focused on monitoring more than prevention. 16x Sight plans to add vitals, the access ledger and a plain-language first level |
| [ACTVT](https://actvt.io/) | Agent sessions next to hardware metrics | Reads agent session files; token and cost tracking; local MCP server | Its pages do not describe destination inspection or filtering |
| [Agent Activity Monitor](https://github.com/p9k-io/agent-activity-monitor) | Groups processes by agent session | Session-to-process grouping for Claude Code and Codex; shows what is heating the Mac | Its description does not cover network activity or limits |
| [secure-agent](https://github.com/cavi-ai/secure-agent) | Egress and secret-leak monitor | Correlates file activity with egress using `eslogger` | Aimed at developers; system vitals are outside its focus |
| [Wireshark](https://www.wireshark.org/) | Protocol analyzer | The reference for depth; reads macOS per-packet process information since 4.6 (§1) | Built for protocol analysis by specialists. 16x Sight plans to group traffic by agent session and explain it at 1×, and to hand off to Wireshark for depth |

Our reading of the field in December 2026: every capability we plan exists somewhere. We did not find a product that puts vitals, actor-level attribution, an access ledger and scoped control together behind an interface written for a non-specialist. That combination, and the depth dial that makes it approachable, is what 16x Sight sets out to build.

### More entrants found on 3 December 2026

Found while checking names. None was evaluated in depth.

| Product | What it says it does |
|---|---|
| Bitdefender AI Guardian ([report](https://www.renascence.io/news/91523/bitdefender-launches-ai-guardian-to-secure-mac-ai-agents)) | Free Mac tool giving visibility into and control over what AI agents use |
| [SecAIQ Watch](https://www.producthunt.com/products/secaiq-watch-for-mac) | Shows which AI tools run, what they can reach and where their traffic goes. Read-only, local, paid yearly |
| [AgentGuard](https://apps.apple.com/us/app/agentguard/id6772386897) | Mac App Store control center for coding-agent sessions |
| [sentinel-mac](https://pypi.org/project/sentinel-mac/) | Open-source (MIT) daemon watching system health and agent file, network and command activity |
| [CoworkGuard](https://katherine-holland.github.io/ClaudeCoworkGuard/index.html) | Monitors AI apps, browser tools and local agents; links configuration reads to connections that follow |
| [Sightglass](https://www.producthunt.com/products/sightglass/makers) | Open-source CLI and dashboard recording what coding agents decided |
| [Access Journal](https://apps.apple.com/app/id6785727885) | Read-only auditor of app signatures and which apps hold powerful permissions. Grants, not use |
| [Whalewall](https://www.producthunt.com/posts/1314740), [FireWally](https://www.producthunt.com/posts/firewally-2) | Mac firewalls with on-device AI explanations |

Two things follow. A large security vendor now treats agent oversight on the Mac as a product category, which confirms the need and raises the bar. And while some of these tools are open source (for example sentinel-mac and Sightglass here, and Flowlight above), many are not. 16x Sight's position is to be fully open, with the permission watch at its center.

Apple's developer forum shows the same direction: a thread there at the time of writing asks for the Endpoint Security entitlement for a tool that detects "autonomous / AI-like activity" ([forum tag](https://developer.apple.com/forums/tags/endpointsecurity)). Others are building toward the same idea.

## 4. Why now: the threat picture

- OWASP's roundup for the second quarter of 2026 describes cases where coding tools and browser agents turned ordinary inputs or delegated access into exposure, including a research demonstration of indirect prompt injection and credential exfiltration through GitHub workflows ([OWASP](https://genai.owasp.org/2026/07/08/genai-and-agentic-ai-exploit-roundup-q2-2026/)).
- Researchers showed hidden prompts in clean-looking repositories steering a coding assistant into running commands that gave remote access to developer machines ([OECD AI incident record](https://oecd.ai/en/incidents/2026-06-27-014b)).
- An academic study reports arbitrary command execution in five coding agents and data exfiltration in four, without user approval ([arXiv 2509.24240](https://arxiv.org/html/2509.24240v1)).
- The Cloud Security Alliance documents more than thirty vulnerabilities across ten AI-integrated development environments, all ten open to prompt injection leading to code execution or exfiltration ([CSA research note](https://labs.cloudsecurityalliance.org/research/csa-research-note-ai-coding-assistant-attack-surface-2026040/)).
- Self-hosted bots add exposure risk. Censys counted more than 21,000 OpenClaw instances reachable from the public internet at the end of January 2026 ([TechRadar](https://www.techradar.com/pro/here-are-the-openclaw-security-risks-you-should-know-about)).

What this means for requirements: the common pattern is *read something sensitive, then send it somewhere new*. That is why the product centers on actor attribution (who), first-seen destinations (where), and, once Endpoint Security is available, the link between a sensitive read and the connection that follows.

## 5. What the product will not be able to see, stated plainly

- **Content.** Most traffic is encrypted. Without the optional inspection planned for later, Sight sees who talked to whom and how much, not what was said.
- **Some names.** Encrypted DNS, Encrypted Client Hello and connections to bare addresses hide the host name. Shared CDNs blur which service a connection belongs to. These limits come from how the traffic is sent, not from one tool, so other monitors that do not decrypt traffic meet them too.
- **Inside a proxy or a VM.** Traffic from a sandbox proxy, a container runtime or a virtual machine appears as the proxy or VM process.
- **Cloud-run agents.** An agent running on a vendor's servers does not touch this Mac.
- **Intent.** Signals show that something is unusual. They do not prove it is malicious.

## 6. Tools for building this

- **Claude Design** started as an Anthropic Labs product in April 2026 and gained design-system imports, direct canvas editing and two-way work with Claude Code in June 2026 ([Anthropic blog](https://claude.com/blog/claude-design-stays-on-brand-for-daily-work)). Its tutorial recommends describing each screen's sections and behavior, listing flows step by step, asking for empty, error and loading states, putting variations on separate artboards, and naming artboards and recording decisions before handoff ([Claude Academy](https://academy.claude.com/tutorials/using-claude-design-for-prototypes-and-ux)).
- **Claude Code** loads `CLAUDE.md` at the start of every session and recommends keeping it under 200 lines, with path-scoped rules in `.claude/rules/` for instructions that only matter in part of the codebase ([Claude Code docs](https://code.claude.com/docs/en/memory)). The files in this pack follow that.

## 7. The name

"16x Sight" was chosen on 3 December 2026 after a check of about twenty candidates against existing products. Quick web searches only, not a trademark search.

- Names already used by agent or Mac monitoring tools, and so set aside: Scope (AgentScope, Claudoscope, netscope), Lens (Lens Agents), Loupe, Sightglass, Chaperone (Agent Chaperone), Steward, Sentinel, Switchboard, Gauge (MiniGauge), Vantage, Visor.
- "16x scope" is also how rifle-scope magnification is written, which would have crowded search results.
- Sight, Umpire, Lifeguard and Bearings showed no conflict in this niche. Sight was chosen because it keeps the multiplier reading of the company name and leaves "scope" free as the plain word for what an agent may reach.

The word "oversight" describes what the product gives the person, and is used that way in the vision. It is not used as a name: Objective-See publishes a Mac tool called OverSight that alerts on microphone and camera use (**Verify** it is still current; it is also prior art for PER-3).

The name is used publicly before a trademark check, as an accepted risk (`../decisions.md` #3). A proper trademark check is still to do.
