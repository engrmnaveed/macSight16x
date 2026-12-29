# Security and privacy

A tool that sees every connection and runs code as root has to be held to a higher standard than the things it watches. This document sets that standard. It applies to every ticket.

The product is not built yet. This is the standard it is built to, and the threat model it is designed against.

## 1. What we protect

1. **The Mac's connectivity.** Our filter must never be the reason the network is down.
2. **The person's data that we collect**: which programs talk to which services, when, how much, from which folders. On its own this is a detailed diary of someone's work.
3. **Policy integrity**: scopes and rules must not be changed by anything except the person.
4. **Secrets we pass near**: credential files we inventory, process arguments, captured packets.

## 2. Who we defend against

| Adversary | Wants | Defences |
|---|---|---|
| A manipulated or malicious agent running as the user | To leave no trace, widen its own scope, or turn protection off | Policy lives in the root-owned filter and changes only over XPC from our signed app. The agent cannot answer the hold prompt for the person (non-activating panel, no keyboard default; **Verify** resistance to synthetic clicks from a process with Accessibility permission, and record the result as found). Any change to scopes, mode or filter state is written to the timeline as an event the person will see |
| Local malware as the user | The activity database, or to blind the tool | Database is in the user's folder with user-only permissions. It is not encrypted at rest beyond the disk's own encryption; say so. The filter keeps enforcing if the app is killed. Stopping the filter from outside our app does not always need an administrator: in spike S1 (macOS 27.2.1, one try) System Settings → Network → Filters turned it off with no password, while disabling the extension asked for one ([S1](spikes/S1-network-filter.md) §8.2). The system tells our app when it happens, and the app must say so. Whether an account without administrator rights, or software acting as the user, can do the same: **Verify** |
| Hostile content | To exploit our parsers or mislead the person through text we display | Every observed string is untrusted (see §5). Decoders are bounds-checked and fuzzed. Displayed strings are length-limited and stripped of control and bidirectional-override characters |
| Tampered updates or data files | To ship a malicious build or a registry that mislabels an agent, or to keep a security fix from arriving | Signed app updates, found in a signed list of versions. A list that is not signed is refused, but for the way back after a lost key, which nothing in the preferences opens ([updates.md](updates.md) §3.2). A signed list that is older than one before it is refused too, and what Sight knew stays; that rests on a record in the app's preferences, and an old list can't be told on a Mac that never had a newer one (updates.md §4.4). Refreshed registry and knowledge-base files signed and verified against a compiled-in key, and bundled copies checked against digests compiled into the app (architecture §11.1). Verification failure means ignore and keep the bundled copy. A refreshed file older than the newest recorded as used is refused, but that rests on the record: if it is lost, an older signed file still newer than the bundled copy can be used again; an app put back to an older build uses that build's older bundled copy; and a record or signed file with a very large sequence stops every later refresh. Nothing stores the record yet; when it is stored (M6), it must be kept where other programs cannot change it |
| A malicious repository | To get a permissive scope applied | Scope files from a repo (SCP-14, later) are proposals shown to the person, never applied automatically |
| An impersonator | To get people to install a look-alike or a modified fork | Official builds are signed and notarized by Muhammad Naveed, and published with their checksums and a comparison with GitHub's build of the same source. One download location, stated in the README. The name is not licensed to forks |
| A malicious or careless contributor | To weaken privileged code, or to mislabel an agent or service | Two-maintainer review and a prior design discussion for the filter, helper and extension. Data contributions need evidence, pass schema validation, and are signed only at release. Labels are never for sale |
| Us, by mistake | — | No telemetry, no accounts, nothing uploaded. We cannot leak what we never receive |

Out of scope: an attacker with root or with physical access to an unlocked Mac; kernel-level compromise.

## 3. What a determined agent can still do

State these in the product's help and never imply otherwise.

- Send data to a destination already in its scope (a repository it may push to, a paste to a permitted service). Scopes narrow where data can go. They do not judge the data.
- Hide a destination's name with encrypted DNS, Encrypted Client Hello or a bare address. We show "name hidden" and score it, but cannot name it.
- Reach another tenant of a shared address under a name in its scope, where the name was looked up and nothing on the wire contradicts it. A looked-up name bound to an address (M2-08, `../decisions.md` #61) names the address, not the service reached, and what travels inside the encrypted stream, such as a Host header that differs from the server name, is not seen.
- Act through another program that has its own access: a browser, a cloud CLI with cached login, a connected tool running on the provider's side.
- Run an Electron app's own signed program as Node and be taken for that app, so a scope the person gives such an app is a scope for whatever its program is made to run.
- Do damage that needs no network at all: delete files, alter code. We are not a sandbox.
- Race the scanner for process lineage before M5. With the filter, network attribution is not affected, since that happens at flow start. 1.0 has no filter and finds a connection's program by looking, so there it is affected too: a program whose parent has ended before the next look can be shown without its agent.
- Use a granted permission in a way the system gives no signal for. Control of the computer through Accessibility and scripting of other apps through Automation are grant-only: Sight can show that the permission exists, not what was done with it.

## 4. Data we hold

| Data | Where | Kept | Notes |
|---|---|---|---|
| Flow records (actor, destination, sizes, times, verdict) | App database | 30 days after the connection ends, and longer where Sight seldom runs, or never for long (below) | No content. A browser's connection outside an agent's or a bot's session is kept with its times, its counts and its bytes, and without either end's address or port, its host name or its first contact: Sight keeps that the browser connected and how much moved, never where (the owner's ruling on M2-07, "live only"; [store.md](store.md) §15.2). The same is kept, and no more, of a connection whose program could not be told from a browser in time, or that may have been in a session Sight has lost track of. A browser inside an agent's or a bot's session is that agent's activity and is kept as any other. A session whose own first program is a browser, as when the person says that a browser is an agent, is kept as the browser's connections are: nothing says where any of it connected. When an app joins the list of browsers, what is stored of it is cleared the same way, and so is what is stored of the sessions it was the agent of. A browser that only its signature shows to be one can have been stored as another program before the signature was read: it is then cleared. What a browser's program did for another actor, such as macOS, is looked for at each start and once a day, and cleared too. One thing outlasts that: when an app joins the list by its place alone, more than 31 days after a session it was the agent of has ended, that session's hours go on saying what kinds of place it reached, for as long as hours are kept, and never a host or an address. By then Sight no longer keeps where the session's program is. Who signed it is kept with the session, so one that joins by its signature can still be found. [store.md](store.md) §15.8 and §15.9 say what can remain and until when. Connection records are to be held under a size cap the person sets, from 512 MB to 4 GB, with a default by the size of the disk (the owner's ruling; not built yet); past it the oldest connection records go first, and the hourly roll-ups last |
| Per-minute roll-ups | App database | 31 days | Connections and bytes per minute, by actor, session and destination |
| Hourly roll-ups | App database | 1 year | By actor, session and class of destination (a service, this Mac, unrecognized, not kept, not known). Never a host or an address |
| First and last contact per actor and destination | App database | 30 days after the last contact | None for a destination that is not kept |
| Coverage and gaps of the connection record | App database | 1 year | When Sight was looking and when it was not |
| Recent destinations of a browser's connections, of a session's whose own first program is one, and of those whose program could not be told from one in time | Memory only | 10 minutes after the connection ends | Never written. Shown only in Network's open row at 4× and in the connection inspector, marked as recent and not kept; Activity never names them. Cleared when the app quits and on erase. The app does not start what holds it yet (M6-14) |
| Process records (path, name, signature, parent) | App database | As long as a stored connection names them, so 30 days after the end of the last | No arguments and no summary of them: "arguments and environment values are still never read" (`../decisions.md` #52 h), so neither can be stored |
| Agents' and bots' sessions (whose, when, the root process's number and start, the project's identifier) | App database | 1 year after the session's end, like the hourly roll-ups that name it | The project's path and the name of the app the session was started from go 30 days after its end. The program the session was recognized by is kept too: who signed it for as long as the session, and where it is for 31 days after the session's end, a day longer than the other paths and longer still while a stored connection or minute says where the session connected. By it Sight finds what is to be cleared when an app joins the list of browsers. A session in another person's login on this Mac is not stored, and what was written of one before that was known is taken back. Four things are left. *What a connection of the person's own that was made in such a session says:* which agent made it, that agent's program, and its root process's number and start. When that session ended is not stored, so the times above count from the next start of Sight that no longer finds it. They have no fixed limit from the session's own end: where the program is stays for 31 days, and for as long before them as Sight ran on without a new start. *When such a session or its agent was seen:* a row that is kept for another reason can still say it. The agent's keeps the first and the last time the agent was seen, and the session's its first sighting, where only a process or a count names it. *A session that was over before Sight had stored whose it was:* it stays as if it were the person's own, with its project and the app it was started from, and goes when one of the person's would. In Sight 1.0 the user is known with the first word of a process, so this takes an agent whose own process changes its user while it runs. *A session that another person runs as root,* which Sight cannot tell from the person's own ([store.md](store.md) §15.7, §15.9, §15.12) |
| Vitals history | App database | 1 year, hourly after the first month | |
| Scopes, rules, review decisions | App database and a JSON export | Until deleted | |
| What the person said a program is (M2-28) | App database | Until taken back or deleted | The program's team and signing identifier, the answer, when it was given, and the build of Sight that kept it. No path and no name. Kept only for a program whose signature was checked ([store.md](store.md) §16) |
| The person's choices in Settings: appearance, the meter's rows with their order and its rate, and whether Sight checks for updates by itself | The app's preferences | Until changed, or removed with Sight's settings | Appearance and the meter's choices leave nothing at their default. "Delete everything" leaves them all (`../decisions.md` #196). Whether Sight opens at login is kept by macOS alone ([views.md](views.md) §17.1, §17.2) |
| Decision table (M3) | Filter's data directory, sent by the app | Until replaced | Also holds which destinations each agent, and this Mac as a whole, has already reached (for the signals "New for this agent" and "No app on this Mac other than a browser has contacted it before"; the Mac's own record holds nothing a browser contacted, `../decisions.md` #98), as registrable domains, services and addresses, and each agent's usual upload, so the filter keeps no history of its own (`../decisions.md` #50). An exact host only for a name with no registrable domain, for a name whose registrable domain has a public suffix beneath it (`sts.amazonaws.com`, whose registrable domain `amazonaws.com` lies above `s3.amazonaws.com`: the exact host is kept so that no record covers other customers' names, which means the table holds the deeper hosts an agent reached there, and in this Mac's own record the ones any app on this Mac other than a browser reached), for a name on a domain that many customers share (`someone.pages.example`, where `pages.example` is shared: the table then holds that customer's page, and not only the provider's domain, in both kinds of record), or while the suffix list is not known. Kept for agents, bots, macOS and any app other than a browser that the person gave a scope, not for other apps; what does not fit is left out (`policy-engine.md` §8.2). It stays on the Mac |
| Recent DNS answers (M2-08) | Memory only | At most a day | Only the system resolver's answers to its own queries. Never written, listed or sent; used only to name a connection that is made (`../decisions.md` #61, #62) |
| Access ledger entries | App database | Until the item disappears | Type, name and location only. Never values |
| Permission events and observed uses | App database | 1 year | Which app, which permission, when and for how long. Never what was captured |
| Packet captures | Files under the app's data folder | 7 days | Created only on request, scoped to a process set, capped in time and size |
| Filter journal | Filter's data directory | Until drained | Bounded |

The times that Sight already deletes by are written in one place in the code, `KeptRecord` in `SightCore`. A change to one of them is a change to this table. The words that Settings will show are made from the same times ([views.md](views.md) §20.2).

Everything can be deleted from Settings, and from 1.1 on exported from there (`../decisions.md` #186). Neither is on `main` yet. Deleting really deletes: the database is vacuumed and capture files are removed. Two facts about the connection record stay. One is when it was last erased: without it Sight would say of the hours before that it was not running, which would be false. The other is a count that only goes up, of how many changes were ever recorded, and says nothing of what they were or when ([store.md](store.md) §15.11).

**What the times in the table mean for connections** ([store.md](store.md) §15.11):
- **Sight deletes only while it runs, once a day, and never in the first quarter of an hour after it starts,** since the Mac's clock may still be put right then. Where it runs at least once a week, for longer than that, a connection goes the first day Sight runs after its 30 days are over. Where it never runs for a quarter of an hour at a time, nothing goes, however old it is. Nor does anything go while Sight is off. A connection that was open when Sight stopped counts as ended when Sight next starts.
- **When Sight begins to see connections in another way,** as when its network filter is turned on, it goes more slowly for four weeks if it runs less often than every other day. In made-up histories the oldest connection was then up to 49 days old.
- **Where Sight is off for more than eight days at a time, connections stay longer than 30 days:** for up to 56 days and the longest time it was off. In made-up histories the oldest one was 68 days old on a Mac that ran Sight every 20 days, and 73 on one that ran it every 45. After a year off, the connections from before it are still there when Sight starts. They then go two days' worth at a time, and all were gone after two weeks of daily use. The other times in the table are longer by as much.
- **Sight goes slowly because the Mac's clock can be wrong.** A clock that is far ahead would otherwise delete the whole record at once. So it takes two days' worth of connections for each day it is wrong, and again each time it is put right and then far ahead once more, or is set to another day before Sight starts. If it is set ahead by eight days or less, it takes that many days' worth at once, each time it is. Enough such changes in one day can take everything, and so can two starts of Sight within an hour, if the clock is far ahead at the first and four weeks further on at the second. Only what can set the Mac's clock can do that: an administrator, or the time server the Mac asks. The connections a program makes have no part in it.
- **A clock that stays far ahead for four weeks is believed,** and so is one that is far ahead on the first day Sight ever runs. Then everything goes that is too old by that clock: with a clock a year ahead, every connection that has ended and nearly a year of hourly totals. After it is right again, connections go on the day they end until the date comes near what the clock had shown. Erasing the record ends that.
- **What is stored while the clock is wrong keeps the wrong time.** Stored with the clock behind, a connection can go as many days early, and at once if that is more than 30. Stored with the clock ahead, it stays as many days longer: a year, if the clock was a year ahead. While the clock is behind, what was stored before stays longer too, by as many days as that lasts, and by up to four weeks more where Sight runs less often than every other day.
- What is deleted is overwritten at once. SQLite can leave a copy of a row it moved in an unused part of the file, and overwriting does not reach it. In made-up histories that was a few in a thousand of those deleted, or fewer. The file is therefore rebuilt once in thirty days. What a person erases of this record, and what Sight may not keep in it, does not wait for that: the file is rebuilt at once, or within ten minutes. (What the person said a program is has a clean-up of its own, [store.md](store.md) §16.) While Sight runs each day and the disk has room, such a copy is gone at the latest 31 days after its record was deleted. A rebuild needs free space for twice what the file holds. Without it none is begun, so that Sight never fills the disk with one, and the copies stay until there is room. Sight looks again after ten minutes, and then less and less often down to once an hour, for what was erased or may not be kept. For what went by its age it looks once a day.
- No program can promise what an SSD keeps in blocks it has not reused, or what a backup made earlier holds. The disk's own encryption (FileVault) protects the first.

## 5. Engineering rules

1. **Observed data is untrusted input.** Host names, process names and paths, arguments, file names, certificate fields, packet bytes. Never build a shell command, SQL string, file path, regular expression or prompt by interpolating them. Use argument arrays, bound parameters and fixed templates. In the store, all SQL is fixed text in `StoreSQL` and values are bound; `Scripts/check-sql.swift`, a step of `Scripts/check`, checks it.
2. **No secret values, anywhere.** The ledger detects a credential's type from its location and, at most, its first line or header, in memory, and stores only the type. Environment variable values are never read. A capture file may hold a decryption secrets block: its bytes can pass through the pcapng reader's read buffer; they are overwritten when the block's type is read, and the whole buffer is overwritten when reading stops; they are never parsed, kept, returned or written (architecture §10.1). A captured HTTP message in clear text may hold a credential: of what their rules recognize as one, the packet decoders give the place and the length and never the text, while the packet's own bytes stay as they were captured (architecture §10.2, which also says what the rules cannot recognize). Every dynamic value in a log message is private (see "Logging" below), and a secret value is not logged at all, private or not.
3. **Least code as root.** The filter and the helper link only our own small packages. No third-party libraries, no scripting, no network clients, no file access outside their own data directory and the capture output.
4. **Authenticate every XPC peer** by team ID and signing identifier before the first message. Reject unknown message versions.
5. **No listening sockets.** The product exposes no local server, no remote control and no web UI.
6. **Fail safe, visibly.** If something we depend on is missing (permission revoked, extension disabled), say so in the interface. Never show stale data as live.
7. **Parsers are fuzzed.** Every decoder gets a fuzz target and runs in CI for a fixed time budget. The DNS answer and TLS ClientHello parsers (M2-08), the strict reader for data files (`DataFileReader` in `SightCore` since M2-09; it was the registry's structural pass in M2-05), the decision table's decoder (`TableDecoder`, M3-01, `policy-engine.md` §8.4), for now the pcapng reader (M4-01, architecture §10.1) and the packet decoders (M4-02, architecture §10.2) have seeded random tests in Swift Testing instead, which run with every test run and name their seed when they fail, with no fuzzing toolchain (`name-sources.md` §6.4, actors-and-agents §9). The data file reader has three: the registry's random hostile-input test in `SightActors`, the destination knowledge base's in `SightNet` (`DestinationHostileInputTests`, with a seeded test of its lookup against a reference, `DestinationPropertyTests`; `destinations.md` §6.6), and a differential test in `SightCore` that holds it to a frozen copy of the pass as it was before the move. For the two parsers, that differential test (`DataFileReaderDifferentialTests`), the knowledge base's two seeded tests, the table's decoder and the packet decoders, `SIGHT_FUZZ_SEED` and `SIGHT_FUZZ_COUNT` set a longer run.
8. **AI features never act.** If on-device summaries ship (EXP-5), the model reads observed text that an attacker can influence. Its output is displayed as text and nothing else: it cannot create rules, resolve holds, or trigger any action, and its input is delimited and length-limited.
9. **The app reports itself.** Its own update and registry checks appear in Activity like any other program's.

### Logging

Product code logs only through `SightLog` in `SightCore`, a thin wrapper over the unified log (`os.Logger`). Entries go under the subsystem `SightProduct.bundleIdentifierPrefix`, in one category per package plus `App`, `NetworkFilter` and `Helper`. The levels are the unified log's own: debug, info, notice (its default), error and fault. Nothing is written to a file or sent anywhere.

- **Private by default.** Every value interpolated into a message reaches the unified log as a private argument, which the log shows as `<private>` unless the Mac is set up to reveal private data. Observed text logged this way is its real text, so a developer allowed to see private data can use it.
- **Public only on purpose.** `privacy: .public` at the call site shows a value in the clear, and accepts only types that conform to `PubliclyLoggable`: numbers, `Bool`, `StaticString`, and our own types declared so on purpose. The compiler refuses it for `ObservedString`, `String` and `Substring`, because text may have been observed. A test in `SightCoreTests` compiles a probe to prove that.
- **A check for what the types cannot see.** `Scripts/check-logging.swift`, a step of `Scripts/check`, rejects in product code (not tests, not `Scripts/`): direct use of the unified log (`Logger`, `OSLog`, `os_log`, signposts), `NSLog`, `print`, `debugPrint` and `dump`; an interpolation that puts `untrusted` text under `privacy: .public`; and a declaration that `String`, `Substring`, `Character` or `ObservedString` is `PubliclyLoggable`. It skips comments and string text. It first runs against `Scripts/fixtures/logging-violations.swift`, a file of deliberate mistakes, and fails unless it reports exactly those.
- **Not in the filter's hot path.** The network filter does not log from `handleNewFlow` or anything it calls. It counts in memory and logs a summary from outside the hot path.
- **What none of this catches.** A secret is text like any other, so keeping secrets out of messages, even private ones, is left to review. Observed text copied into our own type that is then declared `PubliclyLoggable` passes. So does output written by other means: files, `FileHandle`, `fputs`.

### Requests over the network

Sight asks the network for two things: which version is the newest, and a new version when the person asks for it. The code for both is in the update package. No build has an address to ask yet, so none asks ([updates.md](updates.md) §1). The registry checks and the lookup of the public address, which the rules allow too, are not built.

`Scripts/check-imports.swift`, a step of `Scripts/check`, refuses the ways we know for Sight's own code to ask for anything else (`NetworkRequestCheck`). It is a list of ways, not a proof. It reads the app, the filter, the helper and the packages, but not a package's tests, with comments and the text of strings taken out. It refuses:

- **a module that asks**, or that loads by itself what an address names, such as `CFNetwork`, `WebKit`, `CoreLocation` and the update library;
- **what asks, by its name**, such as `URLSession`, `NWConnection` and `AsyncImage`;
- **a socket made by hand, or a host looked up**, such as `connect(` and `getaddrinfo`;
- **a read that takes any address**, a server's as readily as a file's, such as every type's `contentsOf:`, `URL.lines` and `InputStream(url:)`;
- **another program**, started or handed an address, such as `Process()`, `popen`, `system(`, `NSAppleScript`, `NSWorkspace`'s `open` and SwiftUI's `Link`;
- **a function or a class found by its name**, such as with `dlsym` or `NSClassFromString`, which could be any of these;
- **an import handed on** (`@_exported`), which gives a module to files that do not name it.

Each list is closed and written out in the check, which fails unless its fixture (`Scripts/fixtures/network-request-violations.swift`) shows everything on it. A way that is found missing is added to both. What only shares a word with the system passes: `case socket(…)`, our own `connect(_:)`, our own type `Process`, but where a function gives it, write its whole name, as in `-> [SystemTableModel.Process]`: `Process` alone is taken there for Foundation's.

**What may stand** is written in the check, each thing for its one file, word for word as it stands there:

| Where | What | Why |
|---|---|---|
| `NetworkPathWatcher.swift` and `NetworkPathState.swift` in SightVitals | `import Network`, with `NWPathMonitor` in the first and `NWPath` in the second | It hears from the system how the network path is, and opens nothing |
| `App/ActivityContext.swift` | One `Data(contentsOf:)` of the address that the bundle gave | A file of the app's own bundle |
| `App/Notices+Bundle.swift` | One `String(contentsOf:)` of the address that the bundle gave | A file of the app's own bundle |
| `GeneralSettingsView.swift` in SightUI | One `Link`, to `SightProduct.repository` | The person's own browser goes to the repository's page, on their press. Sight makes no request |
| `App/AppUpdates+App.swift` | One `NSWorkspace.shared.open`, of `SightProduct.downloadPage` | The person's own browser goes to the download page, on their press. Sight makes no request |
| Five files of the update package | `import Sparkle` | The two requests that Sight makes |
| `ReportLibrary.swift` in SightVitals | One `dlopen` of `libIOReport`, by its path, and its `dlsym` | A library of the system's that counts how much power the parts of this Mac use |
| `HIDEventSystem.swift` in SightVitals | One `dlopen` of `IOKit`, by its path, and its `dlsym` | A framework of the system's that reads the temperatures inside this Mac |

What those last two look up is held by SightVitals' tests, which compare each file whole with a copy (`PinnedCodeTests`).

- **A second one in the same file is refused**, and so is the same in another file. The two addresses that the browser opens must be written out in `SightProduct` as constants, each declared once in that file, with nothing that goes on after the text, on the same line or on a later one. So neither constant can be put together at run time.
- **An exception ends with its reason.** The check fails when a file it names is gone, or no longer holds what is excused there. A file that is not on `main` yet is marked as awaited and may be missing. The check refuses the mark once the file is there, so the ticket that brings the file takes the mark away.
- **What it does not read may not ship.** A source in another language is refused in the app, the filter, the helper and the packages. A package's tests are not read, since they may ask a server of their own on this Mac and ship to nobody. So a target that is not a test may not be built from the folder `Tests`, but for the program that SightStore's crash test starts, which nothing links.
- **A new exception is a decision**, made before the code lands. It changes the table above and, where Sight itself asks, what the app says of what leaves the Mac.
- **What none of this catches.** A way that is on none of the lists. What the system asks for by itself, inside a call. What the update library asks for, which its package's tests hold. A listed name written another way, such as `.init(url:)` where only the type says what is made. Code after a pattern literal that holds a quote (`/"/`), which the check takes for the start of a string. A method reached by a selector, or a function taken as a value under its bare name. The `lines` of an address that is not called a URL, outside `for try await`. A link inside a text.

## 6. Permissions and entitlements

| Capability | Mechanism | Needed for | Who grants it | When the person is asked |
|---|---|---|---|---|
| None | — | Vitals, menu bar | — | Never |
| Network content filter | Network Extension entitlement, content filter provider packaged as a system extension, Developer ID | NET, SCP | Enabled on the App ID by the developer account holder | Onboarding D3: the person approves the extension and the filter in System Settings |
| System extension install | System Extension entitlement | Activating the filter | Developer account | Same step |
| Notifications | User Notifications | Needs-you and digest | The person | First time something would be sent |
| Privileged helper | `SMAppService` daemon | Capture, root-only sensors | The person, in Login Items | First capture (D7) |
| Full Disk Access | System Settings | Endpoint Security client; reading some agent configuration | The person | When turning on file insights (D8) |
| Endpoint Security | Entitlement issued by Apple on request | ACC-6, the permission watch (PER), exact lineage | Apple | Not a user prompt. Granted to the project on 15 Dec 2026 (`../decisions.md` #78) |
| Location | Core Location | Showing the Wi-Fi name | The person | Only if they switch the Wi-Fi name on |

Hardened runtime and notarization apply to every binary. The app is not sandboxed (direct distribution). Whether the filter extension must be is an open question in `architecture.md` §13.

## 7. When we get it wrong

- **We stopped something legitimate.** The Stop appears in review with "Allow and add to scope" one click away. The agent's own retry usually succeeds after that.
- **We broke the network.** The crash-loop breaker disables filtering by itself and screen C6 explains. The manual escape (System Settings, then Network) is documented in the app's help and in onboarding.
- **We mislabeled an agent.** The person can say what a program is: an agent, a bot or just an app. That takes a signature the answer can be kept by, which many command-line tools do not have (`actors-and-agents.md` §5). The answer stays on this Mac, and holds until they take it back.
- **A security report arrives.** Reports come in through GitHub's private vulnerability reporting, as `SECURITY.md` describes (`../decisions.md` #14). A security e-mail address is added once a monitored one exists. The maintainers own the response.

## 8. Being open source

The project is public (`../product/open-source.md`). That changes some things and not others.

- **No security through obscurity.** Assume every adversary has read the code. Nothing may rely on a check being hard to find.
- **Privileged code has a higher bar.** Changes to the filter, the helper and the Endpoint Security extension need two maintainers and a written design discussion first. Outside contributors do not merge there at the start.
- **Contributed data is untrusted input.** A registry or knowledge-base entry can mislabel an agent or make a hostile service look ordinary. Entries need evidence, pass schema validation, are reviewed by a maintainer, and are signed only in the release process.
- **Secrets stay out.** Signing keys, notarization credentials and the keys that sign updates and data files never enter the repository or a fork's CI.
- **Releases can be traced.** A download maps to a tagged commit through published checksums. 1.0 is to be signed on the owner's Mac, and GitHub's machine builds the same tag, unsigned, to compare with (`../decisions.md` #172, #182). Until releases are made in CI, that comparison stands in for build provenance: a machine that the project does not own made the same files from the same commit, as they were before the signature, and each file that differs has its reason in writing. It says nothing of the signature or the disk image, and the release says so.
- **Reports come in privately**, through GitHub's private vulnerability reporting, and get a first response within three working days.

## 9. Never a tool for watching people

A monitor that is open for anyone to build could be turned on a partner, a child or an employee. The design rules that prevent that are not optional:

- It records what software does. It never captures screen contents, keystrokes, clipboard, messages or browsing history.
- It cannot be hidden. When it is running, its menu bar item is visible, and there is no setting that removes it.
- It reports only to the person at the Mac. No remote viewer, no export on a schedule, no account.
- Permission watch records that a microphone or camera was used and for how long. Never the audio or the picture.

A change that would weaken any of these is refused, whoever asks.
