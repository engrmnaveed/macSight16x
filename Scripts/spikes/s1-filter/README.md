# s1-filter

Spike S1: a content-filter system extension that only watches, a small host app that turns it on and off, and the script that builds them. It answers, on a dedicated test Mac, how a content filter behaves on current macOS: what it is told about each flow, what approving and removing it looks like, and what it costs (`docs/planning/roadmap.md` §3, S1).

This is throwaway spike code, not product code. The product's filter is `Extensions/NetworkFilter` (M2-01), which is written fresh. This folder stays after that, frozen, so that the report's commands still work.

**Run it only on the test Mac.** A faulty content filter cuts off every app's network on the Mac it is loaded on, the coding agent's included. On a development Mac you build it and nothing more: never open the built host, never copy it to `/Applications`, never approve its extension (`CLAUDE.md`, hard rules 1 and 2).

This file is the runbook: building, the escape ladder, sessions 1, 2a, 2b and 3 on the test Mac, the lab tool that sessions 2 and 3 use, the data modes, the first-bytes mode and the counts that session 2b uses, and the statistics modes that session 3 uses.

## Read this first: removing the filter (the escape ladder)

Learn this before anything loads the extension, and keep a copy next to the test Mac, printed, or open on another device: a Mac that does not respond cannot show it to you. Rungs 1 to 4 are drilled in session 1, while everything works; rung 5 at the end of session 3. The paths and results of rungs 1 to 5 are those session 1 saw on macOS 27.2.1 (11 December 2026); on another version, write down the path you took if it differs.

**Where to start.**

- **The Mac responds:** start at rung 1. Each rung is tried only if the one above it did not work.
- **The Mac does not respond at all** (a frozen or black screen, a login that never ends): skip rungs 1 to 5, which all need a working screen, and go straight to rung 6. It starts from a Mac that is off, so its first step is to force the Mac off.
- **A plain restart is not a way out.** It removes neither the extension nor the filter's configuration, so expect the filter to start again with the Mac (**Verify**: no page of Apple's that we found says so, and question 17 measures when it starts). A restart helps only after rung 5 has put the app in the Trash.

**Who does a step** depends on why it is done, not on its rung's number (`docs/decisions.md`, decision 88):

- **In the ordinary way, the agent.** A step that a session's runbook lists, and that disables or removes the filter with the host's own buttons (**Disable filter**, **Remove configuration**, **Deactivate**), is carried out by the agent on the test Mac, under the owner's one yes at the session's start. So it is in sessions 2a and 2b, and for session 3's removal at its end, where the agent also moves the app to the Trash (rung 5, in the ordinary way); the restart after it, the login and the look that the extension is gone are the owner's.
- **As an escape, the owner.** When the filter is faulty, the network is cut or the Mac misbehaves, every rung is the owner's, the first included.
- **In either case, the owner:** any step that needs a password, System Settings, the login after a restart, or `sudo`.

| Rung | What to do | What you should see |
|---|---|---|
| 1 | In the host's window: **Disable filter**, then **Remove configuration** | The event list shows `filterDisableSaved`, then `filterRemoved`. Web pages load again at once |
| 2 | System Settings → Network → Filters: set the pop-up of "16x Sight (S1 spike)" to Disabled | The filter is off in under 2 seconds. No password is asked for |
| 3 | System Settings → General → Login Items & Extensions → Extensions. On the "By App" tab, which opens first: the row "16x Sight" (subtitle "Network Extension"), its ⓘ button, then switch it off. Or on the "By Category" tab: Network Extensions, then switch "16x Sight" off | Asks for your administrator password. The switch stays off, and the filter configuration is removed too. System Settings adds a note that turning it off may not end the extension at once |
| 4 | In the host's window: **Deactivate** | `deactivationCompleted` after about 50 seconds, with no `deactivationNeedsApproval` before it (or `deactivationCompletesAfterRestart`). The filter configuration is removed too. Until the Mac restarts, `systemextensionsctl list` still shows the old copy as "terminated waiting to uninstall on reboot" |
| 5 | Quit the host. Move `/Applications/16x Sight.app` to the Trash. Restart the Mac. Then, in Terminal: `systemextensionsctl list` (it only reads; no `sudo`) | After the restart the line for `com.16xbrains.sight.filter` is simply gone. If it is still listed as "terminated waiting to uninstall on reboot", restart once more and look again, whatever the host reported before. If it is listed after that, or in any other state, write down what its state says, with the team replaced by `TEAM`; rung 3 and one more restart are left to try, and then stop there: the Mac works, so this is a finding to hand back, not a reason for rung 6, which is only for a Mac that cannot be used |
| 6 | If the Mac is unusable, Safe Mode, from off. (a) **Force it off:** press and hold the power button (on a laptop with Touch ID, the Touch ID button) for up to 10 seconds, until the Mac turns off. Unsaved work may be lost. (b) With the Mac off, press and hold the power button until "Loading startup options" appears, then let go. (c) Select the startup disk, hold Shift and click **Continue in Safe Mode**. (d) Log in, then do rung 5. **No session drills this rung**: it could only be tried on a Mac that a filter had already made unusable, and no session makes one on purpose (there is no fault-injection code, ruling L5). Apple says that Safe Mode keeps login items, and extensions that macOS does not need, from loading; it does not say whether a system extension such as this one is among them (**Verify**), nor is it known whether rung 5 works there as it does otherwise (**Verify**). Treat this rung as a hope, and rungs 1 to 5 as what you can rely on | "Safe Boot" at the login window; the Mac works, and the filter is not in the way |
| 7 | The last way, the owner's choice alone, on the dedicated test Mac only. **If the Mac still works:** System Settings → General → Transfer or Reset → Erase All Content and Settings; it asks for your password and your Apple Account's. **If it does not, and Safe Mode did not help**, macOS Recovery, which needs no System Settings: (a) force the Mac off and hold the power button again, as in rung 6 (a) and (b); (b) click **Options**, then **Continue**, choose an administrator and enter their password; (c) first try **Reinstall macOS** onto the same disk: it needs an internet connection and keeps your files and settings, and whether it takes the extension away is not known (**Verify**); (d) if the Mac still cannot be used, start Recovery again, open Disk Utility, select Macintosh HD, click **Erase**, and confirm with **Erase Mac**; (e) after the restart, connect to a network, let the Mac activate, then choose **Exit to Recovery Utilities** and **Reinstall macOS**. What erasing costs: everything on the disk is gone for good; it may ask for your Apple Account; the Mac cannot be used again until it has reached the internet to activate; and the macOS it installs may be older than the one it had | A Mac that works; after an erase, a clean one |

Where rungs 6 and 7 come from, all on support.apple.com, read on 23 December 2026. Nobody has tried these steps for this spike, and none of these pages speaks of a content filter:

- Forcing the Mac off: "How to force an app to quit on Mac" (`/102586`: the button, and the 10 seconds) and "Shut down or restart your Mac" (`/guide/mac-help/mchlp2522/mac`: the unsaved work).
- Safe Mode: "Start up your Mac in safe mode" (`/116946`), and the page of the same name in the Mac User Guide (`/guide/mac-help/mh21245/mac`). To make sure of it after the login: hold Option, Apple menu → System Information → Software, where Boot Mode reads "Safe".
- macOS Recovery, and the reinstall that keeps your files: "Use macOS Recovery on a Mac with Apple silicon" (`/guide/mac-help/mchl82829c17/mac`).
- Erasing from Recovery and what it costs: "Use Disk Utility to erase a Mac with Apple silicon" (`/102506`). Erase All Content and Settings: "Erase your Mac and reset it to factory settings" (`/102664`).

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
| `Filter/` | The system extension, `S1Filter`: a `NEFilterDataProvider`, bundle identifier `<prefix>.filter`, sandboxed, hardened runtime, links system frameworks only. `Filter/DataVerdicts.swift` is the one place it builds a verdict about a flow's data, and the one place it says how often the system is to report an open flow |
| `Host/` | The host app, `S1Host`, named for the product ("16x Sight", ruling L3) so that the approval screens are the real ones. One window of fixed buttons |
| `Shared/` | What both use, and the tests can reach: the report's schema, the counters, the flow table, the flow-time identifier with its cache and queue, the background reader and its timer's interval, the classifiers, the watch-only guard and the two verdicts, the data modes and their ten minutes, with how often each asks for reports of an open flow, the data callbacks' body, the first-bytes reading and its counts, the counting of the system's reports, the DNS counts, the lab port's rows, the names of the `chrome` bucket's programs, the XPC protocol, the peer requirement |
| `Tests/S1SharedTests/` | Tests of `Shared/`, run by `swift test` (the package in `Package.swift`) with no extension built or loaded |
| `Lab/` | The lab tool, `s1-lab`: a command-line program for the test Mac that makes known traffic and prints one report of numbers as JSON (below). The package builds it; the Xcode project does not |
| `Tests/S1LabTests/` | Tests of the lab tool, on the loopback interface only, with no other program run; and `RunbookTests`, which reads session 3 below: who does each step, that each step of the owner's says what it is, why it is theirs and what waits on it, that the agent's parts hold no command but those on a fixed list, and that every command, name and report field in it is there |
| `Tests/S1HostClientTests/` | Tests of the host's XPC client (`Host/FilterClient.swift`, built by the package as `S1HostClient`) on its error paths, against a service name that does not exist: no filter is needed |
| `build` | The build script: `--compile-only`, or `--signed` with your local settings. With no argument it prints its usage and builds nothing |
| `prove-guard` | Proves, by type-checking only, that the guard stops a build without the watch-only condition and lets one with it, that twenty-nine forbidden edits compile and are refused by the check, and that a `hashlib.py` planted beside the check or itself is not imported; and reads `Scripts/check`, which must run the spike's steps only where the check has passed, and never `build`. `build` and `Scripts/check` run it |
| `test-build` | Tests of the build script, with stand-in tools, and with edits to it that must fail |

## Watch-only, by construction

The filter lets every flow go: it builds no verdict that drops or holds one. Whether the system itself holds a flow back while the filter watches its data in a data mode is a separate question, **Verify** (Dt1, under "Data modes" below).

- `handleNewFlow` asks `WatchRule.verdict(for:in:)`, with the data mode in force. Its answer is one of the two cases of `WatchVerdict`, and both let the flow go. `allow`, the answer whenever no data mode is in force or the flow is outside the mode's scope, returns `NEFilterNewFlowVerdict.allow()`. `watchData`, the answer in a data mode (below), returns the data verdict that `Filter/DataVerdicts.swift` builds from the mode's plan: the flow goes on, and the system shows the filter its first bytes. Either way `shouldReport` is set, so the system also reports the flow when it closes, and so is how often it is to report the flow while it is open (`statisticsReportFrequency`): not at all, unless a statistics mode is in force and takes the flow ("Statistics modes" below). A report tells the filter something; it asks for no verdict, and the filter gives none.
- `Filter/DataVerdicts.swift` is the one place the filter builds a verdict about a flow's data (ruling K3). It has three answers: the new flow's data verdict; a chunk passed whole, every byte the system showed (`ChunkAnswer`), with the next fixed number of bytes asked for (16 KiB, 256 KiB or 1 MiB, never more); and the rest of the flow allowed, which the complete callbacks, every chunk the mode no longer watches and the first chunk of a flow a first-bytes mode watched get. It also sets how often the system is to report the flow, on each of these verdicts and on the plain `allow` the provider builds: always one of four fixed values, "never" written out like the rest, and in no other file. The helper is given a chunk's length, never its bytes. The data callbacks count every chunk by its length and read none of its bytes, with one exception: the first outbound chunk of a flow a first-bytes mode watched, of which they copy the first five bytes (`ChunkHead`, in `Shared/DataCallbacks.swift`), look at bytes 0, 3 and 4 (`Shared/FirstChunk.swift`), keep none, and count what they say. With no data mode the filter asks for no data, as in part 1, and the data callbacks are not called.
- `Shared/WatchVerdict.swift` stops any build made without the `SIGHT_WATCH_ONLY` compilation condition (`#error`). `prove-guard` shows it holding, by type-checking `Shared/` with and without the condition; the build script runs it before every build, and so does `Scripts/check`, so a guard that was wrapped in another condition or moved to a file that is not compiled fails in CI.
- `Scripts/check-watch-only`, a step of `Scripts/check`, pins every file the filter compiles, this folder's `Package.swift`, `project.yml` and `build`, and the repository's signing settings and entitlements that `project.yml` names, by the SHA-256 of their bytes, and reads the Swift files here as tripwires: see "What the check is" below.
- There is no fault-injection code (ruling L5). A crash or a hang, for the stress tests of part 2, comes from a signal you send yourself.

### What the check is, and what else stands behind the promise

Four things stand behind the promise that the filter only allows a flow. The check is one of them; it is not a proof, nothing here says the filter cannot do anything but allow, and a passing check is never a reason to skip the review.

1. **The code as reviewed.** The filter's verdict code is small enough to read in full, and is reviewed that way: `handleNewFlow` asks `WatchRule.verdict(for:in:)`, whose two answers both let the flow go, and every verdict about a flow's data comes from `Filter/DataVerdicts.swift`.
2. **The compile-time guard**, `Shared/WatchVerdict.swift`, which stops a build made without the watch-only condition, and `prove-guard`, which shows it stopping one (below).
3. **The check**, `Scripts/check-watch-only`, below.
4. **Review**, which no tool replaces (`docs/decisions.md` #79). A change to `Filter/` or `Shared/`, which the filter compiles, gets a full independent review of the diff, and so does, until the rebuilding of the guard is done, a change to `Package.swift`, `project.yml`, `Config/` or `build`; a pin is updated only in a change that had that full review. A change to the check gets a short independent check; a change to the host, the lab tool or this runbook gets the lead's read. A change to the filter's code is watch-only only after its review, whatever the check says.

The check has two parts, and they are not alike.

**Exact pins.** Every file of `Filter/` and `Shared/`, of any kind (the Swift sources and the filter's `Info.plist`), this folder's `Package.swift`, `project.yml` and `build`, and the three files of the repository's `Config/` that `project.yml` names (`Signing.xcconfig`, `Entitlements/NetworkFilter.entitlements` and `Entitlements/Sight.entitlements`, read where `project.yml` puts them, three folders up), is pinned whole by the SHA-256 of its bytes, in the check's `AUDITED` table, each with one line saying what it may do. The set of files of `Filter/` and `Shared/` is fixed: a changed, added, removed or renamed file fails the check (rule `audited`; `manifest`, `project` and `build` for the three files at the top; `signing` for the three of `Config/`), with a message that says a pin is updated only in a change that had a full independent review. This is what holds what the code means. In Swift a declaration in any file of a module can change which function a line of another file calls, and no pattern over text follows the language closely enough to refuse every such declaration; so every file the filter compiles is pinned, and so are the files that say what is compiled, how, and with which signature and entitlements. The check hashes the bytes it reads itself, never runs `build` or anything else here, and decides nothing about a pinned file by reading it as text, so `project.yml`, `build` and the signing settings need no list of what they may set.

A change to `Config/Signing.xcconfig` or to either entitlements file, for the app or for the spike, now fails this check until the file's pin is updated, in a change that had the full independent review. `Config/Signing.local.xcconfig` is local and never committed, so it is not pinned: the pinned `build` refuses a local file that sets any key but the signing keys.

The rule for anything pinned (`docs/decisions.md` #82): a file the guard vouches for is pinned by the hash of its bytes; the guard never decides by reading a pinned file as text. The tripwires below read some pinned files as text too, but only ever to refuse them.

Nothing else may stand in this folder: a manifest for one version of Swift (`Package@swift-*.swift`), a `Package.resolved`, a `.swiftpm` folder, a plugin folder or a second `Package.swift` is refused anywhere in it, and so is anything at its top but `Filter/`, `Shared/`, `Host/`, `Lab/`, `Tests/`, the files in the table above and what a build writes there (`.build`, `DerivedData` and the generated `S1Filter.xcodeproj`, which are skipped) (rule `place`). The check reads the folder as it is on disk, not the files git tracks.

Links (rule `link`). The check refuses a symbolic link anywhere in this folder (`prove-guard` and `test-build` among its files); this folder, or one of the three `Config/` files, reached through a link from the repository's top; and, before it reads anything else, itself reached through a link (its real path from the repository's top is not `Scripts/check-watch-only`). `build` and `prove-guard` take the repository's top from this folder's real path, and the check reads this folder from its own place and `Config/` by its plain path, three folders up; with none of these links, the spike and the `Config/` the check pins are the ones `build` uses. `build` refuses to start when it, the check or `prove-guard` is reached through a link, a folder on the way from the repository's top included; `prove-guard` when it, or the check it runs, is; and `test-build` when it is. `prove-guard` shows this for the check, itself and `test-build`, and `test-build` for `build` and `prove-guard`. A link above the repository's top changes nothing below it, and is allowed.

To change a pinned file: make the change and have it reviewed in full and independently; in the same change, put the file's new SHA-256 (`shasum -a 256 FILE`) in `AUDITED` and, for the five files with an exception (below), copy it to the same path in `Scripts/fixtures/watch-only/clean/`. Those edits can also be made together without a review, with the lists' new SHA-256 in `LISTS_SHA256` when a list changes too, and the check cannot tell: only the review stops a silent update. An entry added to the check's `EXCEPTIONS`, or any other edit to the check, is the same case. `.github/CODEOWNERS` names who must read changes to this folder, the check, its fixtures and `Scripts/check`.

**Tripwires.** The check also reads the raw text of every Swift file in `Filter/`, `Shared/`, `Host/`, `Lab/` and `Tests/`, of `Package.swift` and of the filter's property list, and does not try to tell code from comments or text: a refused name is refused wherever it stands, a comment or a string included (pick another word). Everywhere: the names of the verdicts, actions and providers that can stop or hold a flow or ask for its data, the property that asks the system to report a flow while it is open (`statisticsReportFrequency`) with whatever is assigned to it, and the names of some ways to reach one by a name made at run time (`verdict`, `dynamic`). The one exception is the data helper, `Filter/DataVerdicts.swift`, which must name the data verdicts (`passBytes`, `peekBytes`, `filterDataVerdict`, the peek of each direction) and build the one that passes a chunk with its initializer: the check's `NAME_EXCEPTIONS` let that one path use those five names, the one spelling `NEFilterDataVerdict(passBytes:`, and four exact assignments (`statisticsReportFrequency = .none`, `.low`, `.medium` and `.high`, each alone on the rest of its line), and nothing more of the two rules: a rate held in a variable, another spacing, or the property named in any other way is refused there too. A verdict class called by its plain name (the name, any spaces, then a parenthesis), with no arguments, with `coder:` or with anything else, is refused everywhere, the helper included: what such a verdict does is documented nowhere. Other spellings that compile pass these rules, such as the class's name in backticks, a comment before the parenthesis, or the class held in a constant or a generic parameter; in `Filter/` and `Shared/` the pins hold those. A stopping verdict, a selector made from a string or any other name of the two rules is refused in the helper by its rule, as anywhere, and its pin holds its text to the reviewed one besides; the check's self-test writes each such name into the helper, and each of the four assignments changed a little, with the helper's pin updated to match, and expects its rule to refuse it. Every other file, in any folder, is refused the five names and the four assignments too; the helper renamed, copied or moved loses the exception. In `Filter/` and `Shared/` only, whatever the case of the folder's name: some ways to hang or end the filter (exit, abort, a crash on purpose, sleeping, a semaphore, a group or a condition), which the host, the tests and the lab tool may use; some ways to make a value the system never gave (rebinding memory, unmanaged references, stored bytes, a pointee, and an initializer that names no type: a bare `.init(`, `.self.init(`, `).init(`); writing into memory with `withUnsafeMutableBytes` or `copyMemory`, and reading it with `withUnsafeBytes`, allowed only in the three pinned files that write or read the bytes of a number, a C structure or a buffer the spike owns: the flow key (`Shared/FlowFacts.swift`), the audit token (`Shared/ProcessReading.swift`) and the sandbox probe (`Shared/SandboxProbe.swift`); two spellings of state that no lock guards (`nonisolated(unsafe)` and `static var`), which no file has an exception for; and `Logger`, allowed only in the filter's state (`Filter/FilterCore.swift`), whose one log line holds numbers and is written off the hot path. Each of these names what it lists and no more: another way to read raw memory, to hold shared state or to log passes the rule, and there the pins hold it (`hold`, `forge`, `writes`, `reads`, `statics`, `logs`, and the check's `EXCEPTIONS`). In every file it reads, a carriage return or any other byte below 0x20 but a tab and a line feed, and 0x7F, comments and strings included (`control`): Swift ends a line comment at a carriage return. And any file in a source folder that is not Swift or the one listed property list, any symbolic link, a provider file that was not read, a guard that is not the first code of a file in `Shared/`, and a `Config/Signing.xcconfig` that sets a key it does not set today (`config`, over a file that is pinned too). These are lists over text: they catch the usual names and the routes found so far, and do not prove that a route is absent. In `Filter/` and `Shared/` the pins hold what they miss; in `Host/`, `Lab/` and `Tests/` they are all the check has.

**The files that are not pinned**, `Host/`, `Lab/` and `Tests/`, have four rules of their own:

- `shadow`: no declaration at the top of a file of a name the pinned files take from a system module (a local `audit_token_t`, a type named `Darwin`, a `func close`; the check's `SYSTEM_NAMES`, built from what `Filter/` and `Shared/` import and use, and prefix families such as `NE…`, `O_…`, `kSec…`), a name after the first of a list of declarations or in a flat tuple among them (not in a nested tuple); no extension in `Host/` of anything but a plain name of a type `Host/` or `Shared/` declares, and none in `Lab/` or `Tests/` of such a system name or of `[T]` or `T?`; no conformance added with `@retroactive`; no operator declared outside a type. The declarations are read with comments and strings blanked out (the reader of spike S6's check, copied with its repairs; it serves only these tripwires, on files the `control` rule reads too; it also finds the backticks in code for all four rules, so that a name in backticks is read as the name, a test's name in backticks is not read as code, and a backtick in a comment or a string hides nothing), only those at the top of a file count, and a file whose braces do not balance in that reading is refused whole. What the rule is and is not: the filter's target compiles only the pinned files, so no declaration in these folders can take the place of a name the filter compiles. The rule is a tripwire for the host's target, which compiles `Host/` with `Shared/`, and for the lab tool's and the tests' own modules. A member or local name (the host's `close()`, the lab tool's nested `Result`) takes no other file's name and is not refused.
- `value`: no name of the filter's verdict, action, rule, settings, flow or provider types, which a value of them made by an initializer, from a raw buffer or by decoding needs; and no initializer that names no type: `.self.init`, `).init`, `?.init`, `Self.init`, the `.init` of a value that holds a type or of a generic parameter. `Type.init(` and `self.init(` stay.
- `import`: imports from a list for each folder, after access modifiers; `@testable` only of the spike's own modules; no other attribute (`@_exported`, also alone on the line before an import, or `@_implementationOnly`) and no other form of import.
- `tests`, in `Tests/` only: nothing that starts a program, asks for a system extension's activation or the filter's configuration (`OSSystemExtension…`, `NEFilterManager`), or ends another process (`kill`, `signal`, `raise`), and no `system(`.

The check, `prove-guard`, `test-build` and `build` run in Python's isolated mode (`python3 -I`, in their first lines and, for the three it runs, in `Scripts/check`), so that a file such as `hashlib.py` placed beside any of them, or in the folder they are run from, is never imported. The check's self-test fails when it is run without it, and `prove-guard` shows it for the first three; `build` refuses to start without it, before it imports anything a file could take the place of, and `test-build` shows that. `test-build`'s cases of the build script use a stand-in `prove-guard`; the real one runs in `test-build`'s seven cases of its own, and in `Scripts/check` and the build. Before it reads the spike, the check tests itself on `Scripts/fixtures/watch-only/`: every fixture line gives exactly the findings it marks, and every refused name has a fixture line; the rules' lists are the ones reviewed (`LISTS_SHA256`), and none is left out of them; every system name is refused when a file of each folder declares it at its top, and not when a type does; the clean fixture's copies of the five files with an exception are the pinned ones, and each exception, of a rule or of a name, is needed; every other name of the data helper's two rules, written into it with its pin updated to match, is refused by its rule; a pin is of a file's bytes, not of its text as read; and a clean spike laid out as in the repository, with a made-up `Config/`, its own files pinned as they are, changed once in each of more than 200 listed ways (one byte in a Swift file, in `Info.plist`, in `Package.swift`, in `project.yml`, in `build` and in each `Config/` file; a file added, removed or renamed; each name this folder may not hold; a control character in a host, lab or test file; each way into the four rules above, the old guard's tries among them; the data helper renamed, copied, bypassed in the provider, or given a stopping verdict, a selector made from a string or its initializer spelled another way or called with no arguments or with `coder:`, which its rules refuse as well as its pin; a raw read, a static variable, a static the compiler is told not to check and a logger, each in a new file and refused by its rule, and none of them refused in the host or the tests) gives exactly that change's findings.

`prove-guard`, without building, signing or running anything of the spike, refuses to start when this folder is reached through a symbolic link; first runs a copy of the check, of itself and of `test-build` with a `hashlib.py`, a `tempfile.py` and a `glob.py` planted beside each, and shows that none is imported in isolated mode and that they are without it; then reads `Scripts/check`, which must run this check once, as the condition of a branch, name this folder in no line of code outside that branch, so that none of the spike's code is built or run once the check has failed, and name no script called `build` anywhere (it first judges made-up shapes of that script; the branch ends at the first line of code that holds the word `else`, `elif` or `fi`, wherever on the line it stands; what it cannot see, such as a path held in a variable or an edit inside another script, rests on review); then type-checks `Shared/` without `SIGHT_WATCH_ONLY` (which must fail with the guard's message) and with it (which must pass); checks a copy of the spike as it stands, laid out with the `Config/` files it names; and makes each of twenty-nine forbidden edits to a fresh copy and asserts both verdicts: the compiler accepts it, and the check refuses it. Six are the old guard's tries A3, B1, D1, E1, F1 and K1. Six are the data modes' (DV1 to DV6): the data helper passing no byte of a chunk, or one byte fewer than it was shown; a second data helper in `Filter/`; a data verdict built in the provider, outside the helper; a data mode that never expires; and a stopping verdict behind an `if` in the data helper. The pin of the file changed refuses each, as decision #82 has it, and the tripwires refuse the third, the fourth and the sixth as well (`verdict`, `dynamic`). Four are the first-bytes mode's (FB1 to FB4): the reading of a chunk's first bytes with no check of its length, so that a chunk too short to hold a record's length would be counted with one; the bytes of every chunk read, a DNS flow's included; a flow's first chunk passed with a peek of 1 MiB, so that the flow stays watched; and the first-bytes mode taking every flow. The pin of the file changed refuses each; no tripwire names what they do. Four are initializers nobody documents (VI1 to VI4): the data helper's verdict made with no arguments and with `coder:` (`dynamic`), and a new flow's verdict made through `.self.init(` and through its type in parentheses (`forge`). Four are in the data callbacks' body (TW1 to TW4): a chunk's bytes read through a raw pointer (`reads`), a static the compiler is told not to check and a static variable (`statics`), and a log line in every callback (`logs`). Five are the statistics modes' (SR1 to SR5): how often the system reports a flow set in the provider, outside the helper; in the helper, set from a variable (both `verdict`) and through a key made from a string (`dynamic`); an open flow's rate changed from the report callback, which gives the flow a new verdict; and a stopping verdict given a rate (both `verdict`). DV6 and these thirteen must be refused by their rule at a line of the file changed, which only a tripwire gives, and not only by the file's pin; for the helper, the check's self-test, which runs first, shows the same with its pin updated to match. The mode `off` asking for reports is not among them: no rule over text can name it, and the pin of `Shared/ModeState.swift` and a test of the package hold it. An edit to `Filter/` or `Shared/` is type-checked with both as the filter's one module; the edit to `Package.swift` as a manifest, against the toolchain's `PackageDescription`.

What the check cannot hold:

- **A pin updated without a review** (above).
- **An edit to the check or to `prove-guard` themselves**, which only review stops. The independent check of the rebuilt guard found such edits that the self-test and the proofs do not notice: a digest compared by its prefix, the lists' hash computed when the check starts instead of stated, a marker that grants, and `prove-guard` with its assertions loosened or its proofs dropped. Replacing the check, `prove-guard`, `test-build` or `Scripts/check` themselves, by a link their own tests do not catch or by other contents, is such an edit, and so is taking the isolation flag (`-I`) off `Scripts/check`'s own lines: only review stops them. This is the limit spike S6's guard states too.
- **What the pinned code does.** The pins say the code is the code that was reviewed, not that the review was right.
- **The two values the spike takes from the repository's own `project.yml`** (the product's name and the bundle identifier's prefix), which feed the filter's bundle identifier and its app group: the check does not pin them, and the pinned `build` checks their shape.
- **The tripwires' gaps**, in `Host/`, `Lab/` and `Tests/`, where they are all the check has: a name no list holds, a name built at run time, a raw value with a comment before its colon, a value of the filter's types reached without naming them, `T.init()` on a type held under an upper-case name, a declaration inside the braces of an `#if` block the reader does not parse or in a nested tuple, and every other route a pattern over text does not follow. None of these folders is compiled into the filter. The host, the lab tool and the tests run on the Mac that runs them, as its user. Two of them, found while rebuilding the guard: a test may load code through `CFPlugInCreate`, which no list names; and the lab tool may start any program, since it runs `networkQuality` by design, `systemextensionsctl` included. Their review holds them.
- **The list of system names as it stands.** A reviewed change that makes a pinned file take a new name from a system module must add the name to `SYSTEM_NAMES`, with `LISTS_SHA256`; the check does not find it.
- **The local settings file**, `Config/Signing.local.xcconfig`, which `build` holds and the check does not read.
- **What a build writes at the top**, which is skipped; before every build `build` removes the `S1Filter.xcodeproj` an earlier run left, whatever was written into it, and generates it again from the pinned `project.yml`.
- **What the unpinned code does while a build runs.** `build` runs the tests, which no pin holds, before it generates the project. It runs the check and looks at the local settings again after them, and once more when the app is built, before anything is packed, so a pinned file or the local settings that they changed and left changed stop the build, and so does a line in `Host/`, `Lab/` or `Tests/` that a tripwire names. Any other change they leave in those three folders it does not find, though the host is then built from it; nor a change to the check itself, a process a test left running, or a file changed and put back between two looks: the review of `Tests/` holds those.
- **`README.md`, `prove-guard` and `test-build`**, which are neither pinned nor read. `Scripts/check` runs `prove-guard` and `test-build`; their review holds them.
- **The interpreter.** The check trusts the Python it runs on and its standard library. Isolated mode keeps out files beside it, in the folder it is run from and in `PYTHONPATH`; it does not cover the `python3` found on the path, the system's site-packages (their `.pth` files and `sitecustomize`), or the standard library itself.

On the test Mac the report is the last check: `reports.actionOther` stays at zero, and so does `dataCallbacks` while no data mode has been set; in a data mode, `data.passedAll` and `data.allowedRest` together equal `dataCallbacks`. `reports.statistics` stays at zero while no statistics mode has been set.

## What `handleNewFlow` does, and what it keeps

It is synchronous. It calls the flow's getters (with Foundation's and Network's bridging of what they return), libbsm's two field reads on each audit token, the clock, an atomic count, the `state` lock twice, the continuous clock and the `modes` lock once (to read the data mode in force: two numbers compared), and the system's allow verdict or, in a data mode and its scope, the system's data verdict that `DataVerdicts.newFlow` asks for, sets two properties of that verdict (that the flow is to be reported at its close, and how often while it is open), and allocates nothing beyond the small values the system's own getters and that verdict hand back. It asks the kernel nothing about a process, makes no Dispatch call and no I/O call, and never logs (rulings K1 and K2; why, below). Each time it holds the `state` lock it does bounded work: cache lookups and at most two queue entries, then counts and fixed-size writes. Another holder may have the lock at that moment (another flow, a report, a data callback's one or two lookups in the flow table and its counts, the background reader swapping the queue or caching one answer, the pass once a second swapping the batch and the queue, a snapshot copying the counts, the log summary, a mark, a reset), so a call can wait behind one of them for that short work. None of them asks the kernel about a process or does I/O while it holds the lock. One thing there can still reach the kernel, rarely: the first flow reads the wall clock, which can fall back to a system call. A snapshot no longer allocates under the lock (review finding 4; the E1 review's F4): it copies fixed fields there, the histograms and the counts by bucket held inline, and builds its arrays after letting the lock go. Under all of this is a floor the spike does not remove: the system's getters and its allow verdict allocate, the Objective-C and Swift runtimes take their own locks on first calls, and the filter's fixed tables are ordinary memory that the system may page out (**Verify**, for M2-01: whether to wire them).

1. Adds one to an atomic count of the calls running at once, and takes one away when it returns (ruling D8: whether the system ever calls it for two flows at the same time is not documented, **Verify**).
2. Reads both audit tokens, and the pid and pid version from each with libbsm's `audit_token_to_pid` and `audit_token_to_pidversion` (never a token field by offset). That is all it reads of a process: fields of the tokens the system handed over with the flow.
3. Classes the remote address (loopback, private network, link-local, multicast, public, …), the remote port (53, 80, 443, 853, the lab's port, other), the direction, the family and the transport.
4. Classes the remote host name: absent, empty, an IP address, or a name; its length in buckets; and whether it is, byte for byte, one of the lab's three fixed names (`example.com`, `example.net`, `example.org`). The name is not kept.
5. **Looks the flow's processes up at flow time** (finding F1 of session 1; ruling D7, always on; rulings G1 and K1): the app token's process, and the process token's when it names another pid. Under the `state` lock it looks each up in a fixed cache of 4,096 slots keyed by pid and pid version. A process the cache knows gives the flow its bucket there and then (a hit). A process it does not know (a miss) goes into a fixed queue of 512 entries, made once at start, with its pid, its pid version and the time the call began: nothing read from the process. A full queue takes no more: the miss is counted as `queueFull`, and the process is read only if another of its flows found room. Then the lock is let go. No one is woken: the reader's timer takes the queue (below).
6. Reads the continuous clock, and the data mode in force under the `modes` lock (two numbers compared), and asks `WatchRule.verdict(for:in:)`: allowed outright, or, in a data mode and its scope, watched (below); and, either way, how often the system is to report the flow while it is open, never unless a statistics mode takes the flow.
7. Under the `state` lock again: counts all of that, puts the flow's identifier in a fixed table of 65,536 slots of 32 bytes, 2 MiB made once at start (a flow that finds no room is counted, not kept), with the time the call began, its port class, its transport, the bucket found at flow time or none, whether its first outbound chunk is to be counted (the first-bytes modes), which the data callbacks read, and whether reports of it were asked for; and a small record, which carries that bucket too, in a fixed batch of 16,384 for the pass once a second; for a flow to the lab's port, writes one row of a fixed table of 32 (below); and times itself.

### Why nothing there reads a path, asks the kernel about a process, or wakes anyone

Three findings from Apple's published source, each of which the lead ruled on.

- **The path read** (piece D's first review; ruling G1). `proc_pidpath` allocates a buffer in a way that may wait for memory, builds the program's path, and then looks the whole path up again in the file system (`proc_pidpathinfo_internal`, in `bsd/kern/proc_info.c`). A read can therefore wait on the file system: a cold name cache, a network share, a file system that runs in user space. If the system calls `handleNewFlow` one flow at a time (**Verify**), every new flow on the Mac would wait behind that read, and if such a file system needed a new flow to answer the lookup, the two could deadlock. Hard rule 3 allows no I/O in `handleNewFlow`, so the read moved off the hot path.
- **The start read, B1** (the second review; ruling K1; `bsd/kern/proc_info.c`, `kern_proc.c`, `kern_exec.c`). Every pid-based `proc_*` call finds the process with `proc_find`, which waits, without interruption, while that process is in an exec; and an exec waits until every other reference to the process is let go, among them the one `proc_pidpath` holds across its file-system lookup. So part 1's start read (`proc_pidinfo`) in `handleNewFlow` could wait for anyone's path lookup of the same process, the background reader's included. It is gone: no `proc_*` call of any kind is reachable from `handleNewFlow`. The permission check those calls pass through, with the sandbox's hooks, is closed source (**Verify**); the rule holds either way.
- **The wake, B2** (the second review; ruling K2; libdispatch's `queue.c` and `event_kevent.c`). Waking a Dispatch queue that is idle asks the kernel for a thread with a `kevent_id` system call, which allocates kernel memory and takes kernel locks, and when the kernel is short of memory libdispatch waits a second and tries again, with no bound. So piece D's wake (`dispatch_source_merge_data`, on a miss) could wait on the kernel's memory. It is gone: no Dispatch call is reachable from `handleNewFlow`.

macOS 27's kernel and libraries may differ from the published source. How it was checked: the source, and the functions that `handleNewFlow` and the four data callbacks reach in the compile-only Release build, by its disassembly: every direct call and every function whose address is taken is followed, and none is a `proc_*`, Dispatch or logging function. The calls made through a pointer there are the copies, moves and destroys that a type's own metadata gives, and the stack check; what a system function does inside is not in that build. A review reads that call graph again after every change here.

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

**What is recorded:** counts, error numbers, nanosecond histograms by powers of two, clock readings, and fixed cases (`Shared/ReportSchema.swift`; a test fails if a field of any other kind is added). **What is never recorded, logged or sent:** host names, addresses, process paths and names, the pids of other programs (from format 5 a report holds one pid, the filter's own, `extensionPID`), bundle identifiers of other programs, audit tokens, how many bytes any one flow carried or how long it lasted (these go into sums, counts and histograms with their largest value; only flows to the lab tool's port have a row each), user names, the Team ID, and any byte of any packet. Two narrow exceptions, from format 4 (piece E2), both in the report file only and never logged: the file names of the programs in the `chrome` bucket, the last component of their paths, each cut to 32 bytes of a fixed set of characters, at most 16 (below, "The `chrome` bucket's programs"); and, in the first-bytes mode, counts, sums and largest values made from bytes 0, 3 and 4 of a flow's first outbound chunk, whose first five bytes are copied for that one reading and not kept (with one handshake in a bucket, the sum and the largest value of `recordLength` are that record's length, the value of bytes 3 and 4). Pids and pid versions are held in memory only: as keys of the flow-time cache, in the queue's entries, in the batch's records, and in the pass's cache and set and the reader's memory of settled processes. The last path read stays in the one path buffer's memory until the next read writes over it. **The filter's own code never logs a path or a name; the kernel may:** the published source shows a path read that is refused (`EACCES`) writing a line to the kernel's log, with the user's numeric id on release kernels, before it tries again (review finding 7). Paths are read only off the hot path, by the reader, so such a line can come only from there.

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
- **The filter's wiring is outside the package's tests.** `swift test` builds `Shared/` only. The lines in `Filter/` that join the parts are not run by any test: `handleNewFlow`'s calls in order, the `defer` that takes one from the count of running calls, the reader's timer made and started with its interval in `startWorkOffTheHotPath`, the two calls that run the reader and the pass, and the data callbacks' own lines, which take the flow's identifier, call `DataCallbacks.record` with the filter's two locks and its own first-chunk reader, and turn the answer into a verdict. They are kept to a line or two each; a review reads them, with the Release build's call graph. The data callbacks' body itself (`Shared/DataCallbacks.swift`: the mode read, the chunk's head made, the count and the answer) is in the package, and its tests drive it with a chunk, both locks and a reader of their own.
- **No test holds that `handleNewFlow` allocates nothing.** The queue, the batch and the table are written in place, and their copy-on-write paths are reachable only if one of them were shared. The same holds for the table's writes from the system's reports and, from piece E2, from the data callbacks, which take a flow's first-chunk mark in place and, from piece E3, note that reports of the flow were asked for. A test of allocations, in a process that runs other tests at the same time, would not be reliable, so this is held by review only.
- **The schema test sees numbers that reach a report only along the paths it drives.** `no number read from a process reaches a report` drives a hit, a miss, the reader, a gone process and the pass with pids, pid versions and starts no count can equal, and fails if any of them is in the report's JSON. It cannot see a number derived from one (a pid shifted, or a sum of two), nor one taken on a path it does not drive, so a review must still look at every new field (review finding 5).
- **The timer's cost and the reader's speed** are known only from session 2 (`queuedRead.runs`, `emptyRuns`, `usage`, `flowToReadNs`). The reader runs on the filter's work queue, at utility quality of service, behind whatever else that queue is doing (the pass, a snapshot, the write probe at start).
- **The short name is cut by the kernel.** The published source copies 16 bytes into `pbi_comm` and sets the last to zero, so a name is compared by its first 15 bytes, and `git-remote-https` comes back as `git-remote-http`: its own line can never match, and is kept in case macOS 27 differs (review finding 6, **Verify**).
- The flow-time cache, the pass's cache and the reader's memory of settled processes survive Reset counters, so a scenario may hit processes known from before it. A reset does empty the queue and the batch.

## Data modes (part 2, piece E1)

A data mode makes the filter ask to see the data of the new flows in its scope, so that session 2b can measure what that costs (question 13, R7) and whether a large peek holds up a flow that waits for a reply (Dt1). With no mode, the filter asks for no data, exactly as in part 1.

**The modes** (ruling Dt3: the rows of question 13 the filter can be in), set in the host's window, by fixed names only:

| Mode | What a new flow in scope is asked for |
|---|---|
| `off` | Nothing: allowed outright. The filter starts in it, and is back in it when a mode ends. **Mode off** sets it at once |
| `allowOutright` | Nothing: allowed outright, as with `off`, but set for ten minutes like the others, so that the snapshots taken during question 13's "allow outright" row say it was in force. Question 13's "off" row is the filter turned off (rung 1 or 2), which no mode can be |
| `outbound16KiB`, `outbound256KiB`, `outbound1MiB` | Its outbound data, 16 KiB, 256 KiB or 1 MiB at a time |
| `both256KiB` | Its data both ways, 256 KiB at a time |
| `firstBytes` | Only a TCP flow to port 443 or to the lab's port: its first outbound chunk, up to 16 KiB, counted by its length and three of its bytes, then the rest of the flow allowed (piece E2; below, "The first-bytes mode") |
| `statisticsLow`, `statisticsMedium`, `statisticsHigh` | Nothing: allowed outright. The system is asked to report how many bytes the flow has carried while it is open, about every 5 seconds, every second or twice a second (piece E3; below, "Statistics modes") |
| `firstBytesStatistics` | What `firstBytes` asks, of the same TCP flows; and of every flow in scope, reports about every second, asked for with the new flow's verdict and again with the answer that allows the rest of a watched flow (piece E3) |
| `firstBytesStatisticsAtStart` | The same, but the reports are asked for with the new flow's verdict alone (piece E3) |

**The scope** (ruling D4: the lab port first, then all flows). `labPort`, the host's default, takes only flows whose remote port is the lab's (47101, `PortClass.lab`): the lab tool's client side, as `s1-lab rr` and `loopback` make it. Those run over loopback, so they reach the filter only with the loopback rules on (the default; below). `allFlows` takes every new flow on the Mac: use it only after the lab port has shown no timeouts. `firstBytes` takes only TCP flows to port 443 or to the lab's port within its scope: with `labPort`, the default, the lab's TCP flows alone, so that it too is tried on the lab port first; with `allFlows`, those and every TCP flow to port 443. In the two modes that also ask for reports, that limit is on whose first chunk is shown; the reports are asked for of every flow in the scope.

**Ten minutes, then off by itself** (ruling L-4). A mode is in force from the moment the filter sets it for ten minutes on the continuous clock, which counts time asleep, and at no other time; then the filter asks for no data again, with no word from the host. Setting a mode again starts its ten minutes again. The mode is held in the filter's memory only: a filter that starts again (a crash, a replacement, a restart of the Mac) starts with none, and the filter's start and its stop both end it, so that a stop and a start of the same provider keep none of its time either, and a mode set on the provider between the two (by a host connected before the stop) does not outlive the start. A flow that began in a mode is called again at its next chunk in each direction the mode watched, even after the mode ended, and the mode in force at that chunk answers it: passed with that mode's next peek if that mode watches every chunk of that direction of flows of the flow's port and transport (the flow stays watched), and otherwise passed with the rest of the flow allowed. So after a mode ends, a flow it watched is called once more in each direction it watched, unless a mode set since watches that direction of such flows. A flow the first-bytes mode watched is the exception: its first outbound chunk is counted and answered by allowing the rest, whatever mode is in force. A flow that found the flow table full carries no mark, so its first chunk is neither read nor counted, and is answered by allowing the rest as any chunk of a flow the table does not hold.

**What the filter does in a mode.** A new flow in scope gets the data verdict of the mode's plan (`DataVerdicts.newFlow`). Each data callback reads the flow's identifier and hands the chunk to `DataCallbacks.record` (`Shared/DataCallbacks.swift`), where the chunk stops; that takes the `modes` lock and then the `state` lock once, for one lookup in the flow table (two when the answer asks for reports of the flow, which the table notes) and its counts; and the callback answers through `Filter/DataVerdicts.swift`, which is given the chunk's length and never the chunk: every byte shown passed with the next 16 KiB, 256 KiB or 1 MiB asked for, while the mode still watches every chunk of that direction of flows to that port, or else the rest of the flow allowed. A chunk is counted by its length; its bytes are read only when the table says it is the first outbound chunk of a flow the first-bytes mode watched (below). The complete callbacks allow the rest. A flow the table does not hold (it found the table full) is allowed with the rest of its data. The filter's own code in a callback allocates nothing; the system's verdict object, and the bridging of each chunk to `Data` before the callback runs, do (below).

**Flows that are not TCP or UDP.** Under `allFlows`, a flow of another protocol can be watched too. For such a flow the header says each chunk starts with a 4-byte attribute field (`NEFilterDataAttribute`), so its counted bytes include those 4 bytes a chunk. Under `labPort` no such flow is watched: it has no port that is the lab's.

**The loopback rules** (ruling L-5, question 11). **Loopback rules on** and **Loopback rules off** apply the filter's settings again, with the two loopback rules or with the default action alone. The filter starts with them on, as in part 1, and starts with them on again after any restart. The answer and its error code are in `settings` and `settingsErrorCode`; `settingsChanges` counts the requests the system answered. The system completes each request later: two in flight can complete in either order, and `settings` shows whichever completed last. So the host sends one at a time (its two buttons are disabled from a request until its reply, or until 15 seconds pass with none: then they work again, the line beside them says that no answer came until the next snapshot or request, and the event list shows `loopbackRulesNoReply`; a reply that comes later is recorded as usual), and its line beside them shows the last snapshot's `settings`, never its own last request: take a snapshot after each switch.

**Verify on the test Mac**, before anything relies on a data mode:

- **Dt1, whether a large peek stalls a flow that waits for a reply.** The header says only that the peek is what the filter needs to see in its next call (`NEFilterDataProvider.h`). If the system waits until it has a whole peek before it shows the filter a chunk, a request smaller than the peek is held back for bytes that never come, and the flow stalls. `s1-lab rr` on the lab port, under `outbound1MiB` and `both256KiB`, counts the timeouts.
- **What the bytes passed count from.** The helper passes the length of the chunk shown, on the reading that it counts from where the last pass ended, the start of the chunk shown (`readBytesStartOffset`), not from the start of the flow. The header does not decide it. If that reading is wrong, a watched flow stalls from its second chunk. How the run tells them apart: `rr` makes 50 round trips a connection, each under a fixed deadline. The first passing and the second timing out means the value is an offset from the flow's start; the first timing out means Dt1, above.
- **UDP.** A mode watches UDP flows in its scope too (the lab's `loopback` echoes datagrams to the lab's port). How the system shows datagrams to a data filter, and whether a peek larger than a datagram holds one back, is not documented: `loopback`'s echoes and their timeouts say.
- **A zero-length chunk**, such as an empty datagram: whether the system shows one to the filter, and what it does with the answer, which passes 0 bytes and asks for the next peek.
- **Whether allowing the rest of a flow in one direction ends the other.** The complete callbacks, and a chunk a mode no longer watches, answer `.allow()`; whether that also ends the watching of the other direction of a `both256KiB` flow is not documented. Either way no byte is held by the filter's answer.
- **Whether settings may be applied again while the filter runs**, from its work queue: the header gives no rule. A refusal shows as `settings` `changeRefused`, with its error code.
- **Whether the system reuses a provider across a stop and a start, and what a request does on a stopped one.** A stop and a start each end any mode either way. The listener is invalidated at a stop, but connections it had accepted survive `listener.invalidate()`, so a host connected before the stop can still send `setLoopbackRules`, which then calls `apply` on a stopped provider, and `setMode`, which sets a mode on it. What the system does with the first is not known, and no code handles that case: the answer, if one comes, is in `settings`. The second is held in memory only, and the provider's start ends it, so a mode set between a stop and a start does not outlive the start; whether the stopped provider is shown any data meanwhile is not known.
- **What the system does with watched flows when the filter crashes, restarts or is turned off in mid-flow**: whether a flow it was showing to the filter goes on unwatched, waits, or ends. It is not documented.
- **What a chunk costs before the filter's own code.** The filter's own code in a callback allocates nothing, but the system's verdict object does, and Foundation's bridging of each chunk to `Data`, before the callback runs, allocates and may copy the chunk. `dataCallbackNs` times the filter's own work from the callback's start to its counts; the cost to throughput is question 13's figures, with the extension's CPU (`usage`).

If a flow seems held: **Mode off** in the host's window, so that no new flow is watched; if the host cannot reach the filter, or the Mac's network seems held, rung 2 of the escape ladder. A mode ends by itself within ten minutes, but that only reaches a flow already watched at its next chunk: a flow the system is holding back for a peek may stay held until it ends or times out (**Verify**), which is why the lab port comes first.

## First bytes, DNS counts, the lab port's rows and the `chrome` bucket's programs (part 2, piece E2)

**The first-bytes mode** (`firstBytes`; rulings Dt2 and L7). Each new TCP flow to port 443 or to the lab's port, within the mode's scope, is asked to show the filter its first outbound chunk, up to 16 KiB; no other flow, no inbound data and no later chunk. With `labPort`, the host's default scope, that is the lab's TCP flows alone (an `rr` request, for one, which is not TLS and is counted as such); with `allFlows`, those and every TCP flow to port 443. Of that chunk a head is made (`ChunkHead`, in `Shared/DataCallbacks.swift`): its length, and a copy of its first five bytes, or as many as it has, taken with `Data`'s own bounds-checked indexing. The head, and never the chunk, is handed to the reading, `FirstChunk.of` (`Shared/FirstChunk.swift`), a small pure function the tests drive without a filter: byte 0 (is it 0x16, a TLS handshake record), and only behind it, once the chunk's length is checked, bytes 3 and 4 (the record's length). Bytes 1 and 2 are in the head and are not looked at; no byte past 4 is copied or read, and nothing is parsed. No byte is kept, logged or sent: only counts by bucket leave it, with the sums and largest values of the lengths (`firstBytes` in the report). The chunk is then answered by allowing the rest of the flow, so the flow is watched for that one chunk. The table marks a flow watched for its first chunk, and the lookup that counts the chunk takes the mark, so a flow's first chunk is counted once; the bytes of any other chunk, of any flow, are not read.

**Verify** before the first-bytes mode is used on all flows: it asks for a 16 KiB peek, and a TLS client sends a ClientHello shorter than that, then waits for the server. If the system waits for a whole peek before it shows a chunk (Dt1), every new HTTPS flow started while the mode is in force stalls, and a flow that stalled stays stalled after the mode ends, until it ends or times out. And its one answer, allowing the rest of the flow at a chunk the system is still holding for the peek, is not known to pass that chunk: `NEFilterDataProvider.h` says only that the verdict allows the flow. If it does not, every HTTPS flow loses its ClientHello. So run it on the lab port first: `rr` under `outbound16KiB` with `labPort` (Dt1: no timeouts), then `rr` under `firstBytes` with `labPort`, where the same 16 KiB peek holds each connection's first request and the filter answers it by allowing the rest (no timeouts shows that the held chunk passes). Only then use it with `allFlows`, and keep rung 2 ready. Also not known: whether the system shows the first chunk as one TCP segment or as much as has come up to the peek (`firstBytes[].wholeRecord` against `handshakes` says how often a whole record was in it). All of this holds for the two statistics modes that read first bytes too: they ask for the same peek and give the same answer.

**DNS counts** (ruling D5). For every flow to port 53 or 853, the inbound chunks the data callbacks were shown and their bytes, by the bucket the flow-time cache gave the flow (`dnsInboundByBucket`). Counts only: no byte of such a flow is read, only each chunk's length. The callbacks are called only for flows a data mode watched in that direction, so these fill only under a mode that watches inbound data of such flows: today `both256KiB` with `allFlows`. The first-bytes mode does not.

**UDP to port 443** (QUIC). No byte is read. Each bucket counts its UDP flows by remote port class (`buckets[].udpPorts`), beside its flows of any transport (`buckets[].ports`): QUIC's share of a bucket's flows to port 443 is `udpPorts.https` over `ports.https`.

**The lab port's rows.** One row per flow to the lab's port (by its remote port, so the connecting side), in the order the flows began: family, transport, direction, whether its close was reported, and the bytes each way its close report gave (`labFlows`). The table holds 32 rows; a flow past that is counted in `labFlowsNotKept`. A reset empties it, so a scenario lists its own. Why: at a session on the test Mac the connecting side's byte counts were short by exactly one TCP transfer, and the report could not say whether that flow's close came without counts or after the snapshot. A row says which: closed with no bytes, or not closed yet. From format 5 it also says when the close came, and what the flow's statistics reports gave and when, all counted from the flow's start ("Statistics modes" below).

**The host's second snapshot.** Ten seconds after each snapshot asked for in its window arrives, the host asks for another and writes both into the report, in the order they came (`followUpSnapshotReceived`; a newer snapshot asked for in the window takes the place of a second one not yet taken). **Reset counters** is disabled until the second snapshot arrives, or until the host gives up on it 15 seconds after asking (`followUpSnapshotNoReply`), so that the second snapshot holds the same scenario as the first. A row that is not closed in the first snapshot and closed in the second had its close come after the first.

**The `chrome` bucket's programs.** At a session on the test Mac that bucket held 15 flows though Chrome was never opened. Its rule is one folder, `/Applications/Google Chrome.app/`, so a count per rule cannot tell the programs in it apart. A signing identifier is not in a flow on macOS (the SDK marks `NEFilterFlow.sourceAppIdentifier` unavailable there), and reading one would need a Security call about another process by its pid, a new kind of call for the filter. Each program in that folder is a file of its own, so the background reader takes the last component of the path it already reads and classifies, for that bucket alone: no other read and no system call. The report lists each name (`chromePrograms`), cut to 32 bytes, with every byte outside letters, digits, the space and `.` `_` `-` `(` `)` `+` `?` written as `?`, at most 16 names, with the bucket's flows and distinct processes counted under each since the last reset. It is the one text a report holds that is not a fixed case name, in that one place: the schema test refuses it anywhere else, and the host reads it back through the same limits. It is never logged.

## Statistics modes (part 2, piece E3)

The filter learns how many bytes a flow carried from the report of its close. A product that shows traffic as it happens needs the numbers earlier, and if a close can come without counts it needs another source for them. The system offers one: a verdict can ask for a report of the flow while it is open, at one of three rates (`statisticsReportFrequency`; about every 5 seconds, every second or twice a second, by the SDK's header). The five statistics modes ask for that, so that session 3 can measure what comes and what it costs.

**What a mode asks.** `statisticsLow`, `statisticsMedium` and `statisticsHigh` allow every flow of the scope outright, as `off` does, and ask for its reports at that rate; the filter sees none of its data. `firstBytesStatistics` is what the product would run: every flow of the scope is reported about every second, and the TCP flows to port 443 and to the lab's port show their first outbound chunk as in `firstBytes`. It asks twice, with the new flow's verdict and with the answer that allows the rest of a watched flow, because the two verdicts each have the property and nothing documented says which one counts. `firstBytesStatisticsAtStart` asks with the first alone. The two run one after the other tell which verdict must ask. Both read first bytes exactly as `firstBytes` does: where this file or the code speaks of a flow the first-bytes mode watched, it means any of the three.

**Where the rate is set.** The modes carry it as a value of the spike's own (`ReportRate`, in `Shared/ModeState.swift`: never, low, medium or high). `Filter/DataVerdicts.swift` alone turns it into the system's, and does so on every verdict the filter gives, "never" included: were the system to hand out one verdict object twice, a rate left on it would otherwise go on in flows no mode asked about. The check refuses the property anywhere else ("What the check is", above).

**What a report does.** `handle(_ report:)` counts it, under the `state` lock once: one lookup in the flow table, counts, and for a flow to the lab's port one row found among at most 32. It gives no verdict, and the flow does not wait for it (**Verify**: `newFlowNs` and `dataCallbackNs` beside `reportNs`, under `statisticsHigh` with `allFlows`, say whether the reports slow the other callbacks). What the filter keeps of a flow for it is fixed in size: a start time and two marks in the flow's slot of the table.

**Never "0 bytes" for "not known".** A close with no counts says nothing about what the flow carried. The report counts such closes apart (`reports.closedWithoutBytes`) and splits those of flows the table held in three: a statistics report had given counts before (`closedWithoutBytesAfterStatistics`), reports were asked for and none had come with counts (`closedWithoutBytesNoStatistics`), and none were asked for (`closedWithoutBytesNotAsked`). The product needs that split: in the first case it knows a lower bound, in the other two nothing.

**Verify on the test Mac**, before the product relies on any of it:

- Whether a flow that is allowed outright is reported at all while it is open, or only one whose data was watched.
- Which verdict must ask, for a flow whose data was watched: the new flow's, the one that allows the rest, or either (`firstBytesStatistics` against `firstBytesStatisticsAtStart`, on `labFlows[].statistics`).
- Whether a data verdict's rate needs `shouldReport`, which only the new flow's verdict has.
- Whether a report gives totals since the flow's start or since the last report: `labFlows[].statisticsBytesIn` and `statisticsBytesOut`, the last report's counts, against what the lab tool says it sent.
- The rates in practice: `labFlows[].statistics` over the time between `firstStatisticsNs` and `lastStatisticsNs`; and whether an idle flow is reported.
- Whether a report can come after the close (`labFlows[].statisticsAfterClose`), or without its flow (`reports.withoutFlow`).
- That what was asked stays asked: nothing takes a rate back, so a flow that began in a mode may be reported until it closes, also after the mode has ended. So after a statistics mode, `reports.statistics` may still rise; it must not for flows begun after it (`reports.statisticsNotAsked` stays at zero).

## How the host and the filter check each other

The filter listens on the Mach service its Info.plist names, `<team>.<prefix>.filter`, inside the app group `<team>.<prefix>` the two share. Each end holds the other to a code-signing requirement made from fixed text and two values it reads from its own signature, its team and its signing identifier (ruling L6):

```
anchor apple generic and identifier "<the other end's identifier>" and certificate leaf[subject.OU] = "<own team>"
```

The host sets it on its connection (`setCodeSigningRequirement`); the filter sets it on its listener (`setConnectionCodeSigningRequirement`), which refuses a peer that does not meet it before the filter sees the connection. Nothing of the peer goes into the requirement, and no team is written in the source. An unsigned or ad hoc build has no team, so it neither listens nor connects (the host records `peerCheckUnavailable`). Every call names the protocol's version, and the filter answers no other. The version is 2 from the data modes on: five calls (a snapshot, a reset, a scenario's mark, a data mode by its fixed names, the loopback rules on or off), every value a number, a Boolean or a fixed name; a call of version 1 is refused (the reply is `nil` or false, and nothing is done), so a host and a filter of the two parts do not talk.

## Building

### On any Mac: compile only

No Apple account, no signing, no keychain:

```
Scripts/spikes/s1-filter/build --compile-only
```

If Xcode is not the selected developer directory, put `DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer` in front. The script runs the watch-only check and shows the guard holding, runs the tests and prints how many ran in each run, builds the lab tool, runs the check again, generates the project, builds the Release configuration with signing turned off, runs the check once more, and answers yes or no to what the built app must be. It ends by saying that the app's binaries are signed ad hoc by the linker, with no team and no entitlement, so that they cannot be activated anywhere. They are not unsigned: the linker gives every program on Apple silicon an ad hoc signature, which holds no team and no entitlement of ours. Do not open the app it built.

In both modes, every tool the script runs is given a fixed set of variables that the script makes: `PATH`, `HOME`, `USER`, `LOGNAME`, `TMPDIR` and `DEVELOPER_DIR` when you have them set, a fixed language, and the product's two values. Nothing else in your shell reaches `xcodebuild`, which would otherwise read build settings from it: a file named in `XCODE_XCCONFIG_FILE`, left over from other work, wins over every other setting.

### On the development Mac: signed, for the test Mac (owner)

Do these in order. Nothing here loads the extension.

| # | Step | Gate |
|---|---|---|
| B1 | Copy `Config/Signing.local.xcconfig.example` to `Config/Signing.local.xcconfig` and fill in your team, your certificate and the names of the two Mac App Development profiles (the app's and the filter's). Set only the keys the example shows: the file feeds both targets' build settings, and `build` refuses to go on if it sets any other key (a flag, a header, a search path), reads another file or holds a line that is not a setting, with one sentence that names the line and the key, never a value. Git ignores the file | — |
| B2 | `Scripts/inspect-profile <file> --device <the development Mac's Provisioning UDID>` for each profile (System Information shows the identifier under Hardware; the script only compares it, never prints it). The line "lists the device you gave" must be no: the signed host must not run on the development Mac. Hand back its yes and no lines (AG-2), never the identifier | Hand back |
| B3 | `Scripts/spikes/s1-filter/build --signed`. macOS asks whether codesign may use your key: **Allow** each time is safer than Always Allow. The build names no Mac as its destination (Xcode's Any Mac), so Xcode does not ask the profiles to list the Mac it is built on. Make them list the test Mac alone, so that the signed host cannot be run on the development Mac (`CLAUDE.md` hard rule 1) | Keychain |
| B4 | Copy `.build/s1/out/s1-host-<version>.zip`, `.build/s1/out/s1-lab-<version>.zip` and `.build/s1/out/SHA256SUMS` to a USB drive. Not AirDrop or a download, which mark the app as quarantined | — |

Every answer the build prints must be yes; the script fails on any no and packs nothing. Among them:

- **The signatures verify.** The extension's, the host's and the lab tool's, each checked with `codesign --verify --strict` on its own path, with codesign's exit status as the answer. The extension has an answer of its own because a verification of the host, even a deep one, passes when the extension inside it has no signature, or was changed after it was signed.
- **The entitlements are the expected ones, and no other.** The whole set the extension holds, and the whole set the host holds, is compared with what each must have, so a key nobody expected is a no, whatever it is. Under a no, one line for each entitlement that is wrong says which it is, by a fixed word of the script's, and whether it is missing, must not be there or has another value than it must; never the value. One the script has no word for is said to be that, and its name is in the log alone. Signing with a profile may add two identifiers, the application's and the team's; each is accepted only with the program's own values (**Verify**, at the first signed build with this script, whether Xcode adds them to these two: step 3.0 of session 3 says how to look, and the accepted set is then made exact).
- **No debugging entitlement.** Xcode adds `com.apple.security.get-task-allow`, which lets a debugger take hold of a program, to every app that is signed and not archived. The build turns that off, and one answer names it.

Before a signed build the script empties the folder it builds into, `.build/s1/DerivedData-signed`, so that nothing an earlier build left there is linked or packed. In signed mode the script prints only its own fixed lines: the headings, the yes and no answers, the lines about a wrong entitlement, one fixed sentence naming the step if something fails, and the path of its log. It never prints a word that a tool said, so no team, certificate name or number, profile name or home folder can reach your screen. **Hand back those lines, never the log.** The log, in `.build/s1/logs/`, holds what the tools said. It is redacted as a second layer, which cannot know every name, so treat it as private: do not paste it, attach it or hand it back. Xcode's own logs, in `.build/s1/DerivedData-signed/Logs/`, say the same things; that folder and its logs are made readable by you alone after every build, whether it worked or not. Every tool the script runs has no input and no terminal to write to, so none can print to your screen. Ctrl-C (or closing the window) ends the script with one line, `FAILED: interrupted`, and ends the tools it started, with no traceback and no path.

## The lab tool, `s1-lab` (test Mac)

`s1-lab` makes known traffic, so that a snapshot taken after it can be read against what was sent. It is a command-line program, built by the package (`Lab/`) for release and packed by the signed build as `s1-lab-<version>.zip`, beside the app, with its sum in the same `SHA256SUMS`. It is never signed with your team: the linker signs it ad hoc, the build answers yes or no to that, and it is the unsigned client the filter's listener must refuse (ruling L-2). Each subcommand prints one report, `LabReport` in `Lab/LabReport.swift`, as one line of JSON on standard output: numbers, Booleans and fixed names only, held to that by the same kind of schema test as the filter's report. No host name, address, path, service name or text of another program leaves it. Exit status: 0 when the subcommand ran to its end (connections that failed are measurements, not failures), 1 when it could not start (the lab's port taken, no extension in the app), 2 for a usage error, which runs nothing.

**Every destination is fixed** in one place, `LabFixed` in `Shared/FlowFacts.swift`: the three reserved names `example.com`, `example.net` and `example.org` (RFC 2606) on port 443, and one public resolver, Cloudflare's 1.1.1.1, for the encrypted-name case only: `https://cloudflare-dns.com/dns-query` (developers.cloudflare.com/1.1.1.1/encryption/dns-over-https/make-api-requests/) at 1.1.1.1, 1.0.0.1, 2606:4700:4700::1111 and 2606:4700:4700::1001 (developers.cloudflare.com/1.1.1.1/ip-addresses/). Confirm at the session that the test Mac's network may reach them (ruling L8). Everything else stays on the Mac, on 127.0.0.1 and ::1 at the lab's port, 47101; the lab binds no other address. `nq` runs macOS's own `networkQuality`, which reaches Apple's measurement servers by its own choice.

| Subcommand | What it does | Bounds | What it reports |
|---|---|---|---|
| `names` (Q9) | Three TCP connections to port 443, each closed once made, with nothing sent: `example.com` by name with `NWConnection` (the system resolver); `example.net` looked up with `getaddrinfo`, then a BSD socket to the first address; `example.org` by name with an encrypted resolver required (`NWParameters.PrivacyContext`), Cloudflare's as the fallback | 10 s each | for each, `ready`, `failed`, `timedOut` or `notResolved`, the time, how many addresses the lookup gave (up to 16), an error number |
| `loopback` (Q11, Q12) | TCP: 8 MiB out, then 1 MiB back; UDP: 512 datagrams of 1,024 bytes, each echoed before the next. Over IPv4, then IPv6, to the lab's port | 30 s a transfer, 500 ms an echo | for each, the bytes planned, sent and received both ways, the echoes, the time, the rate |
| `burst [--remote] [--seconds N]` | Short TCP connections at a fixed rate, each closed once made: 50 a second to the lab's own server, or with `--remote` 2 a second to `example.com` | N seconds, 1 to 300 (30 if not given); 2 s a connection (5 s remote); at most 256 open | per second of the plan: started, succeeded, failed, timed out, the longest; a latency histogram |
| `hold [--remote] [--seconds N]` (session 3) | Keeps connections open. Without `--remote`: 16 TCP connections to the lab's port, made one after the other, so that their order in the report is the order of the filter's rows (`labFlows`). Of the sixteen, eight are over IPv4 and eight over IPv6; eight send 1,024 bytes each way every 100 ms, and eight stay idle between a first and a last exchange; in eight the client's end closes first, in eight the server's, and the other end closes 100 ms after it saw that. With `--remote`: one TLS connection to `example.com`, with one `HEAD /` request every 5 seconds that says nothing but the host's name | N seconds, 5 to 300 (30 if not given); 10 s to connect; 30 s an exchange, and two such waits can follow each other at the end, so a run ends within N + 75 seconds | per connection: `lived`, `closedByPeer`, `stalled`, `failed` or `notConnected`, an error number when there was one; exchanges planned and made; the longest exchange and when it began; the longest gap; the bytes at each end (for `--remote`, the lab's end alone, inside TLS); how long it was open; whether the second end saw the first one's close |
| `rr` (Dt1) | Request and reply round trips on one TCP connection to the lab's port, 50 each of 64 B, 1 KiB, 16 KiB and 256 KiB | 2 s a round trip; the first timeout ends its series | per size: completed, timed out, not run, a latency histogram |
| `spawn [--count N]` (F1) | Starts N copies of itself, one after the other, each of which makes one connection to the lab's port, sends one byte and ends | N from 1 to 500 (50 if not given); 10 s a child, then it is ended | how the children ended, the connections the lab's server took, a histogram of the children's lives |
| `nq [--runs N]` (Q13) | Runs `/usr/bin/networkQuality -c` N times, one after the other, with that fixed argument and no shell | N from 1 to 10 (5 if not given); 90 s and 64 KiB of output a run | per run: how it ended, and the numbers of eight keys (`dl_throughput`, `ul_throughput`, `responsiveness`, `dl_responsiveness`, `ul_responsiveness`, `base_rtt`, `dl_flows`, `ul_flows`) in thousandths; the other keys only counted, never kept, since some hold text (a server's name, the interface, dates) |
| `xpc-probe --app <path>` (Q20) | Reads the Mach service's name from the one system extension's Info.plist inside the app given, connects to it with no code-signing requirement, and asks for a snapshot | 10 s | `refused`, `accepted` or `noAnswer` only; the name it read is never printed or kept |

**Reading `hold`.** `lived` means that the connection made its last exchange, at the end of the run. A connection that waited and then went on also lived: its longest exchange says how long it waited, and `longestExchangeAtMs`, counted from `began`, says when. Exchanges that came due while it waited are left out, not made up for, so `exchangesMade` is then below `exchangesPlanned`. An idle connection shows only at its last exchange that it could not carry data, but a close or an error on it is seen when it comes, except on the remote connection, where it is seen at the next request. The remote server may close the connection for reasons of its own, so run `hold --remote` once with nothing done to the filter, and compare only with that.

**On the test Mac.** Check and extract the archive as the app's (session 1, steps 1 and 2): `ditto -x -k s1-lab-<version>.zip ~/S1-lab`. The archive holds the tool at its top, with no folder, so the tool is at `~/S1-lab/s1-lab`. (An archive that `build` packed before 23 December 2026 holds it in a folder, `Release`, as session 2a found.) Beside the tool the archive lists `._s1-lab`: that is macOS's own `com.apple.provenance` attribute, which `ditto` puts back on the file, and it is not a quarantine mark. Run it from Terminal, writing each report to a file in your results folder, for example `~/S1-lab/s1-lab loopback > ~/S1-results/session-2a/lab-loopback.json`. Treat each subcommand as a scenario of its own, as "What session 2 measures for F1" says: **Reset counters**, choose the scenario, **Start**, run the one subcommand, wait two seconds, **Take snapshot**, **End**; never two at once, so that each snapshot holds one subcommand's flows, unless a step says so. `loopback`, `burst`, `hold`, `rr` and `spawn` can never run together: each takes the lab's port, and the second ends with `setupFailed`. `burst --remote` and `hold --remote` take no port and can run beside any of them. The host names three of them (`labNames`, `labLoopback`, `networkQuality`) and the stress scenarios `burst` and `hold` run under (`crash`, `hang`, `replace`); `rr`, `spawn`, `xpc-probe` and a `hold` outside the stress scenarios have no scenario of their own yet, so start no scenario for them (do not press **Start** or **End**; the host's scenario pop-up has no `none` entry, and a snapshot taken with none running reads `none`) and write down in `notes.txt` which one ran. For `xpc-probe`, give the installed app: `~/S1-lab/s1-lab xpc-probe --app "/Applications/16x Sight.app"`; expected, `refused`. Hand back the report files: they hold numbers and fixed names only.

**Verify**, on the test Mac: the keys `networkQuality -c` prints on macOS 27 (a kept key it does not print is reported as not present; a key it renamed is only counted); which process makes the encrypted lookup of `example.org`, the lab or the system's resolver (session 2.3); and whether the filter sees the `example.net` socket's flow with a name at all.

What no test holds: the lab's flows to the three names, to the resolver and to Apple's servers, and `networkQuality` itself, are never made on the development Mac (the tests stay on the loopback interface and run no other program), so their outcomes are first seen in session 2, and `hold --remote`'s, whose tests run against a server of their own with no TLS, in session 3; the copies `spawn` starts are tested only through a stand-in runner, and the timeout path of the program runner (ending a child that overran) is untested; and `xpc-probe` is tested only against a service that does not exist, so its `accepted` answer has never been seen.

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

**8. The escape drill, rungs 1 to 4 (question 27).** Rungs 2 and 3 go through System Settings, so they are the owner's own steps, and so is any approval or password. Time each rung, from the click to the network working without the filter:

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

**Before the session, on the development Mac:** make a new signed build from `main` (`build --signed`, steps B3 and B4 above; B1 and B2 stand while the profiles are unchanged). The host, the filter and the lab tool are built together and installed together: a host and a filter of different report formats cannot read each other.

**Before the session, on the test Mac:** write down the macOS version and build number again (`sw_vers`); confirm, yes or no, that its network may reach `example.com`, `example.net` and `example.org` on port 443 and Cloudflare's resolver (ruling L8); and note any program that runs from a network share or a file system in user space while the filter is on.

**2a.1 Check and extract.** `shasum -a 256 -c SHA256SUMS`: `OK` for both archives. Extract the app as in session 1, step 2, with the same quarantine check. Then the lab tool: `mkdir -p ~/S1-results/session-2a && ditto -x -k s1-lab-<version>.zip ~/S1-lab`, and `xattr -p com.apple.quarantine ~/S1-lab/s1-lab`, which should print `No such xattr`. If anything else is printed, stop; do not remove the attribute.

**2a.2 Install the new build over the old one (question 16, in part).** Quit the host if it is open. In Finder, drag the new app from `~/Downloads/S1` into `/Applications` and choose **Replace**, so that there is one copy on the Mac. **Verify:** what macOS 27 does at this point is not known. If it says the app holds a system extension that will be removed, write down the wording and what you chose; either outcome is a result. Open the app from `/Applications` and click **Activate**. Expected: `activationRequested`, then `activationReplacing` with two numbers (the build in place, then the new one), then `activationCompleted`. Write down whether macOS asked for approval or a password again. If the list shows `activationNeedsApproval` instead, approve it as in session 1, step 5, and write that down. Any `activationFailed`: stop, write down the code, and go no further.

**2a.3 Turn the filter on and talk to it.** Click **Enable filter**, and write down whether macOS asked again. The status reads Enabled; open a web page to check the network works. Click **Take snapshot**. Expected: `snapshotReceived`. If it fails, the filter in place may still be the old one: write down the event, then **Deactivate**, **Activate** and **Enable filter** (rung 4 and back, as in session 1, step 8; here a listed step, under the session's yes, while an approval or a password, if macOS asks for one, is the owner's), note that the replacement needed it, and take the snapshot again. If it still fails, go to step 2a.13 and stop there.

**2a.4 to 2a.12, the scenarios.** One at a time, each in this order: **Reset counters**, choose the scenario, **Start**, do the one thing its row says, wait two seconds, **Take snapshot**, **End**. Never two at once, so that each snapshot holds one scenario's flows. Run the lab from Terminal; each command below keeps its report in the results folder. Where a row's scenario is `none`, start no scenario: do not press **Start** or **End** (the host's scenario pop-up has no `none` entry; a snapshot taken with none running reads `none`). Where two rows use the same scenario, or the scenario is `none`, write down in `notes.txt` which one ran, and the order.

| Step | Scenario | What to do | What it answers |
|---|---|---|---|
| 2a.4 | `safari` | As in session 1: apple.com, wikipedia.org and example.com in Safari, then quit Safari. Press **Reset counters** just before the pages are opened, since the counters run from the reset. The agent on the test Mac may open the pages and quit Safari itself | F2: whether Safari's page flows now land in the `webKit` bucket |
| 2a.5 | `commandLine` | Only `curl -sS -o /dev/null https://example.com/` | F1: a short-lived program, identified or gone before the read |
| 2a.6 | `commandLine` | Only `git ls-remote https://github.com/swiftlang/swift.git HEAD` | F1 |
| 2a.7 | `dscacheutil` | `dscacheutil -q host -a name example.com` | F1 |
| 2a.8 | `networkQuality` | `~/S1-lab/s1-lab nq --runs 2 > ~/S1-results/session-2a/lab-nq.json` | F1, and the figures with no data mode that session 2b compares its own with (question 13) |
| 2a.9 | `none` | `~/S1-lab/s1-lab spawn > ~/S1-results/session-2a/lab-spawn.json` | F1: 50 processes that each live for one connection |
| 2a.10 | `labNames` | `~/S1-lab/s1-lab names > ~/S1-results/session-2a/lab-names.json` | Question 9: which of the three ways of naming a host reach the filter with a name, and which process makes the encrypted lookup |
| 2a.11 | `labLoopback` | `~/S1-lab/s1-lab loopback > ~/S1-results/session-2a/lab-loopback.json` | Questions 11 and 12: loopback flows seen with the rules on, and byte counts against sizes the lab knows |
| 2a.12 | `none` | `~/S1-lab/s1-lab xpc-probe --app "/Applications/16x Sight.app" > ~/S1-results/session-2a/lab-xpc-probe.json` | Question 20: expected `refused` |

The loopback rules are always on in this build (`settings` reads `loopbackRules`). The other half of question 11, the same transfer with the rules off, waits for session 2b, which brings the switch. If the lab prints nothing, or a step runs past its bound (the table of subcommands above gives each one), write that down and go on with the next row.

**2a.13 Save and stop.** Click **Save report**, then **Disable filter**, and open a web page to check the network works. Copy the host's report (`~/Library/Application Support/com.16xbrains.sight/S1/s1-report-<time>.json`) into the results folder. The filter stays off until the next session.

**Hand back** the folder, as "What to hand back" below says: the host's report, the lab's five reports, `notes.txt` (what happened at the replacement, the yes or no for the network, the order of the scenarios, anything odd), the macOS version and build number, and the lines the signed build printed, never its log.

**Where to read the answers.** The table "Where each question's answer is in a snapshot" names the fields. For this session:

- **F1:** `flowTime` (`hits`, `misses`, `queued`, `queueFull`) and, scenario by scenario, `queuedRead.byName[]`: `identified` and `gone` for `curl`, `git`, `dscacheutil` and `networkQuality`, the lab's copies under `other`, and `byName[notRead].gone`, the share gone before the read. The bar is `newFlowNs` and `newFlowWithMissNs` under 1 millisecond at the 99th percentile; read `pathReadNs` and `flowToReadNs` with their `maxNs`.
- **F2:** the `webKit` bucket's `flows` and `distinctProcesses`, and the `otherApple` bucket's `systemPath` counts.
- **Question 12:** `bytesInByPort` and `bytesOutByPort` at the lab's port, against the bytes in `lab-loopback.json`.
- **Question 16:** the host's `activationReplacing` event, and your note of what macOS asked.

## Session 2b (test Mac)

As from session 2a on, one yes from the owner at its start covers that session's listed steps that load, enable, replace or remove the filter, and its scenarios (`docs/decisions.md`, decision 88). In this session the filter steps are 2b.2 (enable the filter in place, replace it while enabled and, only if the new filter does not answer, deactivate, activate and enable it once) and 2b.14 (disable it). The scenarios are the rows 2b.3 to 2b.13, with the modes they set and the loopback rules' switch. The ladder as an escape is not among them: if the filter is faulty, the network is cut or the Mac misbehaves, every rung is the owner's own step, at the time.

Session 2b brings the data modes ("Data modes" above), the first-bytes mode and the counts of piece E2 (above), the loopback rules' switch and the host's second snapshot. The data modes go on the lab port first and on all flows only after the lab port has shown no timeouts (ruling D4). The filter is on for the session and off again at its end. Keep the escape ladder beside you, with rungs 1 and 2 ready, and write everything down in `notes.txt` as in session 1, in a folder of its own, for example `~/S1-results/session-2b/`.

**While a data mode is in force, stay within reach of the Mac.** Before stepping away, press **Mode off**; to leave for longer, end the session first with step 2b.14. A mode ends by itself after ten minutes, but a flow the system is holding for a peek may stay held after it (above).

**If the network is cut at any point:** the escape ladder's first rung, at the top of this file (**Disable filter**, then **Remove configuration**, in the host's window); if the host does not answer, rung 2; if the Mac does not respond at all, rung 6. Every rung is then the owner's own step, at the time: the session's yes does not cover it. Write down the step, the mode and the time. The session ends there: **Save report**, copy the report as in 2b.14, and stop.

**Before the session, on the development Mac:** make a new signed build from `main` (`build --signed`, steps B3 and B4 above; B1 and B2 stand while the profiles are unchanged). The host, the filter and the lab tool are built together and installed together: a host and a filter of different report formats cannot read each other, and this build's format is 4.

**Before the session, on the test Mac:** write down the macOS version and build number again (`sw_vers`); confirm, yes or no, that its network may reach `example.com`, `example.net` and `example.org` on port 443 and Cloudflare's resolver (ruling L8); and note any program that runs from a network share or a file system in user space while the filter is on.

**2b.1 Check and extract.** As in session 2a, step 2a.1, with `~/S1-results/session-2b` as the results folder: `shasum -a 256 -c SHA256SUMS` (`OK` for both archives), the app extracted to `~/Downloads/S1` with the quarantine check, and the lab tool to `~/S1-lab` with its own (`xattr -p com.apple.quarantine ~/S1-lab/s1-lab` prints `No such xattr`). If anything else is printed, stop; do not remove the attribute.

**2b.2 Replace the build while the filter is enabled (question 16; R2).** Open the host in `/Applications` (session 2a's build), click **Enable filter**, and open a web page to check the network works. Quit the host. In Finder, drag the new app from `~/Downloads/S1` into `/Applications` and choose **Replace**, so that there is one copy on the Mac; write down anything macOS says, as in 2a.2. Open the app from `/Applications` and click **Activate**. Expected: `activationRequested`, then `activationReplacing` with two numbers (the build in place, then the new one), then `activationCompleted`. If `activationCompleted` has not come two minutes after **Activate**, write that down, open a web page, and go to step 2b.14; if the page does not load, the network is cut (above). Write down whether macOS asked for approval or a password again, and whether the filter stayed enabled across the replacement: the host's status reads Enabled, and a web page loads. Then **Take snapshot**: expected `snapshotReceived`, with `dataMode` `off`. If it fails twice, the filter in place may still be the old one, which this host cannot read: write down the event, then **Deactivate**, **Activate** and **Enable filter** (rung 4 and back, as in 2a.3: a listed step, under the session's yes; an approval or a password, if macOS asks for one, is the owner's), note that the replacement needed it, and take the snapshot again. If it still fails, go to step 2b.14 and stop there. Then, with no mode, `~/S1-lab/s1-lab rr > ~/S1-results/session-2b/lab-rr-after-replace.json` (bound: 7 minutes): expected, no timeouts. Any `activationFailed`: go to step 2b.14 and stop there.

**2b.3 to 2b.13, the modes and the scenarios.** One at a time, each in this order: **Reset counters**; choose the scenario and press **Start**, unless the row's scenario is `none`; set the row's mode, if it has one, with the **Mode** and **Scope** pop-ups and **Set mode** (the event list shows `modeSet`); do the one thing its row says; wait two seconds; **Take snapshot**; **End**, unless the scenario is `none`; then wait for the host's second snapshot (the event list shows `followUpSnapshotReceived` about ten seconds later, and **Reset counters** works again; at most 25 seconds) before the next row. The second snapshot reads `scenario: none` when it comes after **End**: it belongs to the row before. A mode lasts ten minutes, so press **Set mode** again just before each command of a row. Where a row's scenario is `none`, start no scenario, as in session 2a, and write down in `notes.txt` which one ran. A row's bound is how long to wait for its command before you write "ran past its bound" in `notes.txt` and go on with the next row; press **Mode off** before you do.

A timeout in a lab report is the finding a row looks for, not a failure of the session: press **Mode off**, write down the row and the mode, and follow what the row says about the rows after it.

| Step | Scenario | What to do | What it answers |
|---|---|---|---|
| 2b.3 | `none` | No mode (**Mode off**). `~/S1-lab/s1-lab rr > ~/S1-results/session-2b/lab-rr-off.json` (bound: 7 minutes). The baseline: no timeouts expected | Dt1: the round trips with no data verdict, which 2b.4 to 2b.7 are read against |
| 2b.4 | `none` | Mode `outbound16KiB`, scope `labPort`. `~/S1-lab/s1-lab rr > ~/S1-results/session-2b/lab-rr-outbound16KiB.json` (bound: 7 minutes). Expected: no timeouts. A timeout: **Mode off**, write it down, and do not run this mode on all flows (2b.8), nor 2b.7 and 2b.12 to 2b.13 | Dt1: whether a 16 KiB peek holds up a 64-byte request that waits for its reply; the added round-trip time against 2b.3 |
| 2b.5 | `none` | Mode `outbound1MiB`, scope `labPort`. `~/S1-lab/s1-lab rr > ~/S1-results/session-2b/lab-rr-outbound1MiB.json` (bound: 7 minutes). Expected: no timeouts. A timeout: **Mode off**, write it down, and do not run this mode on all flows | Dt1 at the largest peek; the added round-trip time |
| 2b.6 | `none` | Mode `both256KiB`, scope `labPort`. `~/S1-lab/s1-lab rr > ~/S1-results/session-2b/lab-rr-both256KiB.json` (bound: 7 minutes). Expected: no timeouts. A timeout: **Mode off**, write it down, and do not run this mode on all flows (2b.8 and 2b.9) | Dt1 with the replies watched too; the added round-trip time |
| 2b.7 | `none` | Mode `firstBytes`, scope `labPort`: only the lab's TCP flows, so each `rr` connection's first request is held for the 16 KiB peek and answered by allowing the rest. `~/S1-lab/s1-lab rr > ~/S1-results/session-2b/lab-rr-firstBytes.json` (bound: 7 minutes). Expected: no timeouts. Any timeout: **Mode off**, write it down, and skip 2b.12 and 2b.13 | Whether allowing the rest of a flow passes a chunk the system holds (the first-bytes mode's one answer); `firstBytes` in the `other` bucket's record, where the lab tool's flows fall: the requests are counted, as not TLS |
| 2b.8 | `networkQuality`, then `labLoopback` | Question 13's grid on all flows. For each of these modes, in this order, so that the outbound peek grows from one to the next: `allowOutright` (question 13's "allow outright" row, which asks for no data), then `outbound16KiB`, `both256KiB` and `outbound1MiB`, each only if its row above showed no timeout. With the mode and scope `allFlows`: under `networkQuality`, `~/S1-lab/s1-lab nq --runs 5 > ~/S1-results/session-2b/lab-nq-<mode>.json` (bound: 8 minutes); then, as a row of its own under `labLoopback`, `~/S1-lab/s1-lab loopback > ~/S1-results/session-2b/lab-loopback-<mode>.json` (bound: 11 minutes). Any timeout, or the Mac's network seeming slow or held: **Mode off**, write it down, and skip the modes left in this row, since each asks for a larger peek | Question 13 and R7: the cost of each data verdict on all flows, `nq`'s figures against session 2a's with no mode, and the extension's CPU (`usage`, which counts from the extension's start: read the difference from the row before) |
| 2b.9 | `chrome` | Only after `both256KiB`'s `loopback` in 2b.8 passed, its UDP echoes included: in `lab-loopback-both256KiB.json`, every transfer's `outcome` is `completed`, and each UDP transfer's `datagramsEchoed` equals its `datagramsPlanned`. Mode `both256KiB`, scope `allFlows`. As in session 1: apple.com, wikipedia.org and example.com in Chrome, then quit Chrome (bound: 5 minutes) | Question 10: the resolver's inbound DNS data; F3: Chrome's own DNS answers, if it makes any; the `chrome` bucket's programs |
| 2b.10 | `labLoopback` | **Mode off**. Click **Loopback rules off** and wait for `loopbackRulesSet` (or `loopbackRulesNoReply`, 15 seconds); **Take snapshot**: `settings` reads `withoutLoopbackRules`. If it does not, write that down and skip this row's `loopback` run. Then the row: `~/S1-lab/s1-lab loopback > ~/S1-results/session-2b/lab-loopback-rules-off.json` (bound: 11 minutes) | Question 11, the half session 2a left: the same transfer with the loopback rules off, against `lab-loopback.json` of session 2a |
| 2b.11 | `none` | Click **Loopback rules on** and wait for `loopbackRulesSet`; **Take snapshot**: `settings` reads `loopbackRules` (bound: 1 minute). If it does not (`loopbackRulesNoReply`, or `settings` still reads `withoutLoopbackRules`): write it down and open a web page. If the snapshot arrived and the page loads, go on to 2b.12: the rows left use no loopback flow, and the rules come back when the filter next starts. If not, go to step 2b.14 | Question 11: the rules back on |
| 2b.12 | `chrome` | Only if 2b.4 and 2b.7 showed no timeout, and 2b.8's `outbound16KiB` rows ran with no timeout and no stall: that is the same 16 KiB peek on all flows. Mode `firstBytes`, scope `allFlows`. As in session 1: apple.com, wikipedia.org and example.com in Chrome, then quit Chrome (bound: 5 minutes). If pages stall: **Mode off**, and write it down; if they still stall, the network is cut (above) | R4 and F3: the share of first chunks that start a TLS handshake, the lengths, and how often the whole record is in the first chunk, in Chrome's bucket; the `chrome` bucket's programs |
| 2b.13 | `safari` | Only if 2b.12 ran with no stall. Mode `firstBytes`, scope `allFlows`. apple.com, wikipedia.org and example.com in Safari, then quit Safari (bound: 5 minutes) | R4: the same for Safari's and WebKit's flows |

**2b.14 Save and stop.** Click **Mode off**, then **Save report**, then **Disable filter**, and open a web page to check the network works. Copy the host's report (`~/Library/Application Support/com.16xbrains.sight/S1/s1-report-<time>.json`) into the results folder. The filter stays off until the next session.

**Hand back** the folder, as "What to hand back" below says, reading `chromePrograms` in the host's report first: the host's report, the lab's reports, `notes.txt` (what happened at the replacement, whether the filter stayed enabled, every timeout with its row and mode, the order of the rows, anything odd), the macOS version and build number, and the lines the signed build printed, never its log.

**Where to read the answers.** The table "Where each question's answer is in a snapshot" names the fields. For this session:

- **Dt1 and the first-bytes answer:** the lab's `rr` reports (`roundTrips.series[]`, one per size: `completed`, `timedOut`, `notRun`, and the `latency` histogram) against `lab-rr-off.json`; in the snapshots, `data` (`newFlowsWatched`, `passedAll`, `allowedRest`, the bytes by port) and `dataCallbackNs` with its `maxNs`.
- **Question 13 and R7:** `nq`'s figures per mode against session 2a's `lab-nq.json`; `dataCallbackNs` in each row's snapshot, and `usage`'s growth from one row's snapshot to the next.
- **Question 10 and F3:** `dnsInboundByBucket` at the `mDNSResponder` and `chrome` places, and `buckets[].udpPorts`, in 2b.9's snapshot.
- **Question 11:** `settings` and `settingsChanges`, and `flows.addresses.loopback` in 2b.10's snapshot against 2b.8's.
- **Question 12:** `labFlows` in each `loopback` row's snapshot and in its second snapshot: a row closed in the second and not in the first had its close come late; a row closed with no bytes had its close come without counts.
- **R4:** `firstBytes` in 2b.12's and 2b.13's snapshots.
- **The `chrome` bucket:** `chromePrograms` in 2b.9's and 2b.12's snapshots.
- **Question 16:** the host's `activationReplacing` event, the status after it, and your note.

## Session 3 (test Mac)

Session 3 measures what reports of open flows give and cost ("Statistics modes" above), and what happens to connections when the filter is replaced, crashes, hangs and starts with the Mac. It ends by removing everything with rung 5. In this section "you" is the owner, and "the agent" is the coding agent on the test Mac. Keep the escape ladder beside you, printed or open on another device.

### What is asked of you

**About 30 minutes of your hands, in a session of about two hours.** Both are estimates: nobody has timed them. The rest of the time you stay within reach. Steps 3.6 to 3.9 follow one another, so you sit down once, for about 45 minutes.

| Step | What you do | Minutes |
|---|---|---|
| 3.0 | The signed build, its answers, and the drive to the test Mac | 8 |
| 3.1 | One yes, in chat on that Mac | 2 |
| 3.2 | An approval or a password | only if macOS asks |
| 3.6 | Crash the filter twice, each time with a line you type | 7 |
| 3.7 | Stop the filter for 20 seconds, with a line you type | 3 |
| 3.8 | Restart the Mac, wait two minutes, log in | 4 |
| 3.9 | Restart it again, log in, and look twice (about 3 more for each further restart, if the list still shows the filter) | 6 |
| 3.10 | Read each browser's signer from your old reports | optional, 5 |

Each of them has a paragraph below, headed **Yours:**, that says what it is, why it is yours and what waits on it.

### Who does what

The rule at the top of this file, applied to this session:

- **The agent**, under your one yes: every listed step that enables, replaces, disables or removes the filter in the ordinary way, every run, every mode, both browsers, and moving the app to the Trash at the end.
- **You:** every password, every approval, everything in System Settings, every restart and its login, the lines that crash or stop the filter, and the last look that nothing is left.
- **You, if the filter is faulty or the network is cut:** the escape ladder, the first rung included. The yes does not cover it. The agent stops, tells you the number it read, and touches nothing more in the host.

**If the agent goes silent, look at the Mac.** The agent needs the network too, so in a cut it cannot tell you. When it has not written for 12 minutes, which is longer than any one run, or for five minutes after a line of yours in 3.6 or 3.7, open a web page. If the page does not load, start the ladder at rung 1.

### The numbers that decide

The agent decides by a number, never by how things look. It saves these lines as `~/S1-results/session-3/numbers.sh` and reads them in at the start of each command (`. ~/S1-results/session-3/numbers.sh`):

```
OUT=~/S1-results/session-3/out
LAB=~/S1-lab/s1-lab
newest()    { ls -t ~/Library/Application\ Support/com.16xbrains.sight/S1/s1-report-*.json | head -1; }
snapshot()  { jq -c ".snapshots[-1] | $1" "$(newest)"; }
net()       { curl -sS -o /dev/null -w '%{http_code}\n' --max-time 20 https://example.com/; }
filterpid() { snapshot '.extensionPID'; }
badaction() { snapshot '.reports | [.actionOther - .statistics, 0] | max'; }
rows()      { snapshot '.labFlows | length'; }
reported()  { snapshot '[.labFlows[] | select(.statistics > 0)] | length'; }
notasked()  { snapshot '.reports.statisticsNotAsked'; }
silent()    { snapshot '.reports | [.closedWithoutBytes, .closedWithoutBytesAfterStatistics, .closedWithoutBytesNoStatistics, .closedWithoutBytesNotAsked]'; }
startedat() { snapshot '[.extensionStarted.continuousNs, (.firstFlow.continuousNs // 0)] | map(. / 1000000000 | floor)'; }
lived()     { jq '[.hold.connections[] | select(.outcome == "lived")] | length' "$OUT/$1"; }
outcomes()  { jq -c '[.hold.connections[].outcome] | group_by(.) | map({(.[0]): length}) | add' "$OUT/$1"; }
waited()    { jq '[.hold.connections[].longestExchangeNs] | max / 1000000 | floor' "$OUT/$1"; }
missed()    { jq '.burst | .failed + .timedOut + .notStarted + .unfinished' "$OUT/$1"; }
timeouts()  { jq '[.roundTrips.series[].timedOut] | add' "$OUT/$1"; }
notwhole()  { jq '[.loopback.transfers[] | select(.outcome != "completed")] | length' "$OUT/$1"; }
runsdone()  { jq '[.networkQuality.runs[] | select(.outcome == "completed")] | length' "$OUT/$1"; }
```

The host writes its report after every snapshot. So the numbers of the filter (`filterpid` to `startedat`) are read once the event list shows `followUpSnapshotReceived`, about ten seconds after **Take snapshot**: they are then the second snapshot's. When no snapshot came, they are an older one's, and are not read.

**The filter is faulty when one of these two numbers says so.** The agent then stops, and the ladder is yours:

- `net` does not print `200`, twice, 30 seconds apart, while the filter is on. If a mode is set, **Mode off** comes first, and then the two tries. (It may be the network itself. Rung 1 tells: if pages still do not load after it, it was not the filter.)
- `badaction` is not `0`: a report named an action the filter never gives. What the system writes as the action in a report of an open flow is not documented (**Verify**), so as many as there were of those are not held against the filter. `actionOther` in the host's report holds them all.

Whichever rung helps, the session then ends with rung 5 and what step 3.9 says about the list and the restarts, all of it yours. That holds after any removal, by whichever rung, and whatever the host reported.

Any other number that is not the expected one is a result: the agent writes it down and goes where the step says.

### Every wait has an end

| What is waited for | How long at most | When the time is up |
|---|---|---|
| `hold --seconds N` | N + 75 seconds | Write `ranPastItsBound`, close the Terminal window it runs in, go on. **Let it finish until then:** a `hold` that is interrupted leaves an empty file |
| `burst --seconds N` | N + 10 seconds | The same |
| `rr`; `nq --runs 5`; `loopback` | 7, 8 and 11 minutes | The same, after **Mode off** |
| **Take snapshot** | 15 seconds, and 25 more for the second one | Press it once more. If that fails too, go where the step says |
| **Set mode**, **Reset counters**, **Enable filter**, **Disable filter** | 30 seconds for the event | Press it once more, then `net`; then go to 3.9 |
| **Activate** | 2 minutes, counted again from your answer if macOS asks you something | Step 3.2 says |
| Three pages in a browser | 5 minutes | Quit the browser, write `ranPastItsBound`, **Mode off**, `net` |
| You | No limit | **Mode off** before asking you anything. With no mode the filter only allows and counts, so nothing is lost by waiting |
| A restart, up to the login window and after the login | 5 minutes each | The Mac does not respond: rung 6, yours |

### 3.0 The signed build and the drive (yours)

**Yours:** make this session's signed build on the development Mac, report its answers, and bring the drive to the test Mac. Why yours: the build signs with your key, and macOS asks you before it lets codesign use it. Waiting on it: the whole session. Session 2b's build has no statistics modes and its lab tool has no `hold`, and a host and a filter of different report formats cannot read each other, so all three are replaced together.

1. From `main`, steps B3 and B4 of "Building" above. B1 and B2 stand while the profiles are unchanged.
2. Report back the lines that end in `yes` or `no`, and nothing else it printed: not the name of its log, and never the log. If one says `no`, stop there: nothing was packed. Under a `no` about entitlements the script prints which one is wrong, in indented lines of its own fixed words; those may be reported too. Six answers are new since session 2b's build, and this is the first real signed product they look at (**Verify**):
   - "The extension's signature verifies, by the extension's own path"
   - "The host's signature verifies"
   - "Neither the host nor the extension carries the debugging entitlement"
   - "The host holds the entitlements it must have, and no other"
   - "The extension holds the entitlements it must have, and no other"
   - "The lab tool's ad hoc signature verifies"
3. **Verify:** does Xcode add a profile's two identifiers to the two programs? `build` accepts them present or absent, and once this is known it is changed to accept only what is true. These lines only read. They print two lists, the host's and then the extension's, of the names found and never a value; report both lists, an empty one included:

```
APP=".build/s1/DerivedData-signed/Build/Products/Release/16x Sight.app"
for P in "$APP" "$APP/Contents/Library/SystemExtensions/com.16xbrains.sight.filter.systemextension"; do
  codesign -d --entitlements - --xml "$P" 2>/dev/null | plutil -convert json -o - - |
    jq -c '[keys[] | select(. == "com.apple.application-identifier" or . == "com.apple.developer.team-identifier")]'
done
```

### 3.1 The yes, the check and the baseline (yours, then the agent's)

**Yours:** say yes once, in the agent's chat on the test Mac, to session 3's listed steps, and say whether this Mac's network may reach `example.com`, apple.com, wikipedia.org and Apple's measurement servers. Why yours: loading and replacing a filter is allowed by your yes alone, given once at a session's start (`docs/decisions.md`, decision 88). Waiting on it: everything the agent does, up to step 3.9. The yes does not cover the crashes and the hang (you type those yourself, at the time) or the escape ladder.

**The agent:**

1. Makes `~/S1-results/session-3/out`, then checks and extracts as in step 2b.1, with the same quarantine check: the app to `~/Downloads/S1`, the lab tool to `~/S1-lab`. Anything but `OK` for both archives and `No such xattr` for both programs: write `stopped`, and the session ends here, with the filter off as session 2b left it.
2. Saves `numbers.sh`, and writes down the macOS version and build number (`sw_vers`).
3. Runs `net`, with the filter off as session 2b left it. Not `200` twice, 30 seconds apart: this is the network and not the filter. Write `stopped`, and tell you.
4. The baseline, with nothing done to any filter: `$LAB hold --remote --seconds 90 > $OUT/lab-base-hold-remote.json`. `lived lab-base-hold-remote.json` decides how the remote runs below are read. `1`: the server keeps a connection that long, so one that ends later in this session ended for another reason. `0`: the server closes it by itself, so a later one that ended says nothing about the filter. The runs are made either way.

### 3.2 Replace the build while the filter is on (the agent's; yours if macOS asks)

**The agent:**

1. Opens the host that is in `/Applications` (session 2b's), clicks **Enable filter**, waits for `filterEnableSaved`, and runs `net`: `200`. Then quits the host.
2. Starts both runs at once, 300 seconds each, and goes on while they run: `$LAB hold --seconds 300 > $OUT/lab-replace-hold.json` and `$LAB hold --remote --seconds 300 > $OUT/lab-replace-hold-remote.json`.
3. In Finder, drags the new app from `~/Downloads/S1` into `/Applications` and chooses **Replace**. Opens it from there, chooses the scenario `replace`, **Start**, then **Activate**. Expected: `activationRequested`, `activationReplacing` with the two builds' numbers, `activationCompleted`. A `scenarioMarkFailed` or `connectionInterrupted` beside them is no fault: the filter in place was the old one, or was just leaving.
4. **Take snapshot** decides:
   - `snapshotReceived`: the new filter answers. Write `yes`, with `filterpid`.
   - It fails twice: the old filter may still be in place. **Deactivate**, **Activate**, **Enable filter** (the way round of step 2b.2), write `wentRound`, and take the snapshot again. If that fails twice too, go to 3.9. The old copy may stay in the system's list until the Mac restarts, whatever the host reported; the restarts of 3.8 and 3.9 and the look after them are for that too.
   - `activationFailed`, or no `activationCompleted` within its two minutes: write `no`, and run `net`. `200`: go to 3.9. Not `200`: the filter is faulty (above).
5. Lets both runs finish, 375 seconds at most from their start, then **End**. `outcomes`, `lived` and `waited` of both files: 16 and 1 lived means that open connections go through a replacement.

**Yours:** only if macOS asks for an approval or a password: give it, as in session 1, step 5, and tell the agent that it asked. Why yours: every approval in System Settings and every password is. Waiting on it: the replacement, and nothing else. The old filter should stay in place until you answer (**Verify**).

### 3.3 Reports of open flows, on the lab's port (the agent's)

**The agent:** one row at a time, in this order: **Reset counters**; the row's mode with scope `labPort`, **Set mode** (`modeSet`); its command; two seconds; **Take snapshot**; `followUpSnapshotReceived`. No scenario is started, since none fits: the order of the rows in the table of results says which ran.

| Row | Mode | Command |
|---|---|---|
| 3.3a | `allowOutright` | `$LAB hold --seconds 20 > $OUT/lab-hold-allowOutright.json` |
| 3.3b | `statisticsLow` | `$LAB hold --seconds 20 > $OUT/lab-hold-statisticsLow.json` |
| 3.3c | `statisticsMedium` | `$LAB hold --seconds 20 > $OUT/lab-hold-statisticsMedium.json` |
| 3.3d | `statisticsHigh` | `$LAB hold --seconds 20 > $OUT/lab-hold-statisticsHigh.json` |
| 3.3e | `firstBytesStatistics` | `$LAB hold --seconds 20 > $OUT/lab-hold-firstBytesStatistics.json` |
| 3.3f | `firstBytesStatisticsAtStart` | `$LAB hold --seconds 20 > $OUT/lab-hold-firstBytesStatisticsAtStart.json` |
| 3.3g | `statisticsHigh` | `$LAB rr > $OUT/lab-rr-statisticsHigh.json` |

What the numbers decide:

- `rows` after a `hold` must be `16`. If not: the same row once more, then go on with what it gave.
- `lived` below `16` in 3.3a to 3.3d: go on. These modes hold no data back, so this is a result about them.
- `lived` below `16` in 3.3e: **Mode off**, and leave out 3.3f, 3.4e and 3.5. The mode held a connection's first bytes, and must not do that to every program on the Mac.
- `reported` in 3.3b, 3.3c and 3.3d: if all three are `0`, leave out 3.4b and 3.4c. The other rows stay, since a flow that leaves the Mac may be treated differently from one that does not.
- `timeouts` in 3.3g: expected `0`. Any other number is a result.

### 3.4 The cost, on all flows (the agent's)

**The agent:** one row at a time, in this order: the row's mode with scope `allFlows`, **Set mode**; `net`; the scenario, **Start**; **Reset counters**; its command; two seconds; **Take snapshot**; **End**; `followUpSnapshotReceived`. `nq` runs under the scenario `networkQuality`, `loopback` under `labLoopback`, and each goes through the whole order on its own, since a mode lasts ten minutes from **Set mode**. If `net` does not print `200` after **Set mode**: **Mode off**, `net` again. `200`: write `skipped` for the row, leave out every row after it in this step and 3.5, and go to 3.6. Not `200`: the filter is faulty (above).

| Row | Mode | Commands |
|---|---|---|
| 3.4a | `allowOutright` | `$LAB nq --runs 5 > $OUT/lab-nq-allowOutright.json`, then `$LAB loopback > $OUT/lab-loopback-allowOutright.json` |
| 3.4b | `statisticsLow` | `$LAB nq --runs 5 > $OUT/lab-nq-statisticsLow.json` |
| 3.4c | `statisticsMedium` | `$LAB nq --runs 5 > $OUT/lab-nq-statisticsMedium.json` |
| 3.4d | `statisticsHigh` | `$LAB nq --runs 5 > $OUT/lab-nq-statisticsHigh.json`, then `$LAB loopback > $OUT/lab-loopback-statisticsHigh.json` |
| 3.4e | `firstBytesStatistics` | `$LAB nq --runs 5 > $OUT/lab-nq-firstBytesStatistics.json`, then `$LAB loopback > $OUT/lab-loopback-firstBytesStatistics.json` |

What the numbers decide: `runsdone` of an `nq` is `5` and `notwhole` of a `loopback` is `0` where all went well. In 3.4e, any other number: **Mode off**, and leave out 3.5. In the rows before it, write it down and go on. After every row, `badaction` is `0` (if not, the filter is faulty) and `notasked` is written down.

### 3.5 Safari and Chrome (the agent's)

**The agent:** `firstBytesStatistics` with scope `allFlows` is what the product would run. For Safari, then for Chrome: **Set mode**; `net`, with the rule of 3.4; the scenario `safari` or `chrome`, **Start**; **Reset counters**; apple.com, wikipedia.org and example.com, then quit the browser; two seconds; **Take snapshot**; **End**; `followUpSnapshotReceived`. Nothing personal is opened. Then **Mode off**.

`silent` says what this step is for: how many flows closed without counts, and of those how many had given counts before in a report (a lower bound is known), had been asked about and gave none, or had not been asked about.

### 3.6 Crash the filter, twice (yours, with the agent)

**The agent**, before each crash: **Mode off**; scenario `crash`, **Start**; **Reset counters**; **Take snapshot**; tells you `filterpid`. When you say you are ready, it starts the runs of that crash together, in the background, and says so at once:

| Crash | Runs, all started together |
|---|---|
| First | `$LAB burst --seconds 90 > $OUT/lab-crash1-burst.json`, `$LAB burst --remote --seconds 90 > $OUT/lab-crash1-burst-remote.json`, `$LAB hold --remote --seconds 90 > $OUT/lab-crash1-hold-remote.json` |
| Second | `$LAB hold --seconds 90 > $OUT/lab-crash2-hold.json`, `$LAB hold --remote --seconds 90 > $OUT/lab-crash2-hold-remote.json`, `$LAB burst --remote --seconds 90 > $OUT/lab-crash2-burst-remote.json` |

The two sets differ because `burst` and `hold` without `--remote` take the same port, so they cannot run together.

**Yours:** crash the filter with one line, and once more when the agent says so. Why yours: it needs your password, and it is meant to cut the network for a moment, which no yes given earlier covers; typing the line is your yes. Waiting on it: what a crash does to open and to new connections, and the agent's runs, which end by themselves within three minutes.

1. Open a Terminal window of your own, not the agent's. `sudo -v`, and your password: the line that matters then runs without asking.
2. Check the number the agent gave you: `ps -p <number> -o comm=` prints one path, which must end in `com.16xbrains.sight.filter`. If it prints anything else, or nothing, stop and tell the agent, which takes a new snapshot.
3. Type `sudo kill -KILL <number>` and **do not press Return yet**. Tell the agent that you are ready.
4. When the agent says that the runs have started, count slowly to 20, then press Return. If Terminal prints `Operation not permitted`, tell the agent: that is an answer too, and nothing else is tried.
5. For the second crash the number is a new one: `sudo -v` again, then 2 to 4 with the new number.
6. If the agent has not written five minutes after you pressed Return, open a web page. If it does not load, the ladder, from rung 1.

**The agent**, after each crash: lets the three runs finish (165 seconds at most from their start), then **End**, `net`, and **Take snapshot**. The first press may give `snapshotFailed`, since the host's connection ended with the old filter; it presses up to three times, ten seconds apart. Then:

| `net` | `filterpid` | What it says | Next |
|---|---|---|---|
| `200` | a new number | The system started the filter again | Go on |
| `200` | the same number, in a snapshot that came after the runs | There was no crash. You saw `Operation not permitted`: write `refused`. Otherwise the line came too late | `refused`: go to 3.8. Otherwise the same crash once more, then go on |
| `200` | three snapshots failed | The system did not start it again, and lets connections through without it | Write `notStarted`, go to 3.9 |
| not `200`, twice | any | The filter is faulty | Stop: the ladder is yours |

In the reports: `missed` of a `burst`, and its `bySecond`, which second had how many; `outcomes` and `waited` of a `hold`.

### 3.7 Stop the filter for 20 seconds (yours, with the agent)

**The agent**, before it: scenario `hang`, **Start**; **Reset counters**; **Take snapshot**; tells you `filterpid`, which has changed since the crashes. When you say you are ready it starts the second crash's three runs again, into `$OUT/lab-hang-hold.json`, `$OUT/lab-hang-hold-remote.json` and `$OUT/lab-hang-burst-remote.json`, and says so at once.

**Yours:** stop the filter for 20 seconds with one line, which lets it go on again by itself. Why yours: it needs your password, and it holds up the whole Mac's network on purpose. Waiting on it: what a hung filter does to connections, the case the product must guard against. While it runs, new connections on that Mac should wait, the agent's own included, so expect the agent to be silent.

1. In your Terminal window: `sudo -v` again, and step 2 of 3.6 again with the new number.
2. Type `sudo sh -c 'kill -STOP <number>; sleep 20; kill -CONT <number>'` and do not press Return yet. Tell the agent that you are ready.
3. When it says that the runs have started, count slowly to 20, then press Return. **Then leave that window alone:** no Ctrl-C, and do not close it. The line ends the stop itself, and the prompt comes back after 20 seconds.
4. If the prompt is not back after 40 seconds, or the window was closed: open another Terminal window and type `sudo kill -CONT <number>`.
5. A minute after the prompt is back, open a web page. If it does not load, the ladder, from rung 1.
6. Last: `sudo -k`, so that this window asks for your password again.

**The agent**, after it: as after a crash, with one difference in the table. The same number is the expected one here: the filter waited and went on. A new number says that the system ended the stopped filter and started another, which is a result.

### 3.8 Restart with the filter on (yours, then the agent's)

**The agent**, before it: **Mode off**, **Save report**, the status reads Enabled, `net` prints `200`. It writes down whether FileVault is on (`fdesetup status` only reads): with it on, the filter's disk is locked until someone logs in, so the answer to question 17 depends on it. Then it tells you that the Mac can restart.

**Yours:** restart the Mac, wait, and log in. Why yours: the login is your password, and the restart ends the agent's own session. Waiting on it: whether the filter runs before anyone has logged in (question 17), and that a restart with it on leaves the network working.

1. Apple menu → Restart. At the login window, wait two minutes by a clock, then log in. What the filter saw before those two minutes were up, it saw with nobody logged in.
2. Open a web page. If it does not load within a minute, the ladder, from rung 1.
3. Start the agent again, and tell it to go on at 3.8.

**The agent**, after it: `net` prints `200`. Opens the host, chooses the scenario `beforeLogin`, **Start**, and **Take snapshot**, **without Reset counters** before it. `startedat` prints two numbers, the seconds from the Mac's start to the filter's and to its first flow. Below `120`: before the login. A second number of `0` says that no flow has come yet. Then **End**.

### 3.9 Remove everything, and look (the agent's, then yours)

**The agent:** the ordinary removal, by rung 5, which is drilled here.

1. **Mode off**, **Save report**, **Disable filter** (`filterDisableSaved`), `net`: `200`. Not `200`, twice: it stops, and the ladder is yours, from rung 2. Quits the host.
2. Fills `~/S1-results/session-3/out` as "What leaves that Mac" says, and copies it to the drive.
3. In Finder, moves `/Applications/16x Sight.app` to the Trash, and writes whether macOS asked anything (`yes` or `no`). Then it tells you that the Mac can restart.

**Yours:** a password, if macOS asks for one when the app is moved; then the restart, the login, and two looks. Why yours: passwords and logins are, System Settings is, and no agent of this project runs a `systemextensionsctl` command by itself (`CLAUDE.md`, hard rule 2). Waiting on it: the end of the session. **The list says whether the filter is gone, never the host:** in session 1 the host reported `deactivationCompleted` while the list still showed the filter, waiting for a restart. So until someone has looked after a restart, nobody knows.

1. Apple menu → Restart, and log in.
2. In Terminal: `systemextensionsctl list`. It only reads. Look for lines with `com.16xbrains.sight.filter`; there may be two, an old copy and the new one. What you write down is `gone`, or the words in square brackets at a line's end, never the line itself: it holds your team.

| The list | What to do |
|---|---|
| No such line | `gone`. Go to 3 below |
| Every such line reads "terminated waiting to uninstall on reboot" | Restart once more, log in, and look again. No line: `gone`, go to 3. Still a line: the next row |
| A line that is still there after that second restart, or one in any other state | Stop: the ladder, from rung 3 (switch it off in System Settings, with your password). Then restart, log in and look one last time. Whatever the list shows then, write it down and go to 3: that is the end of the removal in this session. The filter was turned off before, so the Mac works, and rungs 6 and 7 are not for this |

3. System Settings → Network → Filters: is "16x Sight (S1 spike)" there? The word is `gone` or `there`. `there` is a finding to write down, and nothing more to do: a configuration that is turned off filters nothing, and the agent's last `net` shows whether the network works.
4. Start the agent again and give it your words, one for each look at the list and one for Filters.
5. When the agent says that the drive is ready, take it back to the development Mac.

**The agent**, last, whatever your words are: `net` prints `200`. Not `200`, twice, 30 seconds apart: it tells you. If the list said `gone`, this is the network and not the filter; if not, the ladder is yours, from rung 2. Either way it writes your words into the results, copies `out` to the drive once more, moves `~/Downloads/S1` and `~/S1-lab` to the Trash, and tells you that the session is over.

### 3.10 Each browser's signer (yours, optional)

**Yours:** if the probe's reports from session 0 are still on that Mac, read two lines from them for each web browser: `signing identifier` and `team identifier`, from the block of the browser itself. Hand back the browser's name with those two lines, and nothing else of the reports. Why yours: the reports also hold paths and other programs, which are not to leave that Mac, and only you can tell which lines those are. Waiting on it: how the product recognizes a browser, which it may take only from a real installation. Nothing in this session waits for it. The two values are the makers' own, and the same on every Mac.

### What leaves that Mac

Only the folder `~/S1-results/session-3/out`: counts, times and fixed words. It holds nothing that names the Mac, an account or a program of yours, and no log. `notes.txt`, screenshots and the host's own report files stay.

- **The lab's reports**, `lab-*.json`: numbers and fixed names by construction.
- **The host's reports**, one for each time the host was opened in this session, each as a copy without the one kind of text such a report can hold, the names of the programs in Chrome's folder: `jq '(.snapshots[].chromePrograms.named[].name) = "name"' <report> > $OUT/host-<n>.json`, with `<n>` counting from 1.
- **The results**, `results.md`: the macOS version and build number, and this table, one line for each step and row that ran or was left out, in order. The agent writes each line as soon as its step is done, since a restart or a cut ends the agent too.

| Step | Word | Numbers |
|---|---|---|
| 3.1 | `done` | `lived` of the baseline |
| 3.2 | `yes`, `no` or `wentRound`; `asked` if macOS asked you anything | `lived`, `outcomes` and `waited` of both runs |
| 3.3a to 3.3f | `done` or `skipped` | `rows`, `reported`, `lived`, `notasked` |
| 3.3g | `done` | `timeouts` |
| 3.4a to 3.4e | `done` or `skipped` | `runsdone`, `notwhole`, `badaction`, `notasked` |
| 3.5, a line for each browser | `done` or `skipped` | the four numbers of `silent`, `notasked` |
| 3.6, a line for each crash | `started`, `refused`, `notStarted` or `stopped` | `missed` of each `burst`; `outcomes` and `waited` of each `hold` |
| 3.7 | `same`, `started`, `refused`, `notStarted` or `stopped` | the same |
| 3.8 | FileVault: `yes` or `no` | the two numbers of `startedat` |
| 3.9 | your words: one for each look at the list, in order, and one for Filters; whether macOS asked anything when the app was moved | `net` |

Two more words can stand in any line: `ranPastItsBound`, and `other` for something that no word here covers. What the `other` was, you say yourself, in your own words.

### What stays on that Mac, and what is deleted

| What | Where it ends |
|---|---|
| The filter's extension and its configuration | Gone after 3.9's last restart, if your words say `gone`. If not, they stay, turned off: a finding to settle before anything else is loaded on that Mac |
| The app, the extracted archives and the lab tool | In the Trash. Emptying it is up to you: nothing waits for it, and session 3's signed build stays on the development Mac |
| `~/S1-results/`, with the notes and the full reports | Stays until the spike's report is written |
| The host's own folder, `~/Library/Application Support/com.16xbrains.sight/S1` | Stays: numbers and fixed names, and the names of Chrome's programs |
| The small files of the filter's write probe | Stay, and harm nothing. "Cleaning up what the write probe left" below says where they are, and which of them are yours to remove |

### What only this session can show

| Question | Where the answer is read |
|---|---|
| Is a flow reported at all while it is open, if it was allowed outright? | `reported` in 3.3b to 3.3d; `labFlows` (`statistics`, `firstStatisticsNs`, `lastStatisticsNs`) |
| Which verdict must ask? | 3.3e against 3.3f |
| Are a report's counts totals, or what came since the last one? Can one come after the close? | `labFlows` (`statisticsBytesIn`, `statisticsBytesOut`, `statisticsAfterClose`) against the bytes in the `hold` report of the same row |
| What does asking cost? | `newFlowNs` in 3.4b to 3.4e against 3.4a: the rate is set inside the time it measures. On the verdict that allows the rest of a watched flow the rate is set after `dataCallbackNs` has ended, so only the extension's processor time shows that (`usage`, which counts from the extension's start: read the difference from the row before) |
| What does being told cost? | `reportNs` with its `maxNs`, and `usage`, by rate; `nq`'s figures by row |
| How many closes without counts could a report have covered? | `silent` in 3.5; `closedWithoutBytesAgeNs` |
| Does a connection live across a replacement, a crash and a hang? | `outcomes` and `waited` in 3.2, 3.6 and 3.7, with `longestExchangeAtMs`; the remote ones against the baseline in 3.1 |
| Do new connections fail or wait meanwhile, and for how long? | `missed` and `bySecond` (`failed`, `timedOut`, `largestNs`) in 3.6 and 3.7 |
| Does the system start the filter again, and how soon? | `filterpid`; `extensionStarted` in the host's report against the first second with trouble in a `burst` (its report's `started`, then `bySecond`) |
| Does `hold` work as a program, and its TLS connection? How long does `example.com` keep one? | 3.1's baseline, and `lab-replace-hold-remote.json`. No test of ours reaches either |
| Do the filter's rows come in the order of `hold`'s connections? | 3.3a: `labFlows` (`family`, `bytesOut`) against `connections` |
| Does the filter run before anyone logs in? | `startedat` in 3.8 |
| Does rung 5 remove it all, and after how many restarts? | Your words in 3.9 |

## What to hand back

For session 3, "What leaves that Mac" above says it, and it is less than this. For sessions 1, 2a and 2b, a folder kept outside the repository, for example `~/S1-results/session-1/`:

- the host's report files (`s1-report-*.json`). By construction they hold numbers and fixed names, and, from format 4, one kind of observed text: the file names of the `chrome` bucket's programs (`chromePrograms.named[].name` in each snapshot: at most 16 names, each at most 32 bytes from a fixed set of characters). Any program placed in Chrome's folder can carry any such name, so read `chromePrograms` in every file before you hand it back or it enters the repository;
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
| Q10 the resolver's flows | the `mDNSResponder` bucket's `ports.dns` and `ports.dnsOverTLS` (not mDNSResponderHelper's, which has its own bucket); its inbound DNS data, under a mode that watches inbound data of all flows: `dnsInboundByBucket` at `mDNSResponder`'s place |
| Q11 loopback | `flows.addresses.loopback`, `settings` (`loopbackRules` when the rules were applied, `withoutLoopbackRules` when the host turned them off, `changeRefused` with `settingsErrorCode` when the system refused), `settingsChanges` |
| Q12 byte counts | `reports.flowClosed`, `closedMatched`, `closedUnmatched`, `closedWithBytes`, `bytesInByPort`, `bytesOutByPort`; `table`; `labFlows` and `labFlowsNotKept`, in the snapshot and in the host's second snapshot ten seconds later. A close with no counts: `reports.closedWithoutBytes` and its three parts, `closedWithoutBytesAgeNs` (how old such flows were) |
| Reports of open flows (statistics modes) | `dataMode`, `dataScope`; `reports.statistics`, `statisticsWithBytes`, `statisticsWithoutBytes`, `statisticsNotHeld`, `statisticsNotAsked`; `labFlows[]` (`statistics`, the last counts, the times, `statisticsAfterClose`); the cost: `reportNs` (with its `maxNs`), `usage`, and `newFlowNs` beside a run with no mode |
| Q13 cost of data verdicts, Dt1 | `dataMode`, `dataScope`, `dataModeMsLeft`, `modesSet`; `data` (`newFlowsWatched`, the calls, `passedAll`, `allowedRest`, `largestChunk`, the bytes each way, by port class); `dataInboundBytesByBucket`, `dataOutboundBytesByBucket`; `dataCallbackNs` (with its `maxNs`); `usage`; and the lab's own reports (`rr`'s timeouts, `nq`, `loopback`) |
| Dt2, F3 first bytes and names | `firstBytes` (per bucket: `flowsWatched`, `firstChunks`, `handshakes`, `headerCut`, `wholeRecord`, `chunkLength`, `recordLength`); `dnsInboundByBucket` (Chrome's own DNS answers, if it makes any); `buckets[].udpPorts` against `buckets[].ports` (QUIC's share of port 443) |
| The `chrome` bucket's flows | `chromePrograms` (`named[]`: `name`, `nameCut`, `flows`, `processes`; `flowsNotNamed`, `processesNotNamed`) |
| Q17 before login | `extensionStarted` and `firstFlow` (`continuousNs` counts from the Mac's start) |
| Q18 where it may write | `sandbox[]` |
| Q20 peer checks | `peerCheck` (`required`), `connectionsAccepted`, and the host's events |

`reports.actionOther` should stay at zero: the filter gives no other action. (What the system writes there in a report of an open flow, which only a statistics mode asks for, is not documented: **Verify**, in session 3.) So should `dataCallbacks` in any session that sets no data mode, such as 2a: with none, the filter asks for no data. So should `reports.statistics` where no statistics mode was set.

Three things to remember when reading a report:

- **A flow's remote endpoint can be absent when `handleNewFlow` is called** (the header allows it). So every figure by address or port (`flows.addresses`, `flows.ports`, the buckets' `ports`, `loopback`) is read together with `flows.addresses.noEndpoint`, the count of flows that had none: a low count of an address class may mean few such flows, or many with no endpoint.
- **`proc_pidinfo` and `proc_pidpath` are made by the background reader alone.** A path read looks the path up in the file system (the published kernel source), so it can wait on a slow volume, and a start read can wait for an exec (B1). Read `pathReadNs.maxNs` and `flowToReadNs.maxNs`, not only the 99th percentiles, which are the tops of power-of-two buckets and hide a rare slow call: a slow read holds up the reader, and with it every miss behind it, but no flow. The plan's bar for `handleNewFlow` stands: `newFlowNs` and `newFlowWithMissNs` under 1 millisecond at the 99th percentile.

### Reading the fields of formats 2 to 5

`format` is 5 from piece E3 (4 from piece E2, 3 from the data modes, 2 before them, as in session 2a). A host and a filter of different formats cannot read each other's reports, so the two are always built and installed together. Format 3 adds the fields of the data modes, format 4 those of piece E2 and format 5 those of piece E3, all below this list; the rest is as in format 2.

- **`flowTime`**, the flow-time identifier, in `handleNewFlow`. `hits` and `misses` are lookups in its cache, one or two per flow (the app's process, and the process token's when it names another pid); `capacity` and `entries` are the cache's slots and the processes it held at the snapshot. Each miss is `queued` for the background reader, or `queueFull` when the queue's `queueCapacity` entries were taken (left to the pass once a second). `learned` counts the answers the reader put in the cache, and `evictions` the entries those replaced to make room. A reset sets these to zero, empties the queue and keeps the cache, so a scenario that starts after a reset may hit processes cached before it.
- **`queuedRead`**, the background reader. `timerIntervalMs` is its timer's interval, a constant (10). `runs` counts its runs (on the timer, or at the start of the pass) and `emptyRuns` those that found the queue empty; `taken` the entries it took and `largestRun` the most in one run. `byName` holds one record per short-name class (`curl`, `dscacheutil`, `networkQuality`, `git`, `other`, `notRead`), each counting its entries in `taken` and in exactly one outcome: `identified` (read, the same start on both sides, cached); `notConfirmed` (read, the start not read on both sides, not cached); `replaced` (the start changed: the pid changed hands); `gone` (no process, before the path read or during it); `denied` and `otherError` (the path read failed; the last other error is `otherLastErrno`); `alreadyKnown` and `alreadySettled` (a later entry for a process already identified, or already read with no answer: not read again). `identified`, `notConfirmed`, `replaced`, `gone`, `denied` and `otherError` count processes, one for each process's first entry; the two `already` counts are its later entries. Every class comes from the reader's own first start read, so the two `already` counts, which are not read, and a process gone by that read are `notRead`.
- **`pathReadNs`** is the `proc_pidpath` call alone, in the reader, for every read, failed ones too. **`flowToReadNs`** runs from the beginning of the flow's `handleNewFlow` to the moment the reader turns to its entry, for every entry taken, gone ones included: how long a miss waited. **`newFlowWithMissNs`** is `handleNewFlow`'s whole time for the flows where the cache missed a process (queued, or the queue full); `newFlowNs` holds every flow.
- **`newFlowCalls`**: `peakInFlight` is the most calls of `handleNewFlow` running at once; 1 means they never overlapped, so a slow call would make every new flow wait behind it. `overlapping` counts the calls that began while another ran.
- **In each bucket:** `bucketAtFlowTime` counts the flows whose bucket came from the flow-time cache, in `handleNewFlow`; the rest were put there by the pass once a second, from the reader's answer; a flow whose process the reader had no answer for is in `notIdentified` (`identifier.cacheMisses` counts those lookups). `distinctProcesses` counts distinct processes (pid and pid version) since the last reset, as far as a set of 4,096 has room (`identifier.distinctNotCounted` counts the rest).
- **The shapes, for WebKit (ruling D2).** Every bucket counts them. `systemPath` counts a bucket's flows whose path starts with `/System/`; among those, `systemPathWithWebKitFramework` (the path holds `/WebKit.framework/`), `systemPathWithCryptexes` (it holds `/Cryptexes/`) and `systemPathWithWebKitProcessName` (its last component begins `com.apple.WebKit.`). In `otherApple`, `systemPath` is exactly the flows that fell to the `/System/` catch-all. There `systemPathWithWebKitFramework` is always zero, because the WebKit rule takes every path that holds `/WebKit.framework/` first, so a zero there is no evidence of anything: read that count in the `webKit` bucket. The other two counts in `otherApple` say how many of the catch-all's flows look like WebKit's, whatever the bucket rule is. If the rule is right, the `webKit` bucket holds Safari's page flows and `otherApple`'s `systemPathWithWebKitProcessName` is zero; if it is wrong, that count, and the cryptex count beside it, say where WebKit's processes are instead. No path or part of one is in the report: these are fixed strings compared with the path, and counts.

The fields of the data modes (format 3):

- **`dataMode`, `dataScope` and `dataModeMsLeft`** are the mode in force when the snapshot was taken, its scope, and the milliseconds it had left; `off` with 0 when none was. **`modesSet`** counts the modes the filter set since it started, `off` included; a reset leaves it.
- **`dataCallbacks`** counts the four data callbacks' calls together, and **`data`** splits them: `inboundCalls` and `outboundCalls` (a chunk each), `inboundCompleteCalls` and `outboundCompleteCalls`. Every call gives one answer, counted in `passedAll` (the chunk passed whole, the next bytes asked for) or `allowedRest` (the rest of the flow allowed: every complete callback, and a chunk the mode no longer watched). `newFlowsWatched` counts the new flows given a data verdict; every other flow in `flows.flows` was allowed outright.
- **The bytes** are the chunks' lengths: no byte of a chunk is read. `inboundBytes` and `outboundBytes` hold them all, and `largestChunk` the longest. `inboundBytesByPort` and `outboundBytesByPort` hold those of the flows the table held, by remote port class; `flowNotHeld` counts the calls for a flow it did not hold, whose bytes are in the totals only.
- **`dataInboundBytesByBucket` and `dataOutboundBytesByBucket`** hold the same bytes by the bucket the flow-time cache gave the flow, one count per bucket in the order of `buckets` (`safari` first, `noToken` last), and then one more: the flows whose process the cache did not know at flow time. Those are not put in a bucket later, so a scenario's first flow of a program the filter has not seen lands in that last count.
- **`dataCallbackNs`** is each data callback's own time, from its start to its counts, before the system's verdict is made. Read its `maxNs` as well as its percentiles.
- **`settingsChanges`**, and `settings`' two new values (`withoutLoopbackRules`, `changeRefused`): see "The loopback rules" above.

The fields of piece E2 (format 4):

- **`dataMode`** can also be `firstBytes`, and **`modesSet`** counts it as any other mode.
- **`firstBytes`** holds one record per bucket, in the order of `buckets`, then one for the flows whose bucket was not known at flow time, as `dataInboundBytesByBucket` does. In each: `flowsWatched`, the new flows the first-bytes mode watched (TCP to port 443 or to the lab's port, within its scope; the lab's flows' first chunks, such as `rr`'s requests, are not TLS and count as such); `firstChunks`, the first outbound chunks counted, at most one per flow; among them `empty` (no byte), `handshakes` (byte 0 is 0x16, a TLS handshake record), of which `headerCut` (fewer than five bytes, so the record's length is not in the chunk) and `wholeRecord` (the record's five-byte header and every byte of the length it gives are in the chunk). The share of first chunks that start a TLS handshake is `handshakes` over `firstChunks`; the share whose whole record fits is `wholeRecord` over `handshakes` less `headerCut`. `chunkLength` (every first chunk) and `recordLength` (each handshake whose header is in the chunk) are histograms of lengths in bytes by powers of two: `count`, `sumBytes`, `maxBytes`, and `log2Counts`, where bucket 0 holds zero, bucket `n` lengths from 2^(n-1) to 2^n - 1, and the last (23) 2^22 bytes and above. A flow watched before a reset whose first chunk comes after it is counted in `firstChunks` and not in `flowsWatched`.
- **`dnsInboundByBucket`**, in the same order: `dnsCalls` and `dnsBytes`, the inbound chunks of flows to port 53 and their bytes; `dnsOverTLSCalls` and `dnsOverTLSBytes`, the same for port 853. Zero unless a mode watched inbound data of such flows (`both256KiB` with `allFlows`).
- **`buckets[].udpPorts`** counts each bucket's UDP flows by remote port class, beside `ports`, which counts its flows of every transport.
- **`labFlows`** lists the flows to the lab's port since the last reset, one row each in the order they began, at most 32: `family`, `transport`, `direction`, `closed` (the system reported the flow's close), and `bytesIn` and `bytesOut` as the close report gave them (zero while not closed, and zero when the close came with no counts). **`labFlowsNotKept`** counts the flows past the 32.
- **`chromePrograms`**: `named` lists the file names of the `chrome` bucket's programs seen since the filter started (a reset keeps them), in the order first seen, each with `nameCut` (longer than 32 bytes, and cut), and the bucket's `flows` and distinct `processes` under it since the last reset; `flowsNotNamed` and `processesNotNamed` count those whose name found the list's 16 places taken, or whose class came with no name. Read `flows` against the `chrome` bucket's `flows`.
- **The host's events.** `followUpSnapshotReceived` is the host's second snapshot, ten seconds after one asked for in its window (`code` its flows, as for `snapshotReceived`; `detail` 1 when the host was no longer waiting for it: it came after the host gave up on it, or after a newer snapshot asked for in the window had taken its place, and the two cases are not told apart), kept in `snapshots` after the first; `followUpSnapshotFailed` and `followUpSnapshotNoReply` say it did not come. A second snapshot taken after **End** was pressed reads `scenario: none` (the filter's mark, and the event's): read it with the first, whose scenario it follows. `loopbackRulesNoReply` says the host stopped waiting for a loopback request after 15 seconds.

The fields of piece E3 (format 5):

- **`dataMode`** can also be one of the five statistics modes, and **`modesSet`** counts them as any other mode. In the two that read first bytes, `firstBytes` fills as under the mode of that name; its `flowsWatched` and `data.newFlowsWatched` count the flows whose data was watched, not the many more whose reports were asked for.
- **`reports.statistics`** counts the statistics reports, as before. Those that name a flow are split twice. By their counts: `statisticsWithBytes` (a count in either direction) and `statisticsWithoutBytes`. By the flow: `statisticsNotHeld` (the table did not hold it: the flow began before the filter, found the table full, or had closed) and `statisticsNotAsked` (the table held it, and no verdict had asked for its reports); the rest are of flows whose reports were asked for. `statisticsNotAsked` should stay at zero.
- **`reports.closedWithoutBytes`**, the closes with no counts, now has three parts, for flows the table held: `closedWithoutBytesAfterStatistics`, `closedWithoutBytesNoStatistics` and `closedWithoutBytesNotAsked` ("Statistics modes" above). What the three leave of it are closes of flows the table did not hold. **`closedWithoutBytesAgeNs`** is a histogram of the ages of the flows of the three parts at their close, from the moment `handleNewFlow` was called.
- **`reportNs`** is the time each report takes, of any kind, from the callback's start to its counts. Read its `maxNs` as well as its percentiles.
- **`labFlows`**, in each row: `closeNs`, when the close came; `statistics`, how many statistics reports came; `statisticsBytesIn` and `statisticsBytesOut`, what the last of them gave; `firstStatisticsNs` and `lastStatisticsNs`, when the first and the last came; and `statisticsAfterClose`, how many came after the close. Every time is counted from the moment `handleNewFlow` was called for that flow, and is zero when there is none. With `closed` true and `bytesIn` and `bytesOut` both zero, the row's last statistics report says what the filter knew just before.
- **`extensionPID`** is the filter's own process number, so that a step which names that one process needs no list of the Mac's processes. A new one says the filter was started again. It is the only pid a report holds.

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

Beside session 3's crashes and its hang (steps 3.6 and 3.7), steps 2 and 3 here are the only places in this runbook that need `sudo`. Both are your own choice, and skipping both leaves a dedicated test Mac as it was.

## Left for part 2

The `--developer-id` build, after session 3; and three of the spike's questions that no session above asks: another content filter beside this one, a second account on the Mac, and macOS 26. The data modes, their expiry, `setMode` and the loopback rules' switch are above ("Data modes"), and the first-bytes mode, the DNS counts, the lab port's rows and the `chrome` bucket's programs after them (piece E2), and the statistics modes after those (piece E3); the check refuses every way of asking for a flow's data (`passBytes`, `peekBytes`, `filterDataVerdict` and the rest) in every file but the one data helper. The lab tool is above.

No source from a GPL-licensed project was read or adapted. The code was written from the SDK's headers and Apple's documentation; Apple's sample code for content filters was neither copied nor adapted.
