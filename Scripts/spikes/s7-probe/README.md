# s7-probe

The measuring tool for spike S7, "observation without entitlements". It answers one question: what can a program see about connections, listening sockets, permission grants and startup items on a Mac when it runs as the logged-in user, with no Apple developer account, no entitlement and no root?

The findings are in [`docs/engineering/spikes/S7-no-entitlement.md`](../../../docs/engineering/spikes/S7-no-entitlement.md). This is a throwaway tool for that report. It is not product code and nothing in the app depends on it.

## Build and run

It is its own Swift package with no dependencies.

```
cd Scripts/spikes/s7-probe
swift build -c release
BIN="$(swift build -c release --show-bin-path)/s7-probe"
"$BIN" connections
```

If Xcode is installed but is not the selected developer directory, put `DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer` in front of the `swift` commands. Do not use `sudo` for anything here.

## Commands

| Command | What it measures | Time |
|---|---|---|
| `connections` | Sockets per process through `libproc`, and for which process owners | under 1 s |
| `listeners` | Listening sockets and their bind scope | under 1 s |
| `bytes` | Byte counts: the documented sources, then the private statistics framework | 2 s |
| `socket-list` | Whether the kernel's system-wide socket list is open to an unentitled program | under 1 s |
| `flows [--seconds 300]` | Real traffic: a `libproc` pass every second, scored against the private framework's events | as given |
| `gaps [--seconds 120] [--per-bucket 200]` | A controlled load on a local listener: share of short connections a poller misses | as given |
| `forkwatch [--count 50]` | Short-lived children of a known process: plain polling against looks triggered by kqueue fork events | about 1 min |
| `cost [--seconds 60] [--source libproc\|statistics] [--with-process-table]` | CPU time, wakeups and energy at one-second and five-second intervals | about 2.5 × seconds |
| `hostnames [--reverse] [--limit 40]` | What name can be attached to a remote address | under 5 s |
| `permissions` | Whether the permission (TCC) databases can be read as things stand | under 1 s |
| `startup` | Startup and background items readable without root | under 1 s |
| `attribution` | Executable path, parent, start time, signing identity, audit token, responsible process | about 5 s |
| `audio` | Which processes have audio input running, from CoreAudio | under 1 s |
| `userspace [--url URL]` | Whether a connection made by the system HTTP stack appears as a socket | about 5 s |

## What it does and does not do

- **Read-only.** It installs nothing, loads nothing, changes no setting, grants nothing and asks for no permission.
- **Totals by default.** Every command prints counts. `--detail` adds rows with process names, addresses or paths. Those rows describe your Mac: do not paste them into an issue, a pull request or a document.
- **No secrets.** It never reads environment variables or argument lists of other processes, and never reads the contents of a credential file. From a launch item it reads the label and the program path, never the remaining arguments. If a permission database opens, it prints totals per permission type, never which program holds what.
- **Network use.** Two commands send something. `hostnames --reverse` sends reverse DNS lookups for addresses your Mac is already connected to. `userspace` makes HTTPS HEAD requests to the URL you give it (default `https://www.apple.com/`). Everything else stays on the Mac. `gaps`, `forkwatch` and `bytes` connect only to a listener the probe itself opens on 127.0.0.1; `forkwatch` starts `/bin/sh` and `/usr/bin/curl` against that listener.
- **Observed text is untrusted.** Process names, paths and labels are length-limited and stripped of control characters before printing, and are never used to build a command, a path or a pattern.

## Undocumented interfaces

Three places touch something Apple does not document. Each is marked `UNDOCUMENTED` in the source and in the output, and each is there to be measured, not adopted.

| File | Interface | Why it is here |
|---|---|---|
| `NetworkStatistics.swift` | The private `NetworkStatistics` framework (what `nettop` is built on), loaded with `dlopen` | To see what it adds over `libproc`, and as the reference for the sampling-gap measurement |
| `SystemSocketListCommand.swift` | The record layout of the `net.inet.tcp.pcblist_n` and `net.inet.udp.pcblist_n` sysctls | To find out whether an unentitled program gets the system-wide socket list (it does not) |
| `AttributionCommand.swift` | `responsibility_get_pid_responsible_for_pid`, looked up with `dlsym` | To measure how much attribution depends on it |

Nothing undocumented goes into the product without the owner's agreement (`CLAUDE.md`, "How to work").

No source from GPL-licensed projects was read or adapted. The probe was written from the SDK's public headers, manual pages and Apple's documentation; the private function names come from the SDK's own stub file.
