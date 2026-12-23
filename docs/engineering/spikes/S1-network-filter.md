# Spike S1 — network filter

Ticket M0-03. **M0-03 stays open: it asks for results on macOS 26 and 27, and macOS 26 was not run.** Every result here is from macOS 27.2.1. Question from [`roadmap.md`](../../planning/roadmap.md) §3: does a content filter work end to end in watch-only mode, what is it told about each connection, what does it cost, and what happens when it crashes, hangs, is replaced or is removed?

Measured in four sessions between 11 and 23 December 2026, and at the removal of the extension after the last, all on one dedicated Apple silicon test Mac with macOS 27.2.1 (26B131), with a filter that can only watch. The filter, its host app, the lab tool and the runbook are in [`Scripts/spikes/s1-filter`](../../../Scripts/spikes/s1-filter). Treat the figures as sizes, not constants. **Verify** marks what was not tested here.

**Not established here, and not to be claimed.** §11 has the smaller questions.

| Not established | What would settle it |
|---|---|
| Anything on macOS 26 | Session 1's steps 3 to 9 and session 3's 3.2, 3.3, 3.6, 3.7 and 3.9, on a Mac with macOS 26 |
| Another content filter beside this one | One sitting with a second filter installed: both on, each turned on first, then this one crashed and replaced |
| A second account on the Mac | One sitting with two accounts logged in, reading whose flows are seen and which user ID each token gives |
| Whether the filter starts before the login | A restart with the login's time noted, and one with FileVault off |
| What the filter costs against no filter | `nq` and `loopback` with the filter turned off, next to the same rows with it on, on a faster link too |
| Whether the extension must be sandboxed | One sitting with a build of the filter without the sandbox: whether it activates and starts |
| Whether the removal that worked once (§8.3) works each time, and from a filter that is on | The same from a fresh install with the filter on, with the list read after every step |

## 1. The answer

**On macOS 27.2.1 a watch-only content filter works end to end, and the product can stand on it. It was told which process was behind every flow it was shown, it took under 0.3 ms to answer 99 flows in 100, and the link's speed did not visibly change with what the filter asked for. Three things are worse than the plan assumed: replacing or crashing the filter can silently cut connections that were already open; System Settings turned the filter off without asking for a password; and moving the app to the Trash did not remove the extension.**

1. **Every flow carried both audit tokens.** 34,334 flows in four sessions, browsers and helpers included, and none without a token (§4.1). A page's connections name a WebKit process, very likely its networking process, and not Safari (§4.2).
2. **Most flows carry a host name, and Chrome's do not.** Safari and WebKit: 1,947 of 1,949 outbound flows. Chrome: 3 of 288, probably because it looks names up itself (§4.3).
3. **Loopback is seen, if the filter's rules ask for it.** Without the two loopback rules the filter is not shown it at all (§4.5).
4. **Byte counts are exact when they come, on the lab's loopback connections, and some closes carry none.** All 96 connections of the check matched the lab tool to the byte. No internet flow's count was checked against anything. In the browser and command-line runs, 0 to 23 in 100 closes carried no counts, and nothing tells such a close from a flow that sent nothing (§5).
5. **An open flow's bytes can be had while it is open**, about every 5 seconds, every second or twice a second. A flow whose first bytes were watched must be asked about again when the rest of it is allowed: asked only at its start, none of 16 was reported (§5.3).
6. **Reading a flow's first bytes cost nothing visible and held nothing up.** A large peek did not hold up a request smaller than itself, and the first chunk held the whole first TLS record in 1,432 of 1,432 flows (§6.3, §6.4). Watching a whole flow is not cheap, and costs the flow some or all of its byte counts (§6.2).
7. **A crash heals itself in 5 to 6 seconds, and is felt.** The system started the filter again three times out of three. Meanwhile new connections failed at once. Of the two crashes in which open connections were watched, one cut them all and the other spared the one connection watched (§7.2).
8. **A hang does not heal.** Stopped for about 20 seconds, the filter was neither ended nor replaced. Open connections did not notice; new ones waited (§7.3).
9. **Turning the filter off in System Settings → Network → Filters asked for no password**, in the one try made (§8.2).
10. **The app's own Deactivate and a restart removed the extension; moving the app to the Trash did not.** The app was moved to the Trash, macOS was given its authorization to remove the extension, the Mac was restarted, and the extension was still listed as enabled. It was then switched off in System Settings and the app put back, and the app's own **Deactivate** and a restart left nothing on the list. Each was tried once (§8.3).

Recommendation, in full in §10: **keep the plan, with seven changes.** The product stays a content filter that watches, reads first bytes only, and never watches a whole flow all the time. What changes is how an update and a crash are handled, what the app says about being turned off and removed, and what a close without counts means.

## 2. How it was measured

The runbook is [`Scripts/spikes/s1-filter/README.md`](../../../Scripts/spikes/s1-filter/README.md): building, the escape ladder, and each session step by step. Every figure below comes from the host's report (numbers and fixed names) or from the lab tool's (`s1-lab`), read at the step named here. The full reports stay private, as the runbook says.

| Session | Date (UTC) | What it was for | Flows seen |
|---|---|---|---|
| 1 | 11 December | Activation, approval, the drill of ladder rungs 1 to 4, scenarios with three browsers and the command line | 1,208 |
| 2a | 16 December | Replacing the build with the filter off; identifying a process off the hot path; the lab tool | 2,240 |
| 2b | 17 December | Replacing with the filter on; the data modes; loopback rules; first bytes | 6,708 |
| 3 | 23 December | Reports of open flows; replacement, crash and hang with connections open; a restart; the removal | 24,178 |

| Section | Runbook step |
|---|---|
| 4 What a flow says | Session 1 step 9; 2a.3 to 2a.10; 2b.9 to 2b.11; 3.5 |
| 5 Bytes | Session 1 step 9; 2b.3 to 2b.8; `s1-lab hold` against `labFlows` in 3.3; 3.4; 3.5 |
| 6 Cost | `s1-lab nq --runs 5`, `s1-lab loopback`, `s1-lab rr` in 2b.4 to 2b.8 and 3.3 to 3.4 |
| 7 Replacing, crash, hang, restart | 2a.2, 2b.2, 3.2, 3.6, 3.7, 3.8, with `s1-lab hold` and `s1-lab burst` |
| 8 Turning it off, and removal | Session 1 step 8; 3.9; after session 3, the end of rung 5 |

Limits that hold for every figure:

- **One Mac, one network, one version of macOS.** Most tries were made once. Where the text says "1 try", nothing is known about how often it goes that way.
- **Four builds of the filter**, each with more in it than the last. Figures from two sessions are compared only where the text says so.
- **The filter counts; it does not record what it saw.** Its report holds that a flow had a name, never the name.
- **Histograms.** A percentile is the top of its power-of-two bucket, so "p99 at most 131 µs" is what the data says. Means and largest values are exact.
- **The scenarios are small**: three public pages in each browser, a few commands, and the lab tool's own traffic.

## 3. Every numbered question

The runbook numbers its questions and the roadmap does not, so the roadmap's are given letters here, in the order in which §3 lists them, and the two lists do not line up one to one. **(a)** end to end on macOS 26 and 27, watch-only; **(b)** the activation experience; **(c)** the audit token on all flows; **(d)** host name coverage; **(e)** loopback flows; **(f)** byte counts from flow reports; **(g)** what data verdicts cost in throughput; **(h)** crash and hang; **(i)** another content filter; **(j)** the sandbox, and where the extension may write.

| Runbook | Roadmap | Question | Answer | Session | How sure |
|---|---|---|---|---|---|
| — | a | End to end on macOS 26 and 27 | **27.2.1: yes. 26: not established** | all | Four sessions on one Mac. No run on 26 |
| 1, 2 | b | What activation asks, and where it is approved | An approval in System Settings, with an administrator password (§8.1) | 1 | Done twice; the password was written down the second time |
| 3 | b | Activating outside `/Applications` | Refused: `systemExtension` error 3 | 1 | 1 try |
| 4 | b | What turning the filter on asks | macOS asks to allow filtering, the first time and after each removal of the configuration | 1 | 4 times asked; not asked after a plain off and on in three sessions |
| 5 | c | Audit token on every flow | Yes, both tokens, every flow | all | 34,334 of 34,334 |
| 6 | — | Does `libproc` work in the sandbox | Yes | 1, 2a, 2b, 3 | No read refused |
| 7 | — | What `handleNewFlow` costs | Mean 37 to 50 µs, p99 at most 262 µs, largest 2.75 ms | all | 34,334 calls |
| 8 | d | Share of flows with a host name | Nearly all, except Chrome's | all | Table in §4.3 |
| 9 | d | Which ways of connecting give a name | The system resolver, a socket after a system lookup, and an encrypted resolver all did | 2a | 5 flows, 1 run |
| 10 | d | Can the filter see lookups | Yes: the system resolver's and Chrome's own, on port 53 | 2a, 2b, 3 | No DNS over TLS met |
| 11 | e | Loopback | Seen with the two rules, never without | 2a, 2b, 3 | 0 flows without the rules, 1 run |
| 12 | f | Byte counts at close | Exact when present; some closes carry none | all | 96 of 96 exact, 1 session. Closes without counts in every session |
| 13 | g | What data verdicts cost | No visible change on a 95 Mbit/s link; heavy on loopback. **Against no filter: not established** | 2b, 3 | 5 runs a row |
| 14, 15 | — | — | Not defined anywhere in the repository | — | — |
| 16 | — | Replacing the build | Works without a prompt; cuts open connections (§7.1) | 2a, 2b, 3 | 3 replacements, connections watched in one |
| 17 | — | Does it start with the Mac, before the login | It starts with the Mac. **Before the login: not established** | 3 | 1 restart |
| 18 | j | Where the extension may write | Its temporary directory, its container and the app group; not `/Library/Application Support` | all | Four places tried at each start |
| 19 | — | — | Not defined anywhere in the repository | — | — |
| 20 | — | Is a stranger refused on the filter's XPC service | Yes, an unsigned program was refused in 2.6 ms | 2a | 1 try |
| 21 | — | Does the app group's container prompt | No prompt was seen | 1 | 1 try |
| 22 to 26 | — | — | Not defined anywhere in the repository | — | — |
| 27 | — | The ways out (ladder rungs 1 to 4) | All four worked | 1 | 1 try each |
| — | h | Crash | Started again by the system in 5.2 to 5.8 s; new connections fail meanwhile | 3 | 3 crashes |
| — | h | Hang | Nothing ends it in 20 s; new connections wait | 3 | 1 try |
| — | i | Another content filter beside this one | **Not established** | — | Never run |
| — | j | Must the extension be sandboxed | **Not established** | — | Only a sandboxed one was run |
| — | — | A second account on the Mac | **Not established** | — | Never run |
| — | — | Rung 5: is it gone after the Trash and a restart | **No** (§8.3) | 3 | 1 try |
| — | — | Rung 4: is it gone after **Deactivate** and a restart | **Yes**, with the extension switched off beforehand (§8.3) | After 3 | 1 try |

## 4. What a flow says

### 4.1 The two audit tokens (question 5)

Both `sourceAppAuditToken` and `sourceProcessAuditToken` were present and well formed on **34,334 of 34,334 flows**, for Safari, WebKit, Firefox, Chrome, the command-line tools, macOS's own services and the lab tool. The report of empty tokens for Firefox on macOS 15 did not repeat: 136 Firefox flows, all with both.

The two tokens named different processes in 1,861 flows. In 1,860 of them the second was the system's resolver: they are lookups, where the first token is the program that asked and the second is the resolver that sent the question. That is the useful case: a lookup can be credited to the program that wanted it.

Every flow also had a remote endpoint when `handleNewFlow` was called (0 without, of 34,334), though the header allows it to be missing.

### 4.2 Which process a page's connections name

With Safari open on three pages (session 2a), 259 page flows named one process in **both** tokens, a WebKit process and very likely its networking process: the reports hold the start of its name, not which one it is. Safari's own 342 flows were 341 lookups and one connection. So the filter does not say that a page's connection belongs to Safari. No other browser or app that uses WebKit was tried. In sessions 2a, 2b and 3, 736 flows matched the path rule for WebKit (`/WebKit.framework/`), and none of macOS's own programs with a WebKit name fell outside it.

### 4.3 Host names (questions 8 and 9)

Outbound flows that carried a host name, over all four sessions:

| Program | TCP | UDP |
|---|---|---|
| Safari | 14 of 14 | 1,199 of 1,199 |
| WebKit | 223 of 223 | 511 of 513 |
| Firefox | 50 of 53 | 66 of 83 |
| **Chrome** | **0 of 94** | **3 of 194** |
| `curl` | 15 of 15 | 4 of 4 |
| `git` | 2 of 2 | 2 of 2 |
| `networkQuality` | 14,834 of 14,834 | 130 of 130 |
| Other parts of macOS | 253 of 253 | 700 of 747 |
| The system's resolver, for itself | 2 of 3 | 55 of 130 |

Programs outside this list are left out: most of their flows were the lab tool's own over loopback, which carry no name. No name was an address written as text.

Chrome looks names up itself: 24, 28 and 34 lookups of its own in three runs (in the second, 3 more went through the system's resolver), sent by a helper inside its app. That is probably why macOS has no name to give for the connection that follows. The helper also runs with Chrome closed: in session 2b it made 9 flows then, and in session 2a 15 flows matched Chrome's rule though Chrome was never opened.

The lab tool's `names` run (2a, once) made connections in three ways: by name with the system's resolver, with a plain socket to an address after a `getaddrinfo` lookup, and by name with an encrypted resolver required. All five of its outbound flows, four connections and one lookup, carried one of its three names.

**Is a flow's own name bound to its address? Open.** The policy engine takes it as bound (`../../decisions.md` #50 a) and left it to this spike to verify. The spike did not close it, and sharpened it:

- **Seen:** a socket opened to a bare address after a `getaddrinfo` lookup carried the looked-up name. The address was one the lookup had given for that name, so this shows no mismatch, and none has been seen. So the name a flow carries is not only what the program handed to the connection.
- **Not known: Verify** whether a flow can carry a name for an address that the system's resolver never gave for that name. If it can, a program could look up a name its scope may reach and then connect elsewhere under it, and the name could not be bound.
- **Not known: Verify** whether a program can choose who answers for the name. The system's API lets it name an encrypted resolver of its own (`requireEncryptedNameResolution` with a fallback resolver) and a proxy. If the system asks that resolver and the flow carries the name, the program decides which address goes with it. The `names` run made one such connection, to `example.org`: the system's resolver made the lookup (§4.4), and the flow carried a name. Whose resolver answered is not known.

The cases that settle it, for the next sitting:

1. A lookup of name N, then a connection to a bare address that is among N's answers.
2. The same, to an address that is **not** among them.
3. Two names with one address, looked up in each order, then a connection to that bare address.
4. A lookup by the program's own resolver, with none by the system's, then a connection to the bare address.
5. A connection made by name through the system's own API.
6. Each of the connections above from a second process that did not make the lookup.
7. A connection made by name through the system's API, with an encrypted resolver the **program** names. Does the system ask that resolver, and does the flow carry the name for the address it gave? The system's header says that the fallback is used only where no other encrypted resolver is set up, so the case needs a Mac with none. Last step: **another** program then looks the same name up in the ordinary way and connects. Does **its** flow ever carry the name for the address that the first program's resolver gave?
8. A connection made by name through a proxy the program names. Which name and which address does the flow carry?

The flow's own name can be bound only where the address came from the **system's** resolver, and not from one the program chose. So:

- If cases 1 to 6 show a name only on addresses the system's resolver gave for it, and cases 7 and 8 show no name that rests on the program's own resolver or proxy, the name stays bound.
- If the system asks a resolver the program chose, and the flow carries that name, the name is claimed, unless the filter can tell which resolver answered. Whether it can is not known either: in the `names` run it was shown the lookup only as a connection to port 443 with no name (§4.4), and the spike kept what kind of address that was, not the address.
- If a flow through a proxy carries the name of the far end with the proxy's address, or any case from 1 to 6 shows a name on another address, the name is claimed too.
- If the last step of case 7 shows the name with that address on another program's flow, the flow's own name is claimed for every program, and not only for the one that chose the resolver. The names Sight reads from DNS answers (`../../decisions.md` #61) are not touched by it: an encrypted answer is one it cannot read, so none is kept ([name sources](../name-sources.md) §5).

A claimed name can make a verdict stricter, never looser, and scopes by name then rest on the resolver's answers alone (`../../decisions.md` #61). **Until the test is made, nothing on a real Mac may let a connection through on the flow's own name.** That is the lead's ruling, not a finding, and a condition on M3-16, the first ticket whose builds let the filter act on the evaluator's verdict.

### 4.4 Lookups (question 10)

The filter is shown the flows on port 53, of the system's resolver and of programs that ask by themselves, and under a mode that watches inbound data it is shown the answers: 23 chunks, 2,763 bytes, for 24 of Chrome's lookups in one run. No byte was parsed. No flow used DNS over TLS (port 853) in any session. The lab tool's encrypted lookup was made by the system's resolver, as one connection to port 443 with no name: a lookup inside HTTPS looks like any other connection.

### 4.5 Loopback (question 11)

With the default settings alone the filter was shown **no** loopback flow while the lab tool made four transfers (2b, once). With two added rules, one for IPv4 and one for IPv6 loopback, it was shown them: 100 of 100 in one run. Switching the rules while the filter runs took effect at once in both directions.

### 4.6 When a program is gone before it can be asked about (question 6)

`libproc` works inside the sandbox: no read was refused in any session. Session 1's build read each process's start time inside `handleNewFlow`, on all 1,208 flows; the largest read took 191 µs. That was fast, and is still not the design: the published kernel source shows that such a call can wait on the file system or on another process's launch, so later builds ask the kernel nothing there and read off the hot path (`../../decisions.md` #83).

That has a price. Of 50 children that each lived about 8 ms, **all 50 were gone** when the reader came, up to 10.9 ms after their flow. `curl`, `git` and the other everyday tools were identified. A short-lived tool can be named only if its process is known before its first flow, which is what spike S6 measures.

## 5. How many bytes

### 5.1 Exact, when they come (question 12)

Session 3 held 16 loopback connections open for 20 seconds in each of six modes. All 96 close reports matched the lab tool's own count to the byte in both directions (205,824 bytes for a busy connection, 2,048 for an idle one).

### 5.2 Closes with no counts

A close report can come with both counts at zero. That happened in every session:

| Run | Closes | Without counts |
|---|---|---|
| Session 1: Safari, Firefox, Chrome, command line | 688, 109, 151, 40 | 60, 4, 19, 9 |
| Session 2a: Safari, second run | 621 | 68 |
| Session 2b: `networkQuality`, everything allowed outright | 1,534 | 37 |
| Session 3: the same | 1,546 | 62 |
| Session 3: Safari, Chrome, with reports asked for | 44, 74 | 0, 6 |
| Session 3: the filter's first 11 minutes after the Mac's restart | 1,187 | 129 |

- **They are not late.** A second snapshot ten seconds later said the same.
- **They are not only flows that sent nothing.** In session 2b one of the lab's TCP transfers, 8 MiB out and 1 MiB back, closed with no counts; in session 2a the counts were short by exactly one such transfer.
- **They are not only short flows.** In session 3's `networkQuality` run with everything allowed outright, 36 of the 62 were at least 8.6 seconds old, the oldest 31.4.
- **None had been reported with counts before.** In session 3, no flow that had been reported while open then closed without counts.

Why it happens is not known. **A close without counts means "not known", never "0 bytes".**

### 5.3 Reports while a flow is open

The system can report a flow while it is open. Session 3 asked for that at three rates, on 16 connections held for 20 seconds, 8 busy and 8 idle.

| Asked for | Flows reported | Reports for a busy flow | First, then every |
|---|---|---|---|
| Nothing | 0 of 16 | 0 | — |
| Low, flow allowed outright | 16 of 16 | 3 to 4 | 5.0 s, 5.0 s |
| Medium, flow allowed outright | 16 of 16 | 19 | 1.0 to 1.5 s, 1.0 s |
| High, flow allowed outright | 16 of 16 | 38 to 39 | 0.5 to 1.0 s, 0.5 s |
| Medium, first bytes watched, **asked with both verdicts** | 16 of 16 | 19 | 1.0 to 1.5 s, 1.0 s |
| Medium, first bytes watched, **asked with the new flow's verdict alone** | **0 of 16** | 0 | — |

- **Asking once is enough for a flow allowed outright, and not for one whose first bytes were watched.** For the second kind the answer that allows the rest of the flow must ask again. Whether that second verdict would do alone was not tested: **Verify**. The product can ask with both.
- The counts are totals since the flow began, not what came since the last report.
- An idle flow is reported only after its counts change: 1 or 2 reports in 20 seconds.
- No report came after a close, and none came for a flow nobody had asked about.
- A flow shorter than the first interval should get none, so these reports would not cover short connections. That is inferred from when the first reports came: no short flow was followed.
- With reports asked for, 0 of Safari's 44 closes and 6 of Chrome's 74 had no counts, in one run each. The runs with no reports are from other sessions, so this does not show that asking reduces them.

## 6. What it costs

### 6.1 The decision itself (question 7)

`handleNewFlow`, over all 34,334 flows: mean 37 to 50 µs by session, 99th percentile at most 262 µs, 99.9th at most 524 µs. In six of the 64 counting periods (from one reset of the counters to the next) the slowest call took longer than 1 ms; the longest of all, 2.75 ms, came in the filter's first 11 minutes after the Mac's restart. The plan's limit is 1 ms at the 99th percentile. It was missed only in two periods of fewer than 100 flows, where one slow call is the 99th percentile: 1.04 ms in 86 flows just after the filter was turned on, and 1.36 ms in 74 flows.

Calls never overlapped: at most one was running in every snapshot of sessions 2a, 2b and 3. That is what was seen, not a promise of the system's. If it holds, one slow decision delays every new connection on the Mac.

The filter's memory was 16 to 20 MiB. Its CPU was 0.06 to 0.09 % of one core in session 1. The later builds wake their background reader every 10 ms, and used about 0.5 to 0.7 % while idle, so the product's reader must be woken by work, not by a clock.

### 6.2 Watching a flow's data (question 13)

`networkQuality`, five runs a row, means with the range of the five. The link carried about 95 Mbit/s each way.

| What the filter asked for | Down, Mbit/s | Up, Mbit/s | Filter's CPU |
|---|---|---|---|
| Session 2b: everything allowed outright | 97.3 (93.1–99.9) | 96.4 (86.7–111.8) | 0.89 % |
| 2b: outbound data, 16 KiB at a time | 94.1 (86.8–101.8) | 96.3 (92.4–100.8) | 1.54 % ¹ |
| 2b: outbound data, 1 MiB at a time | 94.9 (88.5–98.7) | 103.0 (96.1–107.9) | 3.49 % |
| 2b: both directions, 256 KiB at a time | 93.1 (89.7–97.1) | 95.6 (89.9–102.6) | 5.79 % |
| Session 3: everything allowed outright | 85.8 (75.7–93.0) | 101.0 (92.3–105.5) | 0.88 % |
| 3: reports, low | 90.9 (87.3–94.4) | 93.7 (85.8–100.1) | 0.92 % |
| 3: reports, medium | 88.8 (85.5–95.5) | 97.8 (86.4–110.0) | 0.93 % |
| 3: reports, high | 90.2 (86.4–99.1) | 96.4 (89.9–106.2) | 0.99 % |
| 3: first bytes, and reports, medium | 85.5 (80.4–88.6) | 96.4 (89.5–102.8) | 1.15 % |

¹ Measured over a span with a ten-minute wait in it, so it is lower than the run's own cost.

Every difference is inside the spread of one row: **at this speed the link is the limit, and no mode is visibly slower.** This says nothing about a faster link. The row with the filter turned off was never run, so **what the filter costs against no filter at all is not established**.

Loopback has no link to hide behind. One 8 MiB transfer over TCP each, IPv4 then IPv6:

| What the filter asked for | MB/s, IPv4 | MB/s, IPv6 |
|---|---|---|
| Loopback not shown to the filter | 2,003 | 1,489 |
| Everything allowed outright (2b, 3) | 1,823, 2,127 | 1,921, 1,896 |
| Reports, high | 1,917 | 1,236 |
| First bytes, and reports, medium | 1,803 | 1,166 |
| Outbound, 1 MiB at a time | 306 | 1,137 |
| Both directions, 256 KiB at a time | 208 | 561 |
| Outbound, 16 KiB at a time | **15** | **4** |

One transfer a cell, so read only the large steps: allowing outright and reading first bytes stay in the same range as a loopback the filter is not shown. In five of the six cells, watching a whole flow cost from about 70 % to nearly all of the speed; the sixth (1 MiB, IPv6) cannot be told from first bytes. The 16 KiB row made 306,262 callbacks for 21 MB, about 69 bytes each.

**Watching a flow to its end also spoils its byte counts.** The lab's own connections all closed without counts in every mode that kept watching them. In the `networkQuality` rows that watched outbound data, the counts at close added up to 426 of the 964 MB the filter had been shown (16 KiB at a time), and to 293 of 860 MB (1 MiB). In the row that watched both directions, 14 of 3,370 close reports carried counts, and nearly half (1,613) matched no flow the filter still held: there were 1,749 flows and almost twice as many closes.

### 6.3 Does a large peek hold up a small request

No. `s1-lab rr` made 50 round trips on each of four connections (64 bytes to 256 KiB), and none timed out in any of seven rows, with peeks of 16 KiB, 256 KiB and 1 MiB. Means were 60 to 283 µs for requests up to 16 KiB, and 202 to 607 µs for 256 KiB. So the system shows the filter what has arrived and does not wait for the whole peek. A chunk that was being held also passed when the filter answered by allowing the rest: 4 of 4, one on each connection, and all 200 round trips on those connections completed.

### 6.4 First bytes

Asked for at most 16 KiB of each new TCP flow to port 443, the filter was shown a first chunk that began with a TLS handshake and held its whole first record in **1,432 of 1,432** flows that sent anything (Chrome 32, Safari 4, WebKit 16, the rest mostly `networkQuality`). The largest chunk was 2,027 bytes. Only the record's header was read; nothing was parsed. QUIC (UDP on port 443) was not read.

### 6.5 What reports cost

Asking for reports changed the mean cost of a new flow by nothing that can be told apart: 43.8 µs with none, 43.8, 44.0 and 45.4 µs at the three rates. Handling a report took 1.8 to 3.5 µs on average in those runs and at most 45 µs. What Apple's setter itself costs is not established: the filter calls it on every verdict, also to say "never".

### 6.6 Callbacks nobody asked for

The runbook said the data callbacks are not called while no data mode has been set. In one start of the filter they were:

- **Which:** the two "data complete" callbacks, inbound twice and outbound once. No chunk came, and no byte.
- **When:** in the start after the Mac's restart in session 3, with the filter running since 144.0 s after the Mac's start. All three came before the first snapshot at 812.6 s, and none in the ten seconds after it. The report does not say when in between.
- **For how many flows:** one to three. All three calls were for flows the filter had decided itself. The report does not say which flows, or whether two calls were for one.
- **What the filter did:** answered each by allowing the rest of the flow. Its own work took 6.7 µs at most.

In every other snapshot taken with no mode in force these callbacks stayed at zero, but for one outbound chunk of a flow that a mode had been watching just before it ended. The cause is not known.

What the files carry for the design is small: the filter must have an answer ready in the complete callbacks even if it never asked for data, and must not count on them staying silent. What sets them off is a question for the next sitting.

## 7. Replacing, crash, hang, restart

The lab tool held connections open through each event: 16 over loopback (8 busy, 8 idle, IPv4 and IPv6) and one over TLS to a public host. "Stalled" means that the other side never answered within 30 seconds and that neither side was told anything: no error, no close.

| Event | 16 open loopback connections | Open remote connection | New connections |
|---|---|---|---|
| Replaced while enabled | **All 16 stalled** | Failed, error 57 | Not measured |
| Crash, first measured | Not held in this one | Lived | Failed at once for 5.2 s |
| Crash, second measured | **All 16 stalled** | Failed, error 57 | Failed at once until the filter was back |
| Hang of about 20 s | All 16 lived | Lived | Waited; 30 of 180 passed the lab's 5 s limit |
| Nothing done | All lived, for 20 s | Lived for 90 s | None failed |

One run each.

### 7.1 Replacing the build (question 16)

Three times the new build was dragged over the old one in Finder and **Activate** clicked. Finder showed its ordinary Replace dialog and nothing about a system extension. macOS asked for no approval and no password. Activation took 0.07 to 0.12 s, with the filter off (2a) and on (2b, 3), and a filter that was on stayed on.

In session 3, with connections open, the old filter went away 0.10 s after the request and the new one started 0.53 s later. All 16 loopback connections stopped where they were. A program in that state sees a connection that looks open and never answers. The remote one failed at its next exchange.

### 7.2 A crash

The filter's process was killed three times in under five minutes (`kill -KILL`, typed by the owner).

- **The system started it again every time**, 5.17, 5.71 and 5.76 s after the kill, still enabled. It did not give up after three crashes in 4 minutes 36 seconds.
- **New connections failed at once in the gap**, within about 10 ms, and none waited: 258 of 4,500 local connections started at 50 a second, and 11 and 12 of 180 remote ones started at 2 a second.
- **Open connections**: see the table. A remote one lived through the first and was lost in the second, so the outcome is not fixed.

That a crash cuts connections that were already open contradicts what the plan had from Apple's forum ("flows already allowed keep going").

### 7.3 A hang

The filter's process was stopped for about 20 seconds (`kill -STOP`, then `-CONT`), once. The system did not end it or replace it. Every open connection went on: the longest exchange took 4.3 ms on loopback. New remote connections waited for the filter: 30 passed the lab's limit of 5 seconds, and those started later waited up to 4.5 s and then succeeded. None failed.

Not tested: new local connections during a hang, and a hang longer than 20 seconds.

### 7.4 A restart of the Mac (question 17)

With the filter on and FileVault on, the filter started by itself 144.0 s after the Mac's start and saw its first flow 69 ms later. The network worked. The Mac stood at the login window for about two minutes by the owner's own account, and the time of the login was not written down, so **whether the filter ran before the login is not established**. A restart with the login's time noted settles it, and one with FileVault off would show the case where the disk is not locked.

### 7.5 Where the extension may write (question 18)

The sandboxed extension wrote, read back and deleted a small file in its temporary directory, its container's Application Support and the app group's container, and a file it kept in each was whole after the Mac's restart. It was refused `/Library/Application Support`. Whether an extension must be sandboxed at all was not tested.

## 8. Turning it on, turning it off, removing it

### 8.1 Turning it on (questions 1 to 4, 21)

**Activate** leads to an approval in System Settings → General → Login Items & Extensions → Extensions, with an administrator password. Then **Enable filter** makes macOS ask whether the app may filter network content. An approval that is not finished leaves the extension waiting, and the app hears nothing until it is. The exact words of both prompts were not written down: **Verify** before the onboarding screens quote them. From outside `/Applications` activation is refused with `systemExtension` error 3. The host asking for the app group's container set off no prompt.

### 8.2 Turning it off (question 27)

| Way | Effect | Password | Time |
|---|---|---|---|
| The app's own button (rung 1) | Off, configuration removed | No | 0.18 s |
| System Settings → Network → Filters (rung 2) | Off, configuration kept | **No**, nor to turn it on again | Under 2 s |
| System Settings → … → Extensions (rung 3) | Extension disabled, configuration removed | Yes | About 80 s, mostly the password |
| The app's **Deactivate** (rung 4) | Extension deactivated, configuration removed; listed as "terminated waiting to uninstall on reboot" | Not written down | 49.6 s |

The network kept working through all of it. Each was tried once, in session 1, on a filter that was on and healthy, with the account that was logged in; an account without administrator rights was not tried. Rung 2 came seven minutes after an approval in System Settings on the same account, and whether that is why it asked for no password is not known. The system told the host app each time that its configuration had changed, so an app can notice. **Deactivate** was pressed once more after session 3, with the extension already switched off, and took 4.5 s (§8.3); what the 49.6 s in session 1 were spent on is not known.

Copies that were deactivated (session 1) or replaced (2a, 2b, 3) stayed on the list as "terminated waiting to uninstall on reboot" and were gone from it after the Mac's next restart. Each time a newer copy was active, so none of them showed a Mac with nothing left. The removal after session 3 showed one (§8.3).

### 8.3 Removing it

**The app's own Deactivate and a restart removed the extension. Moving the app to the Trash did not.** Each was tried once, both on 23 December 2026, on one Mac with macOS 27.2.1 (26B131).

What a person would do came first:

1. The filter was turned off and the app moved from `/Applications` to the Trash in Finder.
2. Finder said that the app "is hosting system extensions" and that they "will be removed if you continue". **Continue** was clicked, and macOS asked for a password or Touch ID, which was given. The session's file does not record that request; the person at the Mac confirmed it after the session.
3. The Mac was restarted. **The extension was still listed, as `[activated enabled]`.** The filter's configuration was still there too, turned off.
4. The extension was then switched off in System Settings, with the password. With its app in the Trash its row was missing under "By App" and was still there under "By Category", Network Extensions, with its switch on.
5. After one more restart the filter's configuration was gone and **the extension was still listed, as `[activated disabled]`**.

The network worked at every step. Why the extension stayed is not established. The list was not read between steps 2 and 3, the Trash was not emptied, and the button beside the extension's switch was not tried.

Then the app was put back, to remove its extension itself. This began where step 5 had ended: the extension listed as `[activated disabled]`, the app in the Trash, and no filter configuration.

1. Finder offered **Put Back** for the app in the Trash, and it was in `/Applications` again at once. Nothing was asked.
2. The app was opened. It showed that no filter configuration was saved, and nothing about the extension.
3. **Deactivate** was pressed once. After 4.5 s the system told the app that the deactivation had completed. It had asked for no approval, named no restart and given no error, and no prompt was seen.
4. The list now read `[terminated waiting to uninstall on reboot]`.
5. The app was quit and moved to the Trash. This time Finder showed no dialog, and nothing was asked.
6. The Mac was restarted. **The list was empty: "0 extension(s)".** Network settings had no Filters row any more, and a web page loaded.

So the extension was gone only after the restart, although the system's answer to the app did not say that one was needed. An app that goes by that answer alone would call the extension removed too early.

Not seen, and so **Verify**:

- **The same from a filter that is on, to an empty list.** In session 1 **Deactivate** was pressed on a healthy filter that was on. It turned the filter off, and that copy left the list at the next restart, but by then a newer copy was active (§8.2).
- **A deactivation that macOS wants approved.** The system never told the app of one. Whether a prompt was on the screen during session 1's 49.6 s was not written down.
- **A removal on macOS 26**, or a second one on any version.

The truthful sentence is: turning the filter off works at once and in several ways; to remove the extension, its own app deactivates it and the Mac restarts, which worked in the one try; and moving the app to the Trash is not enough.

## 9. Every Verify

What the documents and the runbook left for this spike. "Held" and "refuted" are for macOS 27.2.1 alone.

### 9.1 In the documents

| Where | What was to be verified | Result |
|---|---|---|
| architecture §5 | Apple's SimpleFirewall sample is still published and current | **Open.** Not looked at |
| architecture §5.1 | The start time can be read in `handleNewFlow` without blocking | **Not relied on.** 1,208 reads, at most 191 µs, and the kernel's source shows it can wait. Read elsewhere (#83) |
| architecture §5.1 | Report statistics are delivered reliably | **Refuted in part.** Exact when they come, on the lab's loopback connections; some closes carry none (§5.2). macOS 26 open |
| architecture §13, 1, and §16.4; S7 §5, §7 | Loopback is seen | **Held**, with the two rules (§4.5) |
| architecture §13, 2 | Two content filters coexist | **Open.** Never run |
| architecture §13, 3, and §16.4; S7 §5 | Empty audit tokens | **None** in 34,334 flows (§4.1) |
| architecture §13, 4 | Where the extension may write | **Answered** (§7.5). Whether it must be sandboxed: **open** |
| architecture §16.4 | Share of flows with a name | **Answered** (§4.3) |
| architecture §16.4 | Name sources: the flow, DNS answers, ClientHello | **Held** that the filter is shown all three. Nothing was parsed |
| actors-and-agents §2; S7 §4.9 | The filter reports the app behind web content (stated there as a fact; the web-view app itself was **Verify**) | **Refuted** for Safari's pages: both tokens name WebKit's process (§4.2). Another app's web view: open |
| policy-engine §2 | User IDs in the audit token | **Open.** Not looked at |
| policy-engine §3.1 | How often a flow has no remote address | **Never** in 34,334 flows |
| policy-engine §3.1 | A program cannot give a flow a name apart from its address | **Open**, and sharper than before: the test that settles it is in §4.3 |
| policy-engine §5 | What mid-flow observation costs | **Measured** (§6.2) |
| policy-engine §6 | A flow held at its start has sent nothing | **Open.** This filter cannot hold a flow |
| security-privacy §2 | Stopping the filter from outside the app needs administrator rights | **Refuted** for the Filters pane (§8.2) |
| connections/sampling §4 | Behind a proxy, a VPN or user-space networking | **Open.** None was running |

### 9.2 In the runbook

| What was to be verified | Result |
|---|---|
| The filter starts again with the Mac | **Held**, 1 restart |
| Dt1: a large peek stalls a flow that waits for a reply | **Refuted**: it does not (§6.3) |
| The bytes passed count from the start of the chunk shown | **Held**: no second chunk stalled |
| UDP under a data mode | **Held**: 512 of 512 echoes in every mode |
| Settings can be applied again while the filter runs | **Held** |
| A held chunk passes when the rest of the flow is allowed | **Held**, 4 of 4 held chunks |
| Large first chunks: is the whole record in the first | **Held**, 1,432 of 1,432 |
| `handleNewFlow` is never called for two flows at once (D8) | **Never seen.** Not a guarantee |
| The path rule for WebKit (D2) | **Held** |
| A flow allowed outright is reported while open | **Held** (§5.3) |
| The new flow's verdict is enough to ask with, once first bytes were watched | **Refuted**: 0 of 16 |
| Reports give totals, may come after the close, name the action | Totals; none after a close; the action was never another one than the filter's |
| Reports slow the other callbacks | Not measurably (§6.5) |
| A rate once asked for goes on after the mode has ended | **Held**: 4 reports came later, all for flows that had been asked about |
| What a watched flow does when the filter crashes or is turned off | **Open.** The crashes were made with no data mode in force |
| What `networkQuality -c` prints on macOS 27 | Both throughputs, responsiveness, the base round trip and the flows each way; no separate responsiveness for each direction |
| Which process makes an encrypted lookup | The system's resolver, 1 run |
| What Finder does when the app is replaced | Its ordinary dialog, 3 times |
| With the app in the Trash its row may be missing | **Held** under "By App"; it stays under "By Category" |
| After rung 5 the extension's line is gone | **Refuted** (§8.3) |
| What Apple's setter costs; whether a data verdict's rate needs `shouldReport` | **Open** |
| A zero-length chunk; whether allowing one direction ends the other; a provider used again after a stop | **Open** |
| How long a flow already held for a peek stays held once a mode has ended | **Open.** None was held |
| `git-remote-https` cut to 15 characters | **Open.** The report does not say which line matched |
| Whether Xcode adds a profile's two identifiers | **Open.** The answer was not in the results |
| Rungs 6 and 7, and Safe Mode | **Open.** Never needed |
| Whether the system removes the extension's folders | **Open.** They were not looked at after the removal that worked (§8.3) |

## 10. What follows

Recommendation: **keep the plan, with these changes.** They are consequences to plan, not decisions taken here.

| | Change | Touches |
|---|---|---|
| 1 | **Treat an update and a crash as cutting connections.** Replace the extension only when the person agrees, say that open connections may stop answering, and never during a capture or a hold. | M2-01, architecture §5.4 |
| 2 | **Look again at the watchdog that exits after two seconds.** It trades new connections that wait for five to six seconds in which they fail and open ones may be cut. It may still be right for a filter that would never come back; the limit needs its own reason. | M3-17, architecture §5.4 |
| 3 | **The breaker for repeated crashes is ours to build.** The system started the filter again after three crashes in under five minutes. | M2-01, architecture §5.4 |
| 4 | **Say when protection was turned off elsewhere.** It took no password, and the system tells the app at once (§8.2). The app says it, and no text suggests that it cannot be done. | M2-01, security-privacy §2 |
| 5 | **"Not known" is a value.** A close without counts is stored and shown as not known, never as 0. The last report of the open flow, where there is one, is a lower bound. | M2-02, store |
| 6 | **Ask for reports with both verdicts, and do not watch whole flows all the time.** First bytes of new TCP flows to port 443, then allow the rest. Mid-flow watching is for the flows a rule needs, with a peek well above 16 KiB, and its cost and its lost counts are part of that ticket's measurement. | M2-02, M3-17, policy-engine §5 |
| 7 | **The app removes its own extension, in words that are true.** It deactivates the extension before the app is deleted, and says that the Mac must restart before the extension is gone, even where the system's answer does not say so. No screen, README or uninstall guide says that moving the app to the Trash removes the network extension. | ONB-5, copy guide E6, M6 |

Also, by area:

- **Filter design (M2-01).** Keep both loopback rules. Ask the kernel nothing in `handleNewFlow`. Wake the reader by work, not by a timer. Answer the data-complete callbacks even though no data was asked for. Expect calls one at a time and do not depend on it.
- **Who is behind a connection (M2-02, M2-17).** A WebKit connection needs another source for its app. A tool that lives a few milliseconds needs its process known beforehand (S6).
- **Names (M2-08).** Chrome's connections need their ClientHello or its lookups; its QUIC flows stay without a name for now.
- **Policy and holds (M3-15 to M3-17).** No enforcing build (M3-16) lets a connection through on the flow's own name before the test in §4.3 is made. The decision table can live in the extension's container or the app group and is there after a restart. Whether it applies before the login is open. A crash while holds are pending was not tested, because this filter cannot hold.
- **What Sight can say it sees.** "Every connection the system shows its filter", on macOS 27.2.1, with loopback. Not "everything": nothing here tested other filters, VPNs, proxies or user-space networking.

### 10.1 Where this differs from the docs

These were corrected with this report.

| Document | Said | Found |
|---|---|---|
| Runbook, ladder rung 5 | After the Trash and a restart the extension's line "is simply gone" | Still listed as enabled (§8.3) |
| Runbook, ladder rung 6 | In Safe Mode, "do rung 5" | Rungs 2, 3 and 4 instead: each turned the filter off, and rung 4 with a restart took the extension off the list. Rung 5 left it enabled, and was tried only with the filter already off |
| Runbook | Data callbacks stay at zero with no mode set | Three complete callbacks in one start (§6.6) |
| landscape §2 | Flows already allowed keep going in a crash | Open connections were cut in one of two crashes, and in a replacement |
| landscape §2 | An extension is removed by removing its app, or in System Settings | Neither removed it. The app's own **Deactivate** and a restart did (§8.3) |
| architecture §5.1 | The process's start time is read at flow time, and byte counts come with every close | Not read there (#83); some closes carry no counts |
| architecture §5.4 | The effects of a crash, a hang and an update | Now as measured |
| actors-and-agents §2, S7 | The filter reports the app behind a web view | It names WebKit's process twice |
| security-privacy §2 | Turning the filter off should need administrator rights | It asked for no password |
| PRD §11 | On a crash or a hang, connections stall | On a crash they fail, on a hang they wait |

## 11. What is left, and what would settle it

First the seven at the top of this report, macOS 26 before the rest, since M0-03 waits for it. Then these:

| Open | What would settle it |
|---|---|
| A flow's name for an address the system's resolver never gave for it, or that a resolver or proxy of the program's choosing decides | The eight cases in §4.3. An enforcing build (M3-16) waits for them |
| The complete callbacks nobody asked for | A count by flow age and port in the filter, and two restarts |
| Why some closes carry no counts | A count by transport, port and bytes seen first; several runs of one known transfer |
| Whether the second verdict alone brings reports | One more mode in the lab's `hold` row |
| A hang longer than 20 seconds; new local connections in a hang | Step 3.7 again, longer, with a local `burst` |
| A macOS virtual machine for these tests | Not tried |
| The words of the prompts | Written down at the next fresh install |
