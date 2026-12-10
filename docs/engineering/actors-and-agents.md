# Actors, agents and sessions

How 16x Sight will decide who is behind a process, a connection or a file read. Everything else (sentences, scopes, the ledger) depends on it. Requirements: ACT-1 to ACT-9.

The lineage resolver in §2 is built (M2-04), and so are the registry's model and matcher in §3 (M2-05), both in `SightActorsCore`. The providers that feed them, the signed registry file and sessions are planned.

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
3. **Decide each process's session, from the top of the walk down.** A process the recognizer matches keeps a remembered session of that agent; if nothing is remembered for it, joins its parent's session of that agent; or else starts its own session as its root, which carries the session it was started inside: the session the process was in, even when it was that session's root, else its parent's. So a process in a session never joins another by `exec`: one that runs its parent's agent in its place starts a session of that agent inside the sessions it was in, as a child it started running that agent would. That is a separate session of the agent, beside its parent's and bounded at least as that one is: a pause or a grant on its parent's session does not reach it, while rules on the agent do. Any other process keeps the session remembered for it, or joins its parent's. So a session is sticky: a process stays in it after its parent exits or it is handed to `launchd`, and only its own `exec` into a different agent moves it, into a session that carries the one it left. Every process on a whole walk is remembered with its session.
   A walk cut short at 32 links is anchored when any process on it has a remembered session. It starts from the highest such process, whose entry stands for everything above it, and decides and remembers what lies below as a whole walk does. An answer is `remembered` when its session rests on that entry, and `observed` when the walk read the session's root itself, the process it is anchored at included, as in a whole walk. A cut walk that meets no remembered process writes nothing. A session it finds is `incomplete`, and a root it finds, with nothing remembered above it, says that the sessions it was started inside are not known, not that there are none. All of this holds for the hop to a responsible process too, when the shared budget cuts it. So beyond 32 links the answer rests on the ancestors having been resolved before. Resolved as they appear, and outside the one limit below, a session's processes are remembered at any depth: its root by a walk that reaches `launchd` or meets the entry of the session it was started inside, and every other process because its parent already has its entry. Resolving processes as they appear is proposed to M2-01 and M2-06.
   **The one limit.** While a session's root has more than 32 ancestors in no session between it and `launchd`, the session is recognized by every walk that reaches its root, `incomplete` with its chain not known, but never remembered: no walk from the root or below it reaches `launchd` or meets an entry. A process more than 32 links below that root is read as in no session, `incomplete`. For such a session alone, a process leaves it once its parent is gone from the table or it is handed to `launchd`, and a child that has exited is not known, whatever step 1, the rule above and the rows for short-lived children and re-parenting below say. Nothing inside a session can bring this about for itself, since its descendants rest on its entries.
   **Order at the anchor.** The process a cut walk is anchored at is decided without its parent, which the walk did not read. That changes no answer: the anchor has a remembered session, and a process with one never joins its parent's session, so a walk from the process itself decides it the same way, even after it has run `exec` into its parent's agent. The owner still resolves a process whose program has changed before that process's descendants, and every process as it appears, so that the memory sees each session a process is in before it leaves it (sessions inside sessions, below).
4. **Responsible process.** If the process is in no session and a provider reports a responsible process that started before it, the resolver walks up from that one with the links left. A session found there is the answer, with that walk's end, but it is not remembered for this process.
   The responsible process is an optional input. Without the content filter or Endpoint Security, the system reports it only through an undocumented call, and only for the person's own processes. That call is not used (decision #15). In spike S7 (§4.9), 116 of 709 same-user processes were linked to their app by nothing else. Almost all were helpers that are part of macOS, and none held a connection to another machine when measured. The known case where it matters is an app that shows web content through the system's web engine: **Verify** in the traffic lab (M2-17). The content filter and Endpoint Security report the link through documented fields.
5. **No session.** In this order: the app bundle that holds the process's own program; the responsible process's app, or else its program; the nearest app on the walked chain (a tool that a terminal or an editor ran is that app); macOS, when the walk reached `launchd` and every process on it runs a platform program with a signature anchored to Apple (§3); the program itself; not known.
6. **Record** path, name, signing ID, team ID, parent and start time on first sight. This is the provider's work (M2-00).

**Sessions inside sessions.** A process that runs an agent other than its session's starts a new session. A session is identified by its root process, its agent and the kind of rule that recognized it (`SessionRoot`). Sessions compare and hash by these three alone, the agent key byte for byte, and M2-06 should key sessions on them. The sessions one was started inside travel beside it, as a `SessionChain` on the answer: outermost first, each with its root, agent and kind of rule, never the session itself. A process never leaves a session by replacing its program (decision #60 b, amending #39 a): when a session's root runs `exec` into a program recognized as another agent, the new session's chain keeps the session it replaced, after everything that one was started inside. So an agent recognized by its signature that runs, in its own place, a file placed at another agent's path rule is still bounded by its own session, and so is an inner agent that runs its outer agent's program in its place (step 3). A root that comes back to an agent it ran before is that session again, with the chain that session was first given, which the memory keeps for the root while it remembers the root (see Memory). If the memory let that chain go, the chain lists what lies outside that session and says it may be incomplete. **A stated limit:** a session's identity is its root, agent and rule, so a root that comes back leaves the sessions it ran in between, and is bounded by what that session was bounded by, no more. That holds because those sessions came from the root's own `exec`s, one process and one controller throughout, so it regains only what it had as that session; a chain that was not known stays not known. A member that left its session never comes back to it this way: it starts a new one (step 3). The chain keeps a replaced session only if the memory saw the process in it before the `exec`: a root first resolved afterwards carries only its parent's session and that session's chain. A memory made after the root started says that chain may be incomplete; one made before cannot tell, so its owner resolves processes as they appear (step 3). A chain lists at most four; past that, the outermost is kept with the nearest three and the rest are counted. One process's chain does not grow without bound, since it re-enters its own sessions, but nesting grows by two a generation when each process, started by the one before, runs one agent and then the other in its place: past four, the outermost stays and the count left out grows by two each time, so nothing is dropped uncounted. The memory keeps one chain per session for as long as any remembered process is in that session, or its root process is remembered and was in it. A chain says whether it is complete. It is not known when the walk stopped before `launchd` with no session above. It may be incomplete once the memory has dropped a process, been emptied or let go of a chain it kept for a root, since a session the memory alone held may then be gone without a trace, and when its session's root started before the memory began. From then on, a process the memory knows nothing about may have been in a session it dropped: when such a process joins its parent's session, or takes its responsible process's (step 4), the chain says it may be incomplete, and keeps saying so while the process stays in the session it joined. A process the memory remembered before then keeps its session's chain. The policy evaluator and the network filter read only the chain, so the chain carries this. So nothing that reads the inner session loses the outer agent while the memory holds the inner root's entry, or any other entry in that session. Outside the one limit in step 3, that is always the case when the owner forgets each process once nothing will ask about it again, and the capacity covers every process that can still be asked about (see Memory). A command-line agent started in an agentic editor's terminal is the common case. A session recognized only by a path rule inside another agent's session is the case to watch, since anything placed at that path satisfies the rule.

**Recognizing an agent.** The recognizer says which agent a process runs and by which kind of rule (§3). The resolver refuses a claim the record cannot carry: a signature rule needs a signature anchored to Apple, with a team, that is not ad hoc, and a path rule needs a known path. A match on a name alone cannot be expressed.

**How strong an answer is.** Each answer says how it reaches the process (the process itself, an ancestor at some depth, the memory, or the responsible process) and why the walk stopped. A session is `observed` when every link was read from the table and `remembered` when one rests on the memory. What lies above its root does not weaken it, with one exception: a session found by a cut walk that met no remembered process is `incomplete`, since an ancestor past the cut might have put it in another session. Any other answer is `observed` only when the walk reached `launchd`, and otherwise `incomplete`, since a missing ancestor might have been an agent. macOS needs more: it is `observed` only when the provider reports that the process is responsible for itself. When the provider does not report it, or names another process, the answer is `incomplete` and says the process may have been detached from another. Not known is `none`. `observed` describes the table, not history: a process re-parented before anyone saw it looks like one that `launchd` started.

**An app's bundle is a location, not an identity.** The bundle is the outermost path component whose name ends in `.app`, in any letter case, with a name before the suffix and something inside it. The path must be absolute, with no empty, `.` or `..` components. Anyone can name a folder `Something.app`, and macOS may run a downloaded app from a randomized temporary folder. The app's identity comes from its signature (M2-05). Nothing may show or trust a product name taken from the bundle path alone.

**The host app.** `HostApp.find(above:in:)` says what a session was started from, for orientation only: it is never an identity and never decides a scope. Sessions (M2-06) find it once, at the root's first sight. It walks up from the root's parent by the walk's own rules (records by their full key, a parent that started strictly before its child, `launchd` by pid 1, at most 32 links), and reads the table alone: no memory, no recognizer, no file. The host is the nearest process above the root whose program is inside an app bundle, such as a terminal, an editor or an app that starts agents, with that process's key, path and signature and the bundle as a location. The root's own bundle does not count. Otherwise it is `launchd`, when the root's own parent is `launchd`, which also covers a process handed to `launchd` before it was first seen; or the outermost program below `launchd`, such as a multiplexer's server; or not known, with why the walk stopped, since an app may sit above it. The app is named by its bundle folder's name without the extension, as untrusted text, shown only through the display function for observed names (decision #60 e). That name can be `.` or `..` (from folders named `..app` and `...app`) or hold control characters, newlines and direction marks, so it is never used to build a path. No file is opened for it, so a folder named like a known app reads as that name: a known app is named by its signature, through the registry's `recognize`, never by its path. Reading an app's own display name or icon is decided with the Agents screen (M2-12).

**The wall clock.** Start times come from the wall clock. If it is set back, a child can read as older than its parent. The walk stops there and the answer is `incomplete`, never a wrong session. The order check is the second guard against a reused pid; the first is that a record is found only by pid and start time together. One gap remains. A provider that reads a parent's pid, and then the start time of whatever runs on that pid, could pick up a reused pid if the parent exits in between. Then only the order check stands, and a clock set back in that window would let it through. M2-00 should read the parent's key in one step, or order processes without the wall clock: the comparison is one function that a table can replace.

**Memory.** It holds 2,048 processes by default. When it is full, the process used least recently is dropped, and drops are counted. Only sessions are remembered; fallback answers and answers through a responsible process are not. Its owner forgets a process once nothing will ask about it again. A process that has exited can still be asked about while its record stays in the table, since a child can still name it as its parent. When the registry changes, its owner empties it: until then, a session found under the old registry stays.

It keeps the chain of every session a remembered process was root of, for as long as it remembers that process, so a root that runs other agents in its place and comes back finds the chain its session was first given, and a session never has two complete chains. Forgetting or dropping the process lets those chains go. At most as many chains are kept only for their roots as the memory holds processes, so it holds at most twice its capacity in chains; past that, the chain of the session a root leaves is let go, and the memory says it may have lost sessions. **A stated limit:** any process can bring that about, by running agent after agent in its place until those chains fill the room. It cannot push out another root's chain, but the next root to leave a session, anyone's, then has that session's chain let go, so a return to it says it may be incomplete. And since the memory never stops saying it may have lost sessions, every chain built afresh and every join after that says it may be incomplete too. That only ever makes chains stricter.

A memory records when its owner began resolving processes as they appear (`began`). A process that started no later than that may have run another agent in its place before the memory saw it, as after Sight restarts or the filter is loaded, so a chain built for a session it is root of says it may be incomplete, and so do the chains of sessions started inside it. Only the root's own start counts: a process that started earlier in no session, such as the person's shell, is taken as the table shows it, as a process re-parented before anyone saw it is (how strong an answer is, above).

The capacity is the owner's choice, and it decides what software can do to the memory. A process that is still running can be dropped, and then lose its session or read `incomplete`. That is ruled out only when the owner forgets each process once nothing will ask about it again, and the capacity is at least the most processes that can be asked about at once: the system's limit on processes, and the exited ones whose records the table still keeps. Otherwise an agent that starts enough processes can push a chosen one out. The count of drops is how an owner knows that answers may have degraded. It is proposed to M2-01 that it set the capacity from the system's limit and the exited records its provider keeps.

**Cost.** Measured in a release build on an Apple silicon development Mac, over a table of 600 processes: about 1.1 µs per answer with 7 links walked, 3.9 µs at the 32-link limit, and 0.7 µs for an answer that falls back to an app. Heap blocks in use did not grow over a million answers. The walk keeps its chain in fixed storage, and the memory sets its storage aside when it is made. Since that measurement, a walk cut at the limit also looks for the highest process on it with a remembered session, at most 33 more lookups in the memory; that has not been measured. M2-06's second review (a release build, medians of 11 interleaved rounds, against the code before M2-06) puts M2-06's changes to the resolver and the memory at about +5 per cent: +4.6 per cent for a 7-link answer through three nested sessions, +5.8 per cent for a new root, and +2.6 per cent for a root that ran another agent in its place; heap blocks in use did not grow. The mark on joins after the memory may have lost sessions came after that measurement; it adds a few comparisons for each process on the walk and has not been measured apart.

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

- A parent's start time, in microseconds, is always strictly earlier than its child's. Seen on a development Mac for the test process's chain and its children; `SightSampling`'s live tests check it on every run (architecture §16.9).
- `exec` keeps the start time, so a process keeps its key when it replaces its program. Seen the same way.
- When a parent exits, its children's parent becomes pid 1 at once. Seen the same way: pid 1 is the parent by the time the old parent is a zombie.
- A child seen between `fork` and `exec` still carries its parent's program and signature, so it is a member and not a second root. Whether a provider sees this state, and which signature it reports.
- 32 links is enough: the deepest chain in the traffic lab, and no agent there is started below more than 32 processes in no session (the one limit in §2 step 3).
- 2,048 remembered processes is enough: the drops in the soak test.
- The system's limit on processes on real Macs, and how much memory a capacity that large costs (M2-01). It was 12,000 on a development Mac (`KERN_MAXPROC`, architecture §16.9).
- The recognizer needs the signature of each process on the walk. Whether the filter can afford that at flow start (M2-01).
- `proc_pid_rusage` reports a start time on a clock that is not set back (`ri_proc_start_abstime`) for the person's own processes, which M2-00 could use to order processes.
- The path a quarantined app runs from.
- An agent an app starts, such as a command-line agent a desktop agent app runs, has that app, or a helper inside its bundle, within 32 links above it at first sight, so the host walk finds the app.

## 3. Registry

`Resources/Registry/agents.json`, bundled, and refreshable as a signed file (architecture §11). It is data, not code, so new agents do not need an app release. The model, the reading of a file and the matcher are built (M2-05, in `SightActorsCore`, which imports only Foundation and `SightCore`, so the filter can check a file's structure itself). The structural pass that reading starts with (step 2 below) is the strict reader for data files, `DataFileReader` in `SightCore`. It moved there in M2-09, unchanged, so that the reader of `destinations.json` can use it as well; nothing reads that file yet. It takes each kind's limits as a value, holding the depth to at most 64 and the members of one object to at most 128 whatever a caller asks for. The registry gives it the first group of `RegistryLimits` and puts each of its refusals as the `RegistryRefusal` case of the same name. Checking the bundled copy against its compiled digest and a refreshed copy's signature, and choosing which copy to use, are built in the app-only `SightActorsSessions` (architecture §11.1). The bundled file is in the repository and copied into the app's resources, and its digest is compiled into the app and kept in step with it by `Scripts/check` (architecture §11.1, which also says how the file is written). The app reads it at launch from M2-06 on. The bundled file (schema 1, sequence 2) lists only the first entries read with the probe (M2-03) on real installs (see "The first entries" below), so a live build recognizes those and no other, and must never say that it recognizes every agent. Every change to the bundled file raises its `sequence`, in the same commit as the file and its digest in `CompiledDigests`; otherwise two different bundled files would share a sequence, and a signed refresh at that sequence would be refused.

```json
{
  "schema": 1,
  "kind": "agents",
  "sequence": 1,
  "updated": "2026-12-10",
  "agents": [
    {
      "key": "example-agent",
      "name": "Example Agent",
      "vendor": "Example Vendor",
      "kind": "agent",
      "surface": "cli",
      "sessionRoot": true,
      "match": [
        { "kind": "codeSignature", "teamId": "EXAMPLETM1", "signingId": "com.example.agent" },
        { "kind": "executablePath", "directory": "/opt/example/bin", "name": "example-agent" }
      ],
      "modelHosts": ["api.agent.example"],
      "defaultScope": "coding-agent"
    }
  ]
}
```

Every value above is made up. A real entry's identifiers come from a real installation, never a guess (hard rule 8). `Scripts/probe` (ticket M2-03) is a small command-line tool for exactly this purpose. Pointed at a process, it prints that process and the ones below it (and, if asked, the chain above): the executable path, signing identifier, team identifier, whether the program is a platform binary or ad hoc signed, how its code checks against `anchor apple generic`, and whether its file name is a known shell or interpreter. It reads no arguments, environment or working directory (hard rule 5), and lists no process it was not pointed at. Its README says what to run on a real installation and which lines to paste into a pull request. A value still to be read is written `VERIFY`, and a file that contains that text anywhere is refused.

### Schema 1

| Field | What it holds |
|---|---|
| `schema` | `1`. A file with a larger number needs a newer Sight and is refused as that. It is read before any other field |
| `kind` | `agents`, so that a file made for another purpose, such as `destinations.json`, is refused |
| `sequence` | A whole number of at least 1, raised with every signed release. The only field that orders files: a refreshed file is used only if it is newer than the bundled copy and not older than the newest file used before (architecture §11.1) |
| `updated` | A day written `YYYY-MM-DD`, shown to people and never compared with a clock |
| `agents` | 0 to 256 entries |
| `key` | 1 to 64 bytes of `a` to `z`, `0` to `9` and `-`, unique in the file. It becomes the `AgentKey` |
| `name`, `vendor` | Shown to people. 1 to 64 UTF-8 bytes, with no space at either end, no combining mark at the start and none of these characters: control, format (direction marks and overrides, joiners, zero-width characters), default-ignorable (such as the Hangul fillers and the variation selectors, which draw nothing), noncharacter, line or paragraph separator and private-use, and no character newer than Unicode 15.0 or not assigned at all. Whether a character is assigned depends on the Unicode tables of the system that reads the file, so a name may use only characters from Unicode 15.0 or before, which every supported macOS knows: a name then means the same on each, and no system refuses a file another system reads. That is a list of kinds of character, not a promise that no name is drawn blank (the Braille blank is not on it), so a reviewer reads every name. No two entries have the same `name`, compared as a person would read them: under canonical equivalence, so that an accent written as one character or as a letter and a combining mark, or the Kelvin sign (U+212A) and the letter `K`, make one name. This is the one comparison that is not byte for byte; keys, rules and hosts are. Letter case, spacing and compatibility forms (such as the ligature "ﬁ") still make two names |
| `kind` | `agent`, `bot` or `app`. Never `system`, which only the resolver decides. An `app` has no sessions |
| `surface` | `cli`, `desktop`, `ide`, `browser` or `service` |
| `sessionRoot` | Whether a process the entry recognizes starts a session. An agent's helper can be an entry that does not |
| `match` | 1 to 8 rules, each with its `kind` (below) |
| `modelHosts` | 0 to 16 host names in the written form of the one host-name rule (`HostName(written:)`, destinations.md §2): plain lower-case names of at least two labels, no wildcard, port or final dot, and a last label that does not start with a digit, which keeps out the forms of an IPv4 address that a URL parser reads (`127.0.0.1`, `api.0x7f`). That does not make every host a name for sure: `localhost.localdomain`, or a name that resolves to a local address, still reads. M2-09 decides how they meet `destinations.json`, and what else to refuse |
| `defaultScope` | `coding-agent`, `model-only` or `assistant-bot` (policy-engine §3). A data file cannot start an agent on `Trusted`, which reaches everything, or on `Custom`, which is the person's |

There is no `config` field: a data file that tells the app which files to open gets a review of its own (ACT-6). Every field is required, and a field the schema does not define is refused, so a new field means a new schema number; the update host serves one file per schema (M6).

**Rules.** Two kinds, strongest first. They are the two cases of `MatchRule`, which the resolver already knows.

- `codeSignature`: `teamId` (ten upper-case letters and digits) and `signingId` (letters, digits, `.`, `-` and `_`), both required. It matches only a signature the provider checked against the fixed requirement `anchor apple generic`, that is not ad hoc and that names a team (`SignatureValidity.anchoredToApple`). A check with no requirement also passes a signature made with a certificate anyone can create, and such a signature can claim any team. The requirement is fixed text, never built from observed text.
- `executablePath`: the program's exact `directory` and exact file `name`, compared byte for byte: no substring, no pattern, no letter case ignored. The folder is absolute and printable ASCII, with no empty, `.` or `..` component and no component that starts or ends with a space (so no space beside a `/` or at the end, where a reviewer could miss it), and is neither one macOS owns (`/System`, `/bin`, `/sbin`, `/usr` other than `/usr/local`, `/Library/Apple`) nor under one of a fixed list of folders that every account or any mounted disk can write to, that hold system data, or that belong to a person (`/tmp`, `/var`, `/private`, `/etc`, `/dev`, `/cores`, `/Volumes`, all of `/Users`, the automounter's `/home`, `/Network` and `/net`, and `/.vol`, which reaches any file by volume and file number). Both checks ignore letter case, as the Mac's usual volume does. Schema 1 has no rule relative to a home folder, so a path under `/Users` could only name one person's folder, which would put an account name in a public file, or the folder shared by all accounts. The name has no space at either end (a space there would match, since a path is compared byte for byte, but a reviewer could miss it) and is not a listed shell, interpreter or launcher such as `env`, since those run whatever they are given. It is refused in any letter case, and with a version after it: a listed name followed by a digit and anything after it (`python3.13t`, `python3-intel64`, `luajit-2.1.0-beta3`) is refused, and a name such as `python-example` is not. That is a list of the names that are known, and it cannot be complete: an interpreter nobody has listed passes, so a reviewer reads the file name of every path rule. The probe keeps the same list, in a package of its own, and a test in each pins the same cases.

  **What a path rule is worth.** A path proves only that a file sits there. Any program that can write to the rule's folder can be recognized as that agent by placing a file at the path. The reading rules refuse a fixed list of such folders, those that every account or any mounted disk can write to, but Sight cannot tell from a registry file who may write to any other folder: a package manager's folder is often writable without a password. So a path rule is the weaker kind, and a reviewer accepts one only where the program has no signature to match. That is a review rule; the code does not check it.

**Review rules the code cannot check.** A reviewer holds every entry to these as well.

- A signature rule never names an interpreter's own team and signing identifier. A signature names no file, so the reading rules cannot tell a signed interpreter from an agent, and a rule naming one would recognize every script that interpreter runs. When the probe says `shell or interpreter: yes` for a process, no rule is written from that process's signature either.
- A path rule is used only where the program has no signature to match (what a path rule is worth, above).
- A person reads every file name in a path rule, since the list of interpreters cannot be complete, and every `name` and `vendor`, since a few characters that draw blank are not on the list.

There is no bundle-identifier kind: under a signature anchored to Apple the bundle identifier is in practice the signing identifier, and without one any program can claim it. There is no argument kind: a process record carries no arguments, by design (hard rule 5). A name alone matches nothing.

**What "valid" means.** A file is valid when every rule above holds. The first rule it breaks refuses the whole file, and no entry is ever dropped, so what is used is exactly what was reviewed and signed. The steps, in order:

1. The size: at most 256 KiB, checked before anything is read.
2. A structural pass that reads strict JSON (RFC 8259, UTF-8, no byte order mark, nothing after the one value) without recursion: `SightCore`'s strict reader for data files, with the registry's limits. It refuses nesting deeper than 8, an object that names a key twice (compared byte for byte once escapes are read, since JSON readers differ on which of two equal keys counts and a reviewer may have read the other), a string over 256 bytes, a number over 32 characters and an object of more than 32 members. So reading costs time and memory in proportion to the file's size and no more.
3. The schema number, before any other field, so that a newer file is told apart.
4. The text `VERIFY` anywhere, in a key or a value.
5. Every field and rule of the schema.
6. The lookups the matcher uses. Two rules that claim one signature, or one path ignoring the letter case of ASCII letters (one file on the Mac's usual volume), refuse the file, so the answer never depends on the order of the entries.

Each refusal is one value of a fixed list (`RegistryRefusal`) that carries nothing from the file, and a person is told one of three things: the file is too large, it needs a newer Sight, or it could not be checked. The words belong to the copy guide, never come from the file, and never say the file was tampered with or that every agent is recognized. M2-19's validation in CI is meant to call this same code, so CI and the app read a file one way.

**The matcher.** `AgentMatcher` is an immutable value that conforms to `SessionRootRecognizer`. It reads a process's signature and the path of its program, and nothing else: not its name (anyone can name a file anything), its working folder, its parent (lineage is the resolver's) or its arguments. It builds nothing from observed text.

- Signature rules are looked up first, then path rules, and the first hit is the answer, so a weaker kind never outranks a stronger one.
- A platform program matches nothing: no entry may claim a part of macOS.
- Observed text that was cut, or that is not ASCII, matches nothing. Every match is decided byte for byte: Swift's `==` on text calls canonically equivalent text equal, and would call the Kelvin sign (U+212A) the letter `K`.
- An entry with a signature rule does not match by its path a program validly signed by another team.

`sessionRoot` gives the agent of an entry that starts sessions. `recognize` names an entry of any kind and the rule that matched, so that an app the registry knows, such as a local model runtime, can be named from its signature. A matcher carries its file's identity, the sequence and the SHA-256 digest of the file's bytes (`RegistryIdentity`); the app-only code that checks the file computes the digest with CryptoKit, since `SightActorsCore` has no cryptography. When the identity in use changes, the owner of the attribution memory empties it (§2, Memory). When no registry file can be used (the bundled copy fails its check), the app uses `AgentMatcher.empty`, which recognizes nothing; its identity has sequence 0, which no file's has.

**What schema 1 cannot recognize.**

- An agent run by an interpreter, such as a script run by `node` or `python`. Its program is the interpreter, which a path rule may not name if it is a listed one, and which no signature rule may name (a review rule above, which the code does not check). Whether a provider ever reports a shortened script path depends on what M2-03 finds on real installs, and touches hard rule 5, so it is the owner's ruling.
- An agent installed under a person's home folder, which would need a rule relative to each home folder. It is added only if M2-03 shows the need.

A session recognized by a path rule inside another agent's session can take on the identity of the agent whose path it uses, just by placing a file there. Proposed to M2-06 and M3: such a session never gets a wider scope than the session it was started in.

**Cost.** Measured in a release build on an Apple silicon development Mac (`RegistryCostTests`), with the most a file may hold, 256 entries of 8 rules each. A lookup took 80 ns when nothing matched, and under 20 ns for text that is not ASCII, a platform program or a path longer than any rule. When a rule matched, or a path was refused for another team, it took 120 to 220 ns in the author's runs and 232 to 356 ns in an independent review's runs of the same harness: up to about 360 ns for a signed program at a path rule, under the target of 500 ns. Heap blocks in use did not grow over a million lookups. Reading the largest file (213,539 bytes) takes about 6 ms, 1.8 ms of it the structural pass; measured again on 10 December 2026, when model hosts came to be read by the one host-name rule (`HostName`, `destinations.md` §2), it took 6.0 to 6.1 ms, against 5.9 to 6.3 ms for the code before it measured alongside.

An answer of the resolver, over a table of 600 processes, is compared below like for like. These are the review's figures, not a new measurement: a release build, the resolver part of the same harness, three rounds each, the lowest and the highest of the three.

| Recognizer | 7 links | 32 links |
|---|---|---|
| None at all | 2.0 µs | 5.6 µs |
| The fixture recognizer of M2-04, without the cross-check | 1.8 to 1.9 µs | 3.1 to 3.3 µs |
| The registry matcher | 2.0 to 2.2 µs | 3.2 to 3.5 µs |
| The fixture recognizer with the cross-check | 2.2 to 2.4 µs | 3.5 to 3.7 µs |

Since M2-05 the fixture recognizer also asks the matcher about every record it sees (it compares its own answer with the matcher's answer for the registry file that states the same agents), so the harness's row of that name already includes the matcher and is the last row here, not a baseline. The matcher costs about 35 ns a record against 17 ns for the fixture recognizer without the cross-check. A 7-link answer puts 10 records to the recognizer (the chain up to `launchd`), so the matcher adds about 0.1 to 0.3 µs to an answer. The 7-link answer is about twice the 1.1 µs of §2 because it is another harness, one that walks 10 records through the terminal's chain to `launchd`: with no recognizer at all it takes the same 2.0 µs. It is not a regression. These figures move by a few tenths between runs. Reading the largest valid file, 213 KB, took about 6 ms, of which the structural pass took 1.9 ms; 256 KiB of `[` was refused in 6 µs, and a 10 MB file in under a microsecond. Moving the structural pass to `SightCore` (M2-09) left these costs unchanged within measurement: in an independent review's 31 rounds of the same test, before and after the move in turn, the medians were 5.96 and 5.99 ms for the largest valid file and 1.815 and 1.813 ms for the structural pass alone. The pass keeps the string limit in a local while it reads a string: read from the limits value at every byte instead, 1,200 strings of 200 bytes took about 960 µs against about 610 µs.

Candidate list for launch, to confirm each is current and to fingerprint: Claude Code, the Claude desktop app, Codex CLI, the ChatGPT desktop app (M2-03 found it to be the Codex desktop app too: one program, signed as Codex), Cursor, Windsurf, VS Code with Copilot agent mode, Gemini CLI, Aider, OpenCode, Cline, Goose, pi, OpenClaw, and the local model runtimes Ollama and LM Studio (kind `app`, flagged as model hosts).

**The first entries** (M2-03, sequence 2). Read with the probe on 10 December 2026, on macOS 27.2.1, from one installation of each product. Each rule is a signature rule, and each program it names had a valid signature anchored to Apple, with a team, and was neither a platform program nor ad hoc. None was a shell or an interpreter as far as the probe can tell, and that rests only on its check of the program's file name against its list.

| Entry | Kind | Starts sessions | Default scope | Verified with |
|---|---|---|---|---|
| Claude Code | agent | yes | Coding agent | Claude Code 2.1.335, as the Claude app ships it |
| Codex | agent | yes | Coding agent | The Codex command-line program in ChatGPT 26.1201.41126 |
| Claude | app | no | Model only | Claude 18.35363.2 |
| ChatGPT | app | no | Model only | ChatGPT 26.1201.41126 |
| Cursor | app | no | Model only | Cursor 3.31.15 |
| Visual Studio Code | app | no | Model only | Visual Studio Code 1.149.0 |
| Ollama | app | no | Model only | Ollama 0.40.21: the app, and the programs it ships under one signing identifier |

- A desktop app that ships an agent is an `app` beside the agent's own entry. An editor is an `app`, and its agent is an entry only once a signed program of its own is shown to tell the agent apart (§2, IDE agents); until then the agent's traffic is the editor's. A local model runtime is an `app`.
- Schema 1 requires `defaultScope` on every entry, so an `app` entry carries the narrowest preset, `model-only`. The field is not applied to an entry of kind `app`: an app has no scope unless the person gives it one (policy-engine §2), and the preset in the file is only where that would start.
- An Electron app's main program can be started as plain Node: Electron documents the `ELECTRON_RUN_AS_NODE` switch, which works unless the app has turned off its `runAsNode` fuse, and that fuse is on by default. So a matched signature of an Electron app says whose program is running, not that the app's own code is. This is one reason an app entry starts no session and is given no scope by the file.
- `codex` is a bare name, and `com.electron.ollama` is the form Electron gives an app by default: each is an identity only together with its team.
- Not entries: a helper that only starts an agent from its app, the apps' and editors' own helpers, Electron's shared helper identifier, the interpreters vendors ship (such as a signed `node`), and programs whose role a probe has not yet shown.
- Left to do:
  - The Copilot runtime that Visual Studio Code ships. Its signature is read, its role is not. A probe run with `--ancestors` during an agent task must show what starts it, what it starts and how long it lives; if it lives as long as the editor, a session for it would hold a person's own work too.
  - Model hosts. No entry lists any, since the probe reads none. An agent's model hosts come from observation on real installs (M2-17), and are settled before Guard applies a scope to that agent.
  - Not verified, so not in the file: a second version of each, the same agents installed on their own for a terminal, and Gemini CLI, LM Studio, Windsurf, Aider, OpenCode, Cline, Goose, pi and OpenClaw.
  - **Verify** on the next probe runs:
    - the state of the `runAsNode` fuse in each Electron app's main program;
    - whether Claude Code's program has a switch that makes it run as its own runtime;
    - with `--ancestors`, what starts each `codex` and `claude` process the apps start, what each starts and how long each lives (a session may last as long as its app);
    - the roles of `codex-code-mode-host`, `node_repl`, `bare-modifier-monitor` and the computer-use service;
    - whether a Codex app installed on its own carries the ChatGPT app's pair (it would be shown as "ChatGPT");
    - each app's helpers and display name.

### Verify

Each of these is assumed by the matcher or its fixtures, and is checked on the test Mac or with the probe (M2-03).

- A copy of a program re-signed with a self-made certificate that claims another team's identifier passes a check with no requirement and fails `anchor apple generic`, so a provider reports it as valid without an Apple anchor. Making that certificate changes a keychain, so a person does it on the test Mac, never on a development Mac.
- Apple's own programs pass `anchor apple generic`, so a platform program reports as anchored to Apple and the macOS fallback (§2 step 5) holds. Seen on a development Mac: all 911 programs that were part of macOS passed (architecture §16.9).
- A provider reports a program's path in the form the rules use: symlinks and firmlinks resolved, and, on a volume that ignores letter case, in the letter case of the folders on disk.
- Signing and team identifiers stay the same across an agent's versions and install methods (M2-03).
- Team identifiers are ten upper-case letters and digits.
- macOS 26's Unicode tables are at least version 15.0, so that every character a name may use has an age there (`Unicode.Scalar.Properties.age`) and a file that reads on one supported macOS reads on all. The development Mac (macOS 27.2) has 17.0.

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

- **Registry:** every refusal of a file has a case of its own. The matcher is held to a slow reference over random registries and records (`RegistryPropertyTests`): the rules are dealt without repeats, so every registry reads and the order of its entries is tried, the records are drawn from the registry's own rules, and about 8 in 100 of them are named by one entry's signature rule and by another entry's path rule, which are the records that show that signatures come first. The test fails if fewer than 5 in 100 are. A file that writes one rule twice, in the same letters or in other ASCII letter case, has its own test. A registry file that states the fixture recognizer's agents gives every M2-04 fixture the same answer through the resolver: the fixture recognizer puts every record it is asked about to that file too, and `RegistryEquivalenceTests` resolves every fixture program in many trees and random histories both ways. A seeded random test feeds the structural pass cut, changed, huge and deeply nested files, and checks that what it reads is what Foundation's reader reads, where the two are documented to agree (`RandomHostileInputTests`). Where they differ, the structural pass is the reader of record and is the stricter one: a U+FEFF that starts a string or a key (Foundation drops it), a number that does not fit a Double (Foundation refuses it, or reads it as infinity) and a trailing comma (Foundation reads it) each have a case of their own (`ReaderDifferenceTests`). The structural pass's own tests are in `SightCore` since it moved there (M2-09): each limit at its edge and one past it, under several sets of limits, and a seeded differential test that holds it, with the registry's limits, to a frozen copy of the pass as it was before the move, over valid, changed and hostile files (`DataFileReaderDifferentialTests`, with `SIGHT_FUZZ_SEED` and `SIGHT_FUZZ_COUNT` as in security-privacy §5 item 7). The frozen copy may go once the move has shipped in a release.
- **Fixtures:** process tables built in Swift for each edge case in §2, with the expected attribution (`LineageFixtures.swift`). Every program, team and signing identifier in them is made up. Each rule of the resolver was taken out in turn, and fixtures failed each time (the M2-04 pull request lists which). `ProcessSnapshot` is `Codable`, but the probe's output is not a table that can be added to it: the probe prints neither process ids nor start times (it names a process by its place in the tree), so fixtures stay hand-built.
- **Traffic lab** (`Scripts/traffic-lab`): starts a fake agent (a signed test binary registered in a test registry) that spawns shells, `curl`, a Node script and a long-lived child, against a local server. Integration tests assert that every flow lands in the right session.
- **Soak:** one hour of the traffic lab at 50 process starts per second; attribution cache stays bounded and no flow is unattributed.
