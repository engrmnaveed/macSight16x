# Policy engine: scopes, signals and verdicts

How 16x Sight will decide what happens to a connection. Requirements: SCP-1 to SCP-14. The design goal is a firewall that almost never asks, and that can always say why.

This is the planned design. None of it is built yet, and the scoring values in §4 are starting points to be tuned.

## 1. Inputs and outputs

**Input** for each new flow: actor and session (from attribution), destination (name or address, port, protocol, direction), the current mode, and whatever signals are available.

**Output:** one of four verdicts, with a reason.

| Verdict | Effect on the connection | Effect on the person |
|---|---|---|
| **Pass** | Allowed | None |
| **Note** | Allowed | Added to the review queue |
| **Hold** | Paused before any data moves | Hold prompt, with a countdown |
| **Stop** | Dropped | Entry in review; a quiet notice |

## 2. Order of evaluation

First match wins.

1. **Paused.** The actor, or all agents, are paused → Stop (reason: "paused by you").
2. **Explicit rules.** A rule the person wrote for this actor and destination → its verdict. More specific beats less specific: session grant, then actor plus project, then actor, then everyone; exact host, then domain, then category, then anywhere.
3. **Time-boxed grants.** "Allow once", "this session", "one hour" → Pass until they expire.
4. **Mode Watch.** Everything else → Pass. Signals are still computed and stored, so the learning summary can show what Guard would have done.
5. **Scope.** If the actor has a scope and the destination is in its "may reach" list → Pass. In its "never" list → Stop. In its "always ask" list → Hold.
6. **Outside scope, or no scope:**
   - Mode **Lockdown** → Stop.
   - Mode **Guard** → score the signals (§4) and map the score to Pass, Note or Hold. For an agent with a scope, the scope's "when something new comes up" setting can raise the floor to Hold or Stop.
7. **Person-driven apps and system actors** in Guard have no scope by default: Pass, with first-seen destinations recorded but not queued. The person is already driving those apps, so reviewing each new site a browser visits would only add noise.

## 3. Scopes

A scope belongs to an actor and, for agents, optionally to a project folder. It has four parts:

- **May reach:** entries by category, service, domain, host or address, with optional port.
- **Always ask** and **Never.**
- **On something new:** Note, Hold or Stop.

Presets (each is a visible, editable list):

| Preset | May reach | On something new |
|---|---|---|
| **Coding agent** | The agent's own model provider; code hosting; package registries; documentation; this Mac only (loopback); services learned for this project during Watch | Score decides between Note and Hold |
| **Model only** | The agent's own model provider; loopback | Stop |
| **Trusted** | Everything | Note |
| **Assistant bot** | Its model provider; the services it is connected to; inbound from this Mac only | Hold |
| **Custom** | Whatever the person sets | Whatever the person sets |

Categories come from the destination knowledge base (`destinations.json`). A category entry in a scope means "any service the knowledge base places in that category", so the scope stays short and updates as the knowledge base grows. The compiled decision table expands categories to domains.

**Learning.** In Watch mode the app records which destinations each agent uses per project. When the person turns Guard on, each agent gets the Coding agent preset plus its learned destinations, shown for confirmation in one screen. Nothing learned is added silently after that.

## 4. Signals and scoring

Additive and explainable. Each signal contributes points and a sentence. The numbers are starting values, to be tuned against recorded sessions before Beta 2.

| Signal | Points | Sentence shown |
|---|---|---|
| Actor is an agent or bot | +2 | (context, not shown alone) |
| Destination is new for this actor | +2 | "New for this agent" |
| Destination is new for this Mac | +1 | "No app on this Mac has contacted it before" |
| Destination category: file drop, paste site, tunnel, dynamic DNS | +3 | "This kind of service is often used to move data out" |
| Destination is a bare address with no name | +2 | "It has no name, only an address" |
| Destination unrecognized | +1 | "Sight doesn't recognize it" |
| Upload larger than five times this actor's usual to a new destination, or over 10 MB | +3 | "Upload: {amount}, more than this agent usually sends to a new service" |
| Sensitive file read by the same session in the last two minutes (M5) | +4 | "{n} seconds earlier it read {thing}" |
| Non-standard port | +1 | "Unusual port ({port})" |
| Many hosts on the local network within a minute | +2 | "It contacted {n} devices on your network" |
| Nobody at the Mac (screen locked or idle over ten minutes) | +1 | "You were away" |
| Destination category is model provider, code hosting or package registry | −2 | (reduces score) |

Mapping in Guard: 2 or less → Pass · 3 to 5 → Note · 6 or more → Hold.

Rules of the scoring:

- A signal that cannot be evaluated contributes nothing. Never guess.
- Scores are never shown as a number at 1× or 4×. People see the sentences. The number and weights appear at 16×.
- The upload signal is evaluated during the flow, not at its start (§5).
- No model, no cloud lookup, no reputation service in 1.0. Every input is local.

## 5. Mid-flow decisions and keeping flows cuttable

A verdict at flow start cannot know how much will be sent. And once a flow is allowed outright, nothing can cut it later.

So for autonomous actors in Guard and Lockdown, a Pass or Note at flow start is returned as a *data verdict*: the flow continues, and the filter is called again after a set number of outbound bytes. At each call it can let more through, convert to Hold (pause), or Stop. This is what makes the upload signal and Pause work on connections that are already open.

Cost: extra callbacks on agent flows. Budget and measure it in spike S1. If the overhead is unacceptable for large downloads, observe outbound only and let inbound pass freely.

Person-driven apps are allowed outright and are not observed mid-flow.

## 6. Hold lifecycle

1. Filter pauses the flow and sends `holdRequested` with actor, destination, signals and a deadline (default 30 seconds).
2. App shows the hold prompt (C1) and a Needs-you notification if the prompt is not visible.
3. The person chooses: Keep stopped, Allow once, Allow for this session, or Add to scope. The app calls `resolveHold`.
4. No answer by the deadline: agents and bots are stopped; person-driven apps pass. Both defaults are settings.
5. Either way a review item records what happened and offers the other choice for next time.

Constraints:

- At most one prompt on screen. Further holds for the same actor and destination join it. Holds for other destinations queue behind it and their countdowns start when shown, up to a hard cap of 60 seconds from the pause.
- If the app is not connected, step 4 applies at once.
- A held connection may time out inside the calling program before the person answers. The prompt says so: "The program may give up and retry."
- Target: one hold or fewer per day for a typical builder. If recorded sessions show more, raise thresholds before shipping.

## 7. Pause

- **Pause an actor** or **pause all agents:** new flows are stopped; observed flows are stopped at their next callback.
- **Freeze** (optional): also suspend the session's processes so nothing continues on disk. Same-user processes can be suspended by the app; the helper is only needed for other users'.
- Pause is instant and needs no confirmation. Resume is one click. A paused state survives restart and is shown in the menu bar until cleared.

## 8. The decision table

What the app sends to the filter. Compact, versioned, self-contained.

- Header: version, mode, thresholds, timeout defaults.
- Actor scopes: for each scope ID, sorted arrays of allowed, ask and never patterns (exact hosts, domain suffixes, address ranges, ports), and the on-new setting.
- Rules: the person's explicit rules in precedence order.
- Grants: time-boxed, with expiry.
- Destination classes: domain suffix → category bits needed for scoring (the subset of the knowledge base the filter needs).
- Paused actor keys.

The evaluator is a pure function `(table, flowKey, signals) → (verdict, reasonCode, ruleID)`. It lives in `SightPolicy`, has no I/O, and is the single most heavily tested function in the product.

## 9. Review queue

- Notes are grouped by actor and by destination, so "Claude Code reached 2 new services" is one card.
- Batch actions: Add to scope (for the actor and project), Allow for this session, Stop these (adds to Never).
- Every action has Undo until the queue view is left.
- Items expire from the queue after seven days into history, without being decided, so the queue cannot grow without bound.

## 10. Tests

- **Table tests** for the evaluator: every row of §2 and every preset, including precedence ties.
- **Replay tests:** recorded flow logs from real agent sessions run through the evaluator, asserting the count of Holds and Notes stays inside the targets. These are the regression suite for threshold changes.
- **Property tests:** the same input always yields the same verdict; adding an allow entry never turns a Pass into a Stop; Watch never yields Hold or Stop.
- **Integration** (test Mac): hold then allow, hold then timeout, pause during an upload, filter restart with holds pending.
