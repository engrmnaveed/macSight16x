# Spike S7 — observation without entitlements

Ticket M0-15. Question from [`roadmap.md`](../../planning/roadmap.md) §3: with no Apple developer account and nothing granted by Apple, what can 16x Sight show about connections, listening sockets, permission grants and startup items, what does that tier miss, and what seam lets the content filter and Endpoint Security plug in later?

Measured on 3 December 2026 on one Mac: macOS 27.2.1, Apple silicon, about 930 running processes, in ordinary development use. The probe ran as the logged-in user (an administrator account), from a terminal whose host app does not have Full Disk Access. No `sudo`, no entitlement, nothing installed, nothing granted. The probe is [`Scripts/spikes/s7-probe`](../../../Scripts/spikes/s7-probe). Figures are from one machine on one day: treat them as sizes, not constants.

"The first tier" below means what the app can do with nothing from Apple. **Verify** marks what was not tested here.

## 1. The answer

**The first tier can honestly show who is connected to where, for the software the person runs, as a sample. It cannot show names, sizes, or anything a system service does.**

| It can show | It cannot show |
|---|---|
| Every process on the Mac: path, parent, owner, signing identity | Process start and exit as they happen (it samples, except under processes it already watches) |
| Connections of the person's own processes: protocol, addresses, ports, TCP state | Connections of root and system-account processes, which includes every DNS lookup |
| Listening sockets of the person's own processes, with bind scope | The host name a program asked for. Only the address |
| Which agent session a connection belongs to, including short-lived children such as `curl` when the session is already known | Bytes sent or received per connection or per process |
| Launch agents and daemons, their program and whether each is enabled | Connections that open and close between two looks, outside watched sessions |
| Which process has the microphone running | Which permissions any app has been granted |
| | Anything at all to stop, hold or pause a connection |

Three facts carry most of the weight:

1. **The boundary is the user account, and it is hard.** Every interface that gives sockets per process refuses processes owned by anyone else. The two undocumented interfaces tried (the private statistics framework and the kernel's socket-list sysctl) have the same boundary or a tighter one for a program without Apple's private entitlement. Agents, bots, terminals, IDEs and apps run as the person, so the product's main subjects are inside the boundary. The system resolver, push, software update and sharing services are outside it.
2. **There is no honest source of host names without the filter.** Nothing documented returns the name a program resolved. Reverse lookup gave a name for 13 of 32 addresses, and every one was an infrastructure name of whoever operates the address, not the name of the service. So in the first tier a destination is an address, labeled at best with who operates the address range.
3. **Polling loses short connections in proportion to their length, but documented process events close most of that gap for agent sessions.** A connection that lives L seconds is seen by a poll every T seconds with probability L / T. On five minutes of real traffic a one-second poll missed 21% of TCP connections to other machines and a five-second poll 35%. Watching a known parent process with kqueue and looking at each child the moment it is forked caught 40 of 40 connections that lasted 20 ms, where the one-second poll caught 1.

Recommendation, in full in §12: **keep the plan, and change the order.** Build M2 on a provider seam, ship the first tier as a sampled, watch-only view that states its coverage, and keep the filter as the provider that completes it.

## 2. How it was measured

Build the probe, then run one command per measurement. Nothing here needs `sudo`.

```
cd Scripts/spikes/s7-probe
swift build -c release
BIN="$(swift build -c release --show-bin-path)/s7-probe"
```

| Section | Command |
|---|---|
| 4.1 Connections | `"$BIN" connections` and `"$BIN" userspace --url https://www.cloudflare.com/` |
| 4.2 Byte counts | `"$BIN" bytes` and `"$BIN" socket-list` |
| 4.3 Host names | `"$BIN" hostnames --reverse --limit 40` |
| 4.4 Sampling gaps | `"$BIN" gaps --seconds 120 --per-bucket 200`, `"$BIN" flows --seconds 300`, `"$BIN" forkwatch --count 40` |
| 4.5 Cost | `"$BIN" cost --seconds 60`, the same with `--with-process-table`, and with `--source statistics` |
| 4.6 Listening sockets | `"$BIN" listeners` |
| 4.7 Permission grants | `"$BIN" permissions` and `"$BIN" audio` |
| 4.8 Startup items | `"$BIN" startup` |
| 4.9 Attribution inputs | `"$BIN" attribution` |

A few figures come from tools that ship with macOS, used as a cross-check. `netstat` and `nettop` hold a private entitlement the probe does not:

```
netstat -anv -p tcp          # system-wide sockets, with a process:pid column
netstat -anv -p udp
nettop -P -L 1 -x            # one sample, one line per process
lsof -nP -i                  # same limits as libproc
codesign -d --entitlements - /usr/sbin/netstat   # shows the private entitlement
```

Every command prints totals. `--detail` adds rows that describe the machine and must not be pasted into public documents.

Process owners are grouped as: **same user** (the logged-in account), **root**, **system account** (service accounts with an ID under 500, such as the one the DNS resolver runs under), **another person**.

## 3. Data sources

One row per source. "Needs" is what the person has to grant. Cost is CPU time as a share of one core, on this Mac with 931 processes.

| Source | Interface | Documented | Needs | Sees | Misses | Cost at 1 s | Cost at 5 s |
|---|---|---|---|---|---|---|---|
| Process list and identity | `proc_listallpids`, `proc_pidinfo` (`PROC_PIDT_SHORTBSDINFO`), `proc_pidpath` | Yes: `<libproc.h>`, `<sys/proc_info.h>` | Nothing | Every process: pid, parent, owner, short name, executable path | Start and exit as events. Start time and long name for other accounts (use the next row) | About 0.06% on top of the socket pass | Negligible |
| Process start time, all accounts | `sysctl` `KERN_PROC_PID` | Yes: sysctl(3) | Nothing | Start time, parent and owner for every process | — | Once per process | Once per process |
| Sockets per process | `proc_pidinfo` (`PROC_PIDLISTFDS`), `proc_pidfdinfo` (`PROC_PIDFDSOCKETINFO`) | Yes: same headers | Nothing | For same-user processes: every socket's protocol, local and remote address and port, TCP state, listening or not | Processes of root, system accounts and other people (refused). Byte totals. Host names. Direction. Anything shorter than the interval | **0.67%** (6.7 ms per pass) | **0.13%** |
| Children of a watched process | kqueue `EVFILT_PROC` with `NOTE_FORK`, `NOTE_EXIT` | Yes: kqueue(2) | Nothing | Fork and exit of processes already being watched, so their children can be read at once | Processes not descended from a watched one. Other accounts | Event-driven; about 0.6 ms per short-lived child (estimate) | Same |
| Signing identity | `SecCodeCopyGuestWithAttributes`, `SecCodeCopySigningInformation`, `SecCodeCheckValidity` | Yes: Security framework | Nothing | Every process, all accounts: signing identifier, team identifier, platform binary or not, ad hoc or not, valid or not | Nothing found missing | 1.3 ms once per process, then cached | Same |
| Audit token | `task_name_for_pid`, `task_info` (`TASK_AUDIT_TOKEN`) | In the SDK's Mach headers; no guide | Nothing | Same-user processes: pid and pid version | Other accounts | Once per process | Once per process |
| Working directory | `proc_pidinfo` (`PROC_PIDVNODEPATHINFO`) | Yes | Nothing | Same-user processes | Other accounts | Once per session root | Same |
| Traffic totals | `sysctl` interface MIB (`ifmibdata`). The route `sysctl` `NET_RT_IFLIST2` named here at first gives an ordinary process counters wrapped at 32 bits and rounded down to 1 KiB (`../../decisions.md` #29) | Yes: `<net/if_mib.h>`, `ifmib(4)` | Nothing | Bytes in and out per interface, whole Mac, 64-bit | Anything per process or per connection | About 66 µs for 29 interfaces (M1-04) | — |
| Reverse lookup | `getnameinfo` | Yes | Nothing, but it sends DNS queries | A name for 41% of addresses; always the operator's infrastructure name | The name the program asked for | 11 ms median, 168 ms at the 95th percentile, per address | Same |
| Launch items | Property lists in the five launch folders; `SMAppService.statusForLegacyPlist(at:)` | Yes | Nothing | Every launch agent and daemon: label, program, triggers, enabled or not | The Login Items list in System Settings (its store is refused). Who added an item | On change (file-system events) | Same |
| Audio in use | CoreAudio `kAudioHardwarePropertyProcessObjectList`, `kAudioProcessPropertyIsRunningInput` | Yes: `<CoreAudio/AudioHardware.h>`, macOS 14.2 | Nothing | Which pid has audio input or output running, all accounts | Camera and screen capture | Listener-driven | Same |
| Permission databases | Opening the TCC database files | No. The files are not an interface | Full Disk Access at the least | **Nothing as things stand** (refused) | Everything. With Full Disk Access: **Verify** | — | — |
| System tools | `netstat -anv`, `nettop`, parsed as text | The tools are (man pages). Their output format is not an interface, and the pid column is not described | Nothing | System-wide sockets with pid and byte totals, root included, because the tools carry a private entitlement | Names. Stability | About 2% (20 ms per run) | About 0.4% |
| Loaded services | `launchctl print` | The tool is. Its manual says the output "is NOT API in any sense at all" | Nothing | Services loaded in the user and system domains | A stable format | — | — |
| Resolver log | `log show` filtered to the system resolver | The tool is. The message format is not | An administrator account | That a lookup happened and which pid asked | The name: it is redacted | — | — |
| **Private statistics framework** | `NetworkStatistics.framework` (`NStatManager…`) | **No** | Nothing | Same-user flows as open and close events, with exact byte and packet counts, start time, duration, round-trip time | Root and system-account flows (those need Apple's private entitlement). Names | 1.49% to refresh every flow's counts | 0.33% |
| **Kernel socket list** | `sysctl` `net.inet.tcp.pcblist_n`, `net.inet.udp.pcblist_n` | **No** (record layout) | Nothing | Only the calling process's own sockets | Everything else | — | — |
| **Responsible process** | `responsibility_get_pid_responsible_for_pid` | **No** | Nothing | For same-user processes, the app the system holds responsible | Other accounts | Once per process | Once per process |

## 4. Findings

### 4.1 Connections per process

`libproc` lists every process and reads the socket descriptors of those the caller owns.

| | Same user | Root | System account | Another person |
|---|---|---|---|---|
| Processes | 707 | 148 | 73 | 1 |
| Short process info (pid, parent, owner, name) | all | all | all | all |
| Full process info (adds start time) | all | refused | refused | refused |
| Descriptor list and socket details | **707 of 707** | **0 of 148** | **0 of 73** | **0 of 1** |

The refusals are `EPERM`, not an empty answer, so the app can tell "nothing there" from "not allowed to look" and say so.

One pass found 241 Internet sockets in 54 processes: 83 TCP sockets with a remote endpoint, 68 listening, 10 UDP sockets with a fixed peer and 80 without. Of the 93 remote endpoints, 66 were public addresses, 24 were on this Mac and 3 were link-local. Per socket it gives the protocol, both addresses and ports, the TCP state and how many bytes are waiting in the buffers. It gives no start time, no direction and no totals.

What the boundary hides, counted at the same time with `netstat` (which holds a private entitlement): 3 TCP sockets and 104 UDP sockets owned by root, and 6 UDP sockets owned by system accounts, against 152 TCP and 88 UDP for the user. The share is small for TCP. What matters is which software it is:

- **The system resolver.** Programs ask it to look names up; the DNS traffic is the resolver's, under a system account. The first tier sees no DNS at all.
- **System services that act for apps**, for example push delivery, background downloads handed to the system, software update and the sharing services. Which of them matter in practice was not broken down.
- **Anything installed as a root daemon**, including a bot or a tunnel set up to run as root.

**User-space networking.** A fear going in was that connections made by the system's own HTTP stack over QUIC would not be sockets at all. On this Mac they are: the probe made an HTTP/3 request (confirmed as `h3` by the system) and it appeared as one UDP socket with a remote endpoint on port 443. Twelve user-space networking descriptors (channel and nexus types) existed in four processes; `libproc` gives no endpoints for those and what they carry is unknown. **Verify** on other Macs and for other apps.

`lsof` has the same limits as `libproc` (56 processes listed, all same-user).

### 4.2 Byte counts

**Documented sources give none per connection or per process.**

- The socket record has buffer occupancy only. After the probe pushed 1,048,576 bytes through a loopback connection to itself, both ends reported 0 bytes waiting and nothing else that counts.
- The per-process resource record (`proc_pid_rusage`, `rusage_info_v6`) has CPU, memory, disk and energy. It has no network field.
- The interface counters are exact and 64-bit, for the whole Mac per interface. They feed the vitals (M1-04). They cannot be divided between processes.

**The private statistics framework adds exact counts, for the same processes `libproc` already covers.** Loaded from a program with no entitlement, it reported 235 flows, every one owned by the same user. For the probe's own 1,048,576-byte transfer it reported exactly 1,048,576 sent on one end and received on the other. It delivers open and close as events, so short connections are not lost to sampling, and adds packet counts, round-trip time, start time and duration. It has no host name field. `nettop`, built on the same framework but signed with the entitlement `com.apple.private.network.statistics`, listed 62 processes including 7 owned by root and 4 by system accounts. The framework without the entitlement shows none of those.

**The kernel's socket list is closed.** The sysctl behind `netstat` returned exactly one record to the probe: the socket the probe had just opened. `netstat` itself shows everything, with byte totals and a pid per socket, because it holds the same private entitlement.

So the only way to system-wide sockets and byte totals without an entitlement is to run `netstat -anv` and parse its text. That works today, costs about 20 ms of CPU per run, and rests on a human-readable format that Apple does not promise to keep. It is listed in §12 as a decision, with a recommendation against.

### 4.3 Host names

| Source | Result |
|---|---|
| `libproc` socket record | Addresses and ports only |
| Private statistics framework | No name field among its 53 description fields |
| Reverse lookup (`getnameinfo`) | 13 of 32 public addresses had a reverse name. 4 of those just spell out the address. All 13 were infrastructure names under a hosting provider's or a large platform's own domain: they say who operates the address, not which service was asked for. Median 11 ms, 95th percentile 168 ms, and each lookup is a DNS query the Mac would not otherwise send |
| System resolver's log (`log show`) | Readable by an administrator without `sudo`. Two minutes held 1,587 lines about lookups. The line that starts a lookup names the pid that asked and shows the host name as `<private>` |
| A DNS cache to read | None. No documented interface exposes the resolver's cache |
| Knowledge base keyed by address range | Not measured. Can say who operates an address ("an address in a large cloud provider's range") where the operator publishes its ranges. Cannot say which service. **Verify** coverage |
| Registry-declared hosts, resolved forward | Not measured. For a known agent the registry lists its model hosts; resolving those names and matching the agent's remote addresses could label them. Shared delivery networks make it ambiguous, and it means the app sends DNS queries. **Verify**, and an owner decision |

Ruled out by the brief and by the project's rules: packet capture, intercepting DNS, changing the system's DNS settings, anything needing root.

Consequence: in the first tier "name hidden" is the normal case, not the exception NET-7 was written for. The copy needs a different line for "Sight cannot see names yet" than for "this program hid the name".

### 4.4 Sampling gaps

**Controlled load.** The probe opened 1,800 connections to a listener it started on 127.0.0.1, 200 at each of nine lifetimes, at random moments over 120 seconds, while a full `libproc` pass ran every second. The five-second figures are every fifth pass, averaged over the five possible phases.

| Connection lifetime | Missed at 1 s | Theory | Missed at 5 s | Theory |
|---|---|---|---|---|
| 0.05 s | 96.0% | 95% | 99.2% | 99% |
| 0.10 s | 86.0% | 90% | 97.2% | 98% |
| 0.25 s | 71.0% | 75% | 94.2% | 95% |
| 0.50 s | 44.0% | 50% | 88.8% | 90% |
| 1 s | 0.0% | 0% | 78.8% | 80% |
| 2 s | 0.0% | 0% | 57.8% | 60% |
| 3 s | 0.0% | 0% | 37.5% | 40% |
| 5 s | 0.0% | 0% | 0.0% | 0% |
| 10 s | 0.0% | 0% | 0.0% | 0% |

The measurement matches the simple model: the chance of missing a connection that lives L seconds with a poll every T seconds is max(0, 1 − L / T). The miss rate for any workload follows from how long its connections live.

**Real traffic.** For five minutes of ordinary use (development tools, a browser, chat and sync apps running), the private statistics framework reported each same-user flow as it opened and closed, and a `libproc` pass ran every second beside it. A flow counts as seen if any pass during its life found its socket. 544 flows began in the window.

| Flows that began in the window | Count | Missed at 1 s | Missed at 5 s | Share of their bytes on the missed ones (1 s, 5 s) |
|---|---|---|---|---|
| TCP connections to other machines | 240 | 51 (21.2%) | 84 (34.8%) | 10.6%, 17.2% |
| TCP connections to this Mac (loopback) | 48 | 26 (54.2%) | 26 (54.2%) | under 0.1% |
| UDP flows with a fixed peer | 139 | 87 (62.6%) | 89 (63.9%) | 1.5%, 1.7% |

How long the 240 TCP connections to other machines lived, which is what decides the miss rate:

| Lifetime | Share | Missed at 1 s | Missed at 5 s |
|---|---|---|---|
| 0.1 to 0.5 s | 15.0% | 91.7% | 98.3% |
| 0.5 to 1 s | 12.9% | 48.4% | 89.7% |
| 1 to 5 s | 10.4% | 12.0% | 81.6% |
| 5 to 30 s | 9.2% | 0% | 0% |
| 30 s or more | 52.5% | 0% | 0% |

Reading it: about half of real connections live long enough that any interval sees them. About a quarter live under a second. A one-second poll loses a fifth of connections and a tenth of the bytes; a five-second poll loses a third of connections and a sixth of the bytes. Loopback connections are either very short (26 of 48 lived under 0.1 s, all missed) or long. Most UDP flows are single exchanges that no poll will see. The reference has the same account boundary as `libproc`, so these are rates within what the first tier can see at all.

**Short-lived children of a known process.** The case the product cares about most is an agent starting `curl`, `git` or a package manager that connects and exits. A shell stood in for the agent and ran `curl` 40 times against a local listener that held each connection for a set time. Two watchers ran side by side: the one-second pass, and a kqueue watch on the shell that, on each fork, listed the new child and read its sockets every 2 ms until it exited.

| Connection held for | Seen by the 1 s pass | Seen by the fork-triggered look | Child program identified |
|---|---|---|---|
| 20 ms | 1 of 40 (2.5%) | 40 of 40 | 40 of 40 |
| 100 ms | 4 of 40 (10%) | 40 of 40 | 40 of 40 |
| 300 ms | 15 of 40 (37.5%) | 40 of 40 | 40 of 40 |

This uses only kqueue(2) and `libproc`. Its limits: it works for processes descended from one the app already watches and owned by the same user; a grandchild forked before its parent is registered needs an immediate second listing; and the 2 ms cadence must back off for children that stay alive. Loads of many concurrent children were not tested. **Verify** in the traffic lab (M2-17).

### 4.5 Cost

A full pass reads the descriptor list of all 931 processes and the details of every socket: about 2,040 system calls.

| Collection | Interval | CPU per pass | Share of one core | Wakeups per second | Energy billed |
|---|---|---|---|---|---|
| Idle process (baseline) | — | — | 0.002% | 1.0 | 0.01 mW |
| Sockets, all processes | 1 s | 6.7 ms | 0.67% | 1.0 | 1.9 mW |
| Sockets, all processes | 5 s | 6.3 ms | 0.13% | 0.2 | 0.4 mW |
| Sockets plus process table | 1 s | 7.3 ms | 0.73% | 1.0 | 3.4 mW |
| Sockets plus process table | 5 s | 6.4 ms | 0.13% | 0.2 | 0.6 mW |
| Private statistics framework, refresh of all flows (undocumented) | 1 s | 14.9 ms | 1.49% | 2.6 | 17.9 mW |
| Private statistics framework, refresh of all flows (undocumented) | 5 s | 16.7 ms | 0.33% | 1.1 | 3.2 mW |

The private framework is not the cheaper route. Open and close arrive as events, but fresh byte counts have to be asked for, and asking for all of them cost about twice a `libproc` pass.

NFR-1 allows the whole app under 1% at a one-second rate and under 0.5% at five seconds. A full connection pass every second would take about two thirds of that by itself. At five seconds it takes about a quarter of the lower budget. So: five seconds in the background, one second only while a network view is open, which is the sampler rule architecture §6 already sets for vitals. A pass limited to processes that held a socket last time, with a full pass less often, would cost less; that was not measured.

Signing identity is the one expensive input: 1.3 ms median and 2.7 ms at the 95th percentile per process, 3.6 s for every process on the Mac. It has to be read once per process and cached against the pid and start time.

### 4.6 Listening sockets (NET-6)

`libproc` gives the local address of each listening TCP socket, which is the bind scope.

| Bind scope | Meaning | TCP listeners |
|---|---|---|
| Loopback address | This Mac only | 45 |
| Wildcard address | Any device on the network | 6 |
| One specific address | Whatever can reach that address (a network interface, a tunnel, a virtual machine bridge) | 17 |

All 68 belonged to same-user processes. `netstat` counted 70 system-wide: the 2 missing were owned by root and bound to loopback. Bound UDP sockets with no fixed peer: 72 (50 wildcard, 20 on one address, 2 loopback).

For M2-18 this is enough for every agent, bot and app the person runs, which is what ACC-3 flags. It does not cover listeners owned by root, and that includes the system's own sharing services (remote login, file sharing, screen sharing) when they are on. Bind scope is also not reachability: the Mac's firewall and the router decide the rest, and the app should say "listening on", not "reachable from".

### 4.7 Permission grants

**Nothing about other programs' grants can be read as things stand, and on macOS 27 the per-user database is no longer where the plan assumes.**

| Database | Path | Metadata | List the folder | Open |
|---|---|---|---|---|
| Per-user, classic location | `~/Library/Application Support/com.apple.TCC/TCC.db` | **Does not exist** | Does not exist | Does not exist |
| Per-user, where it is on 27.2 | `/private/var/containers/Data/ProtectedSystem/<UUID>/Data/Library/Application Support/com.apple.TCC/TCC.db` | Readable: owned by the user, mode 644 | Refused | **Refused** |
| System | `/Library/Application Support/com.apple.TCC/TCC.db` | Readable: owned by root, mode 644 | Refused | **Refused** |

The second row was found by asking `libproc` which file the user's own permission daemon holds open. File permissions would allow reading both databases; the system's privacy protection is what refuses.

- **Without Full Disk Access:** nothing. That is the measured state.
- **With Full Disk Access:** not tested, because nothing was granted. The system database is still at the path Full Disk Access has always covered, so it probably opens. The per-user database, where camera, microphone, automation and folder grants have been kept, now sits in a protected system container, and whether Full Disk Access reaches it is unknown. This is consistent with the report cited in [`landscape.md`](../../product/landscape.md) §2 that apps can no longer read the database on macOS 27. **Verify** in S6 on the test Mac.
- **What the person would have to grant:** Full Disk Access to the app, in System Settings. For a build with no Developer ID that grant is tied to the exact build (§6), so it would have to be repeated after every rebuild. **Verify.**
- **No documented interface lists another program's grants.** The preflight calls (camera, microphone, screen capture, accessibility) answer only for the calling process.
- **What an app may ask for is readable, and is not the same thing.** Of 44 apps in `/Applications`, 19 declare camera use, 23 microphone use and 15 automation in their information property lists. That is "can ask", not "was granted".

One use signal needs nothing at all: CoreAudio lists the processes attached to the audio system (35 here, across same-user, root and system-account owners) and says for each whether audio input is running. That is microphone use attributed to a pid through a documented interface, with no permission and no entitlement. It belongs to S6 and PER-3; it is noted here because it does not depend on Endpoint Security. The matching camera property says a camera is in use, not by whom. **Verify** both in S6.

### 4.8 Startup and background items

| What | Readable without root | Notes |
|---|---|---|
| `~/Library/LaunchAgents`, `/Library/LaunchAgents`, `/Library/LaunchDaemons` | Yes: 17 of 17 property lists read and parsed | Label, program path, triggers (`RunAtLoad`, `KeepAlive`, intervals, watch paths, sockets) |
| `/System/Library/LaunchAgents`, `/System/Library/LaunchDaemons` | Yes: 912 of 912 | Part of macOS; useful as the baseline to subtract |
| Enabled or not, per launch item | Yes: `SMAppService.statusForLegacyPlist(at:)` answered for other software's items (15 "enabled", 2 "not found") | Documented call. What "not found" means for an item switched off in System Settings: **Verify** |
| Items carried inside app bundles (`Contents/Library/LoginItems`, `LaunchAgents`, `LaunchDaemons`) | Yes: 10 of 55 apps carry 17 items | Declared, not necessarily switched on |
| The system's background-item store (what System Settings lists under Login Items) | **No**: listing the folder is refused | The system's own dump command asks for an administrator's authorization; not run. **Verify** |
| Services loaded right now | Yes, through `launchctl print` for the user and system domains | The manual says the output is not an interface. Do not parse it in the product |
| Root's scheduled jobs, other accounts' launch agents | No | |
| Who added or changed an item | No | File-system events give the time of a change, so it can be placed inside an agent session. That is correlation. Endpoint Security names the process |

ACC-4 ("changes made during an agent session flagged") can be met in the first tier as "this item appeared while this session was running", not as "this session added it".

### 4.9 Attribution inputs

| Input | Interface | Same user | Root | System account | Documented |
|---|---|---|---|---|---|
| Executable path | `proc_pidpath` | 709 of 709 | 149 of 149 | 73 of 73 | Yes |
| Parent | `proc_pidinfo`, short form | all | all | all | Yes |
| Start time | `sysctl` `KERN_PROC_PID` | all | all | all | Yes |
| Signing identity | Security framework, by pid | all | all | all | Yes |
| Working directory | `proc_pidinfo` | all | none | none | Yes |
| Audit token (pid version) | `task_name_for_pid` | 708 of 709 | none | none | SDK header only |
| Responsible process | `responsibility_get_pid_responsible_for_pid` | all | none | none | **No** |

Signing identity for the 931 processes: 652 part of macOS, 259 signed with a team identifier, 11 signed with no team identifier, 9 ad hoc. All 931 were valid.

**Identity.** The model in [`actors-and-agents.md`](../actors-and-agents.md) §1 keys a process by `(pid, pidversion)` from its audit token. Without the filter there is no audit token for other accounts' processes. `(pid, start time)` is available for every process through documented calls and serves the same purpose.

**The parent chain is not enough by itself.** 68.5% of same-user processes are started directly by `launchd`. For 336 of 709 the system holds a different process responsible. The parent chain finds that process for 205. The app-bundle rule (a helper inside `Example.app` belongs to Example) finds 15 more. For the remaining 116 only the undocumented call makes the link. They are almost all helpers that are part of macOS and work for an app from outside its bundle: in a later run, 83 of 86 such processes were programs under `/System` or `/usr`.

How much that matters for the network view: at the moment of measurement those 116 processes held 0 of the 67 connections to other machines. The known case where they do is an app that shows web content through the system's web engine, whose networking runs in a system helper. Five such helpers were running and idle. **Verify** with a web-view app under load. This report first said that the content filter reports the link itself. Spike S1 found that it does not for Safari's pages: both of a flow's tokens name a WebKit process, very likely its networking process ([S1](S1-network-filter.md) §4.2). So the link is an open question with the filter too, until Endpoint Security gives it.

**Process events.** There are none without Endpoint Security. The scanner samples, with the exception in §4.4 for children of watched processes.

## 5. Compared with the content filter and Endpoint Security

From Apple's public SDK headers and documentation only. Nothing was installed. Items the other spikes must confirm are marked. What spike S1 has since measured of the content filter, on macOS 27.2.1, is added with its section ([S1](S1-network-filter.md)).

| Question | First tier (measured) | Content filter (`NEFilterDataProvider`) | Endpoint Security |
|---|---|---|---|
| Which connections | Sampled. Same-user processes only | Every TCP and UDP socket flow as it starts, for every process (`handleNewFlow`, `filterSockets`). Loopback only if the filter's settings hold a rule for it (S1 §4.5) | Not a network source. Undocumented network events are reported to exist; not used |
| Which process | pid from the descriptor table; identity by start time | `sourceProcessAuditToken` (macOS 13) and `sourceAppAuditToken`: the process that opened the flow and the app it acted for, exact at flow start. For a page in Safari both name WebKit's process (S1 §4.2). Empty tokens have been reported for some flows; S1 met none (§4.1) | `es_process_t` on every event: audit token, parent and responsible audit tokens, signing identifier, team identifier, platform flag, start time |
| Host name | None | `remoteHostname` (macOS 11) on many flows, `URL` on some, and the first bytes of the flow for the TLS server name | — |
| Bytes | None per connection | `NEFilterReport`: `bytesInboundCount`, `bytesOutboundCount`, at flow close and at a set frequency. Exact when they come, on the lab's loopback connections; some closes carry none (S1 §5) | — |
| Short-lived connections | Missed in proportion to their length, except under watched sessions | All seen | — |
| Root and system processes | Not seen | Seen | Seen |
| Direction | Inferred | `direction` on every flow | — |
| Stop, hold, pause a connection | Impossible. (Pausing one of the person's own processes with a signal needs no entitlement; not tested here) | Verdicts | Cannot block network |
| Process start and exit | Sampled; fork events for watched processes | Only for processes that open a flow | `NOTIFY_EXEC`, `NOTIFY_FORK`, `NOTIFY_EXIT` for every process |
| Permission grants | Not readable | — | `NOTIFY_TCC_MODIFY` (macOS 15.4): permission type, program identity, the right, the reason, who made the change. Changes only, from the moment the client runs |
| Protected files opened | Not observable | — | File events, limited to a watch list |
| Startup items | Files, enabled state, time of change | — | `NOTIFY_BTM_LAUNCH_ITEM_ADD` and `_REMOVE` (macOS 13): the item, the app it belongs to, and the process that added it |
| Microphone in use, by pid | Yes (CoreAudio) | — | Not needed for this |
| Needs from Apple | Nothing | Paid developer account, Network Extension and System Extension capabilities, Developer ID | The above plus an entitlement granted case by case |
| Needs from the person | Nothing | Approve the system extension and the filter | Approve the extension; Full Disk Access |
| Risk to the Mac | None: it only reads | Fails closed. A crash drops flows; a hang stalls them | Observes only |

Header sources: `NetworkExtension/NEFilterFlow.h`, `NEFilterProvider.h`, `NEFilterProviderConfiguration.h`; `EndpointSecurity/ESTypes.h`, `ESMessage.h`, `ESMessageCore.h`, all in the macOS 27.2 SDK.

The first tier is not a weaker filter. It is a different instrument: a camera that takes a picture every few seconds, against a turnstile that counts everyone through. The interface must not present one as the other.

## 6. Distribution with no Developer ID

| Case | What happens | Tested here |
|---|---|---|
| Build from source and run | The linker signs every Apple silicon binary ad hoc (Xcode calls it "Sign to Run Locally"). A file built on the Mac has no quarantine mark, so Gatekeeper does not assess it on first launch | Partly: the probe is such a binary (`flags=0x20002(adhoc,linker-signed)`, no quarantine attribute) and runs. An app bundle was not built. **Verify** in M0-01 |
| Download a build that is not notarized | The download is quarantined and Gatekeeper refuses the first open. Since macOS 15 the Control-click shortcut no longer overrides it: the person has to go to System Settings, Privacy & Security, choose Open Anyway and authenticate | No: checking it would need a Gatekeeper command the project's rules forbid on this machine. **Verify** on the test Mac |
| Permissions granted to an ad hoc build | macOS recognizes a program across versions by its designated requirement. For ad hoc code that requirement is tied to the exact build, so a rebuilt app is a different program to the permission system and grants do not carry over | No. **Verify** |
| Open at login | `SMAppService` registration for an ad hoc app | No. **Verify** in M1-15 |
| Network filter, Endpoint Security, root helper | Not possible. Network Extension is not among the capabilities a free account can sign for, and system extensions need Developer ID | From documentation |
| Updates | No signed update channel. Updating means pulling and rebuilding | — |

Sources: Apple's developer news, ["Updates to runtime protection in macOS Sequoia"](https://developer.apple.com/news/?id=saqachfa); the Mac User Guide, ["Open a Mac app from an unknown developer"](https://support.apple.com/guide/mac-help/mh40616/mac); ["Safely open apps on your Mac"](https://support.apple.com/102445); [TN3127, Inside Code Signing: Requirements](https://developer.apple.com/documentation/technotes/tn3127-inside-code-signing-requirements); [Supported capabilities (macOS)](https://developer.apple.com/help/account/reference/supported-capabilities-macos/).

What follows for the project: until there is a Developer ID, the honest way to distribute is **source only, with a build guide**. Publishing a binary that people must talk Gatekeeper into opening would teach the habit the product exists to counter, and would make an impersonator's download look normal (risk R13). The first tier asks for no permission, so the per-build permission problem does not bite until a feature wants Full Disk Access.

## 7. Proposed provider seam

Demo mode already requires that the interface run from something other than the filter: `SightDemo` "implements the same protocols as the live data sources" (architecture §15). The seam is that same protocol with one addition: every provider says what it covers, as data. The first tier, the filter and the demo fixtures are then three implementations of one interface, and nothing above the seam knows which is running.

The rule already set for the permission watch applies here: **coverage is data, not prose** (architecture §14). Screens, help and the README read one table, so they cannot disagree about what Sight can see.

```swift
/// How well a provider knows one thing about a connection.
public enum Coverage: String, Sendable, Codable {
    case exact      // reported by the system for every connection
    case sampled    // seen only if it was there when we looked
    case inferred   // worked out, may be wrong
    case none       // this provider cannot know it
}

public enum ConnectionFact: String, Sendable, Codable, CaseIterable {
    case existence, process, remoteAddress, hostName, bytes, startAndEnd, direction
}

public enum ProcessScope: String, Sendable, Codable {
    case sameUser       // only processes of the logged-in account
    case allProcesses
}

/// What a provider can and cannot tell. The interface, the help pages and the README render this.
public struct ProviderCapabilities: Sendable, Codable, Equatable {
    public var provider: ProviderID                   // .sampling, .contentFilter, .demo
    public var scope: ProcessScope
    public var facts: [ConnectionFact: Coverage]
    public var interval: Duration?                    // nil when event-driven
    public var canEnforce: Bool                       // hold and stop exist only with the filter
    public var needsFromPerson: [Requirement]         // empty for the first tier
}

/// One connection as a provider saw it. Anything a provider cannot know is nil, never a guess.
public struct ObservedConnection: Sendable, Codable, Equatable {
    public var id: ConnectionID
    public var process: ProcessKey                    // pid plus start time; see below
    public var transport: Transport
    public var local: Endpoint
    public var remote: Endpoint
    public var direction: Direction?
    public var hostName: ObservedHostName?            // the name and the source it came from
    public var bytes: ByteCounts?
    public var firstSeen: Date
    public var firstSeenIsStart: Bool                 // false when sampled
    public var lastSeen: Date
    public var ended: Bool
    public var source: ProviderID
}

public enum ConnectionEvent: Sendable {
    case appeared(ObservedConnection)
    case updated(ObservedConnection)
    case ended(ConnectionID, at: Date, endIsExact: Bool)
    /// The provider could not observe for a while. Stored, and shown as a gap, never as silence.
    case gap(from: Date, to: Date, reason: GapReason)
}

public protocol ConnectionProvider: Sendable {
    func capabilities() async -> ProviderCapabilities
    func events() -> AsyncStream<ConnectionEvent>
    /// Sampling providers look more often while someone is watching, and can be told which
    /// processes matter most. Event-driven providers ignore it.
    func setAttention(_ attention: Attention) async
}

public protocol ProcessProvider: Sendable {       // scanner now, Endpoint Security later
    func capabilities() async -> ProcessCapabilities
    func events() -> AsyncStream<ProcessEvent>    // appeared, forked, exited, gap
}
```

Points the sketch is meant to fix:

1. **Optional means unknown.** `bytes`, `hostName` and `direction` are optional in the model and nullable in the store from the first migration. A first-tier row and a filter row differ in how many fields are filled, not in shape. Adding the filter is then not a schema change.
2. **Process identity does not assume an audit token.** `ProcessKey` is pid plus start time, which every provider can produce. The filter adds the pid version as a check where it has one.
3. **"First seen" is not "started".** A sampled connection has a first and last sighting. Sentences and durations must not turn those into start and end times.
4. **Gaps are events.** A provider that stops, falls behind or is switched off says so, and the timeline shows "not observed" for that stretch. The filter's journal overflow (architecture §5.3) is the same event.
5. **Enforcement is a capability, not a provider.** `canEnforce` is false in the first tier. Everything in M3 that holds or stops a connection checks it. The policy model, the scopes and the review of what an agent contacted can still be built and shown as "would have been held".
6. **Providers merge by fact, not by replacement.** When the filter is on, it supplies connections. The sampling provider can stay on for what the filter does not cover. Loopback is not such a gap when the filter has its two loopback rules (S1 §4.5). The store keeps `source` per row.
7. **Where it lives.** The protocols and records in `SightNet` and `SightActors` (Core). The sampling provider in the app, in a small package of its own that may use `libproc` and kqueue. The filter provider is the app-side wrapper around `FilterEvents`. The filter target is unchanged: still minimal, still our code only.

The same pattern covers the other three areas with one provider each and the same capabilities report: permission grants (none now; database with Full Disk Access if S6 confirms it; Endpoint Security events later), use of the microphone (CoreAudio now), startup items (files and status now; Endpoint Security events later).

The capabilities of the first-tier connection provider, as the interface would state them:

| Fact | Coverage | The line the person reads |
|---|---|---|
| Existence | Sampled | "Sight checks every few seconds. Very short connections can be missed." |
| Process | Exact, same user | "Covers the software you run. System services are not included yet." |
| Remote address | Exact | — |
| Host name | None | "Names are not available until network visibility is turned on." |
| Bytes | None | "Sizes are not available until network visibility is turned on." |
| Start and end | Sampled | Times are shown as "first seen" and "last seen" |
| Direction | Inferred | — |
| Hold and stop | None | Guard and Lockdown are unavailable |

The wording is a placeholder for the copy guide, not a proposal for it.

## 8. Effect on M2 tickets

| Ticket | First tier | What changes |
|---|---|---|
| M2-01 Filter extension, watch-only | **Waits for the filter** | Add a ticket before it: the sampling connection provider (`libproc` passes, kqueue child tracking, capabilities), built behind the seam |
| M2-02 XPC and health | **Waits for the filter** | Provider health and the `gap` event come with the seam |
| M2-03 Probe tool and fingerprints | **As written** | Path, signature and parent chain are readable for every process with documented calls |
| M2-04 Lineage resolver | **As written**, two inputs change | Key by pid and start time. Decide the responsible-process question (§12). Add fork-triggered child tracking to the scanner so short-lived children are attributed |
| M2-05 Registry | **As written** | — |
| M2-06 Sessions | **As written** | Working directory, host app and idle are all readable for same-user processes |
| M2-07 Flow pipeline | **Reduced** | Records are sightings: first seen, last seen, no bytes. Bytes and host name nullable, `source` on every row. Roll-ups count connections. "No dropped records" becomes "every gap is recorded" |
| M2-08 Name sources | **Mostly waits** | No flow name, no DNS answers and no TLS bytes exist without the filter. The two parsers and their fuzz targets are pure code and can still be built. First-tier naming is the knowledge base by address, if the owner wants it |
| M2-09 Destination knowledge base | **As written**, plus | Entries keyed by address range, for owner-level labels when no name exists. **Verify** how many destinations that covers |
| M2-10 Sentences | **Reduced** | Templates need forms with no name and no size. The golden-file test against the copy guide runs on demo data unchanged. New copy is needed for live first-tier sentences |
| M2-11 Activity | **As written on demo data; reduced live** | Filter chips and depth work. Sizes and names are absent live |
| M2-12 Agents | **Reduced** | Sessions, processes and destinations as addresses. "Data sent and received" in the session summary (ACT-8) is empty |
| M2-13 Network | **Reduced** | By actor and by address or operator. "First seen" markers still work |
| M2-14 Glance and Now with actors | **Reduced** | Actors, sessions and live connection counts. No per-actor rates |
| M2-15 Resources by actor | **As written** for CPU and memory | Per-actor network throughput is not available |
| M2-16 Onboarding and recovery | **Waits for the filter** | The first tier needs one short screen of its own: what Sight sees now, and what turning on network visibility will add |
| M2-17 Traffic lab and soak | **Reduced, and earlier** | With no filter the lab can run on any Mac, including in CI. The exit check becomes a measured attribution rate with a stated floor. The probe's `gaps` and `forkwatch` loads are a starting point |
| M2-18 Listening sockets | **As written** for same-user processes | Root-owned listeners and system sharing services are not covered; say so |
| M2-19 Contribution path for data | **As written** | — |

Outside M2: M0-13 (demo mode) should implement the seam's protocols, so that the seam exists before any live provider. M3 (control) cannot ship in the first tier. M5's startup items, the microphone part of PER-3, and "can ask" from app bundles do not need Endpoint Security and could move earlier.

Screens that show sizes, names or holds were designed for the filter. Where the first tier shows them empty, roadmap §2 applies: the affected artboards go back through design before their tickets start.

## 9. Where this differs from the docs

| Document | Says | Found |
|---|---|---|
| architecture §14 | Grants that existed before install: "Reading the permissions database with Full Disk Access. Reported blocked on macOS 27. **Verify** in S6" | The per-user database is not at the classic path on 27.2. It is in a protected system container and is refused. With Full Disk Access: still to verify, on the test Mac |
| landscape §2 | The same report, as a **Verify** | Consistent with it. The file moved; the old path does not exist |
| actors-and-agents §1 | A process is identified by `(pid, pidversion)` from its audit token | Without the filter the audit token is readable for same-user processes only. `(pid, start time)` is available for all |
| actors-and-agents §2, step 3 | "the responsible process if the system reports one (**Verify** availability of that interface)" | The system does report one, through an undocumented call, for same-user processes only. 116 of 709 same-user processes are linked to their app by nothing else |
| actors-and-agents §2 | Short-lived children are "caught by the scanner (every two seconds)" | A two-second scan misses most of them. A fork-triggered look caught all of them in the test |
| architecture §6 | "Per-actor data comes from flows once the filter is on" | Confirmed: nothing documented gives per-process network bytes |

The first two rows and the fourth settle items the docs already mark **Verify**. The others are statements the docs make outright, and each needs a small edit. This ticket may not change existing documents, so the edits are left to the lead.

**Since this report** (checked when M2-00, the sampling provider, was finished, December 2026). Each row above has been carried into the document it names: architecture §14 and landscape §2 say where the permissions database went, with Full Disk Access still to verify in S6; actors-and-agents §1 identifies a process by its pid and start time, with the token's `pidversion` kept as a check where there is one; actors-and-agents §2 keeps the responsible process as an optional input that the first tier does not use (decision #15), and its table says that short-lived children are caught by a watch on fork, not by a periodic scan; architecture §6 says per-process network bytes come only with the filter. The sampling provider built in M2-00 then measured what this report estimated or left untested (architecture §16.9, [`../connections/sampling.md`](../connections/sampling.md)):

| This report | M2-00 found |
|---|---|
| §4.4: a fork-triggered look caught 40 of 40 children, one parent and one child at a time; many children at once not tested | The fork watch reads each child at once, then on a 10 ms grid to 100 ms and a 20 ms grid to a second, at most 32 at once and 256 watched for each focus process, within a budget of reads that bounds its cost whatever the watched processes do. Only a connection held for longer than 21 ms is sure to be seen ([sampling](../connections/sampling.md) §4). As first built it read on a 2 ms grid and then a 10 ms one, and an agent's ordinary work spent the budget (M2-42); the figures here are from then. S7's load: 40 of 40 at 20, 100 and 300 ms holds on a quiet development Mac; 37 to 40 at 20 ms and 39 to 40 at 300 ms on a busy one. With children without end, at most 9.5% of a core in the worst second, and 0.8 to 1.6% added over the worst ten seconds (a review on a busier Mac measured up to about 2.3%); past the budget, children are left to the looks and counted. **Verify** on the test Mac, quiet and busy |
| §11: about 0.6 ms of CPU per short-lived child, estimated from a full pass | Measured with the budget, 0.9 to 6.4 ms of CPU a fork in S7's load over several runs: most of a round's cost is its wakeup and its hops between threads, not its reads |
| §4.5: a socket pass over every process, 6.7 ms at one second, 0.67% of a core | A whole look (every process's record, path and working folder, and the person's processes' sockets) over about 900 processes: 0.25 to 0.27% of a core every five seconds, 0.71 to 0.80% every second; between whole scans a look compares each process with its last whole read |
| §4.4: a one-second poll misses a connection that lives L seconds about max(0, 1 − L) of the time | The provider's own run of the same load agrees within five points at every lifetime but one, which it missed less, and an exact check against each look's reads found nothing missed that a look could have seen |

## 10. Undocumented interfaces touched

| Interface | Used for | Documented alternative |
|---|---|---|
| `NetworkStatistics.framework` (private) | Measuring what it adds; reference for the real-traffic gap figures | For sockets: `libproc`, same coverage, sampled. For byte counts and open and close events: none without the filter |
| Record layout of `net.inet.tcp.pcblist_n` and `net.inet.udp.pcblist_n` | Finding out whether the system-wide socket list is open (it is not) | `libproc` for the caller's user. Nothing for other accounts |
| `responsibility_get_pid_responsible_for_pid` | Measuring how much attribution depends on it | Parent chain plus the app-bundle rule: covers 220 of 336 cases. The filter's `sourceAppAuditToken` and Endpoint Security's `responsible_audit_token` are documented and give the same link |

Also used, documented as tools but not as formats: the output of `netstat -anv`, `nettop -L`, `launchctl print` and `log show`, each as a cross-check or to test readability.

None is used by anything but the probe. None is proposed for the product here; two are put to the owner as decisions in §12.

## 11. Assumptions and limits

- One Mac, one macOS version, one afternoon. An administrator account. Other Macs will differ in counts and may differ in behavior.
- The cross-checks against `netstat` and `nettop` were taken seconds apart from the probe's own passes, so the counts do not line up exactly.
- The real-traffic figures use the private framework as the reference. It reports sockets when they are created; the probe asks again until the remote endpoint is known. A connection that closes before any answer arrives is counted separately (1 of 289 TCP flows). They are one five-minute window; the mix of short and long connections will differ by workload. An earlier run, made before the probe learned to ask again, covered fewer connections and gave 27% and 54% for the same two figures.
- The fork-watch test used one parent and one child at a time. Concurrency, deep process trees and long-lived children were not tested.
- Nothing was tested with Full Disk Access, with a second logged-in user, on macOS 26, or with a VPN or another content filter active.
- Reverse lookups were made from one network with one resolver.
- The estimate of 0.6 ms of CPU per short-lived child comes from the per-call cost of a full pass, not from a separate measurement.
- Everything in §5 and most of §6 is from documentation.

## 12. Recommendation

**Keep the plan. Change the order, and add the seam.**

Keep: the content filter stays the foundation for names, sizes, completeness and all control. Nothing measured here replaces it. The Endpoint Security plan for the permission watch stands, and matters more than before, since the database route looks closed on macOS 27.

Change:

1. **Build M2 on the provider seam in §7**, starting with demo mode (M0-13) as its first implementation. Cost: optional fields and a capabilities report. Benefit: the filter arrives later as a new provider, not a rewrite.
2. **Ship a first tier that is a sampled, watch-only view of the person's own software**, and say so in the interface: checked every few seconds, addresses not names, no sizes, system services not included, cannot stop anything. Its strongest part is the one the product is about: which agent session ran which program and where it connected, including short-lived children.
3. **Add a ticket for the sampling provider** ahead of M2-01, and move M2-17 (traffic lab) earlier, since it no longer needs the test Mac.
4. **Reword the copy for the first tier** before M2-10 and the M2 screens: "not available yet" is a different statement from "hidden". Send the affected artboards back through design.
5. **Tell S6 two things now**: look for the per-user permission database in the protected container, and try CoreAudio's process objects for microphone attribution before reaching for Endpoint Security.
6. **Distribute as source only until there is a Developer ID.**

Decisions for the owner. Each is a use of something undocumented or a new network call; the recommendation is the cautious one, in line with the vision's "an honest 'we cannot see this' over an implied 'you are covered'".

| # | Decision | Gain | Risk | Recommendation |
|---|---|---|---|---|
| A | Adopt the private statistics framework in the first tier | Exact byte counts and no sampling gap, for same-user processes | Private, can change or be closed in any update. Same account boundary as `libproc`, so it does not widen coverage | **No.** It would make the first tier look complete where it is not, on an interface that can vanish. Revisit only if the developer account is refused |
| B | Use the undocumented responsible-process call in the lineage resolver | Links 116 system helpers to the app they work for | Private. Zero effect on connections in this measurement | **Not yet.** Build the resolver so the link is one optional input, measure web-view apps in the traffic lab, then decide |
| C | Parse `netstat -anv` for root-owned listeners | Sees the system's sharing services for the exposure view | A human-readable format with an undescribed pid column | **No for now.** State the gap. Revisit for M5's exposure view |
| D | Reverse lookups, or resolving registry host names, to label addresses | Operator-level labels; possibly service labels for known agents | The app would send DNS queries about what it observes. Hard rule 6 allows only update and registry checks | **No by default.** If wanted, opt-in, off by default, and shown in the app's own activity |
| E | Ask for Full Disk Access in the first tier to read grants | Possibly the system database | Unverified on macOS 27; the grant resets with every ad hoc rebuild | **Wait for S6** |

## 13. How this report was checked

The report was written from the probe's totals, never from `--detail` output. Before committing, the report and the probe's sources were searched for the account name, the home folder path, the Mac's host name, the names of projects on the machine, the container identifier found in §4.7 and private-range addresses:

```
grep -rn -i -E "$(id -un)|$(hostname -s)|/[U]sers/|/[h]ome/" docs/engineering/spikes Scripts/spikes/s7-probe/Sources Scripts/spikes/s7-probe/README.md
grep -rn -E "[0-9A-F]{8}-[0-9A-F]{4}-[0-9A-F]{4}-[0-9A-F]{4}-[0-9A-F]{12}" docs/engineering/spikes Scripts/spikes/s7-probe/Sources
grep -rn -E "\b(10|192\.168|172\.(1[6-9]|2[0-9]|3[01]))\.[0-9]+\.[0-9]+" docs/engineering/spikes Scripts/spikes/s7-probe/Sources
```

All three return nothing. The only address in the report is 127.0.0.1; the probe's source has one more, from the range reserved for documentation, in a comment. No process, app or host seen on the machine is named; the tools named are ones every Mac has.
