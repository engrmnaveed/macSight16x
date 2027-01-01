# The sampling provider

Ticket M2-00 (`../../decisions.md` #52), from spike S7 ([`../spikes/S7-no-entitlement.md`](../spikes/S7-no-entitlement.md)). Code is in `Packages/SightSampling`: the rules in the `SightSampling` target, pure and tested on scripted seams, and the calls into the system in `SightSamplingLive`. The design as built, rule by rule, is in [`../architecture.md`](../architecture.md) §16.9; this page says what the sampler observes and how, what it costs, and what it cannot see.

The sampling provider is the first tier of 16x Sight's connection view: it needs nothing from Apple, no entitlement, no system extension and no root. It looks at the Mac at intervals, and it says so in every record it sends. The content filter (M2-01) replaces it as the source of connections once the person installs it; the sampler stays on for processes, and for what the filter does not cover.

**In a live build** the app starts `SamplingProvider.live()` and calls `switchOn()` once it has opened the record, checked its lists and started the flow clock ([architecture §17](../architecture.md)). It looks every five seconds in the background and every second while Activity, Agents or Network is visible. Demo mode starts no sampler.

Figures here were measured on one Apple silicon development Mac running macOS 27.2, with other work running, by the measurements in §7: treat them as sizes, not constants. **Verify** marks what was not tested here, and §8 lists what is left for the test Mac.

## 1. What it observes, and how

| What | How | Whose |
|---|---|---|
| Every process: its key (pid and start time), parent, owner, short name, program's path | `proc_listpids`, then `proc_pidinfo` `PROC_PIDTBSDINFO` (or `sysctl` `KERN_PROC_PID` where that is refused), `proc_pidpath`, and a second record that confirms the first (`<libproc.h>`, `<sys/proc_info.h>`, sysctl(3)) | Every account |
| The identifier the program a process runs was built with (`LC_UUID`), only to tell whether it still runs the same one (§4) | `proc_pid_rusage`, the smallest record it gives (`RUSAGE_INFO_V0`), of which nothing but `ri_uuid` is taken | The person's own processes (others are refused, `EPERM`) |
| A process's working folder | `proc_pidinfo` `PROC_PIDVNODEPATHINFO` | The person's own processes |
| Each Internet socket a process holds: transport, both endpoints, TCP state, the system's handle | `proc_pidinfo` `PROC_PIDLISTFDS`, then `proc_pidfdinfo` `PROC_PIDFDSOCKETINFO` | The person's own processes (others are refused, `EPERM`) |
| Who signed the program a process runs | `SecCodeCopyGuestWithAttributes` by pid, one `SecCodeCheckValidity` against the fixed requirement `anchor apple generic` with no network access, `SecCodeCopySigningInformation`, and for a program with the platform flag a second against `anchor apple` | Every account |
| The children of the processes that matter most (agent session roots), the moment they are forked | kqueue(2) `EVFILT_PROC` with `NOTE_FORK`, `NOTE_EXEC` and `NOTE_EXIT`, through Dispatch's process source; each new child read at once, then polled | The person's own processes |

A **look** reads all of that but the children: every five seconds, and every second while either seam is watched (a connections or processes view is open). Between looks, the **fork watch** runs small looks of its own, **rounds**, at the few processes it reads (architecture §16.9).

It never reads arguments, environment values, the audit token (`task_name_for_pid`) or the system's undocumented responsible-process call. It opens no file itself (the signature check, through the Security framework, reads the program's signature from its file on disk) and makes no connection. Everything it reads from another process is untrusted text, kept as `ObservedString` and compared for equality only (hard rule 4). The signing queue notes a timeout, a check that takes many looks and repeated reports of a process gone, with the path private. Its status gives no paths (§5).

## 2. What it gives

Two streams under the provider seam (architecture §16.2): processes, and connections. A **connection** here is one process's holding of one connected socket: the system's handle, the transport and both endpoints. Each record says what it could not know, as data, through `ProviderCapabilities.sampling`:

| Fact | Coverage | What that means |
|---|---|---|
| Whose connections | The person's own processes | Other accounts' and root's are absent, not unknown |
| A connection exists | Sampled | Seen only if it was open when a look, or a round, read its process |
| Process, remote address and port | Exact | |
| Host name | Not available | No name is read: the system's resolver, which makes the lookups, runs as another account, whose sockets the sampler cannot read |
| Bytes sent and received | Not available | Nothing documented gives them without the content filter (S7 §4.2) |
| Start and end | Sampled | The first sighting is not a start, and an end is the look that no longer found it |
| Direction | Inferred | Worked out from the process's own listeners; may be wrong (§4) |
| Interval | 5 s in the background, 1 s while watched | Reported by the running provider |
| Can stop a connection | No | Sampling only watches |

The process stream is sampled the same way: a process that starts and exits between two looks, outside the fork watch, is not seen.

**Whether a connection is still sighted** (`sighted`, architecture §16.3). Every connection the sampler reports says whether its looks still see it. It is reported sighted. A look that cannot tell whether it is still open, because every process known to hold its socket is one the look could not read whole, keeps it open and says it is no longer sighted, its `lastSeen` left at its last real sighting; the look or round of the fork watch that sees it again says it is sighted again. Each change is sent once as `updated`; a sighting alone sends nothing (no heartbeats). A connection that is open and sighted was last seen at the later of its `lastSeen` and the latest look the stream has told the reader of: a round of the fork watch can admit a connection, or see one again, after the latest look. A look whose socket list for a process stopped at a cap reads that process as not read whole even if the part it read held the socket, so the connection is said not sighted: it claims less than was seen, never more.

**The latest look.** After every completed look's events, one that stopped at a cap included, the connection stream sends `lookedAt` with the look's moment; an opening and a resync restate the latest one last, before their marker. Rounds of the fork watch and failed looks send none. A reader takes its latest look from this event only, so it is never ahead of the events it has taken. The capabilities carry the same moment (`latestLook`, architecture §16.4) for the status and for a caller with no stream; a reader that polled it instead would be ahead by however far it lags in its stream. To keep a resync with that event within one buffer, the sampler reports at most 8,189 records on each stream, one below the stream's limit.

**Its status** (`SamplingProvider.status`, a `SamplingStatus`): what the provider is doing now and what it has counted, as stream moments, durations and counts only (§5).

## 3. What it costs, as measured

These earlier measurements on the development Mac predate the reads of the program's identifier and the larger first pass over signatures (Release builds, architecture §16.9). See §8 for the runs with both changes.

| What | Figure |
|---|---|
| A look over the whole Mac, every 5 s (about 900 processes, 650 of them the person's, 1,400 socket records) | 12.8 to 13.7 ms of CPU a look, **0.25 to 0.27% of a core** |
| The same every 1 s, while a view is open | 7.1 to 8.0 ms a look, **0.71 to 0.80%** (the runs spread by about 15%) |
| Signature checks | Up to 0.07% while the first checks after launch run, up to 0.26% in a flood of new programs |
| The fork watch, with nothing forking | The same as without it, within noise |
| The fork watch, a focus process forking without end | Bounded by its budget: at most 9,000 reads in any one second and 800 a second after; measured, at most 9.5% of a core in the worst second, and 0.8 to 1.6% added over the worst ten seconds (a review on a busier Mac measured up to about 2.3% added, against a high baseline); in S7's load, 0.9 to 6.4 ms of CPU a fork. All of it with the polls of before M2-42, every 2 ms and then every 10. It polls less now (§4): in one run of S7's load since, 1.0 to 3.4 ms of CPU a fork; the rest is still to be measured |

**Against [NFR-1](../../product/PRD.md).** With recording on and the window closed, the live app exceeded both CPU limits on this Mac (§8). The meter can update every second while the provider still looks every five seconds. Only a visible page that needs it brings the provider to one second.

A whole scan now reads the program's identifier for each of the person's processes (M6-13). The measurement in §8 includes that work. How much the identifier alone adds has yet to be measured.

## 4. What it cannot see

Said plainly, because the interface must never imply more (hard rule 12):

- **Other accounts' processes' connections, and root's.** That includes every DNS lookup, which the system's resolver makes for every program, and the system's own services. Their processes are listed; their sockets are refused.
- **Names and sizes.** No host name and no byte count, for any connection.
- **Short connections.** A connection that opens and closes between two looks is missed. With a look every T seconds, a connection that lives L seconds is missed with a chance of about max(0, 1 − L/T): at one second, every connection that lives a second or more is seen; at five seconds, one that lives a second is missed about 76 to 84% of the time (`scan-gaps`, §7). S7 found about a quarter of real connections live under a second.
- **Very short connections, of the programs that the fork watch follows too.** It reads each new program that it finds of an agent's every 10 ms for its first 100 ms, then every 20 ms for the rest of its first second, and a read may come a millisecond late. So a connection that is held for longer than 21 ms in that time is sure to be seen, and one held for less is not: of 100 held 10 ms, a trial saw 85, and of 100 held 5 ms, 52. A read that comes later still, on a busy Mac, behind a look or past the watch's budget, can miss a longer one. After its first second a program is read by the looks, and between them only when it starts a program or becomes another.
- **A new program that a look finds first.** Where a look lists a program before the fork watch has served the notice of its start, the watch does not read it every 10 and 20 ms: it is read as a program past its first second is, by the looks and when it starts a program or becomes another. A connection that it opens and closes between two looks can be missed, and nothing counts that or says so. With a look every second it happened to 7 of 6,400 new programs, at load averages between 3 and 63 (architecture §16.9).
- **Short processes, outside the fork watch.** The fork watch reads the person's own children of the focus processes the moment they are forked, within its limits and budget: a child that lives less than the time to its first read is missed; one found while 32 are polled, over the 256 watched for its focus, or past the budget is left to the looks and counted, and the status says when that was (`watchLimited`, §5); a process started for the focus by another process, such as a `launchd` agent, is not its descendant. Another account's child is read once, not polled.
- **Direction, for certain.** A connection is inbound when a listener of the same process serves its local port and address, outbound otherwise. A connection accepted through another process's listener (a descriptor passed on, a socket the system's launcher handed over), one whose listener closed before the look that first saw it, and a UDP "server" all read as outbound. The screens say "inferred".
- **What is behind a proxy, a VPN or user-space networking.** Behind a proxy, the remote address is the proxy's. With a VPN, the tunnel's own traffic belongs to its extension. User-space networking channels give no endpoints. An unconnected UDP socket has no peer, so it is not a connection (listeners are M2-18's). Each is a **Verify** for the test Mac.
- **Between two whole scans.** At the one-second rate a look compares each process with its last whole read and reads whole only what changed; a whole scan comes every five seconds. Until the next whole scan, for at most about five seconds and a look: another account's pid handed to a new process of the same account, with the same parent pid and short name, is taken for the old process; and a process that runs another program of the same short name, or changes its working folder, keeps its old path, folder and signature.
- **A socket inherited and never read.** A child that inherited a socket but was never read is not known to hold it, so the connection may end when the process that was seen holding it lets go.
- **A process it cannot read.** Its new connections are missing; its reported ones stay open, ageing and no longer sighted, until a look finds them, or their process, gone. The count is in `unreadableProcesses` (§5). It is meant for the words "Could not be read", as the vitals' lists have them for theirs, but no page about connections shows it yet: until one does, such a program's connections are missing there with no word. A socket record that does not check out is passed over and counted, the rest of its process read as usual.
- **Past its caps.** At most 16,384 descriptors are listed for a process and 16,384 socket records read in one look. A look that reaches either leaves programs unread: the one it stopped in, of which it uses nothing, and after the second cap every one after it. It still sees every program run. What such a program opens and closes before a look reads it whole again is missed, unless a round of the fork watch sees it; what it had open is said to be no longer sighted; and the status says when it was (`lookLimited`, §5), never which programs. At most 8,189 records are open on each stream (one below the stream's limit, so a resync and its latest look fit one buffer); past that, records wait, counted, until there is room. A subscriber holds at most 8,192 events it has not taken; past that it is told it fell behind, then given what is open now. The table keeps at most 4,096 exited processes; past that, the oldest exit is let go and counted.
- **Before it joined.** A subscriber joins when it first asks for an event and gets what is open then, never earlier history; the store keeps history (M2-07).
- **A program whose file is gone.** Once a running program's file is removed, which a program can do to its own, macOS gives no path for it and its signature can no longer be checked.
  - *Gone after a look had read its path:* the sampler keeps that path, and the signature if one had been read, for as long as the process runs the same program: the same process, the same short name and the same identifier. The path was true when it was read. It says where the program ran from, not that a file is still there.
  - *Gone before the first look:* there is nothing to keep, so its path and its signature are not known. The same holds for a process that a program forks once its file is gone, however late that was: the new process is new to the sampler. Sight then cannot rule out that it is a browser, so outside a known session its connections are stored without their far end ([`../store.md`](../store.md) §15.9, `../../decisions.md` #98).
  - *What the identifier cannot tell:* whoever builds a program chooses it, a copy has the same one, and two programs built without one compare as the same. A process that goes on to run another program with the same short name and the same identifier, whose file is gone by the next look, still goes by the path and the signature of the one before.
  - *Another account's process:* its identifier is refused, so once the file is gone its path is not known, as a program put in its place could not be told from it.
- **Another program at the same path.** One that is put at the same path and run there by the same process goes by the signature of the one before, whatever it was built with. Its file need not be gone: a signature that was read is kept for as long as the process's path stays the same.
- **Where the program came from.** A signature is the file on disk that the running program matches, not a reading of its memory, and a short process that exits before the next look reads its signature as not reported.
- **Signature checks.** After ten seconds awake the check counts as unreadable and later answers are discarded. While the check is still out, a check due at that path counts as timed out for any other process running it too. Three checks still out, including those of apps on disk, pause new checks until one returns. Looks continue.

## 5. Gaps, and what "stuck" means

**A gap** is a span the provider says it did not observe: "things may have been missed between these two times", shown as "not observed", never as silence (architecture §16.5). The sampler sends its own gap once observing has resumed, at the look that follows the lost span, from the last look that completed (or the latest round of the fork watch, if that came later) to that look:

| Reason | When the sampler sends it |
|---|---|
| `switchedOff` | It was turned off, and has been turned on again |
| `sourceFailed` | A look could not read the process list; the next look that completes sends it |
| `fellBehind` | A look overran its interval and the next was late, a round of the fork watch held the next look past its time, or a look's list of processes was cut at its cap |
| `notRunning` | A look began later than its interval and tolerance allow, the look before having ended in time and no round of the fork watch having held it |
| `subscriberFellBehind` | One subscriber fell more than 8,192 events behind; a resync follows |

Sampling between two looks is not a gap: it is what "sampled" means. A look is on time within a quarter of its interval after its slot, and is late only if it also began more than its interval and that quarter after the look before it; so a gap for lateness never covers a span shorter than that.

**What "stuck" means.** A gap is sent only once observing has resumed, so until then the stream is silent, and silence alone cannot tell a quiet Mac from a provider stuck inside a system call, a read that never returns. The provider's status can (`SamplingStatus`, architecture §16.9):

| Field | Says |
|---|---|
| `moment` | When the status was taken, in the stream's time |
| `isOn`, `interval` | Whether it is turned on, and its interval now |
| `lookUnderWaySince` | When the look under way began, the moment that will stamp its events; `nil` when none is |
| `lookUnderWayIsLate` | The look under way began late: it owes a gap for the span before it, which it sends when it completes |
| `roundUnderWaySince` | When the fork watch's round under way began; a look that comes due waits for it |
| `overdueSince` | From when the provider is overdue: past this moment the look under way has not ended, or the next has not begun, within its interval and tolerance; `nil` while it keeps its schedule |
| `latestCompletedLook`, `looksCompleted` | The latest look that completed, and how many have |
| `latestLookFailed` | The latest look could not read the process list |
| `latestLookHitCap` | The latest completed look stopped at a cap (the process list or the sockets) |
| `signingPaused` | Every thread allowed for signature checks is held by a check that ran out of time. A reader can ask for this separately from `reading`. The live pages and meter treat the running count as unknown during the pause. The pause sends no gap and leaves the reading below unchanged |
| `turnedOnSince` | When the provider was turned on, while no look begun since then has completed |
| `unreadableProcesses`, `unidentifiedProcesses`, `socketsPassedOver` | The latest completed look's counts: the person's processes it could not use, processes whose key it could not read, socket records passed over; not reported before the first look |
| `exitsDropped` | Exited processes the table let go at its limit, since the provider started |
| `forkWatch`, `processesWatched`, `childrenPolled`, `noticesHeldBackSince` | The fork watch's counts, what it watches and polls now, and since when its budget has held notices back. It is saturated meanwhile, but where nothing is held back it may be too: its polls stop long before its notices wait |
| `watchLimited` | The latest span in which the fork watch was at its limit, in stream time (below) |
| `lookLimited` | The latest span in which looks stopped at the most sockets they read, in stream time (below) |

`overdueSince` is the lateness rule's own time: the later of the next look's slot and its tolerance, and the interval and its tolerance after the look before began (or the provider was turned on). A look that begins after it is late, so the look after the delay sends a gap over the span. A look under way keeps its own time, from its own begin: turning the provider off and on during it moves neither its begin nor the time it is overdue from. Before the first look the time counts from the first switch-on.

A reader shows the first of these that holds:

| State | When | What comes |
|---|---|---|
| **Off** | `isOn` is false | A gap (`switchedOff`) once it is turned on again and a look completes |
| **Stuck** | `overdueSince` is set, and a look (`lookUnderWaySince`) or a round (`roundUnderWaySince`) is under way: stuck in its reads, a look that came due waiting behind a round | A gap once a look completes, from the latest moment the stream reported, or from the stuck look's begin if that look returns and completes. Before the first look ever completes, no gap: nothing came before |
| **Behind** | `overdueSince` is set, and nothing is under way: the look before overran and the next waits for its slot, or the provider was not woken in time. Or the look under way began late (`lookUnderWayIsLate`). The provider is not stuck, but the span is lost | A gap (`fellBehind` after an overrun or a round that held the look, `notRunning` after a late wake) when the late look completes |
| **Not observing** | `latestLookFailed` is set | A gap (`sourceFailed`) at the next look that completes |
| **Behind a cap** | Sight is at a look or watch limit or was less than a minute ago. A look read the most it reads (`latestLookHitCap`, `lookLimited`), or more short-lived programs started between two looks than the fork watch follows (`watchLimited`) | Whoever stores the day stores `lookLimited` and `watchLimited` as gaps of the process stream, each with its reason ([`../store.md`](../store.md) §15.9). Only where a look's list of processes was cut, a gap (`fellBehind`) at the next look on both streams |
| **Starting** | `turnedOnSince` is set: no look begun since the provider was turned on has completed yet | After being turned on again, a gap (`switchedOff`) at the next look; after the first switch-on, none |
| **Quiet** | None of the above | Nothing: no look has been lost. What sampling cannot see (§4) still goes unseen |

A look under way that is not yet overdue and did not begin late is part of the normal schedule, and reads as quiet.

**When the fork watch is at its limit** (`LimitSpan`, M2-42). It has a budget and a room (§4). When an agent starts programs faster than it can follow, some are missed, and their connections with them, which looks like a quiet Mac. So it keeps one span, "at its limit from … to …", made by six signs:

| Sign | From when to when |
|---|---|
| The budget held a poll past its slot | From the slot until the budget held a round for it. A child polled alone is only read late, never put off, so no other sign says so |
| A poll due was put off for want of budget | That moment |
| A round left a new child to the looks, or could not watch one, for want of room | The round's moment |
| Notices were left with the watch for want of budget | From when they were left until the budget held a round for them, or the provider was turned off |
| A round left forks or execs already taken, or processes that a look asked to watch, to a later one for want of budget | The moment of each round that left some |
| A look found more descendants of a focus process than are watched | The look's moment |

- Two signs less than 60 seconds apart are one span. That is four of the times the flow pipeline asks for the status, so while the Mac is awake no span is replaced before it was seen. After a sleep one can be: where a new one begins before the pipeline asks again, what the one before it grew since the last question is lost, some seconds of it ([`../store.md`](../store.md) §15.9). A span that has begun keeps its start, by which its stored gap is found.
- A poll that only a look made late is no sign: the budget then held enough at the poll's slot.
- What the watch misses below its limit, such as a child that lives less than the time to its first read, is not in it (§4).

**When looks stop at the most sockets they read** (`LookLimit`, M2-42), the sampler keeps a span too, `lookLimited`: from the first such look to the first that reads every program whole.

- Two of them less than 60 seconds apart are one, by the same rule and for the same reason as the watch's.
- *No gap of the stream says it.* Such a look once owed one, to the next look. An hour of them was 720 gaps, each of which ended the lines of every program, also of those that every look read whole. And no gap may begin before an event already sent, so where a round of the fork watch came between, it told only the time since. The status is not the stream, so the span has its true start.
- *What that costs.* Who reads the stream and not the status learns of such a time only from the connections that were open then: each says that it is no longer sighted.
- Where the look after one came late, or followed a look that failed or a time turned off, nobody looked for a while. The stream has its gap for that, and the span ends where the gap begins. A gap begins at the latest round of the fork watch, if one came after that look, so each such round makes the span longer at once: a late look that stops there too can begin a span of its own.
- **One process can hold the span for as long as it runs:** one with more than 16,384 descriptors open, files of any kind among them, is never read whole. Where few of them are sockets it alone goes unread, and every other program is read at every look. The span says more than that: that connections may have been missed, for hours perhaps, and not that they were one program's. That is broad and true. To count the process as one that could not be read instead would say nothing at all, since no page about connections shows that count (§6), and its own connections would be missing with no word. While one such process runs, the lane of every session is not known for those hours or says "at least", also for an agent that every look read ([`../views.md`](../views.md) §14.11), and no minute counts to the history of contacts ([`../store.md`](../store.md) §15.7).
- *It is not the watch's span.* That one hides only programs that no look saw. This one leaves programs unread that every look saw run, an agent perhaps, so that no connection of theirs was seen then says nothing of them ([`../views.md`](../views.md) §14.11).

The provider answers its status at any time without waiting on a look: a look's and a round's reads run on queues of their own, off the provider's actor, and the actor makes no call that can block, so it answers while a read is stuck, at most after the work in hand (a pass, a subscriber's resync, or the signing queue's and the fork watch's short locked sections, none of which makes a system call). A stuck read itself costs one thread and stops the looks; when it returns, its sightings carry the moment its look began, and the next look sends the gap (`fellBehind`).

## 6. For the service that starts it

The first ticket that shows connections starts the sampler, in a service of the app that owns it. What that service must know:

- **Starting.** `SamplingProvider.live()` makes it; `switchOn()` starts it; `switchOff()` stops it, and the look after it is turned on again sends a `switchedOff` gap. It reads the wall clock once, at its start; every stream time after that is that start plus the continuous clock, which counts through sleep.
- **Attention.** Each seam sets its own (`setConnectionAttention`, `setProcessAttention`): watched while a view of connections or processes is open, which looks every second instead of every five, and the focus processes (agent session roots), which the fork watch watches. Attention takes effect from the next look.
- **Subscribing.** Each call to `events()` is a new subscriber with an opening; keep reading, since a slow reader falls behind and is told so. A reader of connections that stops reading falls behind even on a quiet Mac, since every look sends its `lookedAt`: after 8,192 looks, about two hours at one look a second and about eleven at one every five seconds; its resync then brings it up to date. Nothing orders the two streams against each other: join them on `ProcessKey` (M2-07).
- **Last sightings.** Apply events in stream order, never sorted by moment. Keep the latest look from the stream's `lookedAt`, never from `capabilities().latestLook`. An open connection that is sighted was last seen at the later of its `lastSeen` and that latest look; one that is not sighted was last seen at its `lastSeen`, which does not move while it is not sighted. The `updated` that says a connection is no longer sighted carries that older `lastSeen`: it is not held to the stream's time rule, so never move a watermark back with it.
- **Status.** Ask for `status` whenever the screen needs it, as often as once a second: it reads what the provider holds and the clock, nothing else, and never waits on a look. Show off, stuck, behind, not observing, behind a cap, starting and quiet as §5's table says, the first that holds: `status.reading` computes it, and reads a late look under way as behind, though that look is not overdue by its own time. The words are in `SightExplain`, as proposals ([`../views.md`](../views.md) §13.15). The activity timeline must say that a gap which has started is still open before a live source can send one ([`../views.md`](../views.md) §13, the gap line): for the sampler, such a gap is under way in every state of §5's table but quiet, and behind a cap where no list of processes was cut, once a look has completed (before the first, none comes), and starts no earlier than the latest moment the stream reported (at the begin of a stuck look, if that look completes). The late look that owes a gap for lateness reads behind while it is itself under way (`lookUnderWayIsLate`), until it completes and sends that gap.
- **What to store of the status.** Give the flow pipeline `watchLimited` and `lookLimited` as they are (`FlowSourceStatus`), each time it asks. Nothing else tells it, so neither has a default: a service that gave `nil` would store days that say nothing of what was missed then. **"Behind a cap" is not stored as a look overdue** (`CoverageState.overdue`): no look was late, and the minute was looked at. What was not read in it is what the two spans say.
- **Counts.** "Could not be read" is to use `unreadableProcesses` (decision #33's pattern), on a page that does not have the row yet; sockets passed over and exits dropped sit beside it for those who look closer. `unreadableProcesses`, `unidentifiedProcesses` and `socketsPassedOver` are present figures of the latest completed look, and they stand while the provider is off. `exitsDropped` and the fork watch's counts are totals since the provider started, except the fork watch's `overWatchLimit`, a present figure of the latest look that a switch-off sets back to zero; the time notices were held back counts up to the switch-off when the provider is turned off while they wait.
- **Cost.** The live app used 1.24% of a core with the meter updating every second and 0.96% every five seconds (§8). The first pass allows 30 signature checks per second of the interval between looks.
- **Not yet in the copy guide.** The coverage lines for this tier, the word for a subscriber that fell behind, and the sentences for each state of §5's table but quiet. The sentences for the states are written, as proposals for the owner ([`../views.md`](../views.md) §13.15), and no page shows them yet.

## 7. Measurements

Each runs only when asked for, in a release build, reads no program but the test process, its parent chain and the processes it starts, and prints counts, durations and processor time only:

```
SIGHT_MEASURE=<name> swift test -c release -Xswiftc -enable-testing \
    --package-path Packages/SightSampling --filter <Tests>
```

| `SIGHT_MEASURE` | Tests | What it measures |
|---|---|---|
| `scan-cost` | `SamplingCostTests` | The process scan, back to back and at its real interval |
| `signing` | `SamplingCostTests` | A signature check, and the launch queue |
| `provider-cost` | `ProviderCostTests` | The parts of a look over processes the test starts |
| `scan-gaps` | `ScanGapsTests` | What sampling misses, connection lifetime by lifetime, with the exact check against each look's reads |
| `forkwatch` | `ForkWatchMeasureTests` | S7's load (40 children, one at a time) and what the fork watch costs |
| `forkwatch-late` | `ForkWatchLateTests` | Whether a connection opened 200 ms after its program started, and held 20, 22 or 25 ms, is seen by the reads every 20 ms (§4); S7's load connects at once, so it tests only those every 10 |
| `forkwatch-load` | `ForkWatchLoadTests` | Many children at once, and children without end, against the budget. And, only when named (`SIGHT_MEASURE_LOADS=8`), what the watch adds to the processor time while an agent does ordinary work, two commands a second for ten minutes: on a quiet Mac at most 1% of a core over all of it, 2% in the worst ten seconds and 10% in the worst second |
| `scan-soak` | `ScanSoakTests` | The provider left running for an hour (below) |

**The hour-long soak** (`scan-soak`; `SIGHT_MEASURE_SECONDS` sets its length, 3,600 by default, so an hour and the build): a shell the test starts, the provider's focus, runs short children without end, about twenty a second, each connecting to a listener of the test's own on 127.0.0.1 or exiting at once, while the provider looks every second with the fork watch; one subscriber keeps up, another lags and resyncs. Each minute it prints one row: the bytes allocations hold and the footprint; the processor time the test process used that minute and its share of a core; the table's records, exits kept and exits dropped; the running processes and open connections; what the fork watch watches and polls, its rounds and reads that minute, the children it read and left to the looks, and the notices its budget held back and for how long; whether the provider was overdue at that moment; and the counts of unreadable processes and sockets passed over. At the end it prints the processor time over the whole run and its share of a core, the busiest minute, and at how many readings the provider was overdue. It fails if the bytes allocations hold rise, in any minute from the third on, more than a tenth (or 4 MB, if that is more) above the third minute's, or if the table keeps more exits than its limit. The processor time is recorded, not judged: it includes the two subscribers and the listener, which run in the test process, not the shell and its children. The shell's loop runs only while its parent, the test process, is there (`kill -0 $PPID`), and the shell exits if its input closes before it is told to go, so a test process that dies without its cleanup leaves nothing running. A nine-minute run before the fork watch's budget held allocations flat at 3.6 to 4.2 MB from the third minute; the hour has not been run.

**The traffic lab** ([`Scripts/traffic-lab`](../../../Scripts/traffic-lab/README.md), M2-17) measures the provider together with what follows it, the sessions and the flow pipeline: whether each connection the lab makes is seen, and is put under the session of the agent that made it. Its `pace` runs an agent's ordinary work and says whether the fork watch was at its limit (`watchLimited`, §5), and, at eight commands a second, whether the status says so when it is. What has to hold, and the figures, are in its README.

## 8. Verify, and what is left for the test Mac

Seen on the development Mac (architecture §16.9 says how): both start-time calls give the same microseconds; a parent's start time is earlier than its child's; `exec` keeps the start time; an orphan has pid 1 as its parent by the time its parent is a zombie; Apple's own programs pass `anchor apple generic`; one validity call tells "valid, not Apple's" from "Apple's"; a program whose file was removed has no path but still has its identifier, and one run in its place under the same short name has another; an IPv6 socket to an IPv4-mapped address says IPv4; one socket held by two processes has the same handle in both; a closed TCP socket says no address version; Dispatch merges a process source's events while its handler is busy, and a suspended source gives one event once resumed.

**Measured on 1 January 2027 on the quiet development Mac.** With 982 to 983 processes, no window open and recording on, the live app used **1.24% of one core** with the meter updating every second (NFR-1 asks for under 1%) and **0.96%** every five seconds (under 0.5%). Peak footprint was **38.7 MB** against NFR-2's 150 MB. This was an unsigned Release build of `ec7f34ec2` with `ENABLE_HARDENED_RUNTIME=NO`. [Views §6.3](../views.md#63-menu-bar-meter-m1-10) shows how the timings account for startup.

Sight does not yet meet NFR-1, and 1.0 will not be released until it does or the owner decides otherwise based on new measurements.

Two separate measurements used SightSampling at `4e6be5cf8`, built for Release with testing enabled.

- **Whole process scans** (`SIGHT_MEASURE=scan-cost`). Of 983 processes listed, 975 were identified and 694 belonged to the person. Sight read all 694 working folders. Back to back, a scan took 8.16 ms of CPU with the folders and 5.44 ms without. At real intervals it took 19.7 ms. A whole scan every five seconds used **0.426% of a core** and one every second **2.016%**. The latter test ran a whole scan each time. In the app the looks between whole scans use the cheaper comparison.
- **Signatures.** Of 982 processes listed, 971 had a path. All 971 were signed and all their signatures were read. The launch queue used 0.53 ms of CPU per check. At 30 checks a second that works out to about **1.6% of one core for 32 seconds**. A warm check used 0.47 ms of CPU. Elapsed time was 0.58 ms at the median and 1.69 ms at the 95th percentile.

Still to verify, on the test Mac unless said otherwise:

- macOS 26, and a second logged-in user.
- Both meter intervals in the built app on the test Mac (M1-17). The figures above are for the development Mac.
- What reading the program's identifier adds to a whole scan (§3): `scan-cost` with it and on the commit before it, the runs at five seconds and at one compared, not the back-to-back run.
- Gaps from sleep and App Nap, and what the status says in the moments after a wake, before the late look begins.
- The fork watch's budget (800 reads a second, a burst of 9,000, a reserve of 250, 13 a round) and S7's load at the default priority, quiet and busy, with a poll every 10 ms and then every 20 (M2-42): 40 of 40 at 20, 100 and 300 ms holds is what a quiet Mac must give, and what the development Mac gave in the one run made since. With a poll every 2 ms and then every 10, it was 40 of 40 there at all three when quiet; 37 to 40 at 20 ms and 39 to 40 at 300 ms when busy.
- What the reads every 20 ms see (`forkwatch-late`, §7): on a quiet Mac, every connection held for longer than 21 ms. Once on the development Mac, its load average falling from 17 to 4: 150 of 150 held 20, 22 and 25 ms, and of 150 held 12 ms, 105.
- That an agent's ordinary work, one shell that runs two commands a second, never brings the fork watch to its limit on a real Mac. On a made-up clock it does not (architecture §16.9). `traffic-lab pace` says it (§7), ten minutes with a look every second and ten with one every five, on a quiet Mac.
- How often the fork watch is at its limit on a real working day, and for how long (`watchLimited`, §5). Where many spans last less than a second, those could be left out.
- Whether any Mac in ordinary use reaches 16,384 socket records in a look (`lookLimited`), and in which order the system lists the processes: where it is the same at each look, the same programs go unread each time.
- The hour-long soak, with its processor time.
- A VPN, a proxy, Private Relay and user-space networking channels; the helpers of an app that shows web content; QUIC from other networking stacks as connected UDP.
- A link-local address with a scope written into it; that a socket's handle stays the same for its whole life; a genuinely invalid running signature; a pid handed round within one scan.
- A miss rate on real traffic: there is no documented reference for it before the content filter (S7 §4.4 used a private one).
