# s1-filter

Spike S1: a content-filter system extension that only watches, a small host app that turns it on and off, and the script that builds them. It answers, on a dedicated test Mac, how a content filter behaves on current macOS: what it is told about each flow, what approving and removing it looks like, and what it costs (`docs/planning/roadmap.md` §3, S1).

This is throwaway spike code, not product code. The product's filter is `Extensions/NetworkFilter` (M2-01), which is written fresh. This folder stays after that, frozen, so that the report's commands still work.

**Run it only on the test Mac.** A faulty content filter cuts off every app's network on the Mac it is loaded on, the coding agent's included. On a development Mac you build it and nothing more: never open the built host, never copy it to `/Applications`, never approve its extension (`CLAUDE.md`, hard rules 1 and 2).

This file is the runbook as far as it goes: building, the escape ladder, sessions 1 and 2a on the test Mac, and the lab tool that sessions 2 and 3 use. The rest (the data modes, the stress tests, sessions 2b and 3) comes with later pull requests.

## Read this first: removing the filter (the escape ladder)

Learn this before anything loads the extension, and keep a copy next to the test Mac, printed, or open on another device. Each rung is tried only if the one above it did not work. You drill rungs 1 to 4 in session 1, while everything works; rung 5 at the end of session 3. The paths and results below are those session 1 saw on macOS 27.2.1 (11 December 2026); on another version, write down the path you took if it differs.

| Rung | What to do | What you should see |
|---|---|---|
| 1 | In the host's window: **Disable filter**, then **Remove configuration** | The event list shows `filterDisableSaved`, then `filterRemoved`. Web pages load again at once |
| 2 | System Settings → Network → Filters: set the pop-up of "16x Sight (S1 spike)" to Disabled | The filter is off in under 2 seconds. No password is asked for |
| 3 | System Settings → General → Login Items & Extensions → Extensions. On the "By App" tab, which opens first: the row "16x Sight" (subtitle "Network Extension"), its ⓘ button, then switch it off. Or on the "By Category" tab: Network Extensions, then switch "16x Sight" off | Asks for your administrator password. The switch stays off, and the filter configuration is removed too. System Settings adds a note that turning it off may not end the extension at once |
| 4 | In the host's window: **Deactivate** | `deactivationCompleted` after about 50 seconds, with no `deactivationNeedsApproval` before it (or `deactivationCompletesAfterRestart`). The filter configuration is removed too. Until the Mac restarts, `systemextensionsctl list` still shows the old copy as "terminated waiting to uninstall on reboot" |
| 5 | Quit the host. Move `/Applications/16x Sight.app` to the Trash. Restart the Mac. Then, in Terminal: `systemextensionsctl list` (it only reads; no `sudo`) | After the restart the line for `com.16xbrains.sight.filter` is simply gone. If it is still listed, write down what its state says, with the team replaced by `TEAM`, and stop there: the Mac works, so this is a finding to hand back, not a reason for rung 6, which is only for a Mac that cannot be used |
| 6 | If the Mac is unusable: start it in Safe Mode (hold the power button until the startup options appear, choose the disk, hold Shift, "Continue in Safe Mode"), then do rung 5. **No session drills this rung**: it could only be tried on a Mac that a filter had already made unusable, and no session makes one on purpose (there is no fault-injection code, ruling L5). Whether Safe Mode keeps a third-party system extension from loading is therefore not known from this spike. Treat this rung as a hope, and rungs 1 to 5 as what you can rely on | The Mac starts, and the filter is not in the way |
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
| `Shared/` | What both use, and the tests can reach: the report's schema, the counters, the flow table, the flow-time identifier with its cache and queue, the background reader and its timer's interval, the classifiers, the watch-only guard, the XPC protocol, the peer requirement |
| `Tests/S1SharedTests/` | Tests of `Shared/`, run by `swift test` (the package in `Package.swift`) with no extension built or loaded |
| `Lab/` | The lab tool, `s1-lab`: a command-line program for the test Mac that makes known traffic and prints one report of numbers as JSON (below). The package builds it; the Xcode project does not |
| `Tests/S1LabTests/` | Tests of the lab tool, on the loopback interface only, with no other program run |
| `Tests/S1HostClientTests/` | Tests of the host's XPC client (`Host/FilterClient.swift`, built by the package as `S1HostClient`) on its error paths, against a service name that does not exist: no filter is needed |
| `build` | The build script. `--compile-only`, or signed with your local settings |
| `prove-guard` | Proves, by type-checking only, that the guard stops a build without the watch-only condition and lets one with it, that six forbidden edits compile and are refused by the check, and that a `hashlib.py` planted beside the check or itself is not imported. `build` and `Scripts/check` run it |
| `test-build` | Tests of the build script, with stand-in tools |

## Watch-only, by construction

The filter can allow a flow and nothing else.

- `handleNewFlow` asks `WatchRule.verdict(for:)`, whose only possible answer is `WatchVerdict.allow`, an enumeration with one case. It returns `NEFilterNewFlowVerdict.allow()` with `shouldReport` set, so the system also reports the flow when it closes. The filter asks to see no data, so the data callbacks are never called; if the system called them, they would allow the flow.
- `Shared/WatchVerdict.swift` stops any build made without the `SIGHT_WATCH_ONLY` compilation condition (`#error`). `prove-guard` shows it holding, by type-checking `Shared/` with and without the condition; the build script runs it before every build, and so does `Scripts/check`, so a guard that was wrapped in another condition or moved to a file that is not compiled fails in CI.
- `Scripts/check-watch-only`, a step of `Scripts/check`, pins every file the filter compiles, this folder's `Package.swift`, `project.yml` and `build`, and the repository's signing settings and entitlements that `project.yml` names, by the SHA-256 of their bytes, and reads the Swift files here as tripwires: see "What the check is" below.
- There is no fault-injection code (ruling L5). A crash or a hang, for the stress tests of part 2, comes from a signal you send yourself.

### What the check is, and what else stands behind the promise

Four things stand behind the promise that the filter only allows a flow. The check is one of them; it is not a proof, nothing here says the filter cannot do anything but allow, and a passing check is never a reason to skip the review.

1. **The code as reviewed.** The filter's verdict code is small enough to read in full, and is reviewed that way: `handleNewFlow` asks `WatchRule.verdict(for:)`, whose only answer is `WatchVerdict.allow`.
2. **The compile-time guard**, `Shared/WatchVerdict.swift`, which stops a build made without the watch-only condition, and `prove-guard`, which shows it stopping one (below).
3. **The check**, `Scripts/check-watch-only`, below.
4. **Review**, which no tool replaces (`docs/decisions.md` #79). A change to `Filter/` or `Shared/`, which the filter compiles, gets a full independent review of the diff, and so does, until the rebuilding of the guard is done, a change to `Package.swift`, `project.yml`, `Config/` or `build`; a pin is updated only in a change that had that full review. A change to the check gets a short independent check; a change to the host, the lab tool or this runbook gets the lead's read. A change to the filter's code is watch-only only after its review, whatever the check says.

The check has two parts, and they are not alike.

**Exact pins.** Every file of `Filter/` and `Shared/`, of any kind (the Swift sources and the filter's `Info.plist`), this folder's `Package.swift`, `project.yml` and `build`, and the three files of the repository's `Config/` that `project.yml` names (`Signing.xcconfig`, `Entitlements/NetworkFilter.entitlements` and `Entitlements/Sight.entitlements`, read where `project.yml` puts them, three folders up), is pinned whole by the SHA-256 of its bytes, in the check's `AUDITED` table, each with one line saying what it may do. The set of files of `Filter/` and `Shared/` is fixed: a changed, added, removed or renamed file fails the check (rule `audited`; `manifest`, `project` and `build` for the three files at the top; `signing` for the three of `Config/`), with a message that says a pin is updated only in a change that had a full independent review. This is what holds what the code means. In Swift a declaration in any file of a module can change which function a line of another file calls, and no pattern over text follows the language closely enough to refuse every such declaration; so every file the filter compiles is pinned, and so are the files that say what is compiled, how, and with which signature and entitlements. The check hashes the bytes it reads itself, never runs `build` or anything else here, and decides nothing about a pinned file by reading it as text, so `project.yml`, `build` and the signing settings need no list of what they may set.

A change to `Config/Signing.xcconfig` or to either entitlements file, for the app or for the spike, now fails this check until the file's pin is updated, in a change that had the full independent review. `Config/Signing.local.xcconfig` is local and never committed, so it is not pinned: the pinned `build` refuses a local file that sets any key but the signing keys.

The rule for anything pinned (`docs/decisions.md` #82): a file the guard vouches for is pinned by the hash of its bytes; the guard never decides by reading a pinned file as text. The tripwires below read some pinned files as text too, but only ever to refuse them.

Nothing else may stand in this folder: a manifest for one version of Swift (`Package@swift-*.swift`), a `Package.resolved`, a `.swiftpm` folder, a plugin folder or a second `Package.swift` is refused anywhere in it, and so is anything at its top but `Filter/`, `Shared/`, `Host/`, `Lab/`, `Tests/`, the files in the table above and what a build writes there (`.build`, `DerivedData` and the generated `S1Filter.xcodeproj`, which are skipped) (rule `place`). The check reads the folder as it is on disk, not the files git tracks.

No symbolic link may stand in this folder, nor between the repository's top and this folder or the three `Config/` files (rule `link`): `build` and `prove-guard` take the repository's top from this folder's real path, and the check reads `Config/` by its plain path, three folders up, so only with no link between them is the `Config/` the check pins the one a build signs with. `prove-guard` refuses to start in that case too. A link above the repository's top changes nothing below it, and is allowed.

To change a pinned file: make the change and have it reviewed in full and independently; in the same change, put the file's new SHA-256 (`shasum -a 256 FILE`) in `AUDITED` and, for the three files with an exception (below), copy it to the same path in `Scripts/fixtures/watch-only/clean/`. Those edits can also be made together without a review, with the lists' new SHA-256 in `LISTS_SHA256` when a list changes too, and the check cannot tell: only the review stops a silent update. An entry added to the check's `EXCEPTIONS`, or any other edit to the check, is the same case. `.github/CODEOWNERS` names who must read changes to this folder, the check, its fixtures and `Scripts/check`.

**Tripwires.** The check also reads the raw text of every Swift file in `Filter/`, `Shared/`, `Host/`, `Lab/` and `Tests/`, of `Package.swift` and of the filter's property list, and does not try to tell code from comments or text: a refused name is refused wherever it stands, a comment or a string included (pick another word). Everywhere: the names of the verdicts, actions and providers that can stop or hold a flow or ask for its data, and the names of some ways to reach one by a name made at run time (`verdict`, `dynamic`). In `Filter/` and `Shared/` only, whatever the case of the folder's name: some ways to hang or end the filter (exit, abort, a crash on purpose, sleeping, a semaphore, a group or a condition), which the host, the tests and the lab tool may use; some ways to make a value the system never gave (rebinding memory, unmanaged references, stored bytes, a pointee, a bare `.init(`); and writing into memory with `withUnsafeMutableBytes` or `copyMemory`, allowed only in the three pinned files that write bytes into a number or a C structure the spike owns: the flow key (`Shared/FlowFacts.swift`), the audit token (`Shared/ProcessReading.swift`) and the sandbox probe (`Shared/SandboxProbe.swift`) (`hold`, `forge`, `writes`, and the check's `EXCEPTIONS`). In every file it reads, a carriage return or any other byte below 0x20 but a tab and a line feed, and 0x7F, comments and strings included (`control`): Swift ends a line comment at a carriage return. And any file in a source folder that is not Swift or the one listed property list, any symbolic link, a provider file that was not read, a guard that is not the first code of a file in `Shared/`, and a `Config/Signing.xcconfig` that sets a key it does not set today (`config`, over a file that is pinned too). These are lists over text: they catch the usual names and the routes found so far, and do not prove that a route is absent. In `Filter/` and `Shared/` the pins hold what they miss; in `Host/`, `Lab/` and `Tests/` they are all the check has.

**The files that are not pinned**, `Host/`, `Lab/` and `Tests/`, have four rules of their own:

- `shadow`: no declaration at the top of a file of a name the pinned files take from a system module (a local `audit_token_t`, a type named `Darwin`, a `func close`; the check's `SYSTEM_NAMES`, built from what `Filter/` and `Shared/` import and use, and prefix families such as `NE…`, `O_…`, `kSec…`), one name of a list or tuple of declarations among them; no extension in `Host/` of anything but a plain name of a type `Host/` or `Shared/` declares, and none in `Lab/` or `Tests/` of such a system name or of `[T]` or `T?`; no conformance added with `@retroactive`; no operator declared outside a type. The declarations are read with comments and strings blanked out (the reader of spike S6's check, copied with its repairs; it serves only these tripwires, on files the `control` rule reads too), only those at the top of a file count, and a file whose braces do not balance in that reading is refused whole. What the rule is and is not: the filter's target compiles only the pinned files, so no declaration in these folders can take the place of a name the filter compiles. The rule is a tripwire for the host's target, which compiles `Host/` with `Shared/`, and for the lab tool's and the tests' own modules. A member or local name (the host's `close()`, the lab tool's nested `Result`) takes no other file's name and is not refused.
- `value`: no name of the filter's verdict, action, rule, settings, flow or provider types, which a value of them made by an initializer, from a raw buffer or by decoding needs; and no initializer that names no type: `.self.init`, `).init`, `?.init`, `Self.init`, the `.init` of a value that holds a type or of a generic parameter. `Type.init(` and `self.init(` stay.
- `import`: imports from a list for each folder, after access modifiers; `@testable` only of the spike's own modules; no other attribute (`@_exported`, `@_implementationOnly`) and no other form of import.
- `tests`, in `Tests/` only: nothing that starts a program, asks for a system extension's activation or the filter's configuration (`OSSystemExtension…`, `NEFilterManager`), or ends another process (`kill`, `signal`, `raise`), and no `system(`.

The check and `prove-guard` run in Python's isolated mode (`python3 -I`, in their first lines and in `Scripts/check`), so that a file such as `hashlib.py` placed beside either of them, or in the folder they are run from, is never imported; the check's self-test fails when it is run without it, and `prove-guard` shows it. Before it reads the spike, the check tests itself on `Scripts/fixtures/watch-only/`: every fixture line gives exactly the findings it marks, and every refused name has a fixture line; the rules' lists are the ones reviewed (`LISTS_SHA256`), and none is left out of them; every system name is refused when a file of each folder declares it at its top, and not when a type does; the clean fixture's copies of the three files with an exception are the pinned ones, and each exception is needed; a pin is of a file's bytes, not of its text as read; and a clean spike laid out as in the repository, with a made-up `Config/`, its own files pinned as they are, changed once in each of about 180 listed ways (one byte in a Swift file, in `Info.plist`, in `Package.swift`, in `project.yml`, in `build` and in each `Config/` file; a file added, removed or renamed; each name this folder may not hold; a control character in a host, lab or test file; each way into the four rules above, the old guard's tries among them) gives exactly that change's findings.

`prove-guard`, without building, signing or running anything of the spike, first runs a copy of the check and of itself with a `hashlib.py` and a `tempfile.py` planted beside each, and shows that neither is imported in isolated mode and that both are without it; then type-checks `Shared/` without `SIGHT_WATCH_ONLY` (which must fail with the guard's message) and with it (which must pass); checks a copy of the spike as it stands, laid out with the `Config/` files it names; and makes each of six forbidden edits, the old guard's tries A3, B1, D1, E1, F1 and K1, to a fresh copy and asserts both verdicts: the compiler accepts it, and the check refuses it. An edit to `Filter/` or `Shared/` is type-checked with both as the filter's one module; the edit to `Package.swift` as a manifest, against the toolchain's `PackageDescription`.

What the check cannot hold:

- **A pin updated without a review** (above).
- **What the pinned code does.** The pins say the code is the code that was reviewed, not that the review was right.
- **The tripwires' gaps**, in `Host/`, `Lab/` and `Tests/`, where they are all the check has: a name no list holds, a name built at run time, a raw value with a comment before its colon, a value of the filter's types reached without naming them, a declaration the reader misplaces inside braces that still balance, and every other route a pattern over text does not follow. The host, the lab tool and the tests run on the Mac that runs them, as its user. Two of them, found while rebuilding the guard: a test may load code through `CFPlugInCreate`, which no list names; and the lab tool may start any program, since it runs `networkQuality` by design, `systemextensionsctl` included. Their review holds them.
- **The list of system names as it stands.** A reviewed change that makes a pinned file take a new name from a system module must add the name to `SYSTEM_NAMES`, with `LISTS_SHA256`; the check does not find it.
- **The local settings file**, `Config/Signing.local.xcconfig`, which `build` holds and the check does not read.
- **What a build writes at the top**, which is skipped; `build` generates `S1Filter.xcodeproj` again from the pinned `project.yml` before every build.
- **`README.md`, `prove-guard` and `test-build`**, which are neither pinned nor read. `Scripts/check` runs `prove-guard` and `test-build`; their review holds them.
- **The interpreter.** The check trusts the Python it runs on and its standard library. Isolated mode keeps out files beside it, in the folder it is run from and in `PYTHONPATH`; it does not cover the `python3` found on the path, the system's site-packages (their `.pth` files and `sitecustomize`), or the standard library itself.

On the test Mac the report is the last check: `reports.actionOther` and `dataCallbacks` stay at zero.

## What `handleNewFlow` does, and what it keeps

It is synchronous. It calls the flow's getters (with Foundation's and Network's bridging of what they return), libbsm's two field reads on each audit token, the clock, an atomic count, the `state` lock twice, and the system's allow verdict, and allocates nothing beyond the small values the system's own getters and that verdict hand back. It asks the kernel nothing about a process, makes no Dispatch call and no I/O call, and never logs (rulings K1 and K2; why, below). Each time it holds the `state` lock it does bounded work: cache lookups and at most two queue entries, then counts and fixed-size writes. Another holder may have the lock at that moment (another flow, a report, a data callback's one count, the background reader swapping the queue or caching one answer, the pass once a second swapping the batch and the queue, a snapshot copying the counts, the log summary, a mark, a reset), so a call can wait behind one of them for that short work. None of them asks the kernel about a process or does I/O while it holds the lock. Two things there can still reach the kernel, rarely: a snapshot allocates the arrays of two histograms (review finding 4), and an allocation can map new memory; and the first flow reads the wall clock, which can fall back to a system call. Under all of this is a floor the spike does not remove: the system's getters and its allow verdict allocate, the Objective-C and Swift runtimes take their own locks on first calls, and the filter's fixed tables are ordinary memory that the system may page out (**Verify**, for M2-01: whether to wire them).

1. Adds one to an atomic count of the calls running at once, and takes one away when it returns (ruling D8: whether the system ever calls it for two flows at the same time is not documented, **Verify**).
2. Reads both audit tokens, and the pid and pid version from each with libbsm's `audit_token_to_pid` and `audit_token_to_pidversion` (never a token field by offset). That is all it reads of a process: fields of the tokens the system handed over with the flow.
3. Classes the remote address (loopback, private network, link-local, multicast, public, …), the remote port (53, 80, 443, 853, the lab's port, other), the direction, the family and the transport.
4. Classes the remote host name: absent, empty, an IP address, or a name; its length in buckets; and whether it is, byte for byte, one of the lab's three fixed names (`example.com`, `example.net`, `example.org`). The name is not kept.
5. **Looks the flow's processes up at flow time** (finding F1 of session 1; ruling D7, always on; rulings G1 and K1): the app token's process, and the process token's when it names another pid. Under the `state` lock it looks each up in a fixed cache of 4,096 slots keyed by pid and pid version. A process the cache knows gives the flow its bucket there and then (a hit). A process it does not know (a miss) goes into a fixed queue of 512 entries, made once at start, with its pid, its pid version and the time the call began: nothing read from the process. A full queue takes no more: the miss is counted as `queueFull`, and the process is read only if another of its flows found room. Then the lock is let go. No one is woken: the reader's timer takes the queue (below).
6. Under the `state` lock again: counts all of that, puts the flow's identifier in a fixed table of 65,536 slots (a flow that finds no room is counted, not kept) and a small record, which carries the bucket found at flow time or none, in a fixed batch of 16,384 for the pass once a second, and times itself.

### Why nothing there reads a path, asks the kernel about a process, or wakes anyone

Three findings from Apple's published source, each of which the lead ruled on.

- **The path read** (piece D's first review; ruling G1). `proc_pidpath` allocates a buffer in a way that may wait for memory, builds the program's path, and then looks the whole path up again in the file system (`proc_pidpathinfo_internal`, in `bsd/kern/proc_info.c`). A read can therefore wait on the file system: a cold name cache, a network share, a file system that runs in user space. If the system calls `handleNewFlow` one flow at a time (**Verify**), every new flow on the Mac would wait behind that read, and if such a file system needed a new flow to answer the lookup, the two could deadlock. Hard rule 3 allows no I/O in `handleNewFlow`, so the read moved off the hot path.
- **The start read, B1** (the second review; ruling K1; `bsd/kern/proc_info.c`, `kern_proc.c`, `kern_exec.c`). Every pid-based `proc_*` call finds the process with `proc_find`, which waits, without interruption, while that process is in an exec; and an exec waits until every other reference to the process is let go, among them the one `proc_pidpath` holds across its file-system lookup. So part 1's start read (`proc_pidinfo`) in `handleNewFlow` could wait for anyone's path lookup of the same process, the background reader's included. It is gone: no `proc_*` call of any kind is reachable from `handleNewFlow`. The permission check those calls pass through, with the sandbox's hooks, is closed source (**Verify**); the rule holds either way.
- **The wake, B2** (the second review; ruling K2; libdispatch's `queue.c` and `event_kevent.c`). Waking a Dispatch queue that is idle asks the kernel for a thread with a `kevent_id` system call, which allocates kernel memory and takes kernel locks, and when the kernel is short of memory libdispatch waits a second and tries again, with no bound. So piece D's wake (`dispatch_source_merge_data`, on a miss) could wait on the kernel's memory. It is gone: no Dispatch call is reachable from `handleNewFlow`.

macOS 27's kernel and libraries may differ from the published source. How it was checked: the source, and the functions `handleNewFlow` reaches in the compile-only Release build, which call no `proc_*` function and no Dispatch function. A review reads that call graph again after every change here.

### The reader's timer

The reader runs from one repeating Dispatch timer on the filter's work queue, made and started once when the filter starts (`FilterDataProvider.startWorkOffTheHotPath`), every 10 milliseconds with a leeway of 1 millisecond (`BackgroundWork.readerIntervalMs`, one constant, written into every report as `queuedRead.timerIntervalMs`), and once more at the start of the pass once a second. **This costs idle wakeups:** about a hundred a second with nothing to read, each taking two locks that no flow holds for long and finding the queue empty. The spike accepts that cost in order to measure it: `queuedRead.runs` and `queuedRead.emptyRuns` say how often the reader ran and how often for nothing, and `usage` what the filter used. A miss now waits up to one interval, plus the leeway and whatever else the work queue is doing, before the reader turns to it; `flowToReadNs` measures that.

### The background reader

The reader is the one place the filter reads a process (`Shared/QueuedReader.swift`, rulings G3 and K3). On each run it swaps the hot path's queue for its own empty one under the `state` lock, which moves two references and copies no entry; the queue it hands back is empty and keeps all 512 slots. For each entry, holding only its own locks:

- A process it identified before, or one it read before with no answer, is counted (`alreadyKnown`, `alreadySettled`, under `notRead`, since nothing is read) and not read again.
- Otherwise one rule: the process's start with `proc_pidinfo` (`PROC_PIDTBSDINFO`), which also gives the class of its short name; its path with `proc_pidpath` into the filter's one path buffer (4,096 bytes, made once at start, ruling C2; the reader alone uses it), classifying only the bytes the call says it wrote; then its start again.
- The same start on both sides, to the microsecond: `identified`. The answer goes into the flow-time cache at once, under the `state` lock for one insertion, so the process's next flow is a hit, and into the pass's own cache, from which the pass puts the flows already recorded in their bucket.
- A first start read that finds no process (`ESRCH`): `gone`, and the path is not read at all, since whatever holds the pid by then is another process; its short name is not read either, so it counts under `notRead`. A start that changed across the read: the pid changed hands, `replaced`. A start that could not be read on both sides (a refused first read, for one): `notConfirmed`. A path read that found no process: `gone`; refused (`EPERM`): `denied`; another error: `otherError`.
- **What is never cached, and why:** a failure, a replaced process and an unconfirmed read. None of them is known to be the flow's process. Each is read once and remembered as settled (the reader remembers the last 512 such processes, in memory only).

The short name (`pbi_comm`, the first bytes of the program's file name) is compared, where the start read is made, with fixed names: `curl`, `dscacheutil`, `networkQuality`, and `git` with git's `git-remote-http` and `git-remote-https` helpers. Only its class leaves that function: one of those four, `other`, or `notRead`. Any program can carry any name, so the class is only counted, never used for a bucket.

The reader counts every entry, by the class of its process's short name, and times two things: the path read alone (`pathReadNs`), and, for every entry it takes, gone ones included, the time from the beginning of the flow's `handleNewFlow` to the moment it turns to the entry, just before its first start read (`flowToReadNs`, whose count is therefore `taken`).

Off the hot path, once a second, the pass takes the batch and the queue together under one `state` lock: a flow's process is queued before its record goes into the batch, so every process of the batch taken is in that queue or was read before. It runs the reader on the queue, then puts each flow in a bucket, **reading nothing of its own** (ruling K3): a flow the flow-time cache gave a bucket keeps it; the rest take the reader's answer, and a process the reader has no answer for (gone, replaced, unconfirmed, refused, or never queued because the queue was full) is `notIdentified`. It counts the distinct processes in each bucket. Its cache holds 4,096 processes, and its set of counted processes 4,096. The parent counts of earlier versions went with the start read at flow time they came from. Every 60 seconds the filter writes one line of numbers to the unified log (subsystem `<prefix>.filter`, category `S1`).

**What is recorded:** counts, error numbers, nanosecond histograms by powers of two, clock readings, and fixed cases (`Shared/ReportSchema.swift`; a test fails if a field of any other kind is added). **What is never recorded, logged or sent:** host names, addresses, process paths and names, pids, bundle identifiers of other programs, audit tokens, user names, the Team ID, and any byte of any packet. Pids and pid versions are held in memory only: as keys of the flow-time cache, in the queue's entries, in the batch's records, and in the pass's cache and set and the reader's memory of settled processes. The last path read stays in the one path buffer's memory until the next read writes over it. **The filter's own code never logs a path or a name; the kernel may:** the published source shows a path read that is refused (`EACCES`) writing a line to the kernel's log, with the user's numeric id on release kernels, before it tries again (review finding 7). Paths are read only off the hot path, by the reader, so such a line can come only from there.

### The buckets

The buckets (`Shared/PathBucket.swift`) are Safari, WebKit's processes, Firefox, Chrome, mDNSResponder, mDNSResponderHelper, curl, networkQuality, git, any other program in a place only macOS writes to, other, not identified, and no token. Their paths are the standard install locations, confirmed in session 0 for all but networkQuality, with two exceptions:

- **WebKit** is any path that holds `/WebKit.framework/`, wherever the framework lives. This is a hypothesis (ruling D2, **Verify**): in session 1 the part-1 table's three WebKit prefixes matched nothing on macOS 27.2.1, and Safari's page flows fell to the `/System/` catch-all (`otherApple`). Each bucket also counts three fixed shapes of its paths under `/System/`, so that the report tells the truth whatever the rule makes of them (the reading guide below). Session 2.1 confirms or corrects the rule.
- **mDNSResponderHelper** (`/usr/sbin/mDNSResponderHelper`, seen in session 0) has its own bucket. So **the DNS counts do not name it**: the resolver's figures are the `mDNSResponder` bucket's, and the helper's flows, if it makes any, are counted in its own bucket, not there and not in `otherApple` (S-3).

At each start the filter also runs a write probe (question 18): 16 fixed bytes written, read back and deleted at four places the system names (its temporary directory, its container's Application Support, the app group's container, and `/Library/Application Support/<prefix>.filter/`), and one file kept at each to see whether it survives a restart. The report gives each place as a fixed name with error numbers; for the app group, only whether its path holds the team's prefix.

### What session 2 measures for F1

How many of the processes the cache missed the reader identified, and how many had gone before it could read them. A process gone before the reader's first start read has no short name read, so it is counted under the class not read: **the share gone before the read is `queuedRead.byName[notRead].gone`**, and `byName[curl].gone` stays near zero by construction (it counts only a process that went between the reader's two start reads). To tell which program the gone ones were, reset the counters before each marked scenario and read them after it, one scenario at a time (`curl`, `dscacheutil`, `networkQuality`, `git`). A short-lived process, as curl's, can be gone before the read; that share is what tells the product whether a read after the flow is enough, or whether it needs to learn of processes as they start (Endpoint Security, M2-01). Beside it: `flowToReadNs` (how long a miss waited before the reader turned to it, gone ones included, with its `maxNs`), `pathReadNs` (the read's own time, with its `maxNs`), `flowTime.queueFull`, `queuedRead.runs` and `emptyRuns` (the timer's work and its idle cost, at the interval `timerIntervalMs` gives), and `newFlowWithMissNs` against `newFlowNs` (what a miss costs `handleNewFlow` now that it reads nothing and wakes no one).

**Before session 2** (from the review of piece D): note in `notes.txt` any program that runs from a network share or a file system in user space while the filter is on (a path read waits on such a volume, now in the reader rather than in `handleNewFlow`); have rung 2 ready, as in session 1; and read every histogram's `maxNs`, not only its percentiles.

### Limits of what this code can show

- **Two windows are open** (ruling K4). An exec before the read: a process that runs a new program between its flow and the path read keeps its pid and its start, so the new program's class is cached under the old pid version and given to that version's later flows. And pid reuse for either token between the flow and the reader's first start read: nothing is read at flow time, so a pid that ended and was given to a new process in that time gives the new process's class, under the old pid version, to the old process's flows. For the app token this includes a token delegated by an app that ended long ago (review finding 2), whose later flows the flow-time cache then answers wrongly. Both windows are as wide as `flowToReadNs`, wider now that no start is read at flow time; macOS hands out pids in rising order (the published `kern_fork.c`), so reuse needs the pid counter to wrap. `proc_pidpath_audittoken` (declared in `<libproc.h>`), with which the kernel compares the token's pid version, would close both, but it needs the whole audit token, and the filter keeps only the pid and pid version: the one place that makes a token value is `AuditTokens.read` in `Shared/ProcessReading.swift`, one of the three pinned files that `Scripts/check-watch-only` allows to write into memory, and the check refuses such a write in any other file of `Filter/` or `Shared/`. Using it needs a change to pinned files, with a full independent review, and, if another file must write a token, an exception in the check, with the check's own independent check (**Verify**, for M2-01).
- **The filter's wiring is outside the package's tests.** `swift test` builds `Shared/` only. The lines in `Filter/` that join the parts are not run by any test: `handleNewFlow`'s calls in order, the `defer` that takes one from the count of running calls, the reader's timer made and started with its interval in `startWorkOffTheHotPath`, and the two calls that run the reader and the pass. They are kept to a line or two each; a review reads them, with the Release build's call graph.
- **No test holds that `handleNewFlow` allocates nothing.** The queue, the batch and the table are written in place, and their copy-on-write paths are reachable only if one of them were shared. A test of allocations, in a process that runs other tests at the same time, would not be reliable, so this is held by review only.
- **The schema test sees numbers that reach a report only along the paths it drives.** `no number read from a process reaches a report` drives a hit, a miss, the reader, a gone process and the pass with pids, pid versions and starts no count can equal, and fails if any of them is in the report's JSON. It cannot see a number derived from one (a pid shifted, or a sum of two), nor one taken on a path it does not drive, so a review must still look at every new field (review finding 5).
- **The timer's cost and the reader's speed** are known only from session 2 (`queuedRead.runs`, `emptyRuns`, `usage`, `flowToReadNs`). The reader runs on the filter's work queue, at utility quality of service, behind whatever else that queue is doing (the pass, a snapshot, the write probe at start).
- **The short name is cut by the kernel.** The published source copies 16 bytes into `pbi_comm` and sets the last to zero, so a name is compared by its first 15 bytes, and `git-remote-https` comes back as `git-remote-http`: its own line can never match, and is kept in case macOS 27 differs (review finding 6, **Verify**).
- The flow-time cache, the pass's cache and the reader's memory of settled processes survive Reset counters, so a scenario may hit processes known from before it. A reset does empty the queue and the batch.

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

If Xcode is not the selected developer directory, put `DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer` in front. The script runs the watch-only check and shows the guard holding, runs the tests and prints how many ran in each run, builds the lab tool, generates the project, builds the Release configuration with signing turned off, and answers yes or no to what the built app must be. It ends by saying that the app's binaries are signed ad hoc by the linker, with no team and no entitlement, so that they cannot be activated anywhere. They are not unsigned: the linker gives every program on Apple silicon an ad hoc signature, which holds no team and no entitlement of ours. Do not open the app it built.

### On the development Mac: signed, for the test Mac (owner)

Do these in order. Nothing here loads the extension.

| # | Step | Gate |
|---|---|---|
| B1 | Copy `Config/Signing.local.xcconfig.example` to `Config/Signing.local.xcconfig` and fill in your team, your certificate and the names of the two Mac App Development profiles (the app's and the filter's). Set only the keys the example shows: the file feeds both targets' build settings, and `build` refuses to go on if it sets any other key (a flag, a header, a search path), reads another file or holds a line that is not a setting, with one sentence that names the line and the key, never a value. Git ignores the file | — |
| B2 | `Scripts/inspect-profile <file> --device <the development Mac's Provisioning UDID>` for each profile (System Information shows the identifier under Hardware; the script only compares it, never prints it). The line "lists the device you gave" must be no: the signed host must not run on the development Mac. Hand back its yes and no lines (AG-2), never the identifier | Hand back |
| B3 | `Scripts/spikes/s1-filter/build`. macOS asks whether codesign may use your key: **Allow** each time is safer than Always Allow. The build names no Mac as its destination (Xcode's Any Mac), so Xcode does not ask the profiles to list the Mac it is built on. Make them list the test Mac alone, so that the signed host cannot be run on the development Mac (`CLAUDE.md` hard rule 1) | Keychain |
| B4 | Copy `.build/s1/out/s1-host-<version>.zip`, `.build/s1/out/s1-lab-<version>.zip` and `.build/s1/out/SHA256SUMS` to a USB drive. Not AirDrop or a download, which mark the app as quarantined | — |

Every answer the build prints must be yes; the script fails on any no and packs nothing. In signed mode the script prints only its own fixed lines: the headings, the yes and no answers, one fixed sentence naming the step if something fails, and the path of its log. It never prints a word that a tool said, so no team, certificate name or number, profile name or home folder can reach your screen. **Hand back those lines, never the log.** The log, in `.build/s1/logs/`, holds what the tools said. It is redacted as a second layer, which cannot know every name, so treat it as private: do not paste it, attach it or hand it back. Xcode's own logs, in `.build/s1/DerivedData-signed/Logs/`, say the same things; that folder and its logs are made readable by you alone after every build, whether it worked or not. Every tool the script runs has no input and no terminal to write to, so none can print to your screen. Ctrl-C (or closing the window) ends the script with one line, `FAILED: interrupted`, and ends the tools it started, with no traceback and no path.

## The lab tool, `s1-lab` (test Mac)

`s1-lab` makes known traffic, so that a snapshot taken after it can be read against what was sent. It is a command-line program, built by the package (`Lab/`) for release and packed by the signed build as `s1-lab-<version>.zip`, beside the app, with its sum in the same `SHA256SUMS`. It is never signed with your team: the linker signs it ad hoc, the build answers yes or no to that, and it is the unsigned client the filter's listener must refuse (ruling L-2). Each subcommand prints one report, `LabReport` in `Lab/LabReport.swift`, as one line of JSON on standard output: numbers, Booleans and fixed names only, held to that by the same kind of schema test as the filter's report. No host name, address, path, service name or text of another program leaves it. Exit status: 0 when the subcommand ran to its end (connections that failed are measurements, not failures), 1 when it could not start (the lab's port taken, no extension in the app), 2 for a usage error, which runs nothing.

**Every destination is fixed** in one place, `LabFixed` in `Shared/FlowFacts.swift`: the three reserved names `example.com`, `example.net` and `example.org` (RFC 2606) on port 443, and one public resolver, Cloudflare's 1.1.1.1, for the encrypted-name case only: `https://cloudflare-dns.com/dns-query` (developers.cloudflare.com/1.1.1.1/encryption/dns-over-https/make-api-requests/) at 1.1.1.1, 1.0.0.1, 2606:4700:4700::1111 and 2606:4700:4700::1001 (developers.cloudflare.com/1.1.1.1/ip-addresses/). Confirm at the session that the test Mac's network may reach them (ruling L8). Everything else stays on the Mac, on 127.0.0.1 and ::1 at the lab's port, 47101; the lab binds no other address. `nq` runs macOS's own `networkQuality`, which reaches Apple's measurement servers by its own choice.

| Subcommand | What it does | Bounds | What it reports |
|---|---|---|---|
| `names` (Q9) | Three TCP connections to port 443, each closed once made, with nothing sent: `example.com` by name with `NWConnection` (the system resolver); `example.net` looked up with `getaddrinfo`, then a BSD socket to the first address; `example.org` by name with an encrypted resolver required (`NWParameters.PrivacyContext`), Cloudflare's as the fallback | 10 s each | for each, `ready`, `failed`, `timedOut` or `notResolved`, the time, how many addresses the lookup gave (up to 16), an error number |
| `loopback` (Q11, Q12) | TCP: 8 MiB out, then 1 MiB back; UDP: 512 datagrams of 1,024 bytes, each echoed before the next. Over IPv4, then IPv6, to the lab's port | 30 s a transfer, 500 ms an echo | for each, the bytes planned, sent and received both ways, the echoes, the time, the rate |
| `burst [--remote] [--seconds N]` | Short TCP connections at a fixed rate, each closed once made: 50 a second to the lab's own server, or with `--remote` 2 a second to `example.com` | N seconds, 1 to 300 (30 if not given); 2 s a connection (5 s remote); at most 256 open | per second of the plan: started, succeeded, failed, timed out, the longest; a latency histogram |
| `rr` (Dt1) | Request and reply round trips on one TCP connection to the lab's port, 50 each of 64 B, 1 KiB, 16 KiB and 256 KiB | 2 s a round trip; the first timeout ends its series | per size: completed, timed out, not run, a latency histogram |
| `spawn [--count N]` (F1) | Starts N copies of itself, one after the other, each of which makes one connection to the lab's port, sends one byte and ends | N from 1 to 500 (50 if not given); 10 s a child, then it is ended | how the children ended, the connections the lab's server took, a histogram of the children's lives |
| `nq [--runs N]` (Q13) | Runs `/usr/bin/networkQuality -c` N times, one after the other, with that fixed argument and no shell | N from 1 to 10 (5 if not given); 90 s and 64 KiB of output a run | per run: how it ended, and the numbers of eight keys (`dl_throughput`, `ul_throughput`, `responsiveness`, `dl_responsiveness`, `ul_responsiveness`, `base_rtt`, `dl_flows`, `ul_flows`) in thousandths; the other keys only counted, never kept, since some hold text (a server's name, the interface, dates) |
| `xpc-probe --app <path>` (Q20) | Reads the Mach service's name from the one system extension's Info.plist inside the app given, connects to it with no code-signing requirement, and asks for a snapshot | 10 s | `refused`, `accepted` or `noAnswer` only; the name it read is never printed or kept |

**On the test Mac.** Check and extract the archive as the app's (session 1, steps 1 and 2): `ditto -x -k s1-lab-<version>.zip ~/S1-lab`. The archive holds one folder, `Release`, so the tool is at `~/S1-lab/Release/s1-lab` (session 2a found this on 16 December 2026; the first runbook gave the path without the folder). Beside the tool the archive lists `._s1-lab`: that is macOS's own `com.apple.provenance` attribute, which `ditto` puts back on the file, and it is not a quarantine mark. Run it from Terminal, writing each report to a file in your results folder, for example `~/S1-lab/Release/s1-lab loopback > ~/S1-results/session-2a/lab-loopback.json`. Treat each subcommand as a scenario of its own, as "What session 2 measures for F1" says: **Reset counters**, choose the scenario, **Start**, run the one subcommand, wait two seconds, **Take snapshot**, **End**; never two at once, so that each snapshot holds one subcommand's flows. The host names three of them (`labNames`, `labLoopback`, `networkQuality`) and the stress scenarios `burst` runs under (`crash`, `hang`, `replace`); `rr`, `spawn` and `xpc-probe` have no scenario of their own yet, so start no scenario for them (do not press **Start** or **End**; the host's scenario pop-up has no `none` entry, and a snapshot taken with none running reads `none`) and write down in `notes.txt` which one ran. For `xpc-probe`, give the installed app: `~/S1-lab/Release/s1-lab xpc-probe --app "/Applications/16x Sight.app"`; expected, `refused`. Hand back the report files: they hold numbers and fixed names only.

**Verify**, on the test Mac: the keys `networkQuality -c` prints on macOS 27 (a kept key it does not print is reported as not present; a key it renamed is only counted); which process makes the encrypted lookup of `example.org`, the lab or the system's resolver (session 2.3); and whether the filter sees the `example.net` socket's flow with a name at all.

What no test holds: the lab's flows to the three names, to the resolver and to Apple's servers, and `networkQuality` itself, are never made on the development Mac (the tests stay on the loopback interface and run no other program), so their outcomes are first seen in session 2; the copies `spawn` starts are tested only through a stand-in runner, and the timeout path of the program runner (ending a child that overran) is untested; and `xpc-probe` is tested only against a service that does not exist, so its `accepted` answer has never been seen.

## Session 0, before the first session (test Mac)

- macOS 27 is up to date, and you have written down its version and its build number (`sw_vers` in Terminal prints both; no identifier is in it). The test Mac is on a network where losing connectivity for a while harms no one (O8).
- Firefox and Google Chrome are installed in `/Applications` from their own sites.
- Confirm the path prefixes of `Shared/PathBucket.swift` with the probe (`Scripts/probe/README.md` says how to build it). With each program running, `"$PROBE" $(pgrep -x Safari)`, and the same for `firefox`, `Google Chrome`, `mDNSResponder`, and for `curl` and `git` while they run. Type these lines yourself: this repository refuses `pgrep` to a coding agent (`docs/decisions.md`, decision 64), so an agent helping you can build the probe and read its reports, but cannot look a process up. Write down, for each, yes or no: its path starts with a prefix in the table. A no means the table needs that program's real location before the counts mean anything: say which, with the path's general form (no user name).
- Print this file, or open it on another device.

## Session 1 (test Mac)

Write everything down in `notes.txt`, kept outside the repository, for example in `~/S1-results/`: each prompt's exact wording, each click, the time, anything odd. Only you can record a prompt's wording: macOS shows its prompts from system processes that an agent helping you may not read, so if you want a wording kept, type it yourself. This runbook quotes no prompt. The host's event list shows every step's result as a fixed name and numbers.

**1. Check the archives.** In the folder holding the files: `shasum -a 256 -c SHA256SUMS`. You should see `OK` for each archive (from part 2, the app's and the lab tool's).

**2. Extract and check for quarantine.** `mkdir -p ~/Downloads/S1 && ditto -x -k s1-host-<version>.zip ~/Downloads/S1`, then `xattr -p com.apple.quarantine ~/Downloads/S1/"16x Sight.app"`. You should see `No such xattr`. If anything else is printed, stop: do not remove the attribute; write down what it said.

**3. Activation outside /Applications (question 3).** Open `~/Downloads/S1/16x Sight.app`, click **Activate**. Expected: `activationFailed` with domain `systemExtension` and a code (3 is "unsupported parent bundle location"). Write down the code. Click **Save report**, then quit the host.

**4. Install one copy.** Move the app from `~/Downloads/S1` to `/Applications`, so there is exactly one copy on the Mac. Open it from `/Applications`. The event list should start with `hostStarted`. `peerCheckUnavailable` or `extensionNotEmbedded` here means the build is wrong: stop. Launching only reads. Now click **Ask for the app group's container**: that creates the container if it is not there, and macOS may ask you. Write down whether a prompt appeared, and its exact wording. Expected: `appGroupContainer 1 1` (the system gave the host the app group's container, and its path holds the team's prefix: question 21, AG-3).

**5. Activate (questions 1 and 2).** Click **Activate**. Expected: `activationRequested`, then `activationNeedsApproval`, and macOS tells you the extension needs your approval. Follow it to System Settings → General → Login Items & Extensions → Extensions. The "By App" tab opens first: the row "16x Sight" (subtitle "Network Extension"), its ⓘ button, and a switch; the "By Category" tab has the same switch under Network Extensions. Switch it on (administrator password). Then `activationCompleted`. Write down every prompt's wording, every click, and every place you were sent. Any `activationFailed`: stop, write down the code, and go no further this session.

**6. Turn the filter on (question 4).** Click **Enable filter**. macOS asks whether "16x Sight" may filter network content: write down the exact wording, then **Allow**. Expected: `filterEnableSaved`, and the status reads Enabled. Open a web page to check the network works. macOS asks again on every **Enable filter** after **Remove configuration**, rung 3 or **Deactivate**, which all remove the configuration, but not after a plain **Disable filter**.

**7. Talk to the filter (question 20).** Click **Take snapshot**. Expected: `snapshotReceived`, with the number of flows so far. `snapshotFailed`, `connectionInterrupted` or `connectionInvalidated`: write down which, and go on with step 8 (the drill does not need the snapshot).

**8. The escape drill, rungs 1 to 4 (question 27).** Time each rung, from the click to the network working without the filter:

1. Rung 1, then **Enable filter** again.
2. Rung 2, then turn it back on where you turned it off (or **Enable filter** if you removed it).
3. Rung 3, then switch it back on.
4. Rung 4, then **Activate** and **Enable filter** again; write down whether approval was asked again (on macOS 27.2.1 it was, with the password).

For each, write down yes or no: it worked; and the time. Rung 5 comes at the end of session 3.

**9. The scenarios (questions 5 to 8, 10 and 18).** For each scenario below: **Reset counters** (it also drops the flows still waiting to be identified), choose the scenario, **Start**, do what it says, wait two seconds after the last connection (the identifier takes the new flows once a second), **Take snapshot**, then **End**. Use only these public pages and commands; no personal browsing.

| Scenario | What to do |
|---|---|
| `idle` | Nothing, for five minutes |
| `safari` | In Safari: apple.com, wikipedia.org, example.com. Then quit Safari |
| `firefox` | The same three pages in Firefox. Then quit it |
| `chrome` | The same three pages in Chrome. Then quit it |
| `commandLine` | In Terminal: `curl -sS -o /dev/null https://example.com/`, then `git ls-remote https://github.com/swiftlang/swift.git HEAD`, then `softwareupdate -l` |
| `dscacheutil` | `dscacheutil -q host -a name example.com` |

**10. Save and stop.** Click **Save report**. The file is in `~/Library/Application Support/com.16xbrains.sight/S1/`, named `s1-report-<time>.json`, where the time is when the host was opened: each launch of the host has one file, which the host writes again, whole, after every snapshot it receives and at every **Save report**. A host that closes keeps everything up to its last snapshot. Then **Disable filter**, and open a web page to check the network works. The filter stays off until the next session.

## Session 2a (test Mac)

From the next session on, one yes from the owner at its start covers that session's listed steps that load, enable, replace or remove the filter (`docs/decisions.md`, decision 88).

Session 2a repeats part of session 1 on the build that identifies a process at flow time, and adds the lab tool. There is no data mode yet: the filter allows every flow and asks for no data, as in session 1. The filter is on for the session and off again at its end. Keep the escape ladder beside you, with rung 2 ready, and write everything down in `notes.txt` as in session 1, in a folder of its own, for example `~/S1-results/session-2a/`.

**Before the session, on the development Mac:** make a new signed build from `main` (steps B3 and B4 above; B1 and B2 stand while the profiles are unchanged). The host, the filter and the lab tool are built together and installed together: a host and a filter of different report formats cannot read each other.

**Before the session, on the test Mac:** write down the macOS version and build number again (`sw_vers`); confirm, yes or no, that its network may reach `example.com`, `example.net` and `example.org` on port 443 and Cloudflare's resolver (ruling L8); and note any program that runs from a network share or a file system in user space while the filter is on.

**2a.1 Check and extract.** `shasum -a 256 -c SHA256SUMS`: `OK` for both archives. Extract the app as in session 1, step 2, with the same quarantine check. Then the lab tool: `mkdir -p ~/S1-results/session-2a && ditto -x -k s1-lab-<version>.zip ~/S1-lab`, and `xattr -p com.apple.quarantine ~/S1-lab/Release/s1-lab`, which should print `No such xattr`. If anything else is printed, stop; do not remove the attribute.

**2a.2 Install the new build over the old one (question 16, in part).** Quit the host if it is open. In Finder, drag the new app from `~/Downloads/S1` into `/Applications` and choose **Replace**, so that there is one copy on the Mac. **Verify:** what macOS 27 does at this point is not known. If it says the app holds a system extension that will be removed, write down the wording and what you chose; either outcome is a result. Open the app from `/Applications` and click **Activate**. Expected: `activationRequested`, then `activationReplacing` with two numbers (the build in place, then the new one), then `activationCompleted`. Write down whether macOS asked for approval or a password again. If the list shows `activationNeedsApproval` instead, approve it as in session 1, step 5, and write that down. Any `activationFailed`: stop, write down the code, and go no further.

**2a.3 Turn the filter on and talk to it.** Click **Enable filter**, and write down whether macOS asked again. The status reads Enabled; open a web page to check the network works. Click **Take snapshot**. Expected: `snapshotReceived`. If it fails, the filter in place may still be the old one: write down the event, then **Deactivate**, **Activate** and **Enable filter** (rung 4 and back, as in session 1, step 8), note that the replacement needed it, and take the snapshot again. If it still fails, go to step 2a.13 and stop there.

**2a.4 to 2a.12, the scenarios.** One at a time, each in this order: **Reset counters**, choose the scenario, **Start**, do the one thing its row says, wait two seconds, **Take snapshot**, **End**. Never two at once, so that each snapshot holds one scenario's flows. Run the lab from Terminal; each command below keeps its report in the results folder. Where a row's scenario is `none`, start no scenario: do not press **Start** or **End** (the host's scenario pop-up has no `none` entry; a snapshot taken with none running reads `none`). Where two rows use the same scenario, or the scenario is `none`, write down in `notes.txt` which one ran, and the order.

| Step | Scenario | What to do | What it answers |
|---|---|---|---|
| 2a.4 | `safari` | As in session 1: apple.com, wikipedia.org and example.com in Safari, then quit Safari. Press **Reset counters** just before the pages are opened, since the counters run from the reset. The agent on the test Mac may open the pages and quit Safari itself | F2: whether Safari's page flows now land in the `webKit` bucket |
| 2a.5 | `commandLine` | Only `curl -sS -o /dev/null https://example.com/` | F1: a short-lived program, identified or gone before the read |
| 2a.6 | `commandLine` | Only `git ls-remote https://github.com/swiftlang/swift.git HEAD` | F1 |
| 2a.7 | `dscacheutil` | `dscacheutil -q host -a name example.com` | F1 |
| 2a.8 | `networkQuality` | `~/S1-lab/Release/s1-lab nq --runs 2 > ~/S1-results/session-2a/lab-nq.json` | F1, and the figures with no data mode that session 2b compares its own with (question 13) |
| 2a.9 | `none` | `~/S1-lab/Release/s1-lab spawn > ~/S1-results/session-2a/lab-spawn.json` | F1: 50 processes that each live for one connection |
| 2a.10 | `labNames` | `~/S1-lab/Release/s1-lab names > ~/S1-results/session-2a/lab-names.json` | Question 9: which of the three ways of naming a host reach the filter with a name, and which process makes the encrypted lookup |
| 2a.11 | `labLoopback` | `~/S1-lab/Release/s1-lab loopback > ~/S1-results/session-2a/lab-loopback.json` | Questions 11 and 12: loopback flows seen with the rules on, and byte counts against sizes the lab knows |
| 2a.12 | `none` | `~/S1-lab/Release/s1-lab xpc-probe --app "/Applications/16x Sight.app" > ~/S1-results/session-2a/lab-xpc-probe.json` | Question 20: expected `refused` |

The loopback rules are always on in this build (`settings` reads `loopbackRules`). The other half of question 11, the same transfer with the rules off, waits for session 2b, which brings the switch. If the lab prints nothing, or a step runs past its bound (the table of subcommands above gives each one), write that down and go on with the next row.

**2a.13 Save and stop.** Click **Save report**, then **Disable filter**, and open a web page to check the network works. Copy the host's report (`~/Library/Application Support/com.16xbrains.sight/S1/s1-report-<time>.json`) into the results folder. The filter stays off until the next session.

**Hand back** the folder, as "What to hand back" below says: the host's report, the lab's five reports, `notes.txt` (what happened at the replacement, the yes or no for the network, the order of the scenarios, anything odd), the macOS version and build number, and the lines the signed build printed, never its log.

**Where to read the answers.** The table "Where each question's answer is in a snapshot" names the fields. For this session:

- **F1:** `flowTime` (`hits`, `misses`, `queued`, `queueFull`) and, scenario by scenario, `queuedRead.byName[]`: `identified` and `gone` for `curl`, `git`, `dscacheutil` and `networkQuality`, the lab's copies under `other`, and `byName[notRead].gone`, the share gone before the read. The bar is `newFlowNs` and `newFlowWithMissNs` under 1 millisecond at the 99th percentile; read `pathReadNs` and `flowToReadNs` with their `maxNs`.
- **F2:** the `webKit` bucket's `flows` and `distinctProcesses`, and the `otherApple` bucket's `systemPath` counts.
- **Question 12:** `bytesInByPort` and `bytesOutByPort` at the lab's port, against the bytes in `lab-loopback.json`.
- **Question 16:** the host's `activationReplacing` event, and your note of what macOS asked.

## What to hand back

A folder kept outside the repository, for example `~/S1-results/session-1/`:

- the host's report files (`s1-report-*.json`). They hold numbers and fixed names only, by construction;
- `notes.txt`: the prompts' wording, the clicks, the places in System Settings, the times, the yes and no of each rung, anything odd;
- the probe's yes and no lines from session 0, the `inspect-profile` lines (AG-2), what the developer portal said when you enabled App Groups with no group (AG-1), and the lines the signed build printed (B3): its yes and no lines, never its log;
- the macOS version and build number;
- optionally, cropped screenshots of the prompts (your call, O7).

Never in it: the Mac's serial number, its provisioning identifier or any device identifier, the Team ID, the Mac's name or your user name. `systemextensionsctl list` prints the Team ID: if you hand back its line for the filter, replace the ten-character team with `TEAM` first. The files enter the repository only after a schema check and `Scripts/check-signing-material`.

## Where each question's answer is in a snapshot

| Question | Fields |
|---|---|
| Q5 audit tokens, by bucket | `buckets[].appToken`, `processToken`, `pidsDiffer`, `viaProcessBucket`, `bucketAtFlowTime`, `distinctProcesses`; `flows.appTokenAbsent`, `appTokenMalformed`, `samePidOtherVersion`; `queuedRead.byName[].replaced` |
| Q6 libproc in the sandbox | `queuedRead.byName[].identified`, `notConfirmed` (a start read refused), `denied` (a path read refused), `gone`, `otherError`; `pathReadNs` (read its `maxNs`, the largest time of any call, and not only `p99Ns`). Session 1's build read the start at flow time (`flows.startRead`, format 1) |
| Q7 cost of `handleNewFlow` | `newFlowNs` (p50, p90, p99, p99.9: each the top of its power-of-two bucket), `newFlowWithMissNs`; `newFlowCalls`; `usage` |
| F1 identification at flow time | `flowTime` (`hits`, `misses`, `queued`, `queueFull`, `learned`, `evictions`); `queuedRead` (`timerIntervalMs`, `runs`, `emptyRuns`, `taken`, and per short-name class `byName[]`: `identified`, `gone`, `replaced`, `notConfirmed`, `denied`, `otherError`, `alreadyKnown`, `alreadySettled`); `flowToReadNs`, `pathReadNs`, `newFlowWithMissNs` (each with its `maxNs`); `buckets[].bucketAtFlowTime` |
| F2 WebKit's flows | the `webKit` bucket's `flows`, `distinctProcesses`; the `otherApple` bucket's `systemPath` and its three `systemPathWith…` counts |
| Q8 host names | `flows.names`; `buckets[].outboundTCPWithName`, `outboundUDPWithName`, `outboundWithIPLiteral` (read with `flows.addresses.noEndpoint`) |
| Q10 the resolver's flows | the `mDNSResponder` bucket's `ports.dns` and `ports.dnsOverTLS` (not mDNSResponderHelper's, which has its own bucket) |
| Q11 loopback | `flows.addresses.loopback`, `settings` (`loopbackRules` when the rules were applied) |
| Q12 byte counts | `reports.flowClosed`, `closedMatched`, `closedUnmatched`, `closedWithBytes`, `bytesInByPort`, `bytesOutByPort`; `table` |
| Q17 before login | `extensionStarted` and `firstFlow` (`continuousNs` counts from the Mac's start) |
| Q18 where it may write | `sandbox[]` |
| Q20 peer checks | `peerCheck` (`required`), `connectionsAccepted`, and the host's events |

`reports.actionOther` and `dataCallbacks` should stay at zero: the filter gives no other action and asks for no data.

Three things to remember when reading a report:

- **A flow's remote endpoint can be absent when `handleNewFlow` is called** (the header allows it). So every figure by address or port (`flows.addresses`, `flows.ports`, the buckets' `ports`, `loopback`) is read together with `flows.addresses.noEndpoint`, the count of flows that had none: a low count of an address class may mean few such flows, or many with no endpoint.
- **`proc_pidinfo` and `proc_pidpath` are made by the background reader alone.** A path read looks the path up in the file system (the published kernel source), so it can wait on a slow volume, and a start read can wait for an exec (B1). Read `pathReadNs.maxNs` and `flowToReadNs.maxNs`, not only the 99th percentiles, which are the tops of power-of-two buckets and hide a rare slow call: a slow read holds up the reader, and with it every miss behind it, but no flow. The plan's bar for `handleNewFlow` stands: `newFlowNs` and `newFlowWithMissNs` under 1 millisecond at the 99th percentile.

### Reading the fields of format 2

`format` is 2. A host and a filter of different formats cannot read each other's reports, so the two are always built and installed together.

- **`flowTime`**, the flow-time identifier, in `handleNewFlow`. `hits` and `misses` are lookups in its cache, one or two per flow (the app's process, and the process token's when it names another pid); `capacity` and `entries` are the cache's slots and the processes it held at the snapshot. Each miss is `queued` for the background reader, or `queueFull` when the queue's `queueCapacity` entries were taken (left to the pass once a second). `learned` counts the answers the reader put in the cache, and `evictions` the entries those replaced to make room. A reset sets these to zero, empties the queue and keeps the cache, so a scenario that starts after a reset may hit processes cached before it.
- **`queuedRead`**, the background reader. `timerIntervalMs` is its timer's interval, a constant (10). `runs` counts its runs (on the timer, or at the start of the pass) and `emptyRuns` those that found the queue empty; `taken` the entries it took and `largestRun` the most in one run. `byName` holds one record per short-name class (`curl`, `dscacheutil`, `networkQuality`, `git`, `other`, `notRead`), each counting its entries in `taken` and in exactly one outcome: `identified` (read, the same start on both sides, cached); `notConfirmed` (read, the start not read on both sides, not cached); `replaced` (the start changed: the pid changed hands); `gone` (no process, before the path read or during it); `denied` and `otherError` (the path read failed; the last other error is `otherLastErrno`); `alreadyKnown` and `alreadySettled` (a later entry for a process already identified, or already read with no answer: not read again). `identified`, `notConfirmed`, `replaced`, `gone`, `denied` and `otherError` count processes, one for each process's first entry; the two `already` counts are its later entries. Every class comes from the reader's own first start read, so the two `already` counts, which are not read, and a process gone by that read are `notRead`.
- **`pathReadNs`** is the `proc_pidpath` call alone, in the reader, for every read, failed ones too. **`flowToReadNs`** runs from the beginning of the flow's `handleNewFlow` to the moment the reader turns to its entry, for every entry taken, gone ones included: how long a miss waited. **`newFlowWithMissNs`** is `handleNewFlow`'s whole time for the flows where the cache missed a process (queued, or the queue full); `newFlowNs` holds every flow.
- **`newFlowCalls`**: `peakInFlight` is the most calls of `handleNewFlow` running at once; 1 means they never overlapped, so a slow call would make every new flow wait behind it. `overlapping` counts the calls that began while another ran.
- **In each bucket:** `bucketAtFlowTime` counts the flows whose bucket came from the flow-time cache, in `handleNewFlow`; the rest were put there by the pass once a second, from the reader's answer; a flow whose process the reader had no answer for is in `notIdentified` (`identifier.cacheMisses` counts those lookups). `distinctProcesses` counts distinct processes (pid and pid version) since the last reset, as far as a set of 4,096 has room (`identifier.distinctNotCounted` counts the rest).
- **The shapes, for WebKit (ruling D2).** Every bucket counts them. `systemPath` counts a bucket's flows whose path starts with `/System/`; among those, `systemPathWithWebKitFramework` (the path holds `/WebKit.framework/`), `systemPathWithCryptexes` (it holds `/Cryptexes/`) and `systemPathWithWebKitProcessName` (its last component begins `com.apple.WebKit.`). In `otherApple`, `systemPath` is exactly the flows that fell to the `/System/` catch-all. There `systemPathWithWebKitFramework` is always zero, because the WebKit rule takes every path that holds `/WebKit.framework/` first, so a zero there is no evidence of anything: read that count in the `webKit` bucket. The other two counts in `otherApple` say how many of the catch-all's flows look like WebKit's, whatever the bucket rule is. If the rule is right, the `webKit` bucket holds Safari's page flows and `otherApple`'s `systemPathWithWebKitProcessName` is zero; if it is wrong, that count, and the cryptex count beside it, say where WebKit's processes are instead. No path or part of one is in the report: these are fixed strings compared with the path, and counts.

## Before session 1 relies on it

"It" is this build and the figures it reports. None of these can be confirmed on the development Mac: session 1 settles each, and part 2 builds only on the ones that came out yes. Tick them in `notes.txt`.

- [ ] The signed build's yes lines are all yes, including the line about the Mach service: the prefix expands to `<team>.<prefix>.filter` in the built extension (B3).
- [ ] `peerCheck` is `required` in a snapshot, and the snapshot arrives (Q20).
- [ ] `libproc` works inside the sandbox (Q6): in session 1's build, `flows.startRead` is not zero, and the 99th percentile, `startReadNs.p99Ns`, is under 100 microseconds, the plan's figure for Q6. Write down the largest time, `startReadNs.maxNs`, beside it: the percentile can hide a rare slow call. Later builds read no start at flow time; their answer is in `queuedRead` (Q6 above).
- [ ] The System Settings paths of rungs 2 and 3 are as written here, and rung 4 behaves as written (on macOS 27.2.1, session 1 confirmed both).
- [ ] Whether a prompt appears when the host asks for the app group's container (step 4).
- [ ] Whether close reports carry the flow: `reports.closedMatched` is not zero (Q12).

## Cleaning up what the write probe left

At each start the filter writes 16 fixed bytes (`S1 probe 16 byte`) at the places named above, and keeps one file, `s1-kept.bin`, at each. The report's `sandbox[]` says which places could be written (`writeErrno` 0): only those hold a file. When all sessions are done and the extension is removed (rung 5):

1. The host's own app group folder: if you asked for the container (step 4), move `~/Library/Group Containers/<your team>.com.16xbrains.sight` to the Trash in Finder. Its name holds your Team ID: do not copy it into your notes.
2. The extension's own folders. Whether the system removes them with the extension is not documented (**Verify**). A sandboxed extension runs as root, so its container (named for its identifier, `com.16xbrains.sight.filter`) and its app group's folder (named for your team and the prefix) are under root's home, in `/private/var/root/Library/Containers` and `/private/var/root/Library/Group Containers`, which `ls` cannot read without `sudo`. **Looking is your own choice**, and needs `sudo`: `sudo ls /private/var/root/Library/Containers /private/var/root/Library/Group\ Containers` only reads. Write down "present" or "absent" for each folder named for the extension, with no path that holds your user name or your team. You may skip this step: nothing else depends on it.
3. `/Library/Application Support/com.16xbrains.sight.filter/`, which only the extension, running as the system, can have made (`ls -ld` on it shows the owner `root`; plain `ls` reads it). It holds one 16-byte file, so leaving it harms nothing on a dedicated test Mac. **Removing it is your own choice**, and needs `sudo` like step 2: in Finder, use Go → Go to Folder, move the folder to the Trash and enter your password; or in Terminal, `sudo rm -r "/Library/Application Support/com.16xbrains.sight.filter"`.

Steps 2 and 3 are the only places in this runbook that need `sudo`. Both are your own choice, and skipping both leaves a dedicated test Mac as it was.

## Left for part 2

The data-verdict modes with their expiry and the `setMode` call, the first-bytes check (ruling L7), the `--developer-id` build, and the runbook's sessions 2b and 3 (session 2a is above). The check refuses every way of asking for a flow's data in this part (`passBytes`, `peekBytes`, `filterDataVerdict` and the rest); part 2 relaxes it for one helper that passes all the bytes it read, with a bounded peek. This part leaves their seams: the protocol's version, and data callbacks that allow and count. The lab tool is above.

No source from a GPL-licensed project was read or adapted. The code was written from the SDK's headers and Apple's documentation; Apple's sample code for content filters was neither copied nor adapted.
