# s6-es

Spike S6: a small Endpoint Security client of the project's own that only listens, on a dedicated test Mac. It answers how much of the permission watch (PER-1 to PER-8) and of exact process lineage Endpoint Security can support, and what that costs, before milestone M5 is built on it (`docs/planning/roadmap.md` §3, S6; `docs/planning/backlog.md`, M0-14).

What it is, and what it is not:

- **It only listens.** It subscribes to seven kinds of notification event and to no authorization event, so the system never waits for an answer from it. That a client too busy to keep up only loses events, which its sequence numbers then show, is what the SDK's headers imply; it is to be confirmed on the test Mac (**Verify**).
- **It runs on the test Mac only.** Nothing in this folder is installed, activated, loaded or run on a development Mac (`CLAUDE.md`, hard rules 1 and 2). On a development Mac it is tested with `swift test` and, in later parts, built and nothing more.
- **It records numbers and fixed cases only**: never a path, a name, an identifier, a token or a process number.
- **It is a spike, not the product's client.** The product's Endpoint Security client (`Extensions/EndpointSecurity`, M5) is written fresh. `eslogger` is not used anywhere (`docs/decisions.md` #70).
- **It does not see everything.** The report counts the events it lost while it ran, from their sequence numbers. It does not show events from before it started or while it was refused, opens it is not told of, or any kind it does not subscribe to (see "Limits").

## What is here now: the shared code, the client and its guard (parts 1, 2a and 2b of about six)

Nothing here is built into a program on a development Mac. The shared code and the client's core are tested, and the client's sources are checked and type-checked, with no client made, built, signed or loaded:

```
DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer swift test --package-path Scripts/spikes/s6-es
Scripts/check-notify-only
DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer Scripts/spikes/s6-es/prove-guard
```

`Scripts/check` runs all three.

| Path | What it is |
|---|---|
| `Package.swift` | A package of its own, so that `swift test` reaches the code with nothing built, signed or loaded. No dependency. Three targets: `S6Shared`, `S6Client` (Client/Core) and `S6ClientSystem` (Client/System, compiled and linked into no test) |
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
| `Tests/S6SharedTests/`, `Tests/S6ClientTests/` | Their tests. The client's are driven through a fake system and messages built in memory |
| `prove-guard` | Shows, by type-checking only, that the client does not compile without `SIGHT_NOTIFY_ONLY` and does with it, and that a set of forbidden edits is refused (see "The guard" below) |
| `Scripts/check-notify-only`, `Scripts/fixtures/notify-only/` | The check: the audited files pinned whole, every other Swift file in this folder read for names; and its self-test's fixtures (see "The guard" below) |

Part 3 adds the host app (`Host/`), the lab tool (`Lab/`), the spike's project, the build script and the runbook, and gives `Scripts/check-notify-only` the rules for each (see "The guard"). A full independent review of the client, this shared code, the check and `prove-guard` comes before anything is loaded on the test Mac; the build script and the removal steps are reviewed after part 3.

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
  - it refuses the folder unless it is a folder, belongs to the client's user (root) and no group or other user may write in it (`folderRefused`);
  - it removes a temporary file left from an earlier write (`staleNotRemoved`), so that a link or a pipe left at that name is removed, never written through or waited on;
  - it makes the temporary file anew inside the open folder, refusing anything already there and following no link, without waiting (`notOpened`); writes and closes it (`notWritten`); syncs it to disk (`notSynced`); and renames it over the report within the folder (`notRenamed`).

  Each refusal is counted in the next report, and the client goes on. `ReportFileWriterTests` runs the writer on folders the tests make, as their own user: links in place of the folder or in its path, a file or a pipe in its place, another owner, folders others may write in, a stale file, hard link, link and pipe at the temporary name, and folders at both names. The making of the folder itself follows a link in its parent's path, which only root can plant; the open that comes next refuses it. Whether the sync is made is not seen by a test.

### The home folder (the one path made from observed text)

The client learns the test account's home folder from one source only: the working folder of a program start of our own lab tool, whose signature the kernel holds valid, is not ad hoc, carries our team and the lab's signing identifier, and was accepted as a development or Developer ID signature (the validation category, which messages carry from version 10; below that version no program is ours). A valid signature alone is not enough: it says only that the code matches it, and a program signed on the Mac can carry any team. The first such folder that is `/Users/` and one plain name wins and is never replaced. It is held only as a `HomeFolder`, which prints as fixed text; it is used to make the watch list's home mute targets and to tell which entry an open was of, and is never opened, written, logged or reported. The report says only whether a home folder is known, and how many candidates were refused while none was. The runbook (part 3) has the lab tool run once from the test account's home folder.

### Our own identifiers

A program is counted as ours (`ourLab`, `ours`) only with our team, not ad hoc, and a development or Developer ID validation category; one that carries our team without such a signature is counted as another team's. The host's bundle identifier, the lab tool's signing identifier, our team and the client's own identifier are fixed when the client is built (`Client/Core/BuildValues.swift`), and never read at run time: the client reads neither its bundle nor its signature. In the repository each is empty, so nothing is taken to be ours. For a signed build, the spike's build script (part 3) compiles a file of the same shape in its place, made from the repository's prefix constant and the local signing settings; that file never enters the repository.

### Limits

- **It does not see everything.** Events before the client starts, while it is refused, and while it is too busy are not seen; lost events are counted from the sequence numbers, the rest are not. Opens made by programs in the system's default mute set are not heard by client F: only its target-path mutes are cleared.
- **Pointers the SDK marks as never empty are trusted.** Swift cannot test such a pointer, so the reader relies on the header's word for a process, a program start's target and working folder, an opened file, a permission change and a startup item.
- **A client the system ends on its own is not noticed**: the system gives no callback, so it is not asked for again until the extension starts again.
- **No report at stop.** The extension handles no signal, so when it is ended the newest report is up to about a minute old. The controller's `stop` (end both clients, write a last report) is there for the part that decides how a stop reaches it.
- **Memory held now is not sampled**, only the most held at once (`getrusage(2)`); sampling it would need a task port.
- **Opens through another hard link are missed.** Target-path muting applies to the path the file system gives for the open, and makes no provision for a file with several hard links (`ESClient.h`, `es_mute_path`): an open of a watched file by a link outside the watch list is not heard.
- **A lost end leaves its process in the table.** Nothing else says the process is gone, so its entry stays for the rest of the run. The table never grows past 16,384 entries for it: once full, each new process is counted as `tableFull` and not kept, and its fork, start and end go unmatched. The report's `tableHeld` and `tableFull`, and the lost ends counted from the sequence numbers, show how far a run got.
- **Per-minute counts of file opens are a timeline of activity.** Each minute's row counts the file opens heard. Today the watch list is the decoy folder alone; once the home entries have paths (keys, cloud logins, browser profiles), those rows show, minute by minute, when the test account's programs opened those files, browsers among them. The plan bounds this: the client runs only on the dedicated test Mac, with no personal account signed in while it runs, under the fixed workload of each session; the report holds counts and fixed cases only, never a path, a site, a name or a process; and the watch paths are used only to choose which opens are counted.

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
- Whether paths arrive in the case they have on disk, or as they were typed.
- The mode and owner of `/Library/Application Support/`, that no symbolic link stands in the report folder's path (the writer refuses one anywhere in it), and the extension's umask, which decides whether the host can read the report.
- How long the report holds the state's lock in the build that ships (`run.reportLockHeld`); a debug build on a full day took about 17 ms.
- Whether the system ever gives a string with no bytes.
- Whether Safari's program is a platform binary, as the browser rule takes it to be.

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

- **The browsers' signatures** (`BrowserSigning`): none is filled in, so no opener is counted as Safari, Chrome or Firefox until the probe has read each from a real install on the test Mac. A browser is its signing identifier with its signer, never the identifier alone: Safari's signer is the platform, each other browser's its team, and a signature cannot be made without its signer.
- **The watch list's home entries** (`WatchList`): keys, cloud logins, and the Safari, Chrome and Firefox profiles in the test account's home folder. Only the decoy folder, `/Users/Shared/S6-decoys/`, has a path; the home entries match nothing and mute nothing until their paths are filled in.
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

`Scripts/check-notify-only` holds the sources to what it can read of this list (see "The guard"); the review holds the rest.

## The guard

Four things stand behind "listens only": the code as reviewed, the compile-time guard, `Scripts/check-notify-only`, and a full independent review of every change to `Client/`, `Shared/`, the check and `prove-guard`. The check is not a proof, and a passing check is never a reason to skip the review.

### What the check is

Two parts, which are not alike.

**Exact pins of the audited files.** The files that act on the system are pinned whole, by the SHA-256 of their bytes, in the check's `AUDITED` table. A change to any of them, a missing one, or a new file in `Client/System/` fails the check (rule `audited`), with a message that says an audited file changed and that its pin is updated only in a change an independent review has read.

| Audited file | What it may do |
|---|---|
| `Client/System/EndpointSecuritySystem.swift` | The one file that calls Endpoint Security: make a client, subscribe it to the kinds it is handed (through the mapping), clear and invert its target-path muting, add one target-path mute of the two target kinds, and end it; each call in one place, each saying whether the system did |
| `Client/System/SpikeEntry.swift` | Start the controller with the seam, the writer, the build's values and the macOS version (its one `sysctl`), and a timer that calls it every 30 seconds |
| `Client/System/main.swift` | The extension's entry point: start the entry and hand the main thread to Dispatch |
| `Client/Core/SystemEvents.swift` | The compile-time guard, the one place a kind becomes one of the seven notifications, and the notify action |
| `Client/Core/BuildValues.swift` | The build's values, empty in the repository, and the report's folder, made from fixed text and the build's identifier |
| `Client/Core/ReportFileWriter.swift` | The one file that touches the file system: make and open the report's folder, check it, remove a stale temporary file, write, sync and close the report, and rename it within the folder; it reads no file |

What the audited files rely on is held too. The report's two file names (`ReportFile.name` and `temporaryName` in `Shared/SpikeReport.swift`) are pinned as a block, so that no other file can send the writer out of its folder. Every name an audited file takes from a system module (`open`, `errno`, `Darwin`, `UInt32` and the rest) is listed in the check (`SYSTEM_NAMES`), and the check fails when an audited file takes a name that is on neither that list nor its short list of the spike's own names. The name rules below still run on the audited files, with a few lines pinned as exceptions (the seam's six calls, the writer's file calls, the entry's `sysctl` and timer), each at most once in its file.

To change an audited file: make the change and have it reviewed independently; in the same change, put the file's new SHA-256 (`shasum -a 256 FILE`) in `AUDITED`, copy the file to the same path in `Scripts/fixtures/notify-only/clean/` (the self-test holds the copy to the pin), and add to `SYSTEM_NAMES` any name the file newly takes from a system module.

**Tripwires everywhere else.** Outside the audited files, nothing may change what they mean or make an Endpoint Security value: no declaration of a name an audited file takes from a system module, or of the `es_`, `ES_`, `O_` and `S_` families; no extension of a type the spike does not declare, or of one an audited file declares; no operator declared outside a type (`shadow`). No value from a number: no `rawValue:` outside a declaration, no Endpoint Security type built with an initializer or through a member type (`Array<es_event_type_t>.Element(0)`), no `type(of:)`, no type alias, no initializer used as a value (`T.init`), no pointer made from a bit pattern or made mutable, no raw memory written or reinterpreted (`raw`, `alias`, `forge`, `pointer`). The event, action, mute-kind and message types only in the files that need them (`kind`); the unsafe pointer types only in the reader and the seam; a message read through a subscript, a field of the system's structures or reflection only in the reader (`message`). Then lists of names: files, network, starting a program, signals, hanging or ending, other processes, input, logging, the system's state, loading code, imports, concurrency opt-outs and characters (`io`, `network`, `spawn`, `signal`, `hold`, `ipc`, `input`, `log`, `system`, `loading`, `import`, `sendable`, `ascii`). The lists catch the usual names and every route found so far; they do not prove that a route is absent.

Where a file sits says which rules read it (folder names compared with case folded): `Client/Core/`, `Client/System/` and `Shared/` get every rule; `Tests/` and `Package.swift` get the rules that keep a test from making a client, starting or ending a program, or loading code (`Process` and `kill` among them). A Swift file anywhere else, a file that is not Swift in `Client/`, `Shared/` or `Tests/`, a symbolic link anywhere, and a `project.yml`, `.swiftpm` folder, Xcode project or workspace at the top are refused. `Package.swift`'s code is pinned line by line (`manifest`).

A rule that hits our own name or a plain word asks for another name or another wording, never a looser rule. Before it reads anything, the check tests itself on `Scripts/fixtures/notify-only/`: every fixture line gives exactly the findings it marks, with each finding's text; every name of every list, every spelling and every name in `SYSTEM_NAMES` has a fixture line of its own, so that a name taken out of a list or a pattern made narrower is noticed; the clean fixture's audited files are the pinned ones, and every pinned line stands once in it and is needed there; a clean spike changed once in each of about a hundred listed ways gives exactly that change's findings; and the comment pattern finishes in time on a line of 400 comments.

### What it cannot hold

It reads text, so it cannot prove behaviour. These pass it:

- **What the code outside the audited files does.** Which of the seven notifications each client is handed (`Shared/AllowedEvents.swift`), which fields of a message the reader reads, whether the handler blocks or grows through a call no list names, whether a bound holds, what a system library does when called. The review holds these.
- **A message under another name.** Outside the reader the check knows a message only by the name `message`. A message held under another name and read through a subscript, or moved by pointer arithmetic, cannot be told by text from any other value.
- **Types.** The check does not know the type of an expression. A value of an allowed type built by a route no rule names passes, and so does a C function reached through a name of our own or passed as a labelled argument (`f(x: read)`), which text cannot tell from a variable.
- **The tests' other powers.** The tests are read only for the rules marked "everywhere": a test may still read and write files, use the network, and read the keychain and the clock. Tests run on development Macs and in CI, never in the extension.
- **What part 3 brings.** A signed build compiles a `BuildValues.swift` that the build script makes in place of the pinned one; that file, the project and the build script are held when part 3 gives the check their rules.

The 44 ways round the previous check that the full independent review of 16 December 2026 found are all refused by this one: its 60 tries were run again against it.

### `prove-guard`

Without building, signing or running anything, and without making a client: it type-checks every Swift source of `Shared/` and `Client/` (with `main.swift`) as one module, once without `SIGHT_NOTIFY_ONLY` (which must fail with the guard's message) and once with it (which must pass); checks a copy of the spike as it stands; then makes each of a set of forbidden edits to a fresh copy and asserts both verdicts for each: the compiler accepts it, and the check refuses it with the rule the edit names. The edits are an authorization event and a notification off the list in the mapping, a response and a file read in the handler, a process mute in the seam, the guard taken out, a test that makes a client, and the review's worst tries: an authorization event subscribed through a member type on an unpinned line of the seam (A1), a program-path mute through a generic helper (A3), the inversion's constant shadowed (A4), the writer's no-follow flag shadowed (C9), the writer's open copied into a second function (P1), a read under a comment that ends in `func` (B2), Foundation imported behind a block comment (C6) and a test that runs a program (T1). An edit to the client is type-checked with the rest of the client; a test's edit is type-checked on its own. Every edit is made in a temporary folder that is removed when the script ends, also when it is interrupted; the spike's own files are only read.

No source from a GPL-licensed project was read or adapted. The code was written from the macOS SDK's headers and manual pages and from Apple's public documentation.
