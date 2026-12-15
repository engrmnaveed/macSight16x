# s6-es

Spike S6: a small Endpoint Security client of the project's own that only listens, on a dedicated test Mac. It answers how much of the permission watch (PER-1 to PER-8) and of exact process lineage Endpoint Security can support, and what that costs, before milestone M5 is built on it (`docs/planning/roadmap.md` §3, S6; `docs/planning/backlog.md`, M0-14).

What it is, and what it is not:

- **It only listens.** It subscribes to seven kinds of notification event and to no authorization event, so the system never waits for an answer from it. That a client too busy to keep up only loses events, which its sequence numbers then show, is what the SDK's headers imply; it is to be confirmed on the test Mac (**Verify**).
- **It runs on the test Mac only.** Nothing in this folder is installed, activated, loaded or run on a development Mac (`CLAUDE.md`, hard rules 1 and 2). On a development Mac it is tested with `swift test` and, in later parts, built and nothing more.
- **It records numbers and fixed cases only**: never a path, a name, an identifier, a token or a process number.
- **It is a spike, not the product's client.** The product's Endpoint Security client (`Extensions/EndpointSecurity`, M5) is written fresh. `eslogger` is not used anywhere (`docs/decisions.md` #70).
- **It does not see everything**, and the report says what it missed: events lost while it ran, events from before it started, and every kind it does not subscribe to.

## What is here now: the shared code (part 1 of about six)

This part holds no Endpoint Security call. It is the code the client will compile in, written to the client's standard from the start: our code only, no I/O, no logging, nothing that grows without a bound, and no clock read (every time is handed in). It is tested with no client built:

```
DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer swift test --package-path Scripts/spikes/s6-es
```

| Path | What it is |
|---|---|
| `Package.swift` | A package of its own, so that `swift test` reaches the shared code with nothing built, signed or loaded. No dependency; no system module but Foundation, for the report's JSON |
| `Shared/AllowedEvents.swift` | The one list of allowed events: seven kinds, and the client that subscribes to each |
| `Shared/ReportSchema.swift`, `Records.swift`, `Lab.swift`, `MinuteRing.swift` | The report: what is recorded, and its records |
| `Shared/ObservedBytes.swift`, `PermissionClassifier.swift`, `ProcessClassifier.swift`, `WatchList.swift`, `FixedCases.swift` | The fixed classifiers, and the system's small enumerations as fixed cases |
| `Shared/ProcessTable.swift`, `Lineage.swift` | The live-process table and the matching of forks, program starts and ends |
| `Shared/SequenceGaps.swift` | Lost events, from the message sequence numbers |
| `Shared/SpikeState.swift`, `SpikeReport.swift` | Everything the handler counts, the report made from it, and the report's bytes |
| `Tests/S6SharedTests/` | Their tests |

Later parts add the client (`Client/`), the host app (`Host/`), the lab tool (`Lab/`), a build script, a compile-time guard with a script that proves it holds, a raw-text check of the client's sources in the manner of `Scripts/check-watch-only`, and the runbook. A full independent review of the client, this shared code, the check, the build script and the runbook's removal steps comes before anything is loaded on the test Mac.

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

Every table is made in full at start, and nothing the handler calls grows one. The only things made later are each enumeration's fixed list of cases (`ordered`) and the classifiers' constants, once, on first use; the client (a later part) is to touch them all at start, before it subscribes.

## Placeholders still to confirm (Verify)

The spike's plan does not give these, and the project does not guess identifiers (hard rule 8). Each is held by `PlaceholderTests`, so filling one in is a deliberate change with its test:

- **The browsers' signing identifiers** (`BrowserSigning`): none is filled in, so no opener is counted as Safari, Chrome or Firefox until the probe has read each from a real install on the test Mac.
- **The watch list's home entries** (`WatchList`): keys, cloud logins, and the Safari, Chrome and Firefox profiles in the test account's home folder. Only the decoy folder, `/Users/Shared/S6-decoys/`, has a path; the home entries match nothing and mute nothing until their paths are filled in.
- **The form of a permission change's service text**: the classifier knows the service names Apple documents for the privacy preferences policy control payload, and accepts each alone or after a lead of letters; it counts which form it saw, so the first session settles it without keeping any text.
- **The first process's number** (`FirstProcess`), 1, by which the lab's open helper is recognised: `launchd(8)` says launchd runs as the first process, not its number.

## What the client must never do (the reviewer's checklist)

1. Subscribe to any authorization event, call any `es_respond_*` function, or set or read a deadline mode.
2. Subscribe to anything outside the seven notification kinds above. They are listed in one file (`Shared/AllowedEvents.swift`) and handed to `es_subscribe` in one place.
3. Read process arguments, environment values or file descriptors (`es_exec_arg`, `es_exec_env`, `es_exec_fd` and their counts).
4. Open, read, inspect or delete any file. The one exception is writing its report and the report's temporary sibling.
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

The shared code in this part already keeps to the items that concern it: it imports nothing but Foundation, whose JSON encoder is the one system interface it uses, reads no clock, and none of the names that S1's watch-only check refuses (its dynamic, hold and forge lists) stands in `Shared/`, so the raw-text check of a later part can read it as it is.

No source from a GPL-licensed project was read or adapted. The code was written from the macOS SDK's headers and manual pages and from Apple's public documentation.
