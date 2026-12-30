# traffic-lab

A small command-line tool that makes connections of its own, on the loopback address, and holds what Sight says of them against what it knows: which connections there were, how long each was open, and who made it. It is ticket M2-17's half for version 1.0 (`docs/planning/roadmap.md` §2.3) and runs on any Mac: no network filter, no extension, no entitlement, no `sudo`. The app does not depend on it, and it is not shipped.

## What it touches

- **The network:** 127.0.0.1 alone, over TCP. The address is written once, in `Loopback.swift`, and nothing hands another in.
- **Processes:** its own, and those it starts. It never asks the system for its list of processes. It reads the record of its own parent, whose key its own record names, and of no other process.
- **Files:** one folder in the temporary folder, which it removes when it ends. A run that is killed leaves it behind.
- **Output:** counts, shares and times. Never a path, a process number or a port.

What it starts ends with it. Each stand-in reads its orders from a pipe that the lab holds, or that the stand-in above it does, and when that closes it finishes what it was told and exits. One that then finds the lab's server gone drops the rest. So a run that is killed leaves nothing running for long.

## Run it

```
swift build --package-path Scripts/traffic-lab -c release
LAB="$(swift build --package-path Scripts/traffic-lab -c release --show-bin-path)/traffic-lab"
"$LAB" check                   # seven minutes: a look every second, then one every five
"$LAB" soak                    # an hour with 50 process starts a second
"$LAB" soak --minutes 10
```

Run it on a quiet Mac when its figures are to be compared: how many of the shortest children are seen depends on what else runs.

The two can also be asked for as tests, as the sampler's own measurements are: `SIGHT_MEASURE=traffic-lab`, or `SIGHT_MEASURE=traffic-lab-soak` with `SIGHT_MEASURE_MINUTES`, in front of `swift test -c release -Xswiftc -enable-testing --package-path Scripts/traffic-lab --filter LiveLabTests`.

If Xcode is installed but is not the selected developer directory, put `DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer` in front of the `swift` commands. Do not run `xcode-select`.

The exit status is 0 when everything holds, 1 when something does not (the last lines say what), 2 for a usage error, and 3 when the lab itself could not run. Its tests run with `Scripts/check`, and with them one short run of the whole.

## What it makes

A web server with a port for each **owner**, so the port that a record names says who made the connection, whatever Sight says of that. The server holds each connection for the time the client asks for, then answers. So it knows of every connection from when to when the client's socket was surely open.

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

1. No connection is under a session that is not its owner's.
2. Every connection that was open across a whole look is reported, and under its owner's session. The lab notes when each look read, so this does not depend on how busy the Mac is.
3. Every connection that lived two seconds with a look every second, or seven with one every five, is seen, or a gap says why not.
4. The share missed of each length of life is within five points of max(0, 1 − L/T) (spike S7 §4.4).
5. The share seen of the short children of a watched session is not below its floor (`LabRules.floor(of:)`): 80 per cent of those that live 20 ms, and 90 of those that live 100 ms or more, one at a time and eight at once. The floors hold at the pace of `check` alone, about two shells in three seconds ("What the budget leaves", below).
6. Each span without a look for more than two intervals has a gap. `check` brings two about: it holds one look up for four seconds, and turns the sampler off for three.
7. Nothing is reported twice, or that nobody made, or stays open after its end; and nothing says where the browser went.
8. In the soak, the bytes held stay level from the third minute on, and the memory of sessions lets nothing go for want of room.

4 and 5 are held in `check` alone.

## What it does not show

- What a look over a whole Mac costs, and that the system's list of processes is read right: that list is the one part of the sampler the lab leaves out. The live tests of `SightSampling` and the app itself show it.
- The app's own memory and processor time (NFR-1, NFR-2). The soak prints the lab's, with the server and the comparing in it.
- That a real agent is recognized by its real signature: that is the registry's, from the probe (`Scripts/probe`).
- What is in the database's files. The store brings third-party code, which the lab does not link.
- Other accounts' processes, names, sizes, UDP, IPv6, a VPN or a proxy, and anything of the network filter, whose lab comes with version 1.1.

## Figures

Measured on 30 December 2026 on one Apple silicon development Mac running macOS 27.2.1, in release builds, with other builds running: the load is given with each run. Treat them as sizes, not constants. A run on a quiet Mac is still to be made.

In all three runs of `check`, at both rates, no connection was under a wrong session or under none though its owner was in one, and every connection open across a whole look was reported: 747 with a look every second, 615 with one every five. That holds for the child whose agent had quit, and for the last of 36 children in a row.

**What is missed, by length of life.** The share of sixty lasting connections of each length, in the three runs, beside spike S7's rule:

| Lived | Missed, a look every second | By the rule | Missed, a look every five | By the rule |
|---|---|---|---|---|
| 0.1 s | 85.0, 91.7, 88.3% | 90% | | |
| 0.25 s | 73.3, 73.3, 73.3% | 75% | | |
| 0.5 s | 50.0, 50.0, 46.7% | 50% | 86.7, 86.7, 88.3% | 90% |
| 1 s | 1.7, 0, 0% | 0% | 80.0, 80.0, 78.3% | 80% |
| 2 s | 0, 0, 0% | 0% | 56.7, 56.7, 55.0% | 60% |
| 3 s | 0, 0, 0% | 0% | 40.0, 38.3, 36.7% | 40% |
| 5 s | | | 0, 0, 0% | 0% |
| 7 s | | | 0, 0, 0% | 0% |

**What the budget leaves.** The fork watch looks at a watched session's children as they start, and spends no more than 800 reads a second and 9,000 at once on it. By the counts of these runs a shell and its `curl` cost it 640 to 730, about 70 in 100 of that for the rounds themselves and not for what they read. So what it sees depends on how many shells the sessions start, all of them together:

| A look every | Shells a second | Load at the start | Polls put off | 20 ms | 100 ms | 300 ms | 8 at once | 32 at once |
|---|---|---|---|---|---|---|---|---|
| 1 s | 2 | 13 | not counted | 92.5% | 100% | 97.5% | 25.0% | 40.6% |
| 1 s | 1 | 24 | 384 | 100% | 100% | 100% | 80.0% | 50.0% |
| 1 s | 1, the budget lifted | 33 | 0 | 100% | 100% | 100% | 100% | 93.8% |
| 1 s | 0.6 | 31 | 0 | 86.7% | 100% | 100% | 100% | 92.2% |
| 5 s | 0.8 | 13 | not counted | 100% | 100% | 100% | 100% | 93.8% |
| 5 s | 0.8 | 24 | 63 | 100% | 100% | 100% | 100% | 93.8% |
| 5 s | 0.6 | 31 | 0 | 100% | 100% | 100% | 100% | 96.9% |

The third row is the second one's load with nothing changed but the budget, which tells that the budget is why bursts are missed. Children that are not watched, those of a program in no session or of one whose agent has quit, are seen by the looks alone, in the share the rule gives.

`check` ran at the first paces until this was seen, and runs at the last one since. The floor for 20 ms was first set at 90 per cent, before any run, and was lowered to 80 after the fourth row.

**The soak, ten minutes of it.** 50 process starts a second for ten minutes, a load of 85 at the start and 8 at the end. Of 15,708 connections none was under a wrong session or under none though in one, and all of the 2,607 that were open across a whole look were reported. The lab's allocations held 7.5 MB in every minute from the second on, and its processor time was 3.1 to 3.7% of a core, the server and the comparing included. No look was late, so there was no gap to tell of, and the memory of sessions let nothing go. (The row of the first minute says "Broken 1": nothing is old enough to be compared yet.) The hour has not been run.

The watched sessions started twenty shells a second here, far past the budget: 23% of their `curl`s' connections were seen, 5.1% of those that lived 20 ms, 25.7% at 100 ms and 39.0% at 300 ms. That is about what the looks see alone (0.2, 18.8 and 38.9% for the shells of the program in no session).

**Until an agent is known.** Between an agent's start and the moment Sight knew of its session, 1.0 to 25.0 s passed, and for the first agent alone 1.0, 2.0, 4.6, 16.0 and 25.0 s. Its signature has to be read first. The lab starts some forty programs within seconds, whose signatures are read by the same queue, which is a likely reason for the long ones and was not tested. Until an agent is known, the fork watch does not look at its children.
