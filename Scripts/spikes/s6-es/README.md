# s6-es

Spike S6: a small Endpoint Security client of the project's own that only listens, on a dedicated test Mac. It answers how much of the permission watch (PER-1 to PER-8) and of exact process lineage Endpoint Security can support, and what that costs, before milestone M5 is built on it (`docs/planning/roadmap.md` §3, S6; `docs/planning/backlog.md`, M0-14).

What it is, and what it is not:

- **It only listens.** It subscribes to seven kinds of notification event and to no authorization event, so the system never waits for an answer from it. That a client too busy to keep up only loses events, which its sequence numbers then show, is what the SDK's headers imply; it is to be confirmed on the test Mac (**Verify**).
- **It runs on the test Mac only.** Nothing in this folder is installed, activated, loaded or run on a development Mac (`CLAUDE.md`, hard rules 1 and 2). On a development Mac it is tested and built, and nothing built there is ever opened.
- **It records numbers and fixed cases only**: never a path, a name, an identifier, a token or a process number.
- **It is a spike, not the product's client.** The product's Endpoint Security client (`Extensions/EndpointSecurity`, M5) is written fresh. `eslogger` is not used anywhere (`docs/decisions.md` #70).
- **It does not see everything.** The report counts the events it lost while it ran, from their sequence numbers. It does not show events from before it started or while it was refused, opens it is not told of, or any kind it does not subscribe to (see "Limits").

## Read this first: removing the client (the removal ladder)

**What this ladder is, before the first sitting: no rung has ever been used with this client, nor on a Mac whose network was cut or that could not be used. Spike S1 tried the like of rungs 1, 3 and 4 with its filter, while it was healthy. The like of rung 4 left the extension on the list; the like of rung 1 and a restart then took it off, once. Rungs 5 to 7 have never been tried.**

Learn this before anything loads the client, and keep a copy beside the test Mac, printed or open on another device: a Mac that does not respond cannot show it to you.

- **The Mac does not respond, or cannot be used, now or at any of rungs 1 to 5: go straight to rung 5,** or to rung 7 if you have done rung 5. Rung 5 starts from a Mac that is off, and it is the owner's. A plain restart does not take the client away: an activated extension stays installed, and the system starts it again (**Verify**).
- **The client keeps ending and starting again:** the owner does rung 1, and if that does not answer, rung 3. Leave rung 2 out: it takes away what the client may ask for, and does not keep the system from starting it.
- **Anything else:** start at rung 1, and go down a rung only when the one above did not work.
- **The ladder has done its work when the Mac can be used and, after a restart, the list has no line for the client.** Until then do not stop: each rung names the next, down to rung 7, which is the last. In a drill, the sitting's own step says what comes next.
- **Where a rung has you do an earlier one's step, do only that step** and come back. What comes next is what the rung you came from says, never what the earlier one says. So nobody goes round in a circle.

The first sitting drills rungs 1 to 3, with a time for each, while everything works. The paths and results below come from the documentation, from spike S1's sessions and from this spike's own code; none has been seen with this client yet (**Verify**), so write down what differs. Rungs 5 to 7 come from the pages of Apple's support site named under the table, read in December 2026. No sitting drills them: they could only be tried on a Mac that a client had already made unusable, and nobody has tried them for this spike.

| Rung | Who | What to do | What you should see |
|---|---|---|---|
| 1 | At the ordinary end of a sitting, a listed step: the agent may click this one button, under the sitting's one yes. When the client is faulty, or the Mac hangs or misbehaves: the owner | In the host's window: **Deactivate**. Nothing else is part of this rung | The event list shows `deactivationAsked`, then `deactivationCompleted` or `deactivationCompletesAfterRestart`. Whichever it was, the client is gone only when `systemextensionsctl list` has no line for it. One may stay that says it waits for a restart: after a plain `deactivationCompleted`, spike S1 saw its filter's old copy stand there as "terminated waiting to uninstall on reboot". Then the owner restarts the Mac and logs in, and the list is read again: spike S1's filter was gone from it then, in the one try that left no other copy (macOS 27.2.1, 23 December 2026). A line that is still there after the restart, or one in any other state after `deactivationCompleted`, means rung 2, or rung 3 if the client keeps ending and starting again. So does `deactivationFailed`, a host that does not open, or no answer in five minutes. `deactivationNeedsApproval` means that macOS waits in System Settings: what it asks for there is the owner's to answer. The client's row may still stand in the Full Disk Access list afterwards: taking it out there is the owner's too |
| 2 | The owner, always | System Settings → Privacy & Security → Full Disk Access: switch "16x Sight (S6 spike)" off | The client is still installed and may still run, but the next time it starts, the system refuses it a client. Whether one that is already running stops being told of events at once is not known: write down what you see. This rung takes nothing off the list, so whatever you see, go on: rung 3 |
| 3 | The owner, always | System Settings → General → Login Items & Extensions. The documentation has Endpoint Security Extensions there, with an ⓘ button. Spike S1 saw another layout for its filter on macOS 27.2.1: Extensions, then the "By App" tab, which opens first, the row "16x Sight" and its ⓘ button; or the "By Category" tab and the extension's kind. In either, switch the entry off ("16x Sight", or "16x Sight (S6 spike)"), and write down which one you found | Asks for your administrator password. The switch stays off: the client is installed and does not run. For its filter, spike S1 saw System Settings add that turning it off may not end the extension at once; look for the same here. The client is still on the list, so whether or not the switch could be turned off, go on: rung 4 |
| 4 | The owner, always | Quit the host. Move `/Applications/16x Sight.app` to the Trash. Restart the Mac, and log in. Then, in Terminal: `systemextensionsctl list` (it only reads; no `sudo`) | No line for `com.16xbrains.sight.endpointsecurity`. That is not sure: the one time spike S1 did this with its filter (macOS 27.2.1, 23 December 2026, the filter already turned off), the line was still there after the restart, as `[activated enabled]`. If there still is one, write down the state it gives, with the team replaced by `TEAM`: that is a finding to hand back. Then do rung 3, so that the client does not run, put the host back from its archive, do rung 1 with it, and restart once more (step 3.10 has this in order). The same three, the switch, **Deactivate** and a restart, took S1's filter off the list later that day, in one try. If there is a line even after that restart, leave the switch off, and go to rung 5, or to rung 6 if rung 5 sent you here. If the Mac cannot be used after a restart: rung 5, or rung 7 if rung 5 sent you here |
| 5 | The owner, always | The Mac does not respond, or cannot be used, or rung 4 left a line for the client on the list. **First turn it off:** hold the power button (on a laptop with Touch ID, the Touch ID button) for up to 10 seconds, until the Mac is off. What was not saved is lost. **Then, from off, start it in Safe Mode:** press the button again and hold it until the startup options appear, let go, choose the disk (usually Macintosh HD), hold Shift, click "Continue in Safe Mode", and log in. Then do rung 1 if the host opens; if it does not, or if that does not answer, rung 3 first and then rung 4. Restart as usual, if rung 4 has not had you do so, and read the list. The order rests on what spike S1 saw of its network extension, outside Safe Mode and once each: the switch in System Settings turned it off, the host's **Deactivate** and a restart removed it, and the app in the Trash did not. None of these has been tried with this client, and nobody has tried these rungs in Safe Mode (both **Verify**) | "Safe Boot" or "Safe Mode" shows at the top right of the screen. Apple says that Safe Mode keeps extensions macOS does not need from loading; whether that covers a system extension like this client is not known (**Verify**): hope for it, and do not count on it. The restart leaves Safe Mode. If Safe Mode does not start, or the Mac still cannot be used after this: rung 7. If the Mac works and the list still has a line for the client: rung 3 and then the whole of rung 4, with what its last cell says, if you have not done both yet; otherwise rung 6. Do not go back to rung 5 from rung 4 |
| 6 | The owner, always, and the owner's choice alone | The last resort on a Mac that still works, while the list still has a line for the client: with no line after a restart the client is gone, and erasing takes nothing more away. On the dedicated test Mac only (whether macOS offers it in Safe Mode too is not known: **Verify**): System Settings → General → Transfer or Reset → Erase All Content and Settings | Asks for the account's password and may ask for the Apple Account's. Everything on the Mac is erased but macOS itself, and nothing of the client should be left. If the erase cannot be started or finished: rung 7 |
| 7 | The owner, always, and the owner's choice alone | **The last rung: there is none after it.** The way that remains when Safe Mode or the erase of rung 6 does not help either: macOS Recovery. Turn the Mac off as in rung 5; from off, press the power button and hold it until the disk and **Options** appear; click Options, then Continue; choose the disk if asked, choose an administrator and type the password. First try **Reinstall macOS**, onto the same disk. While macOS is installed the Mac may restart several times and the screen may be empty for minutes at a time: that is no fault, let it finish. If the Mac still cannot be used, or the list still has a line for the client: **Disk Utility**, Macintosh HD, Erase (Erase Volume Group if it is offered), then Reinstall macOS | Both need an internet connection. **Reinstall macOS** keeps the files and settings, and takes as long as a download of macOS and its installation; whether it takes the client away is not known (**Verify**). **Erasing costs everything on that Mac**: every account, file, app and setting. The Mac then has to be activated over the internet, macOS installed and the Mac set up again, which may ask for the Apple Account it belongs to. If Recovery does not start, or cannot finish, this ladder has nothing more: what is left is Apple's support |

Apple's pages, on support.apple.com: "How to force an app to quit on Mac" ([102586](https://support.apple.com/en-us/102586): turning off a Mac that does not respond), "Start up your Mac in safe mode" ([116946](https://support.apple.com/en-us/116946)), "Erase your Mac and reset it to factory settings" ([102664](https://support.apple.com/en-us/102664)), "Use macOS Recovery on a Mac with Apple silicon" ([Mac User Guide](https://support.apple.com/guide/mac-help/macos-recovery-a-mac-apple-silicon-mchl82829c17/mac)), "How to reinstall macOS" ([102655](https://support.apple.com/en-us/102655): the restarts and the empty screen while macOS is installed) and "Use Disk Utility to erase a Mac with Apple silicon" ([102506](https://support.apple.com/en-us/102506)). They are Apple's words about a Mac in general: none speaks of an Endpoint Security client.

**Who carries out what** (`docs/decisions.md` #99). At an ordinary sitting's end, rung 1, the Deactivate button alone, is a listed step the agent may take under the owner's one yes at the sitting's start. When the client is faulty, hangs the Mac, or the Mac misbehaves, every rung is the owner's, the first included. Rungs past the first are always the owner's, and rungs 6 and 7 are the owner's choice alone. The owner's too, each time and whatever the rung: every password and Touch ID, anything System Settings asks for, Full Disk Access on or off and the client's row in that list, and the login after a restart.

Not used, on purpose:

- `systemextensionsctl reset`, which removes every system extension on the Mac and not only this one.
- `systemextensionsctl developer on`, and any change to System Integrity Protection or to a Gatekeeper setting.
- Taking a quarantine attribute off (`xattr -d`). An app that arrives quarantined is not opened.

Before the first load, spike S1's filter and host must be gone from the test Mac: the two hosts have the same name and the same bundle identifier, and only one spike's extension is on that Mac at a time. **What brought that about is S1's rung 4: the host's own Deactivate, and then a restart,** in the one try there has been (macOS 27.2.1, 23 December 2026; the extension had been switched off in System Settings before). The list was empty only after the restart, though the host had said `deactivationCompleted`. S1's rung 5, the app to the Trash and a restart, had left the filter's line on the list, so if the host is in the Trash, put it back first. Off is not gone: S1's rungs 1 to 3 turn the filter off and leave it installed. The whole of it is in `docs/engineering/spikes/S1-network-filter.md`, §8.3. If the filter has been loaded on that Mac again since, it has to go the same way again.

What stays behind: the client writes its report to `/Library/Application Support/com.16xbrains.sight.endpointsecurity/`, a folder that belongs to root. It holds numbers and fixed words, so leaving it on a dedicated test Mac does no harm. Removing it needs `sudo`, and is the owner's own choice.

The development Mac has no part in this: nothing of the spike is ever loaded there.

## What is here

Nothing here is built into the host, the client or the lab tool on a development Mac but by the build script ("Building" below), whose products are never opened there. The shared code and the client's core are tested, the client's sources are checked and type-checked, the project is generated into a temporary folder and read back, and the host, the lab tool and the runbook are compiled and tested without being started, with no client made, built, signed or loaded:

```
DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer swift test --package-path Scripts/spikes/s6-es
python3 -I Scripts/check-notify-only
DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer python3 -I Scripts/spikes/s6-es/prove-guard
python3 -I Scripts/spikes/s6-es/test-build
DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer python3 -I Scripts/spikes/s6-es/test-lab
```

`Scripts/check` runs all five. The build script itself is run by hand, and `prove-guard` refuses any line of `Scripts/check` that names it. `prove-guard` needs XcodeGen 2.49.0, the version CI installs.

| Path | What it is |
|---|---|
| `Package.swift` | A package of its own, so that `swift test` reaches the code with nothing built, signed or loaded. No dependency. Three targets: `S6Shared`, `S6Client` (Client/Core) and `S6ClientSystem` (Client/System, compiled and linked into no test). Pinned whole by the check |
| `Shared/AllowedEvents.swift` | The one list of allowed events: seven kinds, and the client that subscribes to each |
| `Shared/ReportSchema.swift`, `Records.swift`, `RunRecord.swift`, `Lab.swift`, `MinuteRing.swift` | The report: what is recorded, and its records |
| `Shared/ObservedBytes.swift`, `PermissionClassifier.swift`, `ProcessClassifier.swift`, `WatchList.swift`, `FixedCases.swift` | The fixed classifiers, and the system's small enumerations as fixed cases |
| `Shared/ProcessTable.swift`, `Lineage.swift` | The live-process table and the matching of forks, program starts and ends |
| `Shared/SequenceGaps.swift` | Lost events, from the message sequence numbers |
| `Shared/SpikeState.swift`, `SpikeReport.swift` | Everything the handler counts, the report made from it, and the report's bytes |
| `Client/Core/SystemEvents.swift` | The compile-time guard, and the one place an allowed kind becomes the system's event type |
| `Client/Core/EndpointSystem.swift` | The seam: what the client may ask of Endpoint Security, and of its clock, its report and its own use |
| `Client/Core/MessageReader.swift` | The one file that reads a message |
| `Client/Core/MessageHandler.swift`, `HandlerState.swift` | What each client does with a message, and the state under the one lock |
| `Client/Core/SpikeController.swift`, `Warmup.swift` | Starting the clients, asking again when refused, the report once a minute; the warm-up before the first client |
| `Client/Core/BuildValues.swift`, `OwnProcess.swift` | The build's values, empty in the repository; the clocks, the client's own use, the macOS version's text |
| `Client/Core/ReportFileWriter.swift` | The only file that touches the file system: it writes the report (see "Starting, and the report"). It is in `Client/Core` so that the tests run it, on folders of their own |
| `Client/System/` | The thin shell that calls the system: `EndpointSecuritySystem.swift` (the only file that names an `es_` function), `SpikeEntry.swift` and `main.swift` (compiled only by the spike's project) |
| `Tests/S6SharedTests/`, `Tests/S6ClientTests/` | Their tests, which `swift test` runs. The client's are driven through a fake system and messages built in memory |
| `project.yml` | The XcodeGen spec of three targets: `S6Client`, the system extension, from `Client/` without `Core/BuildValues.swift`, `Shared/` and the one generated `BuildValues.swift` (at `.build/s6/generated/` of the repository), built with `SIGHT_NOTIFY_ONLY` and linked with `-lbsm -lEndpointSecurity`; `S6Host`, the app that embeds it, named for the product, which also copies the lab tool into `Contents/Helpers/`; `S6Lab`, the lab tool, a helper app with no window. No dependency, script, build rule or package. The generated `S6ES.xcodeproj` is never committed |
| `Config/S6.xcconfig` | The configuration file of both configurations: the repository's `Config/Signing.xcconfig` (the `SIGHT_SIGN` switch), the one key of the spike's own, `SIGHT_ES_PROFILE` (the client's profile), empty, and the git-ignored `Config/S6Signing.local.xcconfig` that may set it (its example is the repository's `Config/S6Signing.local.xcconfig.example`) |
| `Config/Client.entitlements`, `Config/Host.entitlements` | For a signed build only: the client holds the Endpoint Security client key alone; the host installing a system extension, and six keys of the hardened runtime for the prompts the spike measures (camera, audio input, Apple events, contacts, calendars, photos), which the owner allowed for this spike's host only |
| `Config/Client-Info.plist` | The sentence System Settings shows for the client. No key of Endpoint Security's own: not the early-boot key, not the restart key, and not a Mach service name, without which the system uses a default service whose meaning is to be confirmed on the test Mac (**Verify**) |
| `build-values` | The generator of the client's build values, a Python module the build script loads: with signing off, the pinned `Client/Core/BuildValues.swift`'s own bytes; signed, the same file with its three value lines filled in from the prefix, the team and the build's stamp, each held to a shape no quote, backslash or line break passes |
| `build` | The build script. `--compile-only`, or `--signed` with your local settings (see "Building" below); with neither it prints its usage and does nothing. Pinned whole by the check |
| `test-build` | Tests of the build script, with stand-in tools on copies in a temporary folder: nothing real is built, signed or run |
| `Host/` | The host app: one window of buttons (see "The host app" below). It installs and removes the client, reads and saves the client's report, asks for the permissions whose prompts the spike measures, tries the permission databases and adds itself as a startup item |
| `Lab/` | The lab tool: one scenario at a time, named on its command line, each printing one line of numbers and fixed names (see "The lab tool" below). `Lab/Children.c` is its one place that makes a process, from a fixed list of two programs, each by an absolute path |
| `Tests/HostAndLabTests/`, `test-lab` | The tests of the host, the lab tool and the runbook. `test-lab` compiles both programs' sources as far as the compiler's own intermediate form, runs the parts that start nothing and ask for nothing on files of its own, and holds the runbook to the code: its scenarios, its buttons, the names it quotes, the form of its steps, and, as far as words show it, who does what, that every wait on the client ends, and that each sitting ends with the client's removal and a look after it. That a step is right rests on the review. It starts neither the host nor the lab tool. `swift test` does not see this folder |
| `prove-guard` | Shows, by generating the project into temporary folders and type-checking only, that the project is the one pinned, that the client's sources are exactly the pinned ones, that the client does not compile without `SIGHT_NOTIFY_ONLY` and does with it, that the generator holds, and that a set of forbidden edits is refused (see "The guard" below) |
| `Scripts/check-notify-only`, `Scripts/fixtures/notify-only/` | The check: every file the extension compiles, and every file that says what is compiled and how it is signed, pinned whole by the SHA-256 of its bytes, the generated project's files pinned for the proof and the build to compare, and every source file in this folder read for names and control characters; and its self-test's fixtures (see "The guard" below) |

A full independent review of the client, this shared code, the project, the check, `prove-guard`, the build script and the removal ladder comes before anything is loaded on the test Mac, and again after every change to them.

## Building

### On any Mac: compile only

No Apple account, no signing, no keychain:

```
Scripts/spikes/s6-es/build --compile-only
```

If Xcode is not the selected developer directory, put `DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer` in front. It needs XcodeGen 2.49.0. In this order, stopping at the first thing that is not as it must be, the script:

1. refuses to start when Python is not isolated (`python3 -I`, as the script's first line has it), when the repository, the script, the check, `prove-guard` or anything else it uses is reached through a symbolic link, or when another run of it is going on;
2. copies what the build needs, once, into a folder of its own that only you can read (`.build/s6/work/`), after removing what an earlier run left there, a generated project and all Xcode built included. Everything after this reads that copy, so a file changed in the checkout meanwhile changes nothing that is built. It takes the SHA-256 of every file of the copy, and says whether the copy is what git holds at the current commit (the same files, bytes and executable bits), by the first twelve digits of that commit's name;
3. runs the copy's check, the copy's `prove-guard` and the copy's tests, and then holds the copy to the files and the bytes it was made with, since the tests are not pinned and could have changed it;
4. generates the project and compares every file of it with the check's `GENERATED`;
5. writes the client's build values, which with signing off are the repository's own, all empty;
6. builds the Release configuration with signing turned off. Just before the build, and again after it, every file of the copy must be there with the bytes it had, and no other file but what the script itself added;
7. answers yes or no to what the built app must be, eleven lines, and fails on any no. One is read from the client's binary: it calls the six functions of Endpoint Security that the spike uses and no other, so none that answers an event;
8. removes the copy and the app it built, whether the build worked or not.

The app's three programs carry only the ad hoc signature the linker gives every program on Apple silicon, with no team, no entitlement and no profile. This mode never opens the two local signing files. The build and the tests run at most three jobs at a time.

### On the development Mac: signed, for the test Mac (the owner alone)

An agent never runs this mode. Nothing here loads the client.

| # | Step | Gate |
|---|---|---|
| B0 | Have the Endpoint Security capability on for the client's App ID, and a development profile of the client's made after that, for the test Mac alone (`docs/decisions.md` #78) | Developer account |
| B1 | Have `Config/Signing.local.xcconfig` as for spike S1 (its README, B1). Copy `Config/S6Signing.local.xcconfig.example` to `Config/S6Signing.local.xcconfig` and give it the name of the client's profile. Set only the keys the two examples show. Git ignores both files | — |
| B2 | `Scripts/inspect-profile <file> --identifier com.16xbrains.sight.endpointsecurity --device <the test Mac's Provisioning UDID>` on the client's profile. "has the Endpoint Security client entitlement", "lists the device you gave" and "lists no other device than the ones you gave" must each be yes. The lines about the Network Extension capability and app groups say nothing here: the client uses neither. Then the same on the host's profile, without `--identifier`: "has the entitlement to install a system extension" and the two lines about devices must be yes. Hand back the yes and no lines, never the identifier | Hand back |
| B3 | From the reviewed commit, with nothing changed since: `Scripts/spikes/s6-es/build --signed`. The mode has to be asked for: with no argument the script prints its usage and signs nothing. macOS asks whether codesign may use your key: **Allow** each time is safer than Always Allow. Hand back the lines it prints, the commit's among them, which should name the reviewed commit | Keychain |
| B4 | Copy `.build/s6/out/s6-host-<version>.zip` and `.build/s6/out/SHA256SUMS` to a USB drive. Not AirDrop or a download, which mark the app as quarantined. Never unpack the archive on this Mac | — |

The signed mode does the same steps, with these differences:

- It is made from a commit alone: if the copy is not exactly what git holds at the current commit, the script stops there.
- It reads the two local signing files itself, once, before anything else, and gives the build a copy of the bytes it read, only after the check, the proof and the tests have run. A file is refused if it sets a key its example does not show, sets one twice or under a condition, reads another file, or holds a line that is not a setting. The one sentence printed names the line and the key, never a value.
- It asks Xcode which team, certificate, profiles and entitlements files the three targets would be signed with, and stops unless they are the ones the local files and the spike's project give. For the certificate that is `SIGHT_LOCAL_IDENTITY`, or the default in `Config/Signing.xcconfig` when the local file does not set it.
- The client's build values are filled in, and compared with the real prefix, team and version before they are compiled.
- It keeps Xcode from adding `com.apple.security.get-task-allow`, the entitlement that lets a debugger attach. Xcode adds it by default to an app that is signed and not archived, and the client runs as root.
- It answers twenty-one lines. Among them: that the host's, the client's and the lab tool's own signatures verify, each asked by that program's own path (a check of the host, however deep, does not read the client's signature); that all three carry the team, and one certificate, the one the local settings name; that each has its own identifier and the hardened runtime; and that the client and the host hold exactly their own entitlements and the two identifiers a profile adds, and the lab tool none.
- It packs the host, with the client and the lab tool inside it, into one archive with a `SHA256SUMS` file.

`SIGHT_LOCAL_IDENTITY` is the start of the certificate's name, or the whole of it, as Keychain Access shows it. A certificate given by its fingerprint may sign, and still gets a no, since only the name is compared.

No agent and no test has run this mode with a real certificate. What Xcode and `codesign` do in it, which identifiers signing with a profile adds among it, is **Verify** at your first signed build: if a line says no, hand back the lines and go no further.

### What it prints, and what it keeps

In both modes the script prints its own fixed lines and nothing else: headings, sentences, yes and no answers, the version, the first twelve digits of the commit's name, and paths inside the repository. It prints no other word a tool said, so no team, certificate, profile name or home folder can reach your screen. **Hand back those lines, never the log.** The log, in `.build/s6/logs/`, holds what the tools said, `codesign` included, and can be read by you alone. When the copy changed, it names the files that did, and never what they hold. Names and identifiers are taken out of it by pattern, which cannot know every name: treat it as private, and do not paste it, attach it or hand it back.

Every tool runs with no input, no terminal and an environment the script makes itself: a fixed set of variables, so that none Xcode would take settings from (`XCODE_XCCONFIG_FILE`) reaches it. Ctrl-C, or closing the window, ends the script with the one line `FAILED: interrupted`, ends the tools it started, and removes the copy. (In its first moments, before it has started anything, an interrupt ends it with no line.) Logs and archives stay until you delete them.

A script that is killed outright, or a power loss, removes nothing: the copies of your two local signing files and, if it got that far, the signed app then stay in `.build/s6/work/`, which you alone can read, until the next run of the script in either mode, which removes them first. Never open what is there.

Xcode may register an app it has just built with the system's list of apps while the app is there. That opens nothing, and the script removes the app when it ends.

## The host app

One window, named for the product so that the approval screens are the real ones. Nothing in it looks like a prompt of macOS's. It asks for permissions and uses none of them: it captures nothing, and it reads no contact, event, photo or file of yours. The list on the left shows the host's own events, newest first, as fixed names and numbers. The list on the right shows the client's newest report, as it was at the last **Status** or **Save report**.

| Button | What it does | What the event list shows |
|---|---|---|
| **Activate** | Asks macOS to install and start the client | `activationAsked`, then `activationNeedsApproval` when macOS waits for an approval in System Settings, `activationReplacing` with two version stamps when another build of the client is in place, and at last `activationCompleted`, `activationCompletesAfterRestart`, or `activationFailed` with a code |
| **Deactivate** | Asks macOS to remove the client: rung 1 of the ladder | `deactivationAsked`, then the results rung 1 names |
| **Status** | Asks macOS about the client, reads the client's report, and reads the host's own permissions. It asks you for nothing and changes nothing | `statusFound` with four numbers: enabled, waiting for approval, being uninstalled (each 0 or 1), and the version stamp; or `statusNone` when macOS knows of no copy of the client. It may say that with `statusFailed 4` instead, the system's number for "not found", and it may add `statusFinished` (**Verify** both): where a step below expects `statusNone`, `statusFailed 4` is the same answer. `clientReporting` or `clientNotReporting` with five: the seconds since the report was written; for client P, how often it was started and how often it was refused for want of Full Disk Access; and the same two for client F. `startupItemState`, and a `permissionState` for each permission macOS tells an app about |
| **Save report** | Copies the client's report, byte for byte, and the host's events into `~/Library/Application Support/com.16xbrains.sight/S6/`, as `s6-report-<time>.json` and `s6-host-<time>.json`, the time in UTC. No file is ever written over | `reportSaved` with the size of the client's report, 0 when there was none to copy. `reportMissing`, `reportNotDecoded` or `reportTooLarge` say why there was none, and `reportNotSaved` that nothing was saved |
| **Try permission databases** | Opens each file macOS keeps permissions in, reads its first 16 bytes, forgets them and closes it | `databaseTried` for each: opened (0 or 1), the bytes read, and the error number. `containersListed`: whether the folder that may hold the account's database could be listed, how many were found there, and the error number |
| **Add startup item**, **Remove startup item** | Adds the host to the apps that open at login, and takes it out | `startupItemAdded` or `startupItemNotAdded`, `startupItemRemoved` or `startupItemNotRemoved`, and `startupItemState`: 0 not there, 1 on, 2 waiting for approval, 3 not found |
| The ten buttons that start with "Ask:" | Each asks macOS for one permission | `promptAsked`, then `promptReturned` with the permission and what the call came back with. Some calls come back before you have answered: the `permissionState` of a later **Status** is the one that counts |

Two things are easily lost:

- **The events are in memory only**, the last 1,000 of them. Click **Save report** before you quit the host.
- **A client that starts again counts from zero**, and its first report takes the place of the old one. Click **Save report** before anything that ends the client: **Deactivate**, a rung of the ladder, a restart. Only a faulty client is removed first and saved after: its last report stays in its folder, and **Save report** still finds it once the client is gone.

The client writes its report about once a minute, so what has just happened is not in it yet. The steps below wait in two ways, and both have an end:

- **"Wait for the next report"**: click **Status** every half minute until the time after `written`, in the list on the right, is later than what you are waiting for. **Five minutes at most.**
- **"Wait until the client reports"**: click **Status** every half minute until `clientReporting` shows. **Five minutes at most.**

When the five minutes are over, nobody waits any longer: the step says what comes next, or else the table under "When something is wrong" does. No wait ever holds up **Deactivate**.

`clientReporting` needs both of the client's halves at work, P and F. If macOS allowed only one of them, it never shows. One of the lines `client processes` and `client files`, in the list on the right, then has `tooManyClients` and no `success`. In that case the client reports when the other line has `success` and the first number of `clientNotReporting`, the report's age in seconds, is 150 or less.

## The lab tool

It makes known activity of its own, so that what the client counted can be held against it. It is inside the host, at `/Applications/16x Sight.app/Contents/Helpers/S6 Lab.app/Contents/MacOS/s6-lab`, and runs one scenario, named on its command line (`--list` prints the names). It prints one line of JSON: the scenario, the wall clock at its start and end, how long it took, and its counts, by fixed names. It ends with 0 when the scenario did all it set out to do, 1 when it did not (`error` is then the last error number), and 2 for a name it does not know, which runs nothing. A run that takes longer than a minute is ended by the system, as the lab tool asks it to.

It touches nothing but its own: its own children, which end by themselves; `/usr/bin/true`, and `/usr/bin/open` on its own bundle, the only two programs it can start; three small files of fixed text in a folder of its own, `/Users/Shared/S6-decoys`; and one, `S6-fixed-text.txt`, in the test account's Documents folder. It writes over no file and removes none that does not hold its own fixed text.

| Scenario | What it does | When all went well |
|---|---|---|
| `home` | Starts and ends, and says whether it was run in the account's home folder, which the client learns from that start | `inHomeFolder` 1 |
| `forkThenExec` | Starts `/usr/bin/true` 10 times, one after the other, each by a fork and then an exec | `done` 10 |
| `posixSpawn` | The same, 20 times, by the system's one spawn call | `done` 20 |
| `burst` | Forks 40 children at once, each living about 20 milliseconds | `done` 40 |
| `chain` | Forks a chain 40 deep, each waiting for the next | `done` 40 |
| `doubleFork` | Forks a child that forks another and ends at once, so that the last one is taken over by the first process | `done` 1 |
| `openHelper` | Has the system's `open` start a second copy of the lab tool, which lives half a second | `done` 1: `open` did as asked. Whether the copy ran, only the client can say |
| `helper` | What `openHelper` starts. Not run by hand | — |
| `makeDecoys` | Makes the three decoy files and their folder | `done` 3 |
| `openDecoys` | Opens each decoy 10 times for reading and 10 times for writing, and writes nothing | `reads` 30, `writes` 30 |
| `timeDecoys` | Opens the first decoy 20,000 times for reading | `done` 20000. `elapsedNs` is the time it took |
| `removeDecoys` | Removes the decoys and their folder | `done` 3 |
| `makeDocument` | Makes the file of fixed text in Documents | `done` 1 |
| `readDocument` | Opens and reads it, at once | `opened` and `matched` say whether it could. A refusal is a result, and the exit status is still 0 |
| `readDocumentDetached` | The same, once the process that started the lab tool is gone | `detached` 1, and the same two |
| `removeDocument` | Removes that file | `done` 1 |

The trees are compiled, analyzed and read here, and never run on a development Mac: they are seen working first on the test Mac.

## The three sittings

Below, "you" is the owner, and "the agent" is the coding agent that works on the test Mac. Every step says whose it is. A step of yours starts with what it is, why it is yours and what waits on it. The times are estimates.

| Sitting | What it is for | How long | Your hands-on part |
|---|---|---|---|
| 1 | Installing, the permission databases, the first approval, the lab tool's trees and decoys, and the first three rungs of the ladder, timed | About 2 and a half hours | About 25 minutes |
| 2 | The list of permissions, what a program inherits from Terminal, startup items, a restart, and a crash if you choose | About 2 and a half hours | About 45 minutes |
| Before 3 | The browsers' signatures, read on the test Mac, and a second signed build that knows them (steps P1 to P3) | Not one sitting: a review comes between P2 and P3 | About 20 minutes |
| 3 | What the client costs: a fixed workload without it and with it, an hour of ordinary use by the agent, and rung 4 | About 2 and a half hours | About 15 minutes |

**In all, about 105 minutes of your own time.** That leaves out what comes before sitting 1: the first signed build (steps B0 to B4 above), and taking spike S1's filter and host off the test Mac. It also leaves out what only comes when something is left after a removal: a restart at the start of a sitting, or the way back in 3.10.

### Who does what

**One yes from you at the start of a sitting** (`docs/decisions.md` #99), in chat on that Mac, covers that sitting's steps marked as the agent's: **Activate**, **Deactivate** at the sitting's ordinary end, the clicks in the permission prompts the spike measures, the lab tool's scenarios and the workload. The agent lists the steps by number when it asks.

**Yours each time**, whatever the step:

- every password and Touch ID, wherever macOS asks for one. The agent stops, and says which window asks and what for;
- the client's approval in System Settings, the first time and whenever macOS asks for it again;
- Full Disk Access on or off, for the client, the host or Terminal;
- a yes before a switch in System Settings is changed for one of the other permissions, one yes for each place, asked for before the first click there. The yes names every change of that place. The agent then does the clicking, and nothing the yes did not name;
- anything with `sudo` or `tccutil` in it, which you type yourself and only if you want to;
- looking up a process's number, in 2.12 and P2;
- the restarts, and the login after each;
- every rung of the ladder past the first, and every rung, the first included, when something is wrong: the table below says when that is;
- anything that is not in this runbook.

A switch of Full Disk Access is always flipped by your own hand. The agent never touches that list, with or without a yes.

**Stay within reach while the client is loaded**: in the room and able to step in, not at the screen. The ladder at the top of this file lies beside the Mac, on paper or on another device.

### When something is wrong

**Go to the ladder yourself, and end the sitting,** when the Mac hangs, or gets so slow that it cannot be used, or does something odd it did not do before the client was loaded. If the agent stops answering, look at the Mac first: it may be the Mac and not the agent.

**The agent goes by what it reads, never by its own judgement.** A client that is faulty is not the agent's to remove. When a line of this table that says **Stop** fits, the agent writes down the time and what it read, and tells you which line it was. It clicks nothing more in the host or in System Settings until you have removed the client. From then on every rung is yours, the first included. Open the ladder, and go to the sitting's last steps: in 1.16 and 2.13 the click on **Deactivate** is then yours; in sitting 3 you click it before 3.9, and 3.10 follows.

| What the agent reads | What it means | What the agent does |
|---|---|---|
| In the report's line `messages`, the number after `notNotify` or after `notOnList` is not 0. The agent looks at that line first, each time it reads a report | The client is getting events nobody asked for | **Stop** |
| `activationCompleted` has not shown five minutes after you approved the client | Nobody can say what state it is in | **Stop** |
| `reportMissing`, `reportNotDecoded` or `reportTooLarge`, still there four minutes after `activationCompleted` or at the end of a wait | The client runs, and nobody can read what it does | **Stop** |
| `clientNotReporting` with a first number above 150 at the end of a wait | The client wrote reports, and has stopped. While you have it switched off in 1.14 or 1.15, that is the answer the step asks for, and the step goes on | **Stop** |
| The time after `clientStarted` changes from one click on **Status** to the next, and no step had just ended the client | The client ends by itself, and macOS starts it again | **Stop** |
| `deactivationFailed`, or no answer five minutes after **Deactivate** | The client was not removed | **Stop**: the next rung is yours |
| After a removal, or at the start of sitting 2 or 3: the client's line in `systemextensionsctl list` says that it waits for a restart, or there is no line and **Status** still gives `statusFound`, or `deactivationCompletesAfterRestart` has just shown | The client is removed but for a restart. Spike S1 saw this after `deactivationCompleted`: "terminated waiting to uninstall on reboot" | Not faulty: you restart the Mac, as in 1.16, and the agent looks again |
| After `deactivationCompleted`, or at the start of sitting 2 or 3, a line for the client in `systemextensionsctl list` in any other state; or, once that restart is done, any line, or `statusFound` | The last removal did not reach its end | **Stop**: no step comes before the rungs, from the first on |
| `clientNotReporting` with a first number of 150 or less at the end of a wait | The client is at work and writes its report. macOS refuses it Endpoint Security: the third and the fifth number say how often | Not faulty: go on as the step says |
| `activationFailed`, and then `statusNone` after a click on **Status** | Nothing was loaded, and there is nothing to remove | Write down the code, click **Save report**, quit the host and hand back: the sitting is over. If `statusFound` shows instead: **Stop** |

**The agent stops and asks you** as well when macOS shows a window the step does not name, or when a step gives something other than what it says to expect and does not say how to go on.

An answer that is not the one expected, and is in no line of the table, is not a failure. It is what the spike is for: write it down and go on.

### Before the first sitting

- **The review is done.** The commit the build is made from is one the full independent review has read.
- **You make the signed build**, on the development Mac: steps B0 to B4 above, with `Scripts/spikes/s6-es/build --signed` as the command of step B3. They are yours because they use your Apple developer account and your signing key, which no agent may touch. Sittings 1 and 2 wait on them, and sitting 3 waits on a second build ("Before sitting 3" below). The capability (B0) lets the client ask for Endpoint Security at all; the profile check (B2) shows that the build can run on the test Mac and nowhere else; the USB drive (B4) keeps macOS from marking the app as downloaded.
- **Spike S1 is off the test Mac**, its filter and its host: `systemextensionsctl list` has no line for its filter, and there is no "16x Sight.app" in `/Applications`. Its host's **Deactivate** and a restart brought that about on 23 December 2026, and the app in the Trash alone had not (the end of "Read this first" above). Step 1.2 looks, and stops if it is not so. Taking it off is yours because it needs a restart and a login. The first activation waits on it, since the two hosts have the same name and identifier.
- **No personal account is signed in** on the test Mac while a sitting runs: no mail, no cloud storage, no browser profile of yours. The client counts what every program there does.
- **The agent does not itself run in the Terminal app.** It runs in an app of its own, or in another terminal. Steps 2.6 and 2.7 quit Terminal, change its permissions, and compare what is started from it with what the agent starts: an agent inside Terminal would be ended by them, and would spoil the answer.
- **For step P2 and sitting 3 only**: Xcode, or its command line tools, and a copy of this repository on the test Mac. No commit and no push is made from there.

In a sitting, the agent's shell and your Terminal use these names. Set them again in every new window, with the sitting's number in place of `<n>`. Pasted as it stands, the last line is refused by the shell, so that no result lands in another sitting's folder:

```
LAB_APP="/Applications/16x Sight.app/Contents/Helpers/S6 Lab.app"
LAB="$LAB_APP/Contents/MacOS/s6-lab"
RESULTS=~/S6-results/sitting-<n>
```

The notes go into `notes.txt` in that folder: each step's time, what the lists showed, each window macOS put up and where it sent you, and anything odd. This runbook quotes no prompt. An agent may not be able to read macOS's own windows, so a wording you want kept is one you type.

### Sitting 1

| Your steps | About |
|---|---|
| 1.1 Your yes | 2 minutes |
| 1.6 Full Disk Access for the host, on and off again | 5 minutes |
| 1.7 The first approval of the client | 3 minutes |
| 1.9 Full Disk Access for the client | 2 minutes |
| 1.14 Rung 2, off and on | 5 minutes |
| 1.15 Rung 3, off and on | 5 minutes |
| 1.16 What the removal needs of you: nothing, an approval, or a restart and the login | 5 minutes |

**1.1 Your yes for the sitting.** *You.*

**Yours:** one yes in chat on the test Mac, for the steps below that are marked as the agent's. It is yours because a program that runs as root is loaded only when you say so. The whole sitting waits on it.

**1.2 The Mac as it stands.** *The agent.*

`mkdir -p ~/S6-results/sitting-1`, then write down the version and the build number `sw_vers` prints. Then `systemextensionsctl list`, which only reads: no line may name `com.16xbrains.sight.filter` or `com.16xbrains.sight.endpointsecurity`. If one does, or if `/Applications/16x Sight.app` is there already, stop: spike S1 has not been removed. What that command prints holds the Team ID, so it is never copied anywhere.

**1.3 Check the archive and install one copy.** *The agent.*

Copy the two files from the USB drive to `~/Downloads/S6`, then:

```
cd ~/Downloads/S6
shasum -a 256 -c SHA256SUMS
ditto -x -k s6-host-<version>.zip .
xattr -p com.apple.quarantine "16x Sight.app"
```

Expected: `OK`, and at the end `No such xattr`. If anything else is printed, stop, and do not remove the attribute. Move the app to `/Applications`, so that it is the only "16x Sight.app" on the Mac; a copy left from spike S1, in Downloads for example, goes to the Trash. Open it from `/Applications`. The event list starts with `hostStarted`.

**1.4 The decoy files (question 4).** *The agent.*

`cd ~ && "$LAB" makeDecoys >> "$RESULTS/lab.jsonl"`. Every line the lab tool prints goes into that one file. Expected: `done` 3 and `error` 0.

**1.5 The permission databases, without Full Disk Access (question 2).** *The agent.*

Click **Try permission databases**. Expected: every database that is there refused, `databaseTried systemWide 0 0 1` for example (not opened, nothing read, error 1), and `containersListed 0 0 1`. Click **Save report**: `reportMissing`, since there is no client yet, and `reportSaved 0`.

**1.6 The permission databases, with Full Disk Access (question 2).** *You, then the agent, then you.*

**Yours:** you let the test host read almost every file on this Mac, for a few minutes, so that it can try the same files again. It is yours because Full Disk Access is one of the widest permissions macOS has, and macOS asks for your password. What waits on it is question 2: whether the product could ever show permissions given before it was installed. In System Settings → Privacy & Security → Full Disk Access, switch "16x Sight" on. If it is not in the list, add it with the + button, from `/Applications`.

The agent: quit the host and open it again, whether macOS offers that or not: a program that was already running may not have the permission until it starts anew, and the answer would be a false no. Click **Try permission databases**, and write down which were opened now. Click **Save report**.

Then you, in the same place: switch it off, and take "16x Sight" out of the list with the − button. The host needs it for nothing else until sitting 2.

The agent: quit the host and open it once more, for the same reason. Click **Try permission databases**: every one refused again, as in 1.5. Write down any that is not.

**1.7 Activate the client, and its first approval (question 6).** *The agent, then you.*

The agent: click **Activate**. Expected: `activationAsked`, then `activationNeedsApproval`.

**Yours:** you allow the client to be installed. It is yours because this is the moment a program of ours gets to run as root on this Mac, and macOS asks an administrator for that, with a password. Everything after this step waits on it. Follow macOS to System Settings → General → Login Items & Extensions, and switch the client on: under Endpoint Security Extensions with its ⓘ button, as the documentation has it, or under Extensions on the "By App" tab, as spike S1 saw it (**Verify**). Write down where you found it, and what macOS said on the way there.

Expected then: `activationCompleted`, within five minutes.

**1.8 The client without Full Disk Access.** *The agent.*

Wait two minutes and click **Status**. Expected: `statusFound 1 0 0` and the version stamp, and `clientNotReporting`. Its second and fourth numbers are 0. Its third and fifth go up with each new report, about once a minute: each of the two clients is refused, and asks again about every 30 seconds. If `reportMissing` shows instead, wait two minutes more and click once more. If it still shows, the client cannot write its report on this macOS: the table's line on `reportMissing` holds.

**1.9 Full Disk Access for the client.** *You, then the agent.*

**Yours:** you give the client the permission without which macOS lets no program listen to Endpoint Security. It is yours because it is Full Disk Access again, this time for a program that runs as root, and macOS asks for your password. Every measurement waits on it. In System Settings → Privacy & Security → Full Disk Access, switch "16x Sight (S6 spike)" on. macOS should have put it in the list by itself (**Verify**). If it is not there, write that down and tell the agent, and the sitting goes to 1.16.

The agent: write down the time of the switch, then wait until the client reports. Expected: both clients start within about 30 seconds, and the report that says so comes within two minutes. In the report, the lines `client processes` and `client files` each show `success 1`. If one of them shows `tooManyClients`, write it down and go on with the other: that client's part stays unanswered.

If the five minutes run out and the first number of `clientNotReporting` is 150 or less, the switch was not enough on this macOS. Write that down and go to 1.16: it is an ordinary end.

**1.10 The home folder.** *The agent.*

`cd ~ && "$LAB" home >> "$RESULTS/lab.jsonl"`. Expected: `inHomeFolder` 1. Wait for the next report: `homeFolder known`. If it reads `homeFolder unknown`, write down the number after `refused`, and go on.

**1.11 The process trees (question 3).** *The agent.*

One at a time, in this order. After each, wait for the next report, and copy its `tree`, `lab` and `lineage` lines into the notes. The first three rows are read from the same number, the most children any one lab process has made, so their order matters.

| Row | What to run | What the next report shows if every child was seen |
|---|---|---|
| a | `"$LAB" forkThenExec >> "$RESULTS/lab.jsonl"` | `tree burst seen 10` |
| b | `"$LAB" posixSpawn >> "$RESULTS/lab.jsonl"` | `tree burst seen 20`. If it still reads 10, Endpoint Security reports no fork for a child made by the spawn call. Either is the answer |
| c | `"$LAB" burst >> "$RESULTS/lab.jsonl"` | `tree burst seen 40 expected 40` |
| d | `"$LAB" chain >> "$RESULTS/lab.jsonl"` | `tree chain seen 40 expected 40` |
| e | `"$LAB" doubleFork >> "$RESULTS/lab.jsonl"` | `tree doubleFork seen 1 expected 1` |
| f | `"$LAB" openHelper >> "$RESULTS/lab.jsonl"` | `tree openHelper seen 1 expected 1` |

If the first report after row a shows `lab starts 0`, the client does not take the lab tool as ours. Write that down with the `lineage` line, and run the other rows all the same.

**1.12 The decoys (question 4).** *The agent.*

`"$LAB" openDecoys >> "$RESULTS/lab.jsonl"`, then `cat /Users/Shared/S6-decoys/decoy-1.txt`. The next report should show `open decoys read by ourLab 30`, `open decoys write by ourLab 30` and `open decoys read by apple 1`. More opens by `apple` may be macOS's own programs looking at the files: write down how many.

**1.13 Save before the drill.** *The agent.*

Click **Save report**. The next steps end the client, and its counts with it.

**1.14 Rung 2 of the ladder, timed.** *You, then the agent, then you.*

**Yours:** you take the client's Full Disk Access away while it runs, and give it back. It is yours because every rung past the first is, and because macOS asks for your password. What waits on it is whether this rung can be counted on when a client misbehaves: nobody knows yet whether a client that is already running goes deaf at once. In System Settings → Privacy & Security → Full Disk Access, switch "16x Sight (S6 spike)" off, and tell the agent.

The agent: write down the time and the number after `lab starts`. Run `"$LAB" forkThenExec >> "$RESULTS/lab.jsonl"`, wait for the next report twice, and write down whether that number went up. If no report comes, the switch silenced the client altogether: that is an answer too. Then tell you.

Then you, in the same place: switch it on again.

The agent: run the same line once more, and write down whether the number goes up now, five minutes at most. If it does not, go on: the next step starts the client anew.

**1.15 Rung 3 of the ladder, timed.** *You, then the agent, then you.*

**Yours:** you switch the client off where you approved it in 1.7, and on again. It is yours because it is the rung you would use on a client that keeps coming back, and macOS asks for your password. What waits on it is the time it takes, and whether the client ends at once. Switch it off, and tell the agent.

The agent: write down the time, and click **Status** every half minute until the first number of `clientNotReporting` is above 150, five minutes at most: the client has then written nothing for two and a half minutes. Write down the numbers of `statusFound`, and the time after `written`, which says when the client wrote last. If new reports still come after five minutes, the switch did not end the client: that is the answer, and the step goes on.

Then you: switch it on again, and tell the agent.

The agent: wait until the client reports, and write down the time. If the five minutes run out, the table says what holds. A first number of 150 or less means that the client is back and refused: write that down, and go on to 1.16 as an ordinary end.

**1.16 The sitting's end, with rung 1, timed.** *The agent, then you.*

If the agent has stopped, by the table under "When something is wrong", point 1 is left out and the click of point 2 is yours, with the ladder open. The rest is the same.

1. Click **Save report**. Do not wait for one more report first: nothing holds up the removal.
2. Click **Deactivate**, and write down the time until `deactivationCompleted` shows, five minutes at most. `deactivationNeedsApproval` says that macOS waits for something only you may answer. After `deactivationCompletesAfterRestart` the client may stay loaded until the restart of point 6. `deactivationFailed`, or no answer in five minutes: stop, as the table says.
3. `systemextensionsctl list`: is there a line for `com.16xbrains.sight.endpointsecurity`? Write down yes or no, and the state it gives, never the line. A line that says it waits for a restart is no failure, whichever event showed: after `deactivationCompleted`, spike S1 saw its filter's line as "terminated waiting to uninstall on reboot". A line in any other state after `deactivationCompleted`: stop, as the table says. Then click **Status**, and write down what it gives: `statusNone`, or, while a restart is awaited, perhaps a `statusFound` whose third number is 1 (**Verify**).
4. Click **Save report** once more, for the events, and quit the host. The events are now in a file, and a restart loses none.
5. `cp ~/Library/Application\ Support/com.16xbrains.sight/S6/s6-*.json "$RESULTS/"`.
6. If point 3 gave no line and `statusNone`, the client is gone, and the sitting is over. If there was a line, or `statusFound`, or if `deactivationCompletesAfterRestart` showed: say that the Mac needs a restart now, whether or not macOS asks for one. After it, set the names again, open the host, and do point 3 once more. Now there must be no line, and `statusNone`. Write down that it is so, and quit the host. Anything else after the restart: stop, as the table says.

**Yours:** what the removal may need of you: an answer in System Settings after `deactivationNeedsApproval`; and, when the agent says so in point 6, a restart from the Apple menu and the login after it. They are yours because the first decides about a program that runs as root, and the second takes your password and ends the agent, which you then start again. What waits on them is the end of the sitting, and the next one, which cannot start while the list has a line: until the agent has told you that the list shows no line, the client may still be loaded, so stay within reach. If the agent has stopped because the removal failed, go on down the ladder, from rung 2 to rung 4, until there is no line. The sitting is not over before that.

The host stays in `/Applications` for the next sitting, and so do the decoys.

**Yours, and only if no later sitting follows:** the client's row in Full Disk Access. Between sittings it stays as it is, since without the client it does nothing. If the spike ends here, switch "16x Sight (S6 spike)" off and take it out with −. It is yours because it is Full Disk Access. Nothing else waits on it. The agent then removes the decoys as in 3.8, moves the host to the Trash, and tidies up as in 3.12.

**1.17 Hand back.** *The agent.*

The folder, as "What to hand back" below says.

### Sitting 2

| Your steps | About |
|---|---|
| 2.1 Your yes | 2 minutes |
| 2.2 A restart and the login, only if the last removal still waits for them | None, or 5 minutes |
| 2.3 The client's approval, if macOS asks again | 2 minutes |
| 2.4 A yes for each row of the table, and the passwords | 10 minutes |
| 2.5 Full Disk Access for the host | 3 minutes |
| 2.6 and 2.7 Lines typed in Terminal, and Terminal's permissions | 10 minutes |
| 2.8 A yes for each of three places, and a look at Full Disk Access | 4 minutes |
| 2.9 The startup item, only if it was not removed | 1 minute |
| 2.10 A restart, and the login | 5 minutes |
| 2.12 Ending the client by hand, only if you want to | 3 minutes |
| 2.13 What the removal needs of you, as after sitting 1 | 5 minutes |

**2.1 Your yes for the sitting.** *You.*

**Yours:** as in 1.1, one yes in chat for the steps marked as the agent's. It is yours because the client is loaded again. The whole sitting waits on it.

**2.2 The Mac and the build.** *The agent, then you.*

The agent: `mkdir -p ~/S6-results/sitting-2`, and set the three names again. Write down what `sw_vers` prints.

First, no client may be loaded: `systemextensionsctl list` has no line for `com.16xbrains.sight.endpointsecurity`, and in the host a click on **Status** gives `statusNone`. Write down that it is so. If the line says that it waits for a restart, or there is no line and `statusFound` shows, the last removal lacks only the restart: quit the host, say so, and after the restart look once more. A line in any other state, or anything left after the restart: stop, as the table says, before anything else is done.

**Yours, and only if the agent says so:** a restart from the Apple menu, and the login after it, as in 1.16. It is yours because the login takes your password, and the restart ends the agent, which you then start again. The whole sitting waits on it: no client is loaded beside what is left of the last one.

The agent, once nothing is left: if a new build was made since sitting 1, check and extract it as in 1.3, quit the host, and in Finder replace the app in `/Applications`; write down what macOS says to that. Open the host.

**2.3 Activate.** *The agent, then you.*

The agent: click **Activate**.

**Yours:** the approval, if macOS asks for it again, as in 1.7. For spike S1's filter it asked, with the password, each time the extension had been removed. It is yours because it is the same decision as the first time. The rest of the sitting waits on it. If the agent tells you that the client is refused, its Full Disk Access went away with the last sitting: give it back as in 1.9.

The agent: wait until the client reports. If the five minutes run out and the first number of `clientNotReporting` is 150 or less, the client is refused: say so, and once the permission is back, wait until the client reports once more. If it is still refused then, write that down and go to 2.13: it is an ordinary end.

Then the agent runs `cd ~ && "$LAB" home >> "$RESULTS/lab.jsonl"`, and waits for the next report: `homeFolder known`.

**2.4 The host's permissions, one at a time (question 1).** *The agent, then you.*

**Yours:** one yes for each row of the table, asked for before its button is clicked, and your password where macOS asks for one. The yes covers every change of that row, and no other: the answer to the prompt, or the switch itself where the prompt only leads there; the switch off and on; the host out of the list; and off again in 2.8 if it is still on. They are yours because each is a privacy setting of this Mac, even though it is only the test host's. What waits on them is the first question of the spike: which of these changes Endpoint Security tells a program about, and which it misses.

The agent, for each row of the table:

1. Say which permission comes next and name each of its changes, for example "Camera, for 16x Sight: allowed when macOS asks, by the prompt or by the switch; then off, on, and out of the list; and off in step 2.8 if it is still on", and wait for the yes. A row that gets none is left out, and the notes say so.
2. Click the row's button. When macOS asks, choose to allow. For the microphone alone, choose to refuse, so that a refusal is seen too. Some prompts only lead to System Settings, and the answer is the switch there: write that down.
3. In the row's place in System Settings → Privacy & Security, switch "16x Sight" off, then on, about 15 seconds apart. (If it was off already, on, off and on.)
4. If the list has a − button, take the host out of it. If it has none, write "no removal here".
5. Write down the time of each action. Wait for the next report, and write next to each action how many `permission` lines came for it, and copy them: they hold fixed words only. None is an answer too.

If macOS wants to quit the host to go on, click **Save report** first. A row that takes longer than six minutes is written down as far as it got, and left.

| Row | Button | Place in System Settings → Privacy & Security (**Verify**) |
|---|---|---|
| a | **Ask: camera** | Camera |
| b | **Ask: microphone** | Microphone |
| c | **Ask: screen recording** | Screen & System Audio Recording |
| d | **Ask: accessibility** | Accessibility |
| e | **Ask: input monitoring** | Input Monitoring |
| f | **Ask: Documents folder** | Files & Folders, under the host |
| g | **Ask: automation** | Automation, under the host. It asks for the Finder, and sends it nothing |
| h | **Ask: contacts** | Contacts |
| i | **Ask: calendars** | Calendars |
| j | **Ask: photos** | Photos |

**2.5 Full Disk Access for the host (question 1).** *You, then the agent.*

**Yours:** the one permission of the list that no app can ask for. It is yours because it is Full Disk Access, and macOS asks for your password. The last row of question 1 waits on it. In System Settings → Privacy & Security → Full Disk Access: switch "16x Sight" on (or add it with +), then off, then take it out with −, about 15 seconds apart.

The agent: write down the times, and the `permission` lines as in 2.4.

**2.6 What a program inherits from Terminal (questions 1 and 3).** *The agent, then you.*

The agent first writes down what Terminal has now, for 2.8 to put back. In System Settings → Privacy & Security, look at Files & Folders (Documents), Automation (the Finder), Accessibility, Input Monitoring, and Screen & System Audio Recording, and change nothing: for each, on, off, or not in the list.

**Yours, before the rest:** tell the agent whether Terminal is in the list of Full Disk Access, and whether it is on. It is yours because that list is, and the whole step waits on it: Full Disk Access covers the Documents folder too, so with it on the four lines below would say nothing. If it is on, either switch it off yourself for this step, and on again in 2.8, or leave the step out.

The agent then makes the file. It has the system start the lab tool on its own, not from Terminal, because macOS may let a program read a file that program made itself (**Verify**):

```
open -n -g -W --stdout "$RESULTS/make-document.json" "$LAB_APP" --args makeDocument
```

If macOS asks whether the lab tool may use the Documents folder, choose to allow, and write that down. Expected in the file: `done` 1. If the file stays empty, look in Finder whether Documents holds `S6-fixed-text.txt`, and go on if it does.

**Yours:** you paste two lines into the Terminal app, twice: once while Terminal may read your Documents folder, and once while it may not. They are yours because the question is about programs started from Terminal itself, and the agent works in a shell of its own, which macOS counts as another app. The lines read one file of fixed text and nothing else. What waits on them is how the product may describe a program that uses the permission of the app that started it. Open a new Terminal window, set the three names, and paste:

```
"$LAB" readDocument >> "$RESULTS/inherit-on.jsonl"
( nohup "$LAB" readDocumentDetached >> "$RESULTS/inherit-on.jsonl" 2>/dev/null & )
```

macOS should ask whether Terminal may use the Documents folder: choose to allow, within a minute, since the lab tool is ended after that. Write down whether it asked, for which app, and whether it asked again for the second line. Wait ten seconds.

**Yours too:** a yes for one switch, once the first two lines have run: Terminal's permission for the Documents folder, off. It is yours because it is a privacy setting of an app that is not the spike's. The second half of the comparison waits on it, and 2.8 puts the switch back as it was.

The agent: ask, and wait for the yes. Then switch Documents off for Terminal in System Settings → Privacy & Security → Files & Folders, and say so.

Then you: if macOS wants to quit Terminal, let it, and open it and set the names again. Paste the same two lines with `inherit-off.jsonl` in place of `inherit-on.jsonl`, and wait ten seconds.

The agent: write down `opened`, `matched` and `detached` of the four lines, and the `permission` lines of the next report whose subject is `terminal`. Then `open -n -g -W --stdout "$RESULTS/remove-document.json" "$LAB_APP" --args removeDocument`.

**2.7 Terminal's other permissions (question 1).** *You, then the agent.*

**Yours:** the same changes for an app that is not ours. They are yours because the first is a line typed in Terminal, and the others ask for your password. What waits on them is whether Endpoint Security tells of another app's permissions as it does of ours. In Terminal, paste `osascript -e 'tell application "Finder" to get version'`, which asks the Finder for its version number, and choose to allow. Then, in System Settings → Privacy & Security, for Accessibility, for Input Monitoring and for Screen & System Audio Recording: add Terminal with the + button, switch it off, and take it out with −, about 15 seconds apart. Where Terminal was in the list before, as the notes of 2.6 have it, switch it off and on instead, and leave it as it was. Full Disk Access for Terminal the same way, only if you want to.

The agent: write down the times, and the `permission` lines whose subject is `terminal`. Terminal has no way to ask for the camera, the microphone, contacts, calendars or photos, so those stay unmeasured for it. Say so in the notes.

**2.8 Undo the sitting's permissions.** *The agent, then you.*

The host first, in the places of 2.4. You said yes to this change of each row there, so the agent does not wait for the yes again: it names each place, and in System Settings → Privacy & Security switches "16x Sight" off where it is still on. A row that was left out has nothing to undo.

**Yours:** a yes for each of the three places below, one at a time, and your password where macOS asks for one. They are yours because they are privacy settings of programs other than the test host. Only one thing waits on them: that this Mac is left as it was found.

| Place in System Settings → Privacy & Security | What changes | What the agent says when it asks |
|---|---|---|
| Files & Folders, Documents, for Terminal | Back to what the notes of 2.6 say | "This lets Terminal, and all that is started from it, read your Documents folder again, or not, as it was before the sitting. It is your app and your folder" |
| Files & Folders, Documents, for "S6 Lab", if it is there | Off | "This takes away what you let the lab tool do in 2.6: read and write in your Documents folder. It is done with it" |
| Automation, the Finder, for Terminal | Back to what the notes of 2.6 say | "This takes away what you allowed in 2.7: that Terminal, and all that is started from it, controls the Finder. It is your app" |

The agent, for each of the three: say the sentence, and wait for the yes. Then make that one change, and no other.

**Yours, by your own hand:** the list of Full Disk Access. Look at it once: "16x Sight" is not in it, and Terminal is as it was before the sitting. What is not so, you change back. It is yours because no agent touches that list. Nothing else waits on it.

The agent: click **Status**. No `permissionState` may read `allowed`, or `limited`, which is allowed in part. That covers nine of the ten rows of 2.4: macOS has no such answer for the Documents folder, and gives none about Terminal or the lab tool. For those, look at the lists in System Settings, change nothing, and write down for each: on, off, or not there.

**Yours, and only if you want to:** `tccutil reset All com.16xbrains.sight`, typed in Terminal. It makes macOS forget every permission answer it holds for the test host, and for no other app. It is yours because it changes the permissions macOS keeps, which an agent never does by a command. Nothing in the spike waits on it: it would show how Endpoint Security tells of a reset, and leave the Mac tidier. Type the line whole: without the identifier at its end it would reset every app's answers.

The agent: wait for the next report, and write down the `permission` lines that came.

**2.9 The host as a startup item.** *The agent, then you.*

The agent: click **Add startup item**. Expected: `startupItemAdded` and `startupItemState 1`; macOS may show a notice about it. If `startupItemNotAdded` shows, write it down and leave out the rest of the step. About 15 seconds later, click **Remove startup item**. Expected: `startupItemRemoved` and `startupItemState 0`. The next report should show two `startupItem` lines, `added` and `removed`, with the app `ours`. If `startupItemNotRemoved` shows, or a click on **Status** still gives `startupItemState 1` or `2`, stop here and say so: a restart comes next, and the host would open at the login.

**Yours, and only if it was not removed:** take "16x Sight" out of the apps that open at login, in System Settings → General → Login Items & Extensions. It is yours because it is a setting of your account that the sitting's yes does not name. The restart of 2.10 waits on it.

**2.10 Restart with the client loaded (question 6).** *The agent, then you.*

The agent: wait for the next report, click **Save report**, and quit the host.

**Yours:** a restart, and the login after it. They are yours because the login takes your password, and because the agent goes away with the restart. What waits on it is whether the client comes back by itself, and how much of the start of the Mac it misses. Restart from the Apple menu. Write down the time the login window shows, wait one minute there, log in, and write down that time. Write down too whether FileVault is on (System Settings → Privacy & Security, yes or no): with it on, the disk is unlocked only at that login, and the client cannot be expected to start before it (**Verify**). Then start the agent again.

**2.11 After the restart (question 6).** *The agent.*

Set the names again, open the host, and wait until the client reports. Expected: `clientReporting`, and after `clientStarted` a time that is after the restart. If the five minutes run out:

- the first number of `clientNotReporting` is above 150: the client did not come back, or not so that anyone can see it. That is an answer to question 6, and the table's line on that number holds;
- it is 150 or less: the client came back, and macOS refuses it. Write that down, leave out the rest of this step and 2.12, and go to 2.13: it is an ordinary end.

Then `cd ~ && "$LAB" home >> "$RESULTS/lab.jsonl"`, wait for the next report, and click **Save report**: the file's `firstMessage`, for each client, holds the wall clock and the time since the Mac started.

**2.12 End the client by hand, if you choose (question 6).** *You, then the agent.*

**Yours, and only if you want to:** you end the client as a crash would. It is yours because it takes `sudo` and your password, and because no agent may look up a process on this Mac. What waits on it is whether macOS starts a client again that has ended, and how long the gap is. Without it, that stays an open question for M5, and nothing else does. First let the agent click **Save report**. Open Activity Monitor, find the process named `com.16xbrains.sight.endpointsecurity`, and read its number (PID). In Terminal, type `sudo kill` and that number. Tell the agent the time, and never write the number down.

The agent: click **Status** every half minute until the time after `clientStarted` has changed, five minutes at most, and write down that time and the last `written` before it. If it has not changed by then, macOS did not start the client again: that is the answer, and the table's line on a first number above 150 holds, so the click on **Deactivate** in 2.13 is yours. If the time changes a second time, the client keeps ending: the table's line on `clientStarted` holds.

If you leave this step out, the agent writes that down and goes on to 2.13.

**2.13 The sitting's end.** *The agent, then you.*

As 1.16.

**Yours:** what the removal may need of you, as in 1.16: an answer in System Settings; a restart and the login, whenever something of the client is left; and every rung if the agent has stopped. They are yours because they decide about a program that runs as root, or take your password. What waits on them is the end of the sitting: stay within reach until the agent has told you that the list shows no line.

**2.14 Hand back.** *The agent.*

The folder, as "What to hand back" below says.

### Before sitting 3: the browsers, and a second signed build

**Sitting 3 does not start without this.** Question 4 asks who opens the files in a browser's profile, and the client knows a browser only by its signature: its signing identifier, with who signed it. Those are read from real installs and never guessed (`CLAUDE.md`, hard rule 8), so the first build cannot have them. They are read with the probe (`Scripts/probe`), which takes a process number, and no agent may look one up (`docs/decisions.md` #64). A probe that finds a program by its exact name waits on a decision of yours and is not built (`docs/planning/backlog.md`, M0-21). Nothing here waits for it: P2 is written for the probe as it is. No client is loaded for these steps, and they can come any time after sitting 1.

| Your steps | About |
|---|---|
| P1 A yes for two browsers | 2 minutes |
| P2 A few lines typed in Terminal, and three facts for each browser handed back | 8 minutes |
| P3 The second signed build | 10 minutes |

**P1 Chrome and Firefox on the test Mac.** *You, then the agent.*

**Yours:** a yes for Google Chrome and Firefox to be installed on the test Mac, if spike S1 did not leave them there, each from its maker's own site: `https://www.google.com/chrome/` and `https://www.mozilla.org/firefox/`. It is yours because it puts two programs of other makers on that Mac (`docs/decisions.md` #65), and macOS may ask for your password. The figures for their profiles wait on it.

The agent, after the yes: install both in `/Applications`, and open each once. Sign in to nothing, and let neither become the default browser.

**P2 The browsers' signatures.** *The agent, then you.*

The agent: build the probe as `Scripts/probe/README.md` says, make the folder `~/S6-work/browsers`, open Safari, Chrome and Firefox with one page each, and say where the probe is.

**Yours:** you type these lines in Terminal, as in session 0 of spike S1, with the probe's place in the first. They are yours because each looks up a process's number, which this repository refuses to an agent. The three reports wait on them.

```
PROBE="<the probe's place>"
"$PROBE" $(pgrep -x Safari) > ~/S6-work/browsers/safari.txt
"$PROBE" $(pgrep -x "Google Chrome") > ~/S6-work/browsers/chrome.txt
"$PROBE" $(pgrep -x firefox) > ~/S6-work/browsers/firefox.txt
```

**Yours too:** you read the three reports, which stay on that Mac, and hand back three facts for each browser: its signing identifier; its team, or for Safari that it is part of macOS and has none; and, yes or no, whether any process below it in the report has another signing identifier. It is yours because the reports hold more than these facts, and nothing else in them leaves that Mac. The second build waits on it.

If the probe can find a program by its exact name by then, the agent makes the three reports, and only the reading is yours.

Then the signatures go into the spike's code (`BrowserSigning`, in `Shared/ProcessClassifier.swift`), as a small change of its own, with its test and its pins, and the full independent review reads it. That happens away from the test Mac. The code has room for one signature for each browser. If the third fact is a yes, it is decided before the second build whether it needs room for more: without it, what those other processes open is counted as another team's or as Apple's, and the result says so.

**P3 The second signed build.** *You.*

**Yours:** steps B3 and B4 once more, on the development Mac, from the reviewed commit that has the signatures: `Scripts/spikes/s6-es/build --signed`, and a new archive on the USB drive. B0 to B2 stay as they are. It is yours because it uses your Apple developer account and your signing key, which no agent may touch. Sitting 3 waits on it.

### Sitting 3

| Your steps | About |
|---|---|
| 3.1 Your yes | 2 minutes |
| 3.2 A restart and the login, only if the last removal still waits for them | None, or 5 minutes |
| 3.4 A yes for one permission | 1 minute |
| 3.5 The client's approval, if macOS asks again | 2 minutes |
| 3.9 Rung 4: the host to the Trash, a restart, the login | 5 minutes |
| 3.10 The client's row in Full Disk Access, and the client itself if it is still there | 2 minutes, or 10 |

**3.1 Your yes for the sitting.** *You.*

**Yours:** as in 1.1, one yes in chat for the steps marked as the agent's. It is yours because the client is loaded a last time. The whole sitting waits on it.

**3.2 The Mac, the build and the workload's folder.** *The agent, then you.*

The agent: as 2.2, with a folder for sitting 3. The look comes first here too: `systemextensionsctl list` has no line for `com.16xbrains.sight.endpointsecurity`, and **Status** gives `statusNone`. The three runs of 3.3 rest on it. What is left is told apart as in 2.2: what waits for a restart gets one, and anything else, or anything left after it, means stop.

**Yours, and only if the agent says so:** a restart and the login, as in 2.2. It is yours because the login takes your password, and the restart ends the agent, which you then start again. The whole sitting waits on it.

The agent, once nothing is left: put the second build (P3) in place of the first, as 2.2 does it. Put the copy of this repository at `~/S6-work/repository`, at the commit the second build was made from.

**3.3 The workload without the client (questions 4 and 5).** *The agent.*

Once with `run=warm-up`, which is not counted, then with `off-1`, `off-2` and `off-3`:

```
run=warm-up
work=~/S6-work/$run
mkdir -p "$work"
for package in SightCore SightNet SightPolicy SightActors; do
    /usr/bin/time -p swift build --package-path ~/S6-work/repository/Packages/$package \
        --scratch-path "$work/$package" > "$work/$package.log" 2>&1
    echo "$run $package status $? $(grep '^real' "$work/$package.log")" >> "$RESULTS/workload.txt"
done
/usr/bin/time -p git clone --quiet https://github.com/swiftlang/swift-format.git "$work/clone" > "$work/clone.log" 2>&1
echo "$run clone status $? $(grep '^real' "$work/clone.log")" >> "$RESULTS/workload.txt"
"$LAB" timeDecoys >> "$RESULTS/lab.jsonl"
```

Then, in Safari, open `https://www.apple.com/`, `https://www.wikipedia.org/` and `https://example.com/`, one after the other, 20 seconds each, and quit Safari. Write down when the run started and ended, and wait one minute before the next.

Each run builds from nothing, in a folder of its own. The builds and `timeDecoys` are what is compared. The clone and the pages depend on the network: they are there for the events they make. The three runs without the client come first and the three with it last, so that it has to be approved only once; a Mac that gets warmer or busier over the hour would count against the client, and the report has to say so. The run of 3.11, with the client gone again, shows how much that was.

**3.4 A permission changed while no client runs (question 1).** *You, then the agent.*

**Yours:** a yes for one permission, the test host's use of the camera: on, and off again. It is yours because it is a privacy setting of this Mac. What waits on it is whether the product has to say that its timeline has gaps: a change made now should never show up in the client's report.

The agent: name both changes, and wait for the yes. Click **Ask: camera**, and choose to allow if macOS asks. If it does not ask, switch "16x Sight" on in System Settings → Privacy & Security → Camera. About 15 seconds later, switch it off there. Write down both times. The camera stays off, and 3.5 changes nothing about it.

**3.5 Activate.** *The agent, then you.*

The agent: click **Activate**.

**Yours:** the approval, if macOS asks for it again, as in 2.3. It is yours because it is the same decision as the first time. The second half of the sitting waits on it.

The agent: wait until the client reports, as in 2.3, and with the same two ways on if the five minutes run out; an ordinary end is here 3.8 and what follows. Check that `statusFound` ends with the second build's version stamp, run `home` as in 2.3, and check that the report shows no `permission` line for the camera.

**3.6 The workload with the client (questions 4 and 5).** *The agent.*

The same block and the same pages, three times, with `on-1`, `on-2` and `on-3`. Then wait for the next report, and click **Save report**.

**3.7 An hour of ordinary use (question 5).** *The agent.*

The agent works for an hour as it would on any day, with the client loaded, and with nothing but what is named here:

- it builds and tests this repository's own packages, in `~/S6-work/repository`, and searches and edits files there;
- it clones these three repositories into `~/S6-work/clones`, and reads and searches them: `https://github.com/swiftlang/swift-format.git`, `https://github.com/apple/swift-argument-parser.git` and `https://github.com/apple/swift-collections.git`. What is cloned is never built and never run;
- it opens the three pages of 3.3 in Safari, in Chrome and in Firefox, signed in to nothing.

It writes down when the hour began and ended, and every ten minutes what it was doing, in a few words. Every ten minutes it also clicks **Status**. If the first number of `clientNotReporting` is above 150, or no report can be read, it waits until the client reports; when those five minutes run out too, the hour is over, and the table says what holds. If the Mac gets slow, the hour is over at once, and the ladder is the owner's. At the end, wait for the next report, and click **Save report**.

**3.8 Save, and remove what the lab tool made.** *The agent.*

`"$LAB" removeDecoys >> "$RESULTS/lab.jsonl"`: expected `done` 3. If `error` is not 0, another file is in that folder, and the lab tool leaves it there: say so. Then copy the saved files as in 1.16, point 5, now and not later: the next step takes the host away. The client stays loaded, since what rung 4 does to it is the question.

**3.9 Rung 4 of the ladder.** *You.*

**Yours:** you remove the client by removing the app it came in, and restart. It is yours because every rung past the first is, and because macOS may ask for your password, and the login takes it. What waits on it is whether taking the app away is enough to be rid of the client, which is what someone who uninstalls the product will do. Quit the host, and move `/Applications/16x Sight.app` to the Trash. Write down what macOS says to that. Restart from the Apple menu, log in, and start the agent again. If the agent has stopped, by the table under "When something is wrong", click **Deactivate** first, as in 1.16: what rung 4 does by itself then stays unanswered.

**3.10 Nothing is left installed.** *The agent, then you.*

The agent: `systemextensionsctl list`. Expected: no line for `com.16xbrains.sight.endpointsecurity`. Write down that it is so. If there is a line, write down its state, never the line, and stop: say so at once, while the owner is there.

**Yours, and only if there is a line:** the client is still installed and may still run, as root, and you take it away before anyone leaves the Mac. First rung 3: switch it off in System Settings → General → Login Items & Extensions, so that it does not run. Then put the host back from its archive, as in 1.3, open it, and click **Deactivate** yourself: rung 1. Then restart the Mac, whether or not macOS asks for it, log in, and start the agent again: until that restart the list may still have a line, as in 1.16. The agent then looks at the list once more. It is yours because every rung is, once something is wrong. What waits on it is that nothing of the spike stays on that Mac. If there is a line even after that restart, leave the switch off, use the Mac for nothing else, tell the lead the same day, and go on with the ladder from rung 5: the spike is not over while there is a line. The host then goes to the Trash again.

**Yours, whatever the list showed:** the client's row in System Settings → Privacy & Security → Full Disk Access, if it is still there: switch it off, and take it out with −. It is yours because it is Full Disk Access. Nothing else waits on it: it leaves the Mac as it was before the spike.

**3.11 The builds once more, with the client gone (question 5).** *The agent.*

Set `RESULTS` again, and run the block of 3.3 from its first line to `done`, with `run=gone`: the four builds alone, with no clone, no `timeDecoys` and no pages. Beside `off-1` to `off-3` it shows how much slower the Mac itself had become over the sitting. If 3.10 still has a line for the client, leave this step out.

**3.12 Hand back, and tidy up.** *The agent.*

The folder, as "What to hand back" below says. Then move `~/S6-work` to the Trash, and `~/Downloads/S6` too unless 3.10 still has a line for the client: the host's archive is in it.

What is left on that Mac, none of it running:

- the client's last report, in `/Library/Application Support/com.16xbrains.sight.endpointsecurity/`, a folder of root's. Removing it is the owner's choice (see the end of the ladder);
- the host's saved files, in `~/Library/Application Support/com.16xbrains.sight/S6/`, and `~/S6-results`. Both may go to the Trash once the lead has said that the results have arrived;
- Chrome and Firefox;
- what is in the Trash, the host and the logs of `~/S6-work` among it, until it is emptied.

The saved files and the reports hold numbers and fixed words. The logs hold paths, and stay on that Mac.

## What to hand back

After each sitting, its folder in `~/S6-results/`, which is kept outside the repository:

- the host's saved files, `s6-report-*.json` and `s6-host-*.json`. They hold numbers and fixed names, by construction;
- the lab tool's lines: `lab.jsonl`, and from sitting 2 `make-document.json`, `inherit-on.jsonl`, `inherit-off.jsonl` and `remove-document.json`;
- from sitting 3, `workload.txt`: the run, the package, whether it built, and the seconds;
- `notes.txt`: the times, what was shown and what was expected, what macOS said and where it sent you, yes and no for each rung, and anything odd;
- the macOS version and build number;
- before sitting 1, the yes and no lines of `Scripts/inspect-profile` (B2) and the lines `build --signed` printed (B3), never its log. Before sitting 3, those lines of the second build;
- from P2, for each browser its signing identifier, its team, and the yes or no about the processes below it, and nothing else of the probe's reports.

A picture of one of macOS's windows only if you took it and cropped it yourself.

**Never leaves that Mac:** any log, those in `~/S6-work` among them; any path that holds a user name; the name of an app, a file or an account that is yours; the Team ID, and so any line `systemextensionsctl list` prints; the Mac's serial number, its name, its Provisioning UDID or any other identifier of it; a process number; and the permission databases, or anything read from them. The agent reads `notes.txt` through for these before it hands it back. The files enter the repository, if they do, only after a check of their form and `Scripts/check-signing-material`.

## Where each question's answer is

In the saved files. The report's fields are described under "What a report holds" below.

| Question | Where to look |
|---|---|
| 1. Which permission changes are reported, and which are missed | `permissionChanges[]`: `kind`, `change`, `right`, `reason`, `subject`, `instigator`, `responsible` and `serviceForm`, in order, with `minute` counted from `clientStarted`; held against the times of 2.4 to 2.8 in the notes. A change with no record is a miss, unless `permissionChangesNotKept` or the kind's `lost` is above 0. The host's own view: `permissionState` in its events. Changes made with no client: 3.4 and 3.5. Startup items: `startupItems[]` |
| 2. Whether permissions given before an install can be read | `databaseTried` and `containersListed` in the host's events of 1.5 and 1.6. They say only whether the files open |
| 3. What a program start says about who started it | `lab.trees[]` and `lab.counts`; `lineage`, and its `presence[]`, which says how often each field was there (`withStartTime`, `withSigningIdentity`, `withParentAndResponsible`) and how often the responsible process was not the parent (`responsibleNotParent`); the kinds' `lost`. What is inherited: `opened` beside `detached` in the four lines of 2.6 |
| 4. What watching files costs | `fileOpens[]`, by entry of the watch list ("The watch list" below) and by opener; the `fileOpen` entry of `kinds[]` with its `handling`; `elapsedNs` of `timeDecoys` and the seconds in `workload.txt`, without the client, with it, and once it is gone |
| 5. How much there is on a working day, and what the client uses | `minutes[]`: `events`, `lost`, `lostByClient`, `handling` and `cost` for each minute of 3.6 and 3.7; `cost` over the run (`userCPUNs`, `systemCPUNs`, `peakResidentBytes`); `run.reportLockHeld` |
| 6. Restart and crash | `clientStarted`, and `clients[].firstMessage`, whose `continuousNs` counts from the Mac's start, in the report of 2.11; the times of 2.10 and 2.12 in the notes; the approval's steps in 1.7, 2.3 and 3.5 |

**A figure of question 4 that could not be measured is given as "not measured"**, never as 0 and never as a guess. That is so for a browser whose signature is not in the build that ran, or that was not opened; and for every entry but the decoys when `homeFolder` stayed `unknown`, or when `homeTargetsAdded` is below 12, the number of the list's places in the home folder. In sittings 1 and 2 no browser is known by its signature yet, so what opens a browser's profile is counted there as another team's or Apple's. A 0 with all of that in place is a real 0, of a Mac that holds few keys and no cloud logins: it says little about a Mac in daily use.

**What the sittings do not answer.** An hour of an agent's work is not a person's working day. Microphone, camera and screen capture in use are not asked of Endpoint Security at all: it has no event for them. The answers go into `docs/engineering/spikes/S6-permission-watch.md`, with each **Verify** of this file confirmed, corrected or carried on.

## The client

One system extension holds two clients, P (processes, permission changes and startup items) and F (opens of the files on the watch list). It only listens, records numbers and fixed cases, and takes no input: no argument, environment value, file or connection is read. It starts from the build's values and the macOS version's text, and nothing else.

### Listening only, by construction

- **The seam.** The client asks Endpoint Security for nothing but what `EndpointSystem` can say: a new client, a subscription, clearing and inverting target-path muting, one target-path mute, and ending a client. A subscription is a list of `EventKind`, whose seven cases are notifications; `EventKind.systemEvent` is the one place a kind becomes the system's event type. The seam has no call to answer a message, mute a process, invert process or program-path muting, unmute program paths, keep a message past its handler, or set how long the system waits. The handler is handed the message alone, never the client.
- **One file calls the system.** `Client/System/EndpointSecuritySystem.swift` makes six calls: `es_new_client`, `es_subscribe`, `es_unmute_all_target_paths`, `es_invert_muting` (the target-path kind only), `es_mute_path` (the two target kinds only) and `es_delete_client`. The package compiles that file but links it into no test, and the check refuses every Endpoint Security call in the tests. The call that ends a client says whether the system did, and the controller counts a refused end (`SetupStep.endClient`).
- **The compile-time guard.** `Client/Core/SystemEvents.swift` stops any build made without the `SIGHT_NOTIFY_ONLY` condition (`#error`). `prove-guard` shows it stopping one, and `Scripts/check-notify-only` pins the file whole, so that the guard stays its first code.
- **The tests.** `SystemConstantsTests` holds each kind to the SDK's notification of its name, and shows that of every event type the SDK declares the reader takes exactly those seven. `ControllerTests` holds each client's calls, in order, to the list above.
- **The reader** reads only a message whose action is a notification, of a type on the list, for its own client; anything else is counted apart (`run.notNotify`, `run.notOnList`, `run.otherClientsKind`), never read.

### What the handler does with a message

The system calls each client's handler for one message at a time, on a thread of its own; the two handlers can run at once, and meet only at the state's one lock. Per message, the handler reads the continuous clock, reads the message, takes the lock once to count, reads the clock again and returns.

- **Read, outside the lock.** The version first. Then each field only from the version that carries it (`ESMessage.h`, `ESMessageCore.h`): the per-kind sequence number from version 2 and the per-client one from 4; a process's terminal from 2, start time from 3, parent and responsible process from 4; a program start's working folder from 3. A process's key is its process number and version, from libbsm's `audit_token_to_pid` and `audit_token_to_pidversion`. Byte strings (signing identifier, team, permission service and subject, opened path) go to the shared classifiers as spans. A string with no bytes but a length is read as empty and counted once (`run.spansWithoutBytes`); a span is never made longer than one byte past the longest input read, so a longer string is too long from its length alone.
- **Never read:** a program's arguments, environment or file descriptors, an executable's path, a startup item's location or program path (only whether each is given), the exit status.
- **Counted, under the lock:** the message, its first-message time (from the message's own time, so no wall clock is read in a handler), the lineage, the permission-change or startup-item record, the file open (its path compared there with the watch list, as the home folder is under the lock), and the time the handler took.
- **It can wait behind:** the other client's handler, the report being made once a minute (`run.reportLockHeld` says how long each held the lock), and the controller's short counts while it starts a client. Nothing holding the lock does I/O, logs or asks the system anything.
- **What it can still allocate:** a home-folder candidate is copied while it is checked, only for our lab tool's program starts and only until a home folder is known. Swift's runtime does its own first-use work (type metadata), which the warm-up does not reach. A count no longer copies a list that a report being written still holds: the report takes copies of the state's lists of its own (`SpikeStateTests` shows the state's storage stays in place after a report).

### Starting, and the report

- Every 30 seconds a timer on one serial queue calls the controller. The first call warms up every table Swift makes on first use (`Warmup`), before any client is asked for.
- **A refused client** is counted by outcome and asked for again after about 30 seconds, for as long as the client runs. It never ends itself.
- **Client P** subscribes to its six kinds and mutes nothing: no process is muted, so no permission change or startup item that a process starts is hidden (`es_mute_process` notes in `ESClient.h`). Only the system's default mutes apply.
- **Client F** clears its target-path mutes, inverts target-path muting, adds the watch list's mute targets, and only then subscribes to file opens. If clearing, inverting or subscribing is refused, the client is ended and asked for again later; it never subscribes without inverted muting, which would hear every file opened on the Mac. A refused mute target is counted and the rest go on.
- **About once a minute** (every second tick), the controller adds the home entries' mute targets if a home folder has become known, samples the client's own use, makes the report under the lock, and writes it outside the lock. The report's write outcome and the lock's time are in the next report.
- **The report's file** is `/Library/Application Support/<the client's identifier>/s6-report.json`. In the repository the client's identifier is empty, so a build made from the repository alone writes no report (`noFolder`). The client runs as root, so the writer trusts nothing it finds there:
  - it makes the folder if it is missing (`folderNotMade`), then opens it as a folder, refusing a symbolic link anywhere in its path (`folderNotOpened`);
  - it refuses the folder unless it is a folder, belongs to the client's user (root) and its mode bits let no group or other user write in it (`folderRefused`). Its access control lists are not read: a folder whose list lets others add or delete files passes this step. The steps that follow still make the temporary file anew, refuse anything already at its name, follow no link, and rename within the folder;
  - it removes a temporary file left from an earlier write (`staleNotRemoved`), so that a link or a pipe left at that name is removed, never written through or waited on;
  - it makes the temporary file anew inside the open folder, refusing anything already there and following no link, without waiting (`notOpened`); writes and closes it (`notWritten`); syncs it to disk (`notSynced`); and renames it over the report within the folder (`notRenamed`).

  Each refusal is counted in the next report, and the client goes on. `ReportFileWriterTests` runs the writer on folders the tests make, as their own user: links in place of the folder or in its path, a file or a pipe in its place, another owner, folders others may write in, a stale file, hard link, link and pipe at the temporary name, and folders at both names. The making of the folder itself follows a link in its parent's path, which only root can plant; the open that comes next refuses it. Not seen by any test: whether the sync is made; that the descriptors are closed when a program starts (`O_CLOEXEC`; the client starts none); the `notWritten` and `notSynced` paths; and that the writer as shipped expects the folder to belong to root (the tests pass their own user).

### The home folder (the one path made from observed text)

The client learns the test account's home folder from one source only: the working folder of a program start of our own lab tool, whose signature the kernel holds valid, is not ad hoc, carries our team and the lab's signing identifier, and was accepted as a development or Developer ID signature (the validation category, which messages carry from version 10; below that version no program is ours). A valid signature alone is not enough: it says only that the code matches it, and a program signed on the Mac can carry any team. The first such folder that is `/Users/` and one plain name wins and is never replaced. It is held only as a `HomeFolder`, which prints as fixed text; it is used to make the watch list's home mute targets and to tell which entry an open was of, and is never opened, written, logged or reported. The report says only whether a home folder is known, and how many candidates were refused while none was. The runbook has the lab tool's `home` scenario run from the test account's home folder each time the client has started.

### Our own identifiers

A program is counted as ours (`ourLab`, `ours`) only with our team, not ad hoc, and a development or Developer ID validation category; one that carries our team without such a signature is counted as another team's. The host's bundle identifier, the lab tool's signing identifier, our team and the client's own identifier are fixed when the client is built (`Client/Core/BuildValues.swift`), and never read at run time: the client reads neither its bundle nor its signature. In the repository each is empty, so nothing is taken to be ours. The extension never compiles `Client/Core/BuildValues.swift` itself: the project names the one file the build script writes at `.build/s6/generated/BuildValues.swift` of the repository instead. With signing off, that file is the pinned file's own bytes; for a signed build, `build-values` fills in its three value lines from the repository's prefix, the local team and the build's stamp (the host's identifier is the prefix, the lab tool's the prefix and `.s6-lab`, the client's the prefix and `.endpointsecurity`). That file never enters the repository.

### Limits

- **It does not see everything.** Events before the client starts, while it is refused, and while it is too busy are not seen; lost events are counted from the sequence numbers, the rest are not. Opens made by programs in the system's default mute set are not heard by client F: only its target-path mutes are cleared.
- **Pointers the SDK marks as never empty are trusted.** Swift cannot test such a pointer, so the reader relies on the header's word for a process, a program start's target and working folder, an opened file, a permission change and a startup item.
- **A client the system ends on its own is not noticed**: the system gives no callback, so it is not asked for again until the extension starts again.
- **No report at stop.** The extension handles no signal, so when it is ended the newest report is up to about a minute old. The controller's `stop` (end both clients, write a last report) is there for the part that decides how a stop reaches it.
- **Memory held now is not sampled**, only the most held at once (`getrusage(2)`); sampling it would need a task port.
- **Opens through another hard link are missed.** Target-path muting applies to the path the file system gives for the open, and makes no provision for a file with several hard links (`ESClient.h`, `es_mute_path`): an open of a watched file by a link outside the watch list is not heard.
- **A lost end leaves its process in the table.** Nothing else says the process is gone, so its entry stays for the rest of the run. The table never grows past 16,384 entries for it: once full, each new process is counted as `tableFull` and not kept, and its fork, start and end go unmatched. The report's `tableHeld` and `tableFull`, and the lost ends counted from the sequence numbers, show how far a run got.
- **A power loss may lose the newest report.** The writer syncs with `fsync(2)`, which on macOS hands the data to the disk without waiting for the disk to store it (`F_FULLFSYNC` would).
- **Every account on the test Mac can read the report.** It is mode 0644 in a folder of mode 0755, by choice, so that the owner can copy it without `sudo`; that includes its per-minute timeline. The test Mac is used for the spike alone.
- **Per-minute counts of file opens are a timeline of activity.** Each minute's row counts the file opens heard. The watch list names the usual places for keys, cloud logins and browser profiles, so once the home folder is known those rows show, minute by minute, when the test account's programs opened files there, browsers among them. The plan bounds this: the client runs only on the dedicated test Mac, with no personal account signed in while it runs, under the fixed workload of each session; the report holds counts and fixed cases only, never a path, a site, a name or a process; and the watch paths are used only to choose which opens are counted.

### To confirm on the test Mac (Verify)

- That a busy client only loses events, which the sequence numbers show, and holds up nothing.
- That two clients in one extension are allowed (`tooManyClients` is counted if not), and whether their handlers run at the same time.
- That the extension may write its report folder in `/Library/Application Support/`.
- That the client is refused as not permitted before it has Full Disk Access, and starts within 30 seconds of being given it.
- That the kernel marks our lab tool's signature valid at its program start, and that its working folder arrives as `/Users/<name>`, with no trailing slash and not by another path to the same folder; otherwise no home folder is learned.
- That target-path muting matches the decoy folder as written (`ESClient.h`: muting applies to the path as the file system gives it).
- Which programs the default mute set hides from client F.
- What the extension is sent when it is deactivated, and whether a last report can be written then.
- The message version the test Mac's macOS sends (from version 10 a message carries the validation category; below it nothing is ours), and the validation category the lab tool and the host show: the client takes them as ours only as development or Developer ID.
- Whether Endpoint Security gives a team for a program signed on the Mac, as against an empty team.
- That an inverted client F with no mute target hears nothing (`ESClient.h` says so); with every target refused it still subscribes.
- Which default mutes apply to client P.
- That the programs on the test Mac keep their files in the places the watch list names ("The watch list" below), and that a target mute is taken for a folder that is not there: a refused one is counted (`addTargetMute`).
- Whether paths arrive in the case they have on disk, or as they were typed.
- The access control lists the new report folder inherits from `/Library/Application Support/` (the writer reads mode bits only).
- The mode and owner of `/Library/Application Support/`, that no symbolic link stands in the report folder's path (the writer refuses one anywhere in it), and the extension's umask, which decides whether the host can read the report.
- How long the report holds the state's lock in the build that ships (`run.reportLockHeld`); a debug build on a full day took about 17 ms.
- Whether the system ever gives a string with no bytes.
- Whether Safari's program is a platform binary with the platform validation category, and whether each other browser carries a Developer ID or App Store category, as the browser rule takes them to.
- Which category a browser running under Rosetta carries. If it is Rosetta's own (8 in `ESTypes.h`), Chrome run that way is counted as another team's (`teamSigned`), not as Chrome: an undercount.
- That the project's settings load, sign and run: the client with its profile and the Endpoint Security key alone, the host with its profile, and the lab tool signed with no profile (if Xcode will not, the lab tool needs an App ID and a profile of its own); that the client need not be sandboxed.
- What the system does with no Mach service name in the client's property list (`man 7 EndpointSecurity` says a deprecated default service is used).
- Whether Endpoint Security reports a fork for a child made by `posix_spawn`, as it does for one made by fork then exec; the lab tool makes and reports both.
- What the git-ignored local signing files may set is not held by `GENERATED`: XcodeGen 2.49.0 does not follow `#include?`, the way both are included, so the generated project is the same bytes with or without them (`prove-guard` shows it with made-up ones that set a team and a signing style). The build script reads both itself, in the signed mode only, and refuses any key their examples do not show; whether Xcode then signs with exactly those settings is seen only in the owner's signed build.

## The allowed events

| Kind | System event | Client |
|---|---|---|
| `processStart` | `ES_EVENT_TYPE_NOTIFY_EXEC` | P |
| `fork` | `ES_EVENT_TYPE_NOTIFY_FORK` | P |
| `processEnd` | `ES_EVENT_TYPE_NOTIFY_EXIT` | P |
| `permissionChange` | `ES_EVENT_TYPE_NOTIFY_TCC_MODIFY` (macOS 15.4 and later) | P |
| `startupItemAdded` | `ES_EVENT_TYPE_NOTIFY_BTM_LAUNCH_ITEM_ADD` (macOS 13 and later) | P |
| `startupItemRemoved` | `ES_EVENT_TYPE_NOTIFY_BTM_LAUNCH_ITEM_REMOVE` (macOS 13 and later) | P |
| `fileOpen` | `ES_EVENT_TYPE_NOTIFY_OPEN` | F |

There are two clients in one extension. Client F inverts its target-path muting to the watch list, so that it hears only opens of the files on the list. Program starts also have a target path, so a single inverted client would hear no program start outside the list; client P keeps the system's default mutes and nothing more. Read or write comes from the open flags, so no close event is needed.

Left out on purpose: every authorization event (they hold an operation until the client answers); writes, closes, renames, deletions and the like, and every lookup event (not asked, and high in volume); signals, task ports and tracing; the events about people's sessions (log-in, lock, screen sharing, remote log-in, `su` and `sudo`: hard rule 11 watches software, never people); and every reserved event type, which the SDK does not document.

## What a report holds

Numbers and fixed cases only. `ReportSchemaTests` walks a fully filled report and fails if a field of any other kind is added: text, bytes, a 32-bit or machine-sized number (a process number is one), a date, a dictionary, or a type that is not a report record. It also fails on a field whose label ends like a path, a name, an identifier, a token or a process number, and if the report's JSON holds any text but a case name.

| What | What is kept |
|---|---|
| Events | Per minute and over the run, by kind |
| Lost events | From the per-kind and per-client sequence numbers. A new client starts its numbers again; the client marks each start, and a start is never read as a loss |
| Message versions | Counted by version |
| Field presence | For process starts, forks and ends: how often a start time, a controlling terminal, a signing identity, a team, a parent and a responsible process were given, and how often the responsible process was not the parent or the parent was not the original one |
| Lab trees | Each of the lab tool's fixed trees, measured against what it should show |
| Timings | Handling-time histograms by powers of two, per kind over the run and per minute |
| Client cost | The client's own CPU and memory |
| Permission changes | The kind (a fixed list; anything else is `other`), the form of the service's text, the subject (ours, Terminal or other) and its identity type, the change, the right, the reason, and who made it and who was responsible, by bucket |
| Startup items | Added or removed, the item type, legacy and managed, the owner as a bucket (system, nobody, an account), who made it and the app, by bucket |
| File opens | By watch-list entry, read or write, and opener (our lab tool, our other programs, a browser, an Apple program, ad hoc or unsigned, another team) |
| The client's running | Whether a home folder is known (never the folder) and the candidates refused; the home mute targets added; messages set apart (not a notification, not on the list, the other client's); byte strings with no bytes; how long each report held the lock; each report write by outcome |

Never kept: paths, names, bundle, signing or team identifiers, user names, permission subjects, audit tokens, process numbers. Observed text is handed to the classifiers as a `Span`, which a function can read and cannot keep; it is compared byte for byte with constants and dropped.

## The watch list

The folders whose file opens client F is told of (`Shared/WatchList.swift`). The list is fixed when the client is built, and none of it comes from any account: each place is the default that public documentation names, read in December 2026. A path only chooses which opens are counted. No folder and no file on the list is ever opened, looked for, stored or reported by the client.

| Entry | Folder | Where it is documented |
|---|---|---|
| `decoys` | `/Users/Shared/S6-decoys/` | The lab tool's own |
| `keys` | `~/.ssh/` | `ssh(1)`, "Files" |
| | `~/.gnupg/` | [The GnuPG manual](https://www.gnupg.org/documentation/manuals/gnupg/GPG-Configuration.html), and [its page on the agent](https://www.gnupg.org/documentation/manuals/gnupg/Agent-Configuration.html) for the private keys inside it |
| | `~/Library/Keychains/` | Apple's [TN3137](https://developer.apple.com/documentation/technotes/tn3137-on-mac-keychains), which names the login keychain's file there |
| `cloudLogins` | `~/.aws/` | [AWS SDKs and Tools Reference Guide](https://docs.aws.amazon.com/sdkref/latest/guide/file-location.html) |
| | `~/.config/gcloud/` | [Google Cloud](https://docs.cloud.google.com/sdk/docs/configurations) |
| | `~/.azure/` | [Microsoft Learn](https://learn.microsoft.com/en-us/cli/azure/azure-cli-configuration) |
| | `~/.kube/` | [Kubernetes](https://kubernetes.io/docs/concepts/configuration/organize-cluster-access-kubeconfig/) |
| `safariProfile` | `~/Library/Safari/`, and `Safari/` and `Cookies/` in `~/Library/Containers/com.apple.Safari/Data/Library/` | No page of Apple's that names them was found. They are the folders [Chromium's importer of Safari's data](https://chromium.googlesource.com/chromium/src/+/main/chrome/common/importer/safari_importer_utils.mm) names, in its public source. It names one more, `~/Library/Cookies/`, for a Mac whose container has no cookies file of its own: that one is not watched |
| `chromeProfile` | `~/Library/Application Support/Google/Chrome/` | [Chromium's documentation](https://chromium.googlesource.com/chromium/src/+/main/docs/user_data_dir.md) |
| `firefoxProfile` | `~/Library/Application Support/Firefox/Profiles/` | [Firefox Source Docs](https://source.firefox.dev/docs/toolkit/profile/) |

`~` is the test account's home folder, which the client learns as "The home folder" above says; until then, client F is told of the decoys alone. A folder that a program was told to use instead is not watched. Neither are the browsers' caches, which they keep elsewhere, nor Safari's website data, which no source read here names, so what the list says of a browser is the least it opens, not all of it. `PlaceholderTests` holds the list, so a change to it is a deliberate one, with its test, its pin and its row here.

## Bounds

| Table | Bound | Past it |
|---|---|---|
| Live processes, keyed by process number and version | 16,384 | Counted as `tableFull`, not kept |
| Rows, one per minute | 1,440 | The oldest row is written over, and counted |
| Permission-change records | 512 | Counted as not kept |
| Startup-item records | 128 | Counted as not kept |
| Observed text read | 4,096 bytes | Not read at all, and classed as too long |
| The report's bytes | 16 MiB | Not written; the largest report the bounds allow is tested to be far under it |

Every table is made in full at start, and nothing the handler calls grows one. The only things Swift makes later are each enumeration's fixed list of cases (`ordered`) and the classifiers' constants, once, on first use; the client touches them all at start, before it asks for a client (`Warmup`, over `ReportEnumerations.all`).

## Placeholders still to confirm (Verify)

The spike's plan does not give these, and the project does not guess identifiers (hard rule 8). Each is held by `PlaceholderTests`, so filling one in is a deliberate change with its test:

- **The browsers' signatures** (`BrowserSigning`): none is filled in, so no opener is counted as Safari, Chrome or Firefox until the probe has read each from a real install on the test Mac. A browser is its signing identifier with its signer, never the identifier alone: Safari's signer is the platform, each other browser's its team, and a signature cannot be made without its signer. A process is that browser only with a validation category of the kind its signer gives (`ESTypes.h`): the platform for Safari, Developer ID or the App Store for the others. A program signed on the Mac can carry any team, so it is never a browser; nor is anything below message version 10, which carries no category (`ESMessageCore.h`).
- **The form of a permission change's service text**: the classifier knows the service names Apple documents for the privacy preferences policy control payload, and accepts each alone or after a lead of letters; it counts which form it saw, so the first session settles it without keeping any text.
- **The first process's number** (`FirstProcess`), 1, by which the lab's open helper is recognised: `launchd(8)` says launchd runs as the first process, not its number.

## What the client must never do (the reviewer's checklist)

1. Subscribe to any authorization event, call any `es_respond_*` function, or set or read a deadline mode.
2. Subscribe to anything outside the seven notification kinds above. They are listed in one file (`Shared/AllowedEvents.swift`) and handed to `es_subscribe` in one place.
3. Read process arguments, environment values or file descriptors (`es_exec_arg`, `es_exec_env`, `es_exec_fd` and their counts).
4. Open, read, inspect or delete any file. The one exception is its report: making the report's folder, opening it and checking its type, owner and mode, removing a stale temporary sibling, writing the temporary sibling and renaming it over the report.
5. Store, log or write any path, process or app name, bundle, team or signing identifier, user name, permission subject, audit token or process number.
6. Take input of any kind: no XPC, socket, file read, environment variable or argument.
7. Use the network, start processes, send signals, suspend processes or take task ports.
8. Mute processes, invert process or program-path muting, or call `es_unmute_all_paths`.
9. Use `es_new_descendants_client`, `es_retain_message`, or any reserved event type.
10. Set `NSEndpointSecurityEarlyBoot`, which makes the system hold up mounts and third-party programs until the client subscribes (`man 7 EndpointSecurity`).
11. Load code at run time, link third-party code, or call an undocumented interface.
12. Block or grow in the handler: no I/O, no sleeping, no waiting, no table without a bound.
13. Build a path from observed text. The single exception is the validated home folder of the test account, used only to make the watch list's mute targets and never opened or recorded.
14. Run on a development Mac (hard rule 1).

`Scripts/check-notify-only` holds the compiled sources to the text that was reviewed, and its tripwires to what they can read of this list (see "The guard"); the review holds the rest.

## The guard

Four things stand behind "listens only": the code as reviewed, the compile-time guard, `Scripts/check-notify-only`, and a full independent review of every change to `Client/`, `Shared/`, `project.yml`, `Config/`, `build-values`, the build script, the check and `prove-guard`. The check is not a proof, and a passing check is never a reason to skip the review.

### What the check is

Two parts, which are not alike.

**Exact pins of every compiled file, and of every file that says what is compiled and how it is signed.** Every Swift file under `Client/` and `Shared/` (rule `audited`), `Package.swift` (`manifest`), `project.yml` (`project`), `build-values` (`generator`), the build script (`build`), every file of the spike's `Config/` and the repository's `Config/Signing.xcconfig` that its configuration file includes (`config`), 39 files in all, is pinned whole, by the SHA-256 of its bytes, in the check's `AUDITED` table, each with one line saying what it is for. The sets of the files of `Client/`, `Shared/` and `Config/` are fixed: a changed, added, removed or moved file fails the check, with a message that says a pin is updated only in a change an independent review has read. This is what holds what the code means and how it is built. In Swift a declaration in any file of a module can change which function a line in another file calls (an overload in an extension such as `extension [UInt8]`, a type named `Darwin`), and no pattern over text follows the language closely enough to refuse every such declaration; so every file of the module is pinned, not only the ones that call the system, and so are the files that choose the module's files, flags, entitlements and signature. Any change to these files needs a full independent review anyway, since the client runs as root.

**The generated project.** `S6ES.xcodeproj` is generated from the pinned `project.yml` and never committed. The check's `GENERATED` table pins each file XcodeGen 2.49.0 writes (`project.pbxproj`, the shared scheme and the workspace data) from the pinned spec, the repository's two values (the product's name and bundle identifier prefix) and the spike's files as they are. Generated in two copies of the repository under folders of different names and depths, the project is the same bytes, so the pins hold wherever the repository is (ruling 1; the generated `BuildValues.swift` stands outside the spike's folder, so its source names no folder above it). The check runs no tool: `prove-guard` and the build script generate the project and refuse it unless every file matches its pin and there is no other file (a stale `xcuserdata` scheme with a pre-action among them; rule `generated`). A change to `project.yml`, to the two values, or to the list of the files of `Client/`, `Shared/`, `Host/` or `Lab/` changes these pins. XcodeGen also reads the configuration file and the file it includes plainly, the repository's signing settings, and writes the team and signing style it finds there into the project; so the project is generated, in `prove-guard`, with those settings beside it. It does not follow `#include?`, the way both git-ignored local signing files are included: the project is the same bytes with or without them, and `GENERATED` holds nothing about them.

The rule for anything pinned (`docs/decisions.md` #82): a file the guard vouches for is pinned by the hash of its bytes; the guard never decides by reading a pinned file as text. Its tripwires read pinned files as text too, but only ever to refuse them. `Package.swift` was once compared line by line with its comments left out; Swift ends a line comment at a carriage return, so code after one got past that reading, and the manifest is now pinned whole like the rest.

Six of them act on the system (`ACTING` in the check): the seam that calls Endpoint Security (`Client/System/EndpointSecuritySystem.swift`), the entry and `main.swift`, the mapping from the seven kinds to the system's event types (`Client/Core/SystemEvents.swift`), the build's values with the report's folder (`Client/Core/BuildValues.swift`), and the report's writer (`Client/Core/ReportFileWriter.swift`). The clean fixture holds copies of these six, and every name they take from a system module is listed in `SYSTEM_NAMES`, which the check holds complete.

A pinned file may break a rule only by an exception the check lists for it (`EXCEPTIONS`): the writer its file calls, the entry its `sysctl` and its timer, the seam its one opt-out of concurrency checking, the protocol and the handler the message's type. The self-test takes each away and expects a finding, so that none stands unused.

To change a pinned file: make the change and have it reviewed independently; in the same change, put the file's new SHA-256 (`shasum -a 256 FILE`) in `AUDITED`, the generated project's new pins in `GENERATED` when the project changes (`prove-guard` names the file whose bytes differ), and, for one of the six, copy it to the same path in `Scripts/fixtures/notify-only/clean/` and add to `SYSTEM_NAMES` any name it newly takes from a system module, with the lists' new SHA-256 in `LISTS_SHA256`. Those edits can also be made together without a review, and the check cannot tell: only the review stops a silent update. `.github/CODEOWNERS` names who must read changes to this folder, the check and its fixtures, and `Scripts/check`, which runs the check and `prove-guard`.

**Tripwires everywhere.** Every rule reads every file, pinned or not, and the tests. Outside the six files that act on the system, nothing may change what they mean: no declaration of a name they take from a system module, or of the `es_`, `ES_`, `O_` and `S_` families; no extension of anything but a plain name of a type the spike declares (all the text between `extension` and its brace is read, so `[T]`, `T?` and `[K: V]` are refused); no operator declared outside a type (`shadow`). No value from a number: no `rawValue:` outside a declaration, no Endpoint Security type built with an initializer (comments before the parenthesis too), through a member type (`Array<es_event_type_t>.Element(0)`), after a parenthesis (`(es_event_type_t)(0)`) or named as a value (`es_event_type_t.self`), no `type(of:)`, no type alias, no initializer used as a value (`T.init`), no pointer made from a bit pattern or made mutable, no raw memory written or reinterpreted (`raw`, `alias`, `forge`, `pointer`). The event, action, mute-kind and message types only in the files that need them (`kind`); the unsafe pointer types only in the reader and the seam; a message read through a subscript, a field of the system's structures or reflection only in the reader (`message`). Then lists of names: files, network, starting a program, signals, hanging or ending, other processes, input, logging, the system's state, loading code, imports, concurrency opt-outs and characters (`io`, `network`, `spawn`, `signal`, `hold`, `ipc`, `input`, `log`, `system`, `loading`, `import`, `sendable`, `ascii`). In every file it reads, the tests and `Package.swift` included, the check refuses, in the raw bytes, a carriage return and every other byte below 0x20 except tab and line feed, and 0x7F, comments and strings included (`control`). The rules that judge code read it with comments and strings blanked out, a line comment ending at a carriage return as Swift ends it; a slash after a name, a number, `)` or `]` is read as a division, not as the start of a regular expression. The lists catch the usual names and every route found so far; they do not prove that a route is absent, and in the tests, the host and the lab tool they are all the check has.

**The host and the lab tool** (`Host/`, `Lab/`) are not pinned: they are scopes of their own, held by tripwires, and the lead's read holds the rest; `prove-guard` shows that no file of theirs is among the client's sources. Both: the imports each folder may use (never `EndpointSecurity`), no Endpoint Security name (`endpoint`), no network, no signal to another process, no loading of code (`dlopen` and the runtime's names), no tool for privileges, permissions, protections, extensions, launch jobs or ending processes (`sudo`, `tccutil`, `systemextensionsctl`, `launchctl`, `csrutil`, `spctl`, `pkill`, `killall`: `tools`), no initializer that names no type (`value`), and, read in code with backticks read only there, no declaration at the top of a file that could take a system name's place, no extension but of a plain name (in the host, of a type `Host/` or `Shared/` declares), no operator outside a type, no `@retroactive`, and no braces that do not balance (`shadow`). The host starts no program (it may add itself as a startup item, `SMAppService.mainApp`, and nothing else through that service), and captures or fetches nothing through a permission it is given: no screen, camera, microphone or input capture, no other app's windows or the pasteboard, no contacts, events or photos (`capture`); it may ask. The lab tool starts programs only in `Lab/Children.c`, and there only by an absolute path, never through a shell or a search of `PATH` (`children`); its C may include only a few headers.

**The configuration files.** `project.yml`, every file of `Config/` and the repository's signing settings are read as text, only to refuse: no key of Endpoint Security's own anywhere, an `INFOPLIST_KEY_` setting included, and in the property lists of `Config/` neither as written nor as parsed, so that a key spelled with an entity (`&#83;` for S) or split by a CDATA section is refused too, as is a property list that cannot be parsed (`plist`); no entitlement beyond the client's one key and the host's seven, a key in a comment counted (`entitlement`); in `Config/S6.xcconfig`, nothing but its one key, with no condition, and its two includes (`settings`); and `ascii` and `control`.

**The test scripts.** `test-build` and `test-lab` are not pinned. The check reads them with the rules marked "everywhere" and with `tools` (`sudo`, `tccutil`, `systemextensionsctl`, `launchctl`, `csrutil`, `spctl`, `pkill`, `killall`, `xcodebuild`, `codesign`, and `open` as a program's name at the start of a string, alone or followed by a space and its arguments, as in `"open"`, `"/usr/bin/open -n built.app"`, a command line for a shell or an f-string; Python's own `open()`, with no quote before it, passes), and refuses either unless its first line is `#!/usr/bin/env -S python3 -I` (`interpreter`). That reading is a tripwire for plain names, nothing more: it does not follow a name built from parts or taken from another module (`test-build` takes the names of the tools it stands in for from the build script, which is pinned), code read from a file and run (`exec`, `runpy`), or a library reached through `ctypes`, and a call is read as a call, never as a bare name (Python's `raise` stands alone). What these scripts run rests on review.

**The layout.** The top of the spike may hold only `Client/`, `Shared/`, `Tests/`, `Host/`, `Lab/` and `Config/`, the files `Package.swift`, `project.yml`, `build-values`, `build`, `README.md`, `prove-guard`, `test-build` and `test-lab`, and what a build writes there (`.build`, `DerivedData`, `S6ES.xcodeproj`, skipped at the top only); a `Package.resolved`, a `.swiftpm` or plugin folder, a manifest for one version of Swift, and any other Xcode project or workspace are refused anywhere (`place`). A symbolic link anywhere in the spike's folder, the generated project at its top included, and a link between the repository's top and the spike's folder or the repository's signing settings (S1's K-1), are refused (`link`); the check and `prove-guard` each refuse to start unless they are where they say they are (S1's K-7).

Where a file sits says which rules read it (folder names compared with case folded): `Client/Core/`, `Client/System/` and `Shared/` get every rule for the client; `Tests/` and `Package.swift` get the rules that keep a test from making a client, starting or ending a program, or loading code (`Process` and `kill` among them), and `Package.swift` is pinned whole; `Host/` and `Lab/` get theirs. A Swift file anywhere else, a file that is not Swift in `Client/`, `Shared/`, `Tests/` or `Host/`, and one that is not Swift or C in `Lab/`, are refused.

A rule that hits our own name or a plain word asks for another name or another wording, never a looser rule. Before it reads anything, the check tests itself on `Scripts/fixtures/notify-only/`: the alarm that bounds its slow cases must cut off a pattern that backtracks, and the comment pattern and the bit-pattern rule must finish in time on lines made to be slow; the comparison of the rules' lists must notice a list changed for a moment, and the lists must be the ones reviewed (`LISTS_SHA256`, so that a name taken out of a list together with its fixture line is noticed); every list, set, mapping and pattern at the top of the check must be among the lists that hash holds (so that `CONTROL` cannot be taken out of it with `LISTS_SHA256` updated: N-b); every fixture line gives exactly the findings it marks, with each finding's text; every name of every list, every spelling and every name in `SYSTEM_NAMES` has a fixture line of its own; the clean fixture's copies of the six files are the pinned ones, and every exception is needed; the control rule reads a folder of no layout too (N-b); the check refuses to start when it is reached through a link; the comparison with `GENERATED` refuses a made-up project changed in each of six ways; and a clean spike laid out as in the repository (three folders down, with a stand-in for the repository's signing settings), its own pinned files pinned as they are, changed once in each of more than two hundred listed ways (a pinned file changed, added, removed, moved or emptied, a carriage return hiding code, a link between the top and the spike, the configuration files given a key or an entitlement, the host and the lab tool given each thing they may not do, and the controls of what they may) gives exactly that change's findings; and a pin is of a file's bytes, not of its text as read. A case is counted only once it has been judged, and one that cannot be set up is a problem (K-4).

The check, `prove-guard` and the spike's other Python scripts run in Python's isolated mode (`python3 -I`, in their first lines and in `Scripts/check`), so that a file such as `hashlib.py` placed beside any of them, or in the folder they are run from, is never imported; `prove-guard` shows it for each script that stands, and that every line of `Scripts/check` that runs one runs it with `python3 -I`.

### What it cannot hold

It reads text, so it cannot prove behaviour. These pass it:

- **A pin updated without a review.** Five things can be changed together in one pull request, and the check then passes: the file, its SHA-256 in `AUDITED`, the clean fixture's copy (for the six files that act on the system), `SYSTEM_NAMES` and `LISTS_SHA256`. An entry added to `EXCEPTIONS`, or any edit to the check itself, is the same case. Only the review stops it.
- **What the pinned code does.** The pins say the code is the code that was reviewed, not that the review was right: which fields of a message the reader reads, whether the handler blocks or grows through a call no list names, whether a bound holds, what a system library does when called.
- **The tripwires' gaps.** The rules are lists and patterns over text. A message held under another name and read through a subscript, or moved by pointer arithmetic, passes them; so does a value of an allowed type built by a route no rule names; a C function reached as a value through a name of our own, a closure (`{ read }()`), a result builder, an implicit return, an `if` expression, a labelled argument or a property wrapper; raw memory read with no pointer type named (`Data(bytes: #dsohandle, count:)`); and functions no list names (`removefile`, `utimes`, `acct`, `clock_settime`, `fsgetpath`, `psignal`, `CFRunLoopRun`, a `CFHost` look-up, key-value coding through `NSSortDescriptor`). In `Client/` and `Shared/` the pins refuse each of these; in the tests nothing does.
- **The tests' other powers.** The tests are read only for the rules marked "everywhere", and they run on the Mac that runs them, as its user: a test may read and write files, use the network, read the keychain and the clock, load code (a plug-in through `CFPlugInCreate`), have another app run a program (an Apple event to Terminal), or write a launch agent that starts a program at the next login. Tests run on development Macs and in CI, never in the extension, and no test binary links Endpoint Security (`Package.swift`, pinned whole).
- **The interpreter.** The check trusts the Python it runs on and its standard library. Isolated mode keeps out files beside it, in the folder it is run from and in `PYTHONPATH`; it does not cover the `python3` found on the path, the system's site-packages (their `.pth` files and `sitecustomize`), or the standard library itself. A changed interpreter or library passes.
- **What a pinned project, configuration file or generator means.** Their pins say they are the files that were reviewed; the review holds what their settings mean. A file and its pin changed together pass.
- **The generated project's tools.** `GENERATED` and the sources proof trust XcodeGen and `plutil`, and the sources proof is only as true as its reading of the project file. Another XcodeGen is refused, never passed.
- **The signed build's values.** A signed build compiles the `BuildValues.swift` that `build-values` writes from the real prefix, team and stamp; `prove-guard` shows the generator with made-up values only. A generator that behaved differently for a real team would be caught only by the build script's own three-line comparison with the real values, and by review.
- **The git-ignored local signing files**, which the configuration files include with `#include?`, are read neither by the check nor by XcodeGen, so `GENERATED` holds nothing about them: a flag, a search path or a condition set there would reach the build without changing any pinned or generated file. What they may set is the build script's to check: in the signed mode it reads both itself, refuses any key their examples do not show, and builds from the bytes it read; with signing off it neither opens them nor copies them. Its reading of the format is its own and not Xcode's, so it refuses every line it does not know. A build started by hand in Xcode has none of this. Neither is the generated file at `.build/s6/generated/` read here, which the build script writes in its own copy, and compares just before the build and again after it.
- **The time between `prove-guard`'s check and its use.** `prove-guard` checks the repository first, then copies the spike, the check and the signing settings from it for its proofs over the next two minutes or so; a writer in the same checkout during that time (another process, an editor saving) changes what is copied after it was checked, and nothing here notices. The build script closes this for a build: it copies the spike once, checks that copy, builds only from it, and compares every file of it, whichever folder it is in, with what was copied: after the tests, just before the build and again after it. What it does not close is a program running as you that writes into the copy itself and puts the file back before the next of these looks.
- **The build script's first moments.** It is the checkout's own `build` that runs, before any check has read it: the copy's check then holds the copied file to its pin, and not the program already running. Run it from a checkout whose `Scripts/check-notify-only` passes.
- **`Scripts/check`'s own shape, beyond what `prove-guard` reads.** `prove-guard` refuses a line of code of `Scripts/check` that holds `s6-es` outside the branch where the check has passed, and any that names the build script or could reach it without its name (it goes into the spike's folder, or has a glob, a brace or a variable after the spike's name). It cannot see the spike's path held in a variable or built from parts, a glob in place of the spike's name such as `Scripts/spikes/*/`, a script that is sourced, a `trap` whose path comes from a variable, or an edit inside another script `Scripts/check` runs before this step, such as `Scripts/check-packages`. Those rest on review of `Scripts/check` and the scripts it runs.
- **The host's and the lab tool's tripwires.** They read text: a name no list holds, a value of an allowed type built by a route no rule names, and every other route the patterns do not follow pass them. The host and the lab tool run on the test Mac as its user; the lead's read holds what they do.

The ways round earlier versions of the check found by the full independent review of 16 December 2026 (60 tries), by the check of both fix rounds (41 tries) and by the last check (26 tries, among them code after a carriage return in a comment of `Package.swift` or of a test) were run again against the version before part 3a: each is refused, is one of the limits above, or is left alone on purpose (a `.build` folder at the top, which the package manager writes; part 3a refuses a `Package.resolved`).

### `prove-guard`

Without building, signing or running anything but XcodeGen into a temporary folder, and without making a client. It refuses to start unless it and the check are where they say they are. A guard must not run what it has not yet checked: so it first runs the check on the spike as it stands and stops on any finding, before it generates a project (XcodeGen would run a spec's `preGenCommand` or `postGenCommand`) or runs any script, and it reads a script's first line before it runs it, never running one that does not start with `#!/usr/bin/env -S python3 -I`; `Scripts/check` runs `prove-guard`, and the spike's `swift test`, and every other step that names this folder, only in the branch where the check has passed, and `prove-guard` reads `Scripts/check`'s shape and refuses any line of code holding the spike's name, `s6-es`, outside that branch, the branch ending at the first line that holds the word `else`, `elif` or `fi`, wherever on it, in a comment too (with made-up shapes it must refuse: the tests after the branch, a second step outside it, the tests in the failing branch, the proof before the check, an `else` with a comment after it or the tests on its own line, an `else` at another indent, an `else` or a `fi` at the end of a line, the name spelt with `./` or in capitals, quoted in halves, or split over two lines). A line that ends in a backslash is read joined to the next. It cannot see the spike's path held in a variable or built from parts, a glob in place of the spike's name such as `Scripts/spikes/*/`, a script that is sourced, a `trap` whose path comes from a variable, or an edit inside another script `Scripts/check` runs before this step, such as `Scripts/check-packages`: those rest on review of `Scripts/check`. It also holds that `Scripts/check` runs the check, `prove-guard` and the test scripts that stand, and that no line of code there names the build script or could reach it without its name (by going into the spike's folder, by a glob, a brace or a variable after the spike's name in a path, or by `eval`, `xargs` or a `find` that runs what it finds), in that branch or out of it, with any argument or none: the script is run by hand, by rule, since its signed mode uses the owner's key (it runs the check and `prove-guard` itself, on its own copy, and `test-build` holds it to that). `prove-guard` adds each of thirty-five ways of running or reaching the build script to `Scripts/check` as it stands, and refuses it each time. Then it runs a copy of the check, of itself and of each of the spike's other Python scripts (each given an argument it does not know, so that it stops at its usage line) with a `hashlib.py` and a `tempfile.py` planted beside each, and shows that none is imported in isolated mode, and that each is without it; the build script, without it, refuses to start. Then the project: XcodeGen must be 2.49.0; the project generated in two copies of the repository, under folders of different names and depths, must be the same bytes and exactly the files `GENERATED` pins, and so must the project generated beside made-up local signing files that set a team and a signing style (XcodeGen does not follow `#include?`); and the sources proof reads the client's sources back from `project.pbxproj` and refuses any list but the pinned Swift files of `Client/` and `Shared/` without `BuildValues.swift`, with `main.swift`, and the one generated `BuildValues.swift`, a file of `Host/`, `Lab/`, `Tests/` or `Config/` among them, any kind of object in the project it does not read (so a legacy or aggregate target, a synchronized folder, a script, resources, headers or frameworks phase, a build rule or a package), a target that is not an ordinary one of its kind with exactly its phases, a copy phase of the host's that writes anywhere but its system-extensions folder (the client alone) or its `Contents/Helpers` (the lab tool alone), so never into the embedded client, a flag, a search path, the sources left out of a build (`EXCLUDED_SOURCE_FILE_NAMES`), the compiler (`SWIFT_EXEC`) or a setting under a condition, an `OTHER_LDFLAGS` in the project's own configurations but `$(inherited)` (it would reach the client through `$(inherited)`), a client not built with `SIGHT_NOTIFY_ONLY` or not linked with exactly `-lbsm -lEndpointSecurity`, and a key of Endpoint Security's own anywhere in the project. It type-checks exactly that list as one module, once without `SIGHT_NOTIFY_ONLY` (which must fail with the guard's message) and once with it (which must pass). It shows that the generator's output with signing off is the pinned `BuildValues.swift`, that its signed output with made-up values type-checks with the client, differs on the three value lines alone and trips no rule, and that it refuses 22 values of a bad shape (a quote, a backslash, a line break, the wrong length, case or type), templates that are not the expected one, and a repository spec whose two values are missing, repeated or of a bad shape. Then it makes each of a set of forbidden edits to a fresh copy and asserts both verdicts for each: the compiler accepts it, and the check refuses it with every rule the edit names. The edits are an authorization event and a notification off the list in the mapping, a response and a file read in the handler, a process mute in the seam, the guard taken out, a test that makes a client, and the review's worst tries: an authorization event subscribed through a member type on an unpinned line of the seam (A1), a program-path mute through a generic helper (A3), the inversion's constant shadowed (A4), the writer's no-follow flag shadowed (C9), the writer's open copied into a second function (P1), a read under a comment that ends in `func` (B2), Foundation imported behind a block comment (C6) and a test that runs a program (T1); and the later check's tries: an overload of `map` in `extension [EventKind]` that makes the seam subscribe to an authorization event (S1), overloads in `extension [UInt8]` that send the writer out of its folder (S2) or move the report's folder (S3), and a type named `Darwin` hidden behind a division (S7), each refused both by its pin and by the repaired tripwire; and the last check's two plantings in `Package.swift` (B1), code after a carriage return in a comment line: a test target made to depend on the system target, and Foundation, an unsafe flag, a remote dependency and a test's file in `S6Shared`'s sources, each refused by the manifest's pin and the `control` rule. An edit to the client is type-checked with the rest of the client; a test's edit is type-checked on its own; an edit to `Package.swift` is type-checked as a manifest, against the toolchain's `PackageDescription`, and never built or run. Then fifteen forbidden edits of the project, each of which XcodeGen accepts, and each refused by the check, by `GENERATED` and by the sources proof: `Host/` or a lab file added to the client's sources, a file added to `Shared/`, a script phase on the host that could sign the embedded client again, `OTHER_SWIFT_FLAGS`, the early-boot key as a setting, a build rule, a package, a library linked into the client, a legacy target in place of the lab tool, the host's copy of the lab tool written into the embedded client's bundle, `Shared/` given to the client as a synchronized folder, a listed source left out of the client's build by `EXCLUDED_SOURCE_FILE_NAMES`, another compiler for the client by `SWIFT_EXEC`, and a library linked from the project's own `OTHER_LDFLAGS` (the last six each refused by the sources proof for its own reason). Last, it shows that nothing unchecked runs: a copy of `prove-guard`, run in a copy of the repository whose spec has a `preGenCommand` and a `postGenCommand`, and in one whose `test-lab` is a shell script, with a stand-in for XcodeGen first on the path, ends with the check's refusal and its own words for stopping there, and the stand-in's marker stays unwritten, so XcodeGen never ran, and with it no command of the spec (these two assertions carry it; a marker for the spec's command could never be written, since the stand-in runs none, so none is asserted; the shell script writes a marker of its own, which must stay unwritten too, so that a `prove-guard` that one day ran it by another route is caught); as a control, a copy of the spike as it stands reaches the stand-in, which writes its marker; and proof 0 alone refuses that shell script by its first line without running it. Every edit is made in a temporary folder that is removed when the script ends, also when it is interrupted; the spike's own files are only read. It takes about a minute and a half.

No source from a GPL-licensed project was read or adapted. The code was written from the macOS SDK's headers and manual pages and from Apple's public documentation.
