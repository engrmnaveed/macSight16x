# traffic-lab

A small command-line tool that makes connections of its own, on the loopback address, and holds what Sight says of them against what it knows: which connections there were, how long each was open, and which agent's session each belongs to, or none. It is ticket M2-17's half for version 1.0 (`docs/planning/roadmap.md` §2.3) and runs on any Mac: no network filter, no extension, no entitlement, no `sudo`. The app does not depend on it, and it is not shipped.

## What it touches

- **The network:** 127.0.0.1 alone, over TCP. The address is written once, in `Loopback.swift`, and nothing hands another in.
- **Processes:** its own, and those it starts. It never asks the system for its list of processes. Two records of others are read, each because it is the parent that a process of the lab's names: that of the lab's own parent, and that of `launchd`, which takes a process whose parent has ended. Of both only the key is kept, the number and the start time.
- **Files:** one folder in the temporary folder, which it removes when it ends. A run that is killed leaves it behind.
- **Output:** counts, shares and times. Never a path, a process number or a port.

What it starts ends with it. Each stand-in has the reading end of a pipe whose writing end the lab alone holds. The system closes that end when the lab ends, killed or not, and the stand-in then ends the shells it started, with their `curl`s, and itself. So no `curl` calls the ports that were the server's once they can be somebody else's, but for one that was starting at that very moment. A test kills a running lab and shows it.

## Run it

```
swift build --package-path Scripts/traffic-lab -c release
LAB="$(swift build --package-path Scripts/traffic-lab -c release --show-bin-path)/traffic-lab"
"$LAB" check                   # seven minutes: a look every second, then one every five
"$LAB" soak                    # an hour with 50 process starts a second
"$LAB" soak --minutes 10
"$LAB" pace                    # 22 minutes: an agent's ordinary work against the fork watch's budget
"$LAB" pace --eight-a-second   # as long: work that has to go over it
"$LAB" pace --seconds 20       # a trial of either
```

How many of the shortest children are seen depends on what else runs. So each of the two parts of `check` judges shares only where the load, how many threads ran or waited for a core over the last minute, is no higher than the number of cores, at its start and at its end. On a busier Mac it tells them, says that it did not judge them, and judges the rest; `check` then ends with a status of its own, and not like a pass.

`check` and `soak` can also be asked for as tests, as the sampler's own measurements are: `SIGHT_MEASURE=traffic-lab`, or `SIGHT_MEASURE=traffic-lab-soak` with `SIGHT_MEASURE_MINUTES`, in front of `swift test -c release -Xswiftc -enable-testing --package-path Scripts/traffic-lab --filter LiveLabTests`.

If Xcode is installed but is not the selected developer directory, put `DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer` in front of the `swift` commands. Do not run `xcode-select`.

| Exit status | What it says |
|---|---|
| 0 | Everything holds, and all of it was judged. The only pass. A short `pace`, or one on a busy Mac, ends so too, and its last line then says that it was a trial. |
| 1 | Something does not hold, and the lines under "DOES NOT HOLD" say what. A missing session or look gives 1 in `check` and `soak`, and 3 in `pace`. |
| 2 | It was not asked properly. |
| 3 | The lab could not run or `pace` had too little evidence to give a verdict. |
| 4 | `check` alone: every other rule held, and the shares were not judged in one of its two parts or in both. The last line says with which loads. Nothing is wrong in Sight by it, and nothing is shown of the shares: run it again on a quiet Mac. |

As a test, `check` passes for 0 alone, and records "NOT JUDGED" for 4. The lab's other tests run with `Scripts/check`, and with them one short run of the whole and four seconds of `pace`.

## What it makes

A web server with a port for each **owner**, so the port that a record names says which owner's the connection is, whatever Sight says of that. The server holds each connection for the time the client asks for, then answers. So it knows of every connection from when to when the client's socket was surely open.

**Stand-ins** are copies of the lab's own program. They open connections themselves, or start a shell that runs `curl`.

| Owner | Who that is | Belongs under |
|---|---|---|
| `first` | An agent and its long-lived child | Its session |
| `beside` | A second session of the same agent, at the same time | Its own session, not the first |
| `inside` | Another agent, started by the first one | A session of its own |
| `outlived` | The child of a third session, after its agent has quit | That session |
| `deep` | The last of 36 children below the agent of `beside`, where one walk of the resolver goes up 32 | The session of `beside` |
| `program` | A program no registry knows | No session |
| `browser` | A listed browser | No session, and where it connects is not kept |

The server's own ends of all these are the lab's process, and belong under no session either.

## What it runs

The chain of the app, from `SightSampling`, `SightActors` and `SightFlows`: the live readers of processes, sockets and signatures, the fork watch, `SamplingProvider`, `SessionService` with the reader and the matcher of the agent registry, and `FlowPipeline`. The lab stands in at three places:

- **The list of processes** is made by asking the lab's own processes for their children (`LabProcesses`).
- **What a stand-in's signature says.** Each agent that Sight knows today is known by a signature that leads to Apple, and nobody can sign a test program so. The stand-ins' signatures are checked as any other's is, and what the check found is then replaced by what the lab's registry names (`LabSigningReader`). So an agent is recognized a moment after it starts, as in the app.
- **The store** is a list in memory (`LabSink`). It holds the lab's own connections, for as long as the lab runs.

## What has to hold

1. No connection is stored under a session that is not its owner's: neither end of it, and the browser's under none.
2. Every connection that was open across a whole look is reported, both ends of it, and under its owner's session. The lab notes when each look read, so this does not depend on how busy the Mac is.
3. Every connection that lived two seconds with a look every second, or seven with one every five, is seen, or a gap says why not.
4. The share missed of each length of life is within five points of max(0, 1 − L/T) (spike S7 §4.4).
5. At least 90 per cent of the short children of the watched sessions are seen, one at a time and eight at once (`LabRules.floor(of:)`). This floor is for the load that `check` makes and no other: about two shells in three seconds, each over within a third of a second ("What the fork watch sees", below).
6. Each span without a look for more than two intervals has a gap. `check` brings two about: it holds one look up for four seconds, and turns the sampler off for three.
7. Nothing is stored twice, or that nobody made, or stays open after its end; and nothing says where the browser went. Of the browser's connections no port is kept, so the lab tells them apart by their times.
8. In the soak, the bytes held stay level from the third minute on, and the memory of sessions lets nothing go for want of room.

4 and 5 are judged in `check` alone, and only on a Mac that is not busy. `pace` holds other things, and none of these.

## What `pace` shows

The fork watch follows the programs that an agent starts, within a budget, and Sight's status says when it was at its limit ([connections/sampling.md](../../docs/engineering/connections/sampling.md) §5). That says something only if ordinary work never brings it there. `pace` tries it on a real Mac: one agent with one shell, which runs a `curl` every half second for ten minutes, while Sight looks every second, and then the same with a look every five. The server holds each connection for 180 ms, so a command takes about a fifth of a second. It ends with these figures, each beside its bound, and with status 0 only if all of them hold in both parts:

| What | Bound |
|---|---|
| The watch at its limit | never |
| Polls put off, times that notices were held back, new programs left to the looks | 0 of each |
| Connections seen | at least 99 in 100 of those made |
| Reads a command, each round counted as the budget counts it | at most 400 |

At either speed, every planned command must connect, stay connected for the full hold and get an answer. The watch's rounds and reads must both increase during the work. A missing command, an early close, a timeout or no new reads in either part means **NO VERDICT** (status 3). The last figures include the three looks after the work. Only a `watchLimited` span that began during the work, in the provider's stream time, counts.

`--eight-a-second` runs four such shells of the one agent, eight commands a second together, which cost more than the budget gains. The watch has to come to its limit in both parts. The other figures, including the share seen, are reported without bounds. Without this run, "never" could mean that the sign is broken.

`--seconds N` accepts 1 to 3,600 seconds per part and defaults to 600. At both speeds the last line says **TRIAL** for a run under 600 seconds per part or unless the load is known to be under 4 at the start and end of each part. This leaves the exit status unchanged, even on failure. For the measurement, check that the Mac is on power. At eight a second the budget first spends what it had saved, about ten seconds' worth, so a run of less than twenty may show no sign with nothing wrong.

At the ordinary pace of two commands a second, a ten-minute run starts each command about 0.4 ms sooner than a full half second after the last. This spreads the starts across the time between looks.

What it does not show:

- An agent that runs each command in a shell of its own, which costs about a quarter more (architecture §16.9), one that runs longer commands or several at once, or several agents at work. All of them share the one budget.
- What the watch costs in processor time. The load 8 of `SIGHT_MEASURE=forkwatch-load` measures it for the same work ([connections/sampling.md](../../docs/engineering/connections/sampling.md) §7).
- Whether a connection is put under the right session: that is `check`'s.

## What it does not show

- What a look over a whole Mac costs, and two parts of the sampler that the lab leaves out: the reading of the system's list of processes, and the comparison of a look's list with the last one's, since the lab's own list is read whole at each look. The tests of `SightSampling` hold both.
- Which process made a connection. A record names one, and the lab compares only the session it is stored under. It compares the last one, too: an answer that was wrong for a while and then put right is not counted.
- An app that shows web content through the system's web engine, whose connections a process of macOS makes. The lab has none, so whether such a connection is put under its app stays to be verified ([actors-and-agents](../../docs/engineering/actors-and-agents.md) §2, step 4).
- The app's own memory and processor time (NFR-1, NFR-2). The soak prints the lab's, with the server and the comparing in it.
- That a real agent is recognized by its real signature: that is the registry's, from the probe (`Scripts/probe`).
- What is in the database's files. The store brings third-party code, which the lab does not link.
- Other accounts' processes, names, sizes, UDP, IPv6, a VPN or a proxy, and anything of the network filter, whose lab comes with version 1.1.

## Figures

Measured on 30 December 2026 on one Apple silicon development Mac with 15 cores, running macOS 27.2.1, in release builds, with other builds running: the load is given with each run. Treat them as sizes, not constants. A run on a quiet Mac is still to be made.

In all four runs of `check`, at both rates, no connection was under a wrong session or under none though its owner was in one, and every connection open across a whole look was reported: 997 with a look every second, 823 with one every five. That holds for the child whose agent had quit, and for the last of 36 children in a row. Only the fourth run compared the browser's connections and the server's ends one by one; the lab counted them before, and would not have noticed one that was stored twice.

**What is missed, by length of life.** The share of sixty lasting connections of each length, in the four runs, beside spike S7's rule:

| Lived | Missed, a look every second | By the rule | Missed, a look every five | By the rule |
|---|---|---|---|---|
| 0.1 s | 85.0, 91.7, 88.3, 90.0% | 90% | | |
| 0.25 s | 73.3, 73.3, 73.3, 75.0% | 75% | | |
| 0.5 s | 50.0, 50.0, 46.7, 50.0% | 50% | 86.7, 86.7, 88.3, 90.0% | 90% |
| 1 s | 1.7, 0, 0, 0% | 0% | 80.0, 80.0, 78.3, 76.7% | 80% |
| 2 s | 0, 0, 0, 0% | 0% | 56.7, 56.7, 55.0, 55.0% | 60% |
| 3 s | 0, 0, 0, 0% | 0% | 40.0, 38.3, 36.7, 38.3% | 40% |
| 5 s | | | 0, 0, 0, 0% | 0% |
| 7 s | | | 0, 0, 0, 0% | 0% |

**What the fork watch sees.** It looks at a watched session's children as they start. Its budget gains 800 reads a second and holds up to 9,000. The watch can spend saved reads in a burst and go into debt by one round. The run in the third row below lifted the budget.

**These runs used the earlier schedule.** The watch read a new program every 2 ms for its first 100 ms and then every 10. Since M2-42 it reads it every 10 ms and then every 20. The runs have not been repeated. By their counts a shell and its `curl` cost it 640 to 730 reads, about 70 in 100 of that for the rounds themselves. The same two cost about 350 now, on a made-up clock and for a command of a fifth of a second (architecture §16.9). What it sees depends on how many shells the sessions start, all of them together, and on how long each runs. All of these were over within a third of a second. The load is the one at the start of the whole run, and in the fourth run that at the start of each part.

| A look every | Shells a second | Load at the start | Polls put off | 20 ms | 100 ms | 300 ms | 8 at once | 32 at once |
|---|---|---|---|---|---|---|---|---|
| 1 s | 2 | 13 | not counted | 92.5% | 100% | 97.5% | 25.0% | 40.6% |
| 1 s | 1 | 24 | 384 | 100% | 100% | 100% | 80.0% | 50.0% |
| 1 s | 1, the budget lifted | 33 | 0 | 100% | 100% | 100% | 100% | 93.8% |
| 1 s | 0.6 | 31 | 0 | 86.7% | 100% | 100% | 100% | 92.2% |
| 1 s | 0.6 | 82 | 0 | 93.3% | 100% | 100% | 100% | 96.9% |
| 5 s | 0.8 | 13 | not counted | 100% | 100% | 100% | 100% | 93.8% |
| 5 s | 0.8 | 24 | 63 | 100% | 100% | 100% | 100% | 93.8% |
| 5 s | 0.6 | 31 | 0 | 100% | 100% | 100% | 100% | 96.9% |
| 5 s | 0.6 | 29 | 0 | 100% | 100% | 100% | 100% | 96.9% |

The third row has the shells of the second one, with nothing changed but the budget, which points to the budget as the reason that bursts were missed there. One shell a second was about where it ran out; at 350 reads a shell it is a little over two. An independent review of the lab saw all of eight at once at that pace the same day, in a run of 90 s. In runs as long it found two more things that lose them:

- **Commands that take longer.** One of a second or more cost about 2,450 reads, so one every three seconds spent the budget: at 0.66 shells a second with commands of 1.5 s, 67.5% of eight at once were seen. Worked out and not measured, it is about 1,000 now: a program is read 56 times in its first second, where it was read about 140 times.
- **A busy Mac,** with budget left and no poll put off: with a load of 110 at the end, 72.2% of those that lived 20 ms and 67.5% of eight at once were seen.

Children that are not watched, those of a program in no session or of one whose agent has quit, are seen by the looks alone, in about the share the rule gives.

**The floor.** It was set at 90 per cent before any run. `check` first made two shells a second, then one, and the bursts were below the floor: the pace was slowed to what it is, below the budget, and the floor says nothing of a faster one. The 20 ms children were below it once since, at a load of 31 (86.7%). For them it was then lowered to 80, which was the wrong answer to a busy Mac. It is 90 again, and a Mac that busy is no longer judged. Of the four runs only the first had a load below the cores at its start and at its end, at a pace that is no longer made. The review's own `check` had one too, with a load of 14 at the start and 6 at the end: every child of a watched session was seen, but for 32 at once, whose share it did not give, and everything held at both rates.

**The soak, ten minutes of it.** 50 process starts a second for ten minutes, a load of 85 at the start and 8 at the end. Of 15,708 connections none was under a wrong session or under none though in one, and all of the 2,607 that were open across a whole look were reported. The lab's allocations held 7.5 MB in every minute from the second on, and its processor time was 3.1 to 3.7% of a core, the server and the comparing included. No look was late, so there was no gap to tell of, and the memory of sessions let nothing go. (The row of the first minute says "Broken 1": nothing is old enough to be compared yet.) The hour has not been run.

The watched sessions started twenty shells a second here, far past the budget: 23% of their `curl`s' connections were seen, 5.1% of those that lived 20 ms, 25.7% at 100 ms and 39.0% at 300 ms. That is about what the looks see alone (0.2, 18.8 and 38.9% for the shells of the program in no session).

**The pace of ordinary work.** On 31 December 2026, `pace` ran on a quiet Mac at `6a7058821` for ten minutes per part. At two commands a second the watch never reached its limit and put off no reads. It saw 1,200 of 1,200 connections, used 545 of its 800 reads a second and added 0.89% of one core. At eight commands a second it reached the limit after 9.8 to 9.9 seconds and stayed there, as expected.

**Until an agent is known.** Between an agent's start and the moment Sight knew of its session, 0.9 to 25.0 s passed. For the first agent of a run it was 1.0 to 2.0 s in three runs with a look every second and 16.0 s in one, and 4.6, 25.0 and 25.0 s with a look every five. Its signature has to be read first. The lab starts some forty programs within seconds, whose signatures are read by the same queue, which is a likely reason for the long ones and was not tested. Until an agent is known, the fork watch does not look at its children.
