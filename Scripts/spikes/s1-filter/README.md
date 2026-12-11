# s1-filter

Spike S1: a content-filter system extension that only watches, a small host app that turns it on and off, and the script that builds them. It answers, on a dedicated test Mac, how a content filter behaves on current macOS: what it is told about each flow, what approving and removing it looks like, and what it costs (`docs/planning/roadmap.md` §3, S1).

This is throwaway spike code, not product code. The product's filter is `Extensions/NetworkFilter` (M2-01), which is written fresh. This folder stays after that, frozen, so that the report's commands still work.

**Run it only on the test Mac.** A faulty content filter cuts off every app's network on the Mac it is loaded on, the coding agent's included. On a development Mac you build it and nothing more: never open the built host, never copy it to `/Applications`, never approve its extension (`CLAUDE.md`, hard rules 1 and 2).

This file is part 1 of the runbook: building, the escape ladder, and session 1 on the test Mac. Part 2 (the lab tool, the data modes, the stress tests, sessions 2 to 4) comes with the next pull request.

## Read this first: removing the filter (the escape ladder)

Learn this before anything loads the extension, and keep a printed copy next to the test Mac. Each rung is tried only if the one above it did not work. You drill rungs 1 to 4 in session 1, while everything works; rung 5 at the end of session 3.

| Rung | What to do | What you should see |
|---|---|---|
| 1 | In the host's window: **Disable filter**, then **Remove configuration** | The event list shows `filterDisableSaved`, then `filterRemoved`. Web pages load again at once |
| 2 | System Settings → Network → Filters: turn off, or remove, "16x Sight (S1 spike)". Write down the exact path you took: it may differ between macOS 26 and 27 | The entry is off or gone. Your administrator password may be asked for |
| 3 | System Settings → General → Login Items & Extensions → Network Extensions (the ⓘ button): switch "16x Sight" off | Asks for your administrator password. The switch stays off |
| 4 | In the host's window: **Deactivate** | `deactivationNeedsApproval` and then `deactivationCompleted`, or `deactivationCompletesAfterRestart` |
| 5 | Quit the host. Move `/Applications/16x Sight.app` to the Trash. Restart the Mac. Then, in Terminal: `systemextensionsctl list` (it only reads; no `sudo`) | The line for `com.16xbrains.sight.filter` is gone, or says it is waiting to be uninstalled at the next restart |
| 6 | If the Mac is unusable: start it in Safe Mode (hold the power button until the startup options appear, choose the disk, hold Shift, "Continue in Safe Mode"), then do rung 5. Whether Safe Mode loads third-party system extensions is one of the things the drill finds out | The Mac starts, and the filter is not in the way |
| 7 | The last resort, and your choice alone: System Settings → General → Transfer or Reset → Erase All Content and Settings, on the dedicated test Mac only | A clean Mac |

Not used, on purpose:

- `systemextensionsctl reset`: it removes every system extension on the Mac, not only this one, and when it needs System Integrity Protection off is not documented.
- Any change to System Integrity Protection, `systemextensionsctl developer on`, or a Gatekeeper setting.
- Removing a quarantine attribute (`xattr -d`). If the app arrives quarantined, stop instead (session 1, step 2).
- `systemextensionsctl uninstall`: macOS 27.2's tool has no such command (it has `developer`, `list` and `reset`), whatever older notes say.

The development Mac is never part of this: nothing is loaded there, so it keeps working whatever happens on the test Mac.

## What is in this folder

| Path | What it is |
|---|---|
| `project.yml` | XcodeGen spec of its own (`S1Filter.xcodeproj`, generated, never committed). The repository's `project.yml`, CI and `Scripts/check` are untouched by it |
| `Filter/` | The system extension, `S1Filter`: a `NEFilterDataProvider`, bundle identifier `<prefix>.filter`, sandboxed, hardened runtime, links system frameworks only |
| `Host/` | The host app, `S1Host`, named for the product ("16x Sight", ruling L3) so that the approval screens are the real ones. One window of fixed buttons |
| `Shared/` | What both use, and the tests can reach: the report's schema, the counters, the flow table, the classifiers, the watch-only guard, the XPC protocol, the peer requirement |
| `Tests/S1SharedTests/` | Tests of `Shared/`, run by `swift test` (the package in `Package.swift`) with no extension built or loaded |
| `build` | The build script. `--compile-only`, or signed with your local settings |
| `test-build` | Tests of the build script, with stand-in tools |

## Watch-only, by construction

The filter can allow a flow and nothing else.

- `handleNewFlow` asks `WatchRule.verdict(for:)`, whose only possible answer is `WatchVerdict.allow`, an enumeration with one case. It returns `NEFilterNewFlowVerdict.allow()` with `shouldReport` set, so the system also reports the flow when it closes. The filter asks to see no data, so the data callbacks are never called; if the system called them, they would allow the flow.
- `Shared/WatchVerdict.swift` stops any build made without the `SIGHT_WATCH_ONLY` compilation condition (`#error`). The build script shows the guard holding before every build.
- `Scripts/check-watch-only`, a step of `Scripts/check`, refuses in every Swift file of this folder the names of every verdict or action that can stop or hold a flow (Swift's and Objective-C's spellings), and the ways of reaching one by a name made at run time. It tests itself on `Scripts/fixtures/watch-only` first. CI therefore enforces watch-only without building the extension.
- There is no fault-injection code (ruling L5). A crash or a hang, for the stress tests of part 2, comes from a signal you send yourself.

## What `handleNewFlow` does, and what it keeps

It is synchronous. It does no I/O, takes one lock (held for a few counts and two fixed-size writes), never waits, never logs, and allocates nothing beyond the small values the system's own getters hand back.

1. Reads both audit tokens, and the pid and pid version from each with libbsm's `audit_token_to_pid` and `audit_token_to_pidversion` (never a token field by offset).
2. Reads the app token's process start and parent with `proc_pidinfo` (`PROC_PIDTBSDINFO`), and times that call.
3. Classes the remote address (loopback, private network, link-local, multicast, public, …), the remote port (53, 80, 443, 853, the lab's port, other), the direction, the family and the transport.
4. Classes the remote host name: absent, empty, an IP address, or a name; its length in buckets; and whether it is, byte for byte, one of the lab's three fixed names (`example.com`, `example.net`, `example.org`). The name is not kept.
5. Counts all of that, puts the flow's identifier in a fixed table of 65,536 slots (a flow that finds no room is counted, not kept) and a small record in a fixed batch of 16,384 for the background identifier, and times itself.

Off the hot path, once a second, the background identifier takes the batch, reads each new process's path with `proc_pidpath`, puts the flow in a bucket by comparing the path with fixed prefixes, and forgets the path. Its cache holds 4,096 processes at most. Every 60 seconds the filter writes one line of numbers to the unified log (subsystem `<prefix>.filter`, category `S1`).

**What is recorded:** counts, error numbers, nanosecond histograms by powers of two, clock readings, and fixed cases (`Shared/ReportSchema.swift`; a test fails if a field of any other kind is added). **What is never recorded, logged or sent:** host names, addresses, process paths and names, bundle identifiers of other programs, audit tokens, user names, the Team ID, and any byte of any packet.

The buckets (`Shared/PathBucket.swift`) are Safari, WebKit's processes, Firefox, Chrome, mDNSResponder, curl, networkQuality, git, any other program in a place only macOS writes to, other, not identified, and no token. Their paths are the standard install locations; confirm them in session 0.

At each start the filter also runs a write probe (question 18): 16 fixed bytes written, read back and deleted at four places the system names (its temporary directory, its container's Application Support, the app group's container, and `/Library/Application Support/<prefix>.filter/`), and one file kept at each to see whether it survives a restart. The report gives each place as a fixed name with error numbers; for the app group, only whether its path holds the team's prefix.

## How the host and the filter check each other

The filter listens on the Mach service its Info.plist names, `<team>.<prefix>.filter`, inside the app group `<team>.<prefix>` the two share. Each end holds the other to a code-signing requirement made from fixed text and two values it reads from its own signature, its team and its signing identifier (ruling L6):

```
anchor apple generic and identifier "<the other end's identifier>" and certificate leaf[subject.OU] = "<own team>"
```

The host sets it on its connection (`setCodeSigningRequirement`); the filter sets it on its listener (`setConnectionCodeSigningRequirement`), which refuses a peer that does not meet it before the filter sees the connection. Nothing of the peer goes into the requirement, and no team is written in the source. An unsigned or ad hoc build has no team, so it neither listens nor connects (the host records `peerCheckUnavailable`). Every call names the protocol's version, and the filter answers no other.

## Building

### On any Mac: compile only

No Apple account, no signing, no keychain:

```
Scripts/spikes/s1-filter/build --compile-only
```

If Xcode is not the selected developer directory, put `DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer` in front. The script runs the watch-only check and shows the guard holding, runs the tests, generates the project, builds the Release configuration with signing turned off, and answers yes or no to what the built app must be. It ends with "nothing is signed, so it cannot be activated anywhere". Do not open the app it built.

### On the development Mac: signed, for the test Mac (owner)

Do these in order. Nothing here loads the extension.

| # | Step | Gate |
|---|---|---|
| B1 | Copy `Config/Signing.local.xcconfig.example` to `Config/Signing.local.xcconfig` and fill in your team, your certificate and the names of the two Mac App Development profiles (the app's and the filter's). Git ignores the file | — |
| B2 | `Scripts/inspect-profile <file>` for each profile. Hand back its yes and no lines (AG-2) | Hand back |
| B3 | `Scripts/spikes/s1-filter/build`. macOS asks whether codesign may use your key: **Allow** each time is safer than Always Allow | Keychain |
| B4 | Copy `.build/s1/out/s1-host-<version>.zip` and `.build/s1/out/SHA256SUMS` to a USB drive. Not AirDrop or a download, which mark the app as quarantined | — |

Every answer the build prints must be yes; the script fails on any no and packs nothing. Its log in `.build/s1/logs/` holds your team and your certificate's name: never paste it anywhere. The script never prints either.

## Session 0, before the first session (test Mac)

- macOS 27 is up to date. The test Mac is on a network where losing connectivity for a while harms no one (O8).
- Firefox and Google Chrome are installed in `/Applications` from their own sites.
- Confirm the path prefixes of `Shared/PathBucket.swift` with the probe (`Scripts/probe/README.md` says how to build it). With each program running, `"$PROBE" $(pgrep -x Safari)`, and the same for `firefox`, `Google Chrome`, `mDNSResponder`, and for `curl` and `git` while they run. Write down, for each, yes or no: its path starts with a prefix in the table. A no means the table needs that program's real location before the counts mean anything: say which, with the path's general form (no user name).
- Print this file.

## Session 1 (test Mac)

Write everything down in `notes.txt`, kept outside the repository, for example in `~/S1-results/`: each prompt's exact wording, each click, the time, anything odd. The host's event list shows every step's result as a fixed name and numbers.

**1. Check the archive.** In the folder holding the two files: `shasum -a 256 -c SHA256SUMS`. You should see `OK`.

**2. Extract and check for quarantine.** `mkdir -p ~/Downloads/S1 && ditto -x -k s1-host-<version>.zip ~/Downloads/S1`, then `xattr -p com.apple.quarantine ~/Downloads/S1/"16x Sight.app"`. You should see `No such xattr`. If anything else is printed, stop: do not remove the attribute; write down what it said.

**3. Activation outside /Applications (question 3).** Open `~/Downloads/S1/16x Sight.app`, click **Activate**. Expected: `activationFailed` with domain `systemExtension` and a code (3 is "unsupported parent bundle location"). Write down the code. Click **Save report**, then quit the host.

**4. Install one copy.** Move the app from `~/Downloads/S1` to `/Applications`, so there is exactly one copy on the Mac. Open it from `/Applications`. The event list should start with `hostStarted`, then `appGroupContainer 1 1` (the system gave the host the app group's container, and its path holds the team's prefix: question 21, AG-3). `peerCheckUnavailable` or `extensionNotEmbedded` here means the build is wrong: stop.

**5. Activate (questions 1 and 2).** Click **Activate**. Expected: `activationRequested`, then `activationNeedsApproval`, and macOS tells you the extension needs your approval. Follow it to System Settings → General → Login Items & Extensions → Network Extensions, and switch "16x Sight" on (administrator password). Then `activationCompleted`. Write down every prompt's wording, every click, and every place you were sent. Any `activationFailed`: stop, write down the code, and go no further this session.

**6. Turn the filter on (question 4).** Click **Enable filter**. macOS asks whether "16x Sight" may filter network content: write down the exact wording, then **Allow**. Expected: `filterEnableSaved`, and the status reads Enabled. Open a web page to check the network works.

**7. Talk to the filter (question 20).** Click **Take snapshot**. Expected: `snapshotReceived`, with the number of flows so far. `snapshotFailed`, `connectionInterrupted` or `connectionInvalidated`: write down which, and go on with step 8 (the drill does not need the snapshot).

**8. The escape drill, rungs 1 to 4 (question 27).** Time each rung, from the click to the network working without the filter:

1. Rung 1, then **Enable filter** again.
2. Rung 2, then turn it back on where you turned it off (or **Enable filter** if you removed it).
3. Rung 3, then switch it back on.
4. Rung 4, then **Activate** and **Enable filter** again; write down whether approval was asked again.

For each, write down yes or no: it worked; and the time. Rung 5 comes at the end of session 3.

**9. The scenarios (questions 5 to 8, 10 and 18).** For each scenario below: **Reset counters**, choose the scenario, **Start**, do what it says, **Take snapshot**, then **End**. Use only these public pages and commands; no personal browsing.

| Scenario | What to do |
|---|---|
| `idle` | Nothing, for five minutes |
| `safari` | In Safari: apple.com, wikipedia.org, example.com. Then quit Safari |
| `firefox` | The same three pages in Firefox. Then quit it |
| `chrome` | The same three pages in Chrome. Then quit it |
| `commandLine` | In Terminal: `curl -sS -o /dev/null https://example.com/`, then `git ls-remote https://github.com/swiftlang/swift.git HEAD`, then `softwareupdate -l` |
| `dscacheutil` | `dscacheutil -q host -a name example.com` |

**10. Save and stop.** Click **Save report**. The file is in `~/Library/Application Support/com.16xbrains.sight/S1/`, named `s1-report-<time>.json`. Then **Disable filter**, and open a web page to check the network works. The filter stays off until the next session.

## What to hand back

A folder kept outside the repository, for example `~/S1-results/session-1/`:

- the host's report files (`s1-report-*.json`). They hold numbers and fixed names only, by construction;
- `notes.txt`: the prompts' wording, the clicks, the places in System Settings, the times, the yes and no of each rung, anything odd;
- the probe's yes and no lines from session 0, the `inspect-profile` lines (AG-2), and what the developer portal said when you enabled App Groups with no group (AG-1);
- optionally, cropped screenshots of the prompts (your call, O7).

Never in it: the Mac's serial number, its provisioning identifier or any device identifier, the Team ID, the Mac's name or your user name. `systemextensionsctl list` prints the Team ID: if you hand back its line for the filter, replace the ten-character team with `TEAM` first. The files enter the repository only after a schema check and `Scripts/check-signing-material`.

## Where each question's answer is in a snapshot

| Question | Fields |
|---|---|
| Q5 audit tokens, by bucket | `buckets[].appToken`, `processToken`, `pidsDiffer`, `viaProcessBucket`, `startRead`; `flows.appTokenAbsent`, `appTokenMalformed`, `samePidOtherVersion`; `identifier.replacedBeforeIdentified` |
| Q6 libproc in the sandbox | `flows.startRead`, `startDenied`, `startGone`, `startOtherError`; `startReadNs`; `identifier.pathDenied`, `pathGone` |
| Q7 cost of `handleNewFlow` | `newFlowNs` (p50, p90, p99, p99.9: each the top of its power-of-two bucket); `usage` |
| Q8 host names | `flows.names`; `buckets[].outboundTCPWithName`, `outboundUDPWithName`, `outboundWithIPLiteral` |
| Q10 the resolver's flows | the `mDNSResponder` bucket's `ports.dns` and `ports.dnsOverTLS` |
| Q11 loopback | `flows.addresses.loopback`, `settings` (`loopbackRules` when the rules were applied) |
| Q12 byte counts | `reports.flowClosed`, `closedMatched`, `closedUnmatched`, `closedWithBytes`, `bytesInByPort`, `bytesOutByPort`; `table` |
| Q17 before login | `extensionStarted` and `firstFlow` (`continuousNs` counts from the Mac's start) |
| Q18 where it may write | `sandbox[]` |
| Q20 peer checks | `peerCheck` (`required`), `connectionsAccepted`, and the host's events |

`reports.actionOther` and `dataCallbacks` should stay at zero: the filter gives no other action and asks for no data.

## Left for part 2

The lab tool (`Lab/`: names, loopback, burst, nq, xpc-probe), the data-verdict modes with their expiry and the `setMode` call, the first-bytes check (ruling L7), the `--developer-id` build, and runbook part 2 with sessions 2 to 4. This part leaves their seams: the lab's fixed names and port (`LabFixed` in `Shared/FlowFacts.swift`), the protocol's version, and data callbacks that allow and count.

No source from a GPL-licensed project was read or adapted. The code was written from the SDK's headers and Apple's documentation; Apple's sample code for content filters was neither copied nor adapted.
