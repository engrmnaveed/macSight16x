# Actors, agents and sessions

How 16x Sight will decide who is behind a process, a connection or a file read. Everything else (sentences, scopes, the ledger) depends on it. Requirements: ACT-1 to ACT-9.

The lineage resolver in §2 is built (M2-04, in `SightActorsCore`). The providers that feed it, the registry and sessions are planned.

## 1. Model

```
Actor ──< Session ──< Process ──< Flow
  kind: app | agent | bot | system
```

- A **process** is identified by its pid and its start time (`ProcessKey`, architecture §16.7). PIDs are reused; this pair is not. Every provider can produce it for every process through documented calls. The `pidversion` in a process's audit token is kept as a check where there is one: without the content filter the token can be read only for the person's own processes (spike S7 §4.9).
- A **session** is one run of an agent: the agent's root process and every process descended from it.
- An **actor** is the stable identity across sessions ("Claude Code"), from the registry or from the app bundle.
- Person-driven apps and system services have an actor and no session.

## 2. Attribution algorithm

The resolver (`LineageResolver`) answers one question: given a process key, a process table, a recognizer and a memory, who is behind the process. It reads nothing else: no `libproc`, no clock, no files, and it logs nothing. A provider fills the table (M2-00 for sampling; where the resolver runs in the filter is M2-01's decision). The registry's matcher is the recognizer (M2-05). Sessions use the answers (M2-06). The same table, recognizer and memory always give the same answer.

1. **Look up.** A record is found by pid and start time together (`ProcessKey`), never by pid alone. A record the table returns for any other key counts as not found. A process that is not in the table is not known, unless the memory holds a session for it: a child that has exited keeps the session it was given while it was alive (outside the one limit in step 3).
2. **Walk up** the parent links in the table. The walk stops:
   - at `launchd`, known by pid 1, never by a name. Pid 0 counts as `launchd` only above pid 1 itself;
   - where a parent is not known, with the reason, or has any other pid below 2;
   - where a parent did not start strictly before its child (`ProcessTable.started(_:before:)`). This one rule turns away reused pids and loops in bad records without a list of visited processes;
   - after 32 links. The hop to a responsible process (step 4) uses the same 32;
   - where a parent is gone from the table. If a session was remembered for it, the walk takes that session.
3. **Decide each process's session, from the top of the walk down.** A process the recognizer matches keeps a remembered session of that agent, or joins its parent's session of that agent, or else starts its own session as its root, which carries the session it was started inside. Any other process keeps the session remembered for it, or joins its parent's. So a session is sticky: a process stays in it after its parent exits or it is handed to `launchd`, and only its own `exec` into a different agent moves it. Every process on a whole walk is remembered with its session.
   A walk cut short at 32 links is anchored when any process on it has a remembered session. It starts from the highest such process, whose entry stands for everything above it, and decides and remembers what lies below as a whole walk does. An answer is `remembered` when its session rests on that entry, and `observed` when the walk read the session's root itself, the process it is anchored at included, as in a whole walk. A cut walk that meets no remembered process writes nothing. A session it finds is `incomplete`, and a root it finds, with nothing remembered above it, says that the sessions it was started inside are not known, not that there are none. All of this holds for the hop to a responsible process too, when the shared budget cuts it. So beyond 32 links the answer rests on the ancestors having been resolved before. Resolved as they appear, and outside the one limit below, a session's processes are remembered at any depth: its root by a walk that reaches `launchd` or meets the entry of the session it was started inside, and every other process because its parent already has its entry. Resolving processes as they appear is proposed to M2-01 and M2-06.
   **The one limit.** While a session's root has more than 32 ancestors in no session between it and `launchd`, the session is recognized by every walk that reaches its root, `incomplete` with its chain not known, but never remembered: no walk from the root or below it reaches `launchd` or meets an entry. A process more than 32 links below that root is read as in no session, `incomplete`. For such a session alone, a process leaves it once its parent is gone from the table or it is handed to `launchd`, and a child that has exited is not known, whatever step 1, the rule above and the rows for short-lived children and re-parenting below say. Nothing inside a session can bring this about for itself, since its descendants rest on its entries.
   **Order at the anchor.** The process a cut walk is anchored at is decided without its parent, which the walk did not read. If that process has run `exec` into an agent's program since its entry was written, and has not been resolved since, the walk makes it the root of a new session of that agent, where a walk from the process itself would have joined its parent's session of that agent. The agent named for each process is the same either way, but one session is counted as two, and the answer is remembered. It takes a process with descendants 32 links below it that changes its program and is resolved after one of them. So the owner resolves a process whose program has changed before it resolves that process's descendants; this is proposed to M2-06.
4. **Responsible process.** If the process is in no session and a provider reports a responsible process that started before it, the resolver walks up from that one with the links left. A session found there is the answer, with that walk's end, but it is not remembered for this process.
   The responsible process is an optional input. Without the content filter or Endpoint Security, the system reports it only through an undocumented call, and only for the person's own processes. That call is not used (decision #15). In spike S7 (§4.9), 116 of 709 same-user processes were linked to their app by nothing else. Almost all were helpers that are part of macOS, and none held a connection to another machine when measured. The known case where it matters is an app that shows web content through the system's web engine: **Verify** in the traffic lab (M2-17). The content filter and Endpoint Security report the link through documented fields.
5. **No session.** In this order: the app bundle that holds the process's own program; the responsible process's app, or else its program; the nearest app on the walked chain (a tool that a terminal or an editor ran is that app); macOS, when the walk reached `launchd` and every process on it runs a platform program with a valid signature; the program itself; not known.
6. **Record** path, name, signing ID, team ID, parent and start time on first sight. This is the provider's work (M2-00).

**Sessions inside sessions.** A process that runs an agent other than its session's starts a new session. A session is identified by its root process, its agent and the kind of rule that recognized it (`SessionRoot`). Sessions compare and hash by these three alone, and M2-06 should key sessions on them. The sessions one was started inside travel beside it, as a `SessionChain` on the answer: outermost first, each with its root, agent and kind of rule, never naming the root's own process. A chain lists at most four; past that, the outermost is kept with the nearest three and the rest are counted. The memory keeps one chain per session for as long as any remembered process is in that session. A chain says whether it is complete. It is not known when the walk stopped before `launchd` with no session above. It may be incomplete once the memory has dropped a process or been emptied, since a session the memory alone held may then be gone without a trace. So nothing that reads the inner session loses the outer agent while the memory holds the inner root's entry, or any other entry in that session. Outside the one limit in step 3, that is always the case when the owner forgets each process once nothing will ask about it again, and the capacity covers every process that can still be asked about (see Memory). A command-line agent started in an agentic editor's terminal is the common case. A session recognized only by a path rule inside another agent's session is the case to watch, since anything placed at that path satisfies the rule.

**Recognizing an agent.** The recognizer says which agent a process runs and by which kind of rule (§3). The resolver refuses a claim the record cannot carry: a signature rule needs a valid signature with a team that is not ad hoc, and a path rule needs a known path. A match on a name alone cannot be expressed.

**How strong an answer is.** Each answer says how it reaches the process (the process itself, an ancestor at some depth, the memory, or the responsible process) and why the walk stopped. A session is `observed` when every link was read from the table and `remembered` when one rests on the memory. What lies above its root does not weaken it, with one exception: a session found by a cut walk that met no remembered process is `incomplete`, since an ancestor past the cut might have put it in another session. Any other answer is `observed` only when the walk reached `launchd`, and otherwise `incomplete`, since a missing ancestor might have been an agent. macOS needs more: it is `observed` only when the provider reports that the process is responsible for itself. When the provider does not report it, or names another process, the answer is `incomplete` and says the process may have been detached from another. Not known is `none`. `observed` describes the table, not history: a process re-parented before anyone saw it looks like one that `launchd` started.

**An app's bundle is a location, not an identity.** The bundle is the outermost path component whose name ends in `.app`, in any letter case, with a name before the suffix and something inside it. The path must be absolute, with no empty, `.` or `..` components. Anyone can name a folder `Something.app`, and macOS may run a downloaded app from a randomized temporary folder. The app's identity comes from its signature (M2-05). Nothing may show or trust a product name taken from the bundle path alone.

**The wall clock.** Start times come from the wall clock. If it is set back, a child can read as older than its parent. The walk stops there and the answer is `incomplete`, never a wrong session. The order check is the second guard against a reused pid; the first is that a record is found only by pid and start time together. One gap remains. A provider that reads a parent's pid, and then the start time of whatever runs on that pid, could pick up a reused pid if the parent exits in between. Then only the order check stands, and a clock set back in that window would let it through. M2-00 should read the parent's key in one step, or order processes without the wall clock: the comparison is one function that a table can replace.

**Memory.** It holds 2,048 processes by default. When it is full, the process used least recently is dropped, and drops are counted. Only sessions are remembered; fallback answers and answers through a responsible process are not. Its owner forgets a process once nothing will ask about it again. A process that has exited can still be asked about while its record stays in the table, since a child can still name it as its parent. When the registry changes, its owner empties it: until then, a session found under the old registry stays.

The capacity is the owner's choice, and it decides what software can do to the memory. A process that is still running can be dropped, and then lose its session or read `incomplete`. That is ruled out only when the owner forgets each process once nothing will ask about it again, and the capacity is at least the most processes that can be asked about at once: the system's limit on processes, and the exited ones whose records the table still keeps. Otherwise an agent that starts enough processes can push a chosen one out. The count of drops is how an owner knows that answers may have degraded. It is proposed to M2-01 that it set the capacity from the system's limit and the exited records its provider keeps.

**Cost.** Measured in a release build on an Apple silicon development Mac, over a table of 600 processes: about 1.1 µs per answer with 7 links walked, 3.9 µs at the 32-link limit, and 0.7 µs for an answer that falls back to an app. Heap blocks in use did not grow over a million answers. The walk keeps its chain in fixed storage, and the memory sets its storage aside when it is made. Since that measurement, a walk cut at the limit also looks for the highest process on it with a remembered session, at most 33 more lookups in the memory; that has not been measured.

### What makes lineage hard

Each row has fixtures in `Packages/SightActors/Tests/SightActorsCoreTests`, named in the last column.

| Case | What happens | Handling | Fixtures |
|---|---|---|---|
| Short-lived children (`curl`, `git`) | Gone before a periodic scan sees them. A scan every second saw 1 of 40 connections that were held for 20 ms, and 15 of 40 held for 300 ms (spike S7 §4.4) | The scanner watches each known session root with kqueue and looks at every child the moment it is forked. That caught 40 of 40 in the same test. It works for the person's own processes that descend from a watched one. Many children at once and deep process trees: **Verify** in the traffic lab (M2-17). With the filter on, attribution happens at flow start, when the process is necessarily alive. From M5, Endpoint Security reports every exec. A child that exits keeps the session it was given while it was alive, outside the one limit in §2 step 3. One never seen alive is not known | `ShortLivedChildrenTests` |
| Re-parenting (`nohup`, daemonized children) | Parent becomes `launchd` | Sticky attribution from first sight, outside the one limit in §2 step 3. A process first resolved after its parent exited takes the parent's remembered session. If first sight is after re-parenting, lineage is lost: the answer is what `launchd` started, and a double fork whose middle process was never seen is `incomplete`. A platform tool detached this way reads as macOS, `incomplete`, unless the provider reports it responsible for itself. A process can detach and disclaim responsibility, and then it reads as macOS, `observed`. Only seeing processes from their start closes that: Endpoint Security, from M5, behind a human gate | `ReParentingTests`, `MacOSFallbackTests` |
| Terminal multiplexers | The ancestor is the `tmux` server, not the terminal app | An agent started inside one is a session root. Commands in a multiplexer that an agent started stay in its session through the remembered server. A person's command there is that program, not macOS. "Host app" falls back to "tmux" | `TerminalMultiplexersTests` |
| Agent sandbox with a network proxy | Child traffic leaves through the agent's proxy | The proxy is the agent's child, so the flow belongs to the session, tool unknown. Say "Claude Code" and not "a tool Claude Code ran" | `AgentSandboxTests` |
| Containers and VMs | Traffic appears as the runtime's networking process | Actor is the runtime's app ("Docker"), even when an agent asked for the container. State that Sight has no view inside | `ContainersAndVMsTests` |
| IDE agents | The IDE is one app with agent and human activity mixed | An agent helper the registry can tell apart starts a session, and the tools it runs join it. The IDE's other helpers, and tools the IDE runs itself, are the IDE, an `app` with an "has an agent mode" note. A command-line agent started in the IDE's agent terminal starts its own session, which carries the IDE agent's session. **Verify** per product | `IDEAgentsTests`, `SessionNestingTests` |
| Agentic browsers and extensions | Same process serves human and agent browsing | Treated as `app` in 1.0, with a note in the registry. No per-tab attribution. A browser an agent runs as its own child is in the agent's session | `AgenticBrowsersAndExtensionsTests` |
| Remote agents over SSH | Run on another machine | Not visible. Only the SSH connection is, in the session of the local agent that ran it, or else the terminal app's | `RemoteAgentsOverSSHTests` |
| PID reuse | A new process gets an old PID | The key includes the start time, and a parent must have started before its child. Where a provider has the audit token, its `pidversion` is compared as a check | `PIDReuseTests`, `WallClockSetBackTests` |
| A process that outlives its session (multiplexer server, build daemon, language server) | The session's root exits while processes it started keep running and start others | They stay in the session. The strength is `remembered` when the root's record is gone, but `observed` when the provider keeps the exited root's record, so the strength is not the signal: `ProcessTable.isRunning(_:)` on the root is. A process handed to `launchd` before it was ever resolved joins no ended session. No interface text may say the agent did something on this evidence alone. How an ended session shows them is M2-06's | `ProcessOutlivingItsSessionTests` |
| An app run from a randomized location | macOS runs a downloaded app that it has not yet let stay in place from a temporary folder | The bundle path is that folder: where it ran, not what it is. The same app from two places is two locations. An agent app there is still recognized by its signature. **Verify** the path form on the test Mac | `AppAtRandomizedLocationTests` |

### Verify

Each of these is assumed by the resolver or its fixtures, and is checked with the probe (M2-03) or in the traffic lab (M2-17).

- A parent's start time, in microseconds, is always strictly earlier than its child's.
- `exec` keeps the start time, so a process keeps its key when it replaces its program.
- When a parent exits, its children's parent becomes pid 1 at once.
- A child seen between `fork` and `exec` still carries its parent's program and signature, so it is a member and not a second root. Whether a provider sees this state, and which signature it reports.
- 32 links is enough: the deepest chain in the traffic lab, and no agent there is started below more than 32 processes in no session (the one limit in §2 step 3).
- 2,048 remembered processes is enough: the drops in the soak test.
- The system's limit on processes on real Macs, and how much memory a capacity that large costs (M2-01).
- The recognizer needs the signature of each process on the walk. Whether the filter can afford that at flow start (M2-01).
- `proc_pid_rusage` reports a start time on a clock that is not set back (`ri_proc_start_abstime`) for the person's own processes, which M2-00 could use to order processes.
- The path a quarantined app runs from.

## 3. Registry

`Resources/Registry/agents.json`, signed, bundled, refreshable (architecture §11). It is data, not code, so new agents do not need an app release.

```json
{
  "schema": 1,
  "updated": "2026-12-02",
  "agents": [
    {
      "key": "claude-code",
      "name": "Claude Code",
      "vendor": "Anthropic",
      "kind": "agent",
      "surface": "cli",
      "sessionRoot": true,
      "match": {
        "any": [
          { "teamId": "VERIFY", "signingId": "VERIFY" },
          { "executableName": ["claude"], "pathContains": ["VERIFY"] }
        ]
      },
      "modelHosts": ["api.anthropic.com"],
      "config": [
        { "purpose": "connected-tools", "paths": ["VERIFY"], "format": "VERIFY" }
      ],
      "defaultScope": "coding-agent"
    }
  ]
}
```

Every `VERIFY` must be filled from a real installation, never guessed. `Scripts/probe` (ticket M2-03) is a small command-line tool for exactly this purpose. Pointed at a process, it prints that process and the ones below it (and, if asked, the chain above): the executable path, signing identifier, team identifier, whether the program is a platform binary or ad hoc signed, how its code checks against `anchor apple generic`, and whether its file name is a known shell or interpreter. It reads no arguments, environment or working directory, and lists no process it was not pointed at. Its README says what to run on a real installation and which lines to paste into a pull request.

Match rules, strongest first: code signature (team ID plus signing ID), then bundle ID, then executable name with a path constraint, then an argument pattern (for agents that run under `node` or `python`). A match on name alone is never enough to mark something an agent. The resolver (M2-04) knows only the two kinds in the example above (`MatchRule`); a bundle-ID or argument kind would be added with the registry (M2-05).

Candidate list for launch, to confirm each is current and to fingerprint: Claude Code, the Claude desktop app, Codex CLI, the Codex and ChatGPT desktop apps, Cursor, Windsurf, VS Code with Copilot agent mode, Gemini CLI, Aider, OpenCode, Cline, Goose, pi, OpenClaw, and the local model runtimes Ollama and LM Studio (kind `app`, flagged as model hosts).

## 4. Sessions

- **Start:** a process matching a `sessionRoot` entry appears.
- **End:** the root exits and no attributed descendant has been alive for 30 seconds. A descendant can outlive the root by much longer (§2, a process that outlives its session); the resolver still puts it in the session, on remembered evidence.
- **Project:** the root's working directory at first sight; the name is the enclosing Git repository's folder name if there is one, else the last path component.
- **Host app:** the nearest GUI app ancestor (Terminal, iTerm, an IDE), for display only.
- **Concurrent sessions** of one actor are separate and are told apart by project.
- **Idle:** no attributed process has used CPU or the network for five minutes.

## 5. Agents the registry does not know

A process tree is proposed as a "possible agent" (ACT-5) when all of these hold within ten minutes:

1. It is not a browser and not Apple-signed.
2. It, or a descendant, connects to a host in the model-provider category.
3. It starts at least three distinct child executables, or a shell.

The proposal appears once, in Agents and as a quiet notice, with the evidence. The answer (agent, bot, app, later) is stored as an override on the actor and never asked again. Nothing is enforced on a possible agent until the person confirms it.

## 6. Bots

An agent is shown as a **bot** when the registry says so, or when its session has been alive for more than 24 hours, or when its root was started by `launchd` and not from a terminal or app. Bots get uptime, a daily story in the digest, and the exposure check (ACC-3): any listening socket owned by the session, classed as "this Mac only" or "any device on your network".

## 7. Connected tools (MCP servers)

Two sources, combined:

- **Observed:** children of an agent that the agent talks to over pipes, plus their network flows. Works without reading any file, but gives only an executable name.
- **Declared:** the agent's configuration files, read with consent, names and endpoints only, never credentials or environment values. This gives the friendly name ("github") and remote servers that have no local process.

Remote tools that the model provider calls from its side never touch this Mac and are listed as "declared, not observable".

## 8. Rules for this code

- Everything read from a process (name, path, arguments, working directory) is untrusted text. Length-limit it, strip control characters before display, never interpolate it into a shell command, a query or a prompt.
- Never store full argument lists by default: they often contain tokens. Store the executable, a redacted summary for burst detection (`git push`, `npm install`), and a hash.
- Reading another process's arguments works for the same user. Do not require root for attribution.
- The resolver is deterministic and pure given a process table, a recognizer and a memory. Resolving the same processes in any order gives the same answers and the same memory, but only while nothing is dropped from the memory and no walk is cut at 32 links (`SameInputSameAnswerTests`, and `LineagePropertyTests` on random tables). With a memory of one, resolving a child and then its agent leaves the agent remembered, and the other order leaves the child; once the child exits, only the second order can still say where it was (`OrderLimitsTests`).

## 9. Testing

- **Fixtures:** process tables built in Swift for each edge case in §2, with the expected attribution (`LineageFixtures.swift`). Every program, team and signing identifier in them is made up. Each rule of the resolver was taken out in turn, and fixtures failed each time (the M2-04 pull request lists which). `ProcessSnapshot` is `Codable`, but the probe's output is not a table that can be added to it: the probe prints neither process ids nor start times (it names a process by its place in the tree), so fixtures stay hand-built.
- **Traffic lab** (`Scripts/traffic-lab`): starts a fake agent (a signed test binary registered in a test registry) that spawns shells, `curl`, a Node script and a long-lived child, against a local server. Integration tests assert that every flow lands in the right session.
- **Soak:** one hour of the traffic lab at 50 process starts per second; attribution cache stays bounded and no flow is unattributed.
