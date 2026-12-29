# traffic-lab

A small command-line tool that makes connections of its own, on the loopback address, and holds what Sight says of them against what it knows: which connections there were, how long each was open, and who made it. It is ticket M2-17's half for version 1.0 (`docs/planning/roadmap.md` §2.3) and runs on any Mac: no network filter, no extension, no entitlement, no `sudo`. The app does not depend on it, and it is not shipped.

## What it touches

- **The network:** 127.0.0.1 alone, over TCP. The address is written once, in `Loopback.swift`, and nothing hands another in.
- **Processes:** its own, and those it starts. It never asks the system for its list of processes. It reads the record of its own parent, whose key its own record names, and of no other process.
- **Files:** one folder in the temporary folder, which it removes when it ends. A run that is killed leaves it behind.
- **Output:** counts, shares and times. Never a path, a process number or a port.

Everything it starts ends with it: each stand-in reads its orders from a pipe the lab holds, and finishes and exits when that closes.

## Run it

```
swift build --package-path Scripts/traffic-lab -c release
LAB="$(swift build --package-path Scripts/traffic-lab -c release --show-bin-path)/traffic-lab"
"$LAB" check                   # five minutes: a look every second, then one every five
"$LAB" soak                    # an hour with 50 process starts a second
"$LAB" soak --minutes 10
```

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
5. The share seen of the short children of a watched session is not below its floor (`LabRules.floors`).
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

To be recorded.
