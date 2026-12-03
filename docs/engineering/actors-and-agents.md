# Actors, agents and sessions

How 16x Sight will decide who is behind a process, a connection or a file read. Everything else (sentences, scopes, the ledger) depends on it. Requirements: ACT-1 to ACT-9.

This is the planned design. None of it is built yet.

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

Given a process key:

1. **Cache.** If the process is already attributed, return it. Attribution is sticky: once a process belongs to a session it stays there even if its parent exits and it is re-parented to `launchd`.
2. **Walk up.** Read the parent from `libproc`. For each ancestor, check whether it is already attributed (then inherit) or whether it matches the registry (then it is a session root). Stop at a match, at `launchd`, or after 32 steps.
3. **No agent ancestor.** Attribute to the enclosing app bundle if there is one (helpers inside `Foo.app` belong to Foo), else to the responsible process if a provider reports one, else to the executable itself, kind `app`. Apple-signed platform binaries with no bundle are `system`.
   The responsible process is an optional input. Without the content filter or Endpoint Security, the system reports it only through an undocumented call, and only for the person's own processes. That call is not used (decision #15). In spike S7 (§4.9), 116 of 709 same-user processes were linked to their app by nothing else. Almost all were helpers that are part of macOS, and none held a connection to another machine when measured. The known case where it matters is an app that shows web content through the system's web engine: **Verify** in the traffic lab (M2-17). The content filter and Endpoint Security report the link through documented fields.
4. **Record** path, name, signing ID, team ID, parent and start time on first sight.

The walk is synchronous and bounded. It runs in the network filter at flow start and in the app's process scanner.

### What makes lineage hard

| Case | What happens | Handling |
|---|---|---|
| Short-lived children (`curl`, `git`) | Gone before a periodic scan sees them. A scan every second saw 1 of 40 connections that were held for 20 ms, and 15 of 40 held for 300 ms (spike S7 §4.4) | The scanner watches each known session root with kqueue and looks at every child the moment it is forked. That caught 40 of 40 in the same test. It works for the person's own processes that descend from a watched one. Many children at once and deep process trees: **Verify** in the traffic lab (M2-17). With the filter on, attribution happens at flow start, when the process is necessarily alive. From M5, Endpoint Security reports every exec |
| Re-parenting (`nohup`, daemonized children) | Parent becomes `launchd` | Sticky attribution from first sight. If first sight is after re-parenting, lineage is lost; Endpoint Security fixes this in M5 |
| Terminal multiplexers | The ancestor is the `tmux` server, not the terminal app | Fine for session attribution (we stop at the agent). "Host app" falls back to "tmux" |
| Agent sandbox with a network proxy | Child traffic leaves through the agent's proxy | Flow belongs to the session, tool unknown. Say "Claude Code" and not "a tool Claude Code ran" |
| Containers and VMs | Traffic appears as the runtime's networking process | Actor is the runtime ("Docker"). State that Sight has no view inside |
| IDE agents | The IDE is one app with agent and human activity mixed | Actor kind `agent` for the IDE's agent helper processes where the registry can tell them apart; otherwise the IDE is an `app` with an "has an agent mode" note. **Verify** per product |
| Agentic browsers and extensions | Same process serves human and agent browsing | Treated as `app` in 1.0, with a note in the registry. No per-tab attribution |
| Remote agents over SSH | Run on another machine | Not visible. Only the SSH connection is |
| PID reuse | A new process gets an old PID | The key includes the start time. Where a provider has the audit token, its `pidversion` is compared as a check |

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

Every `VERIFY` must be filled from a real installation, never guessed. Ticket M2-03 builds `Scripts/probe`, a small command-line tool that prints the path, signing ID, team ID, arguments and parent chain of running processes, for exactly this purpose.

Match rules, strongest first: code signature (team ID plus signing ID), then bundle ID, then executable name with a path constraint, then an argument pattern (for agents that run under `node` or `python`). A match on name alone is never enough to mark something an agent.

Candidate list for launch, to confirm each is current and to fingerprint: Claude Code, the Claude desktop app, Codex CLI, the Codex and ChatGPT desktop apps, Cursor, Windsurf, VS Code with Copilot agent mode, Gemini CLI, Aider, OpenCode, Cline, Goose, pi, OpenClaw, and the local model runtimes Ollama and LM Studio (kind `app`, flagged as model hosts).

## 4. Sessions

- **Start:** a process matching a `sessionRoot` entry appears.
- **End:** the root exits and no attributed descendant has been alive for 30 seconds.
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
- The resolver must be deterministic and pure given a process-table snapshot, so it can be tested with fixtures.

## 9. Testing

- **Fixtures:** recorded process-table snapshots (JSON) for each edge case in §2, with the expected attribution.
- **Traffic lab** (`Scripts/traffic-lab`): starts a fake agent (a signed test binary registered in a test registry) that spawns shells, `curl`, a Node script and a long-lived child, against a local server. Integration tests assert that every flow lands in the right session.
- **Soak:** one hour of the traffic lab at 50 process starts per second; attribution cache stays bounded and no flow is unattributed.
