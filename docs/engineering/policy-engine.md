# Policy engine: scopes, signals and verdicts

How 16x Sight will decide what happens to a connection. Requirements: SCP-1 to SCP-14. The design goal is a firewall that almost never asks, and that can always say why.

The policy model and the matching of one entry against one destination (§3, §3.1), and the compiler and the decision table it makes (§8), are built in `SightPolicy` (M3-01). The rest is the planned design, and the scoring values in §4 are starting points to be tuned.

## 1. Inputs and outputs

**Input** for each new flow: actor and session (from attribution), destination (the names given for it, each either bound to the address or only claimed by the program (§3.1), the address, port, protocol and direction), the current mode, and whatever signals are available.

**Output:** one of four verdicts, with a reason.

| Verdict | Effect on the connection | Effect on the person |
|---|---|---|
| **Pass** | Allowed | None |
| **Note** | Allowed | Added to the review queue |
| **Hold** | Paused before any data moves | Hold prompt, with a countdown |
| **Stop** | Dropped | Entry in review; a quiet notice |

## 2. Order of evaluation

First match wins, with one exception: a match that is only a floor. How one entry is matched is in §3.1. A match of an entry or a rule is confirmed when it rests on the address or a name bound to it, and on a known port and direction. Otherwise it is unconfirmed: it rests on a name the program supplied, on an IPv4 address read out of a NAT64 address, or on a remote address, port or direction that is not known. Then:

- A confirmed match decides: its verdict is the answer.
- An unconfirmed match decides only when it stops (a Never entry, a Stop rule).
- An unconfirmed match that holds or notes (an Always ask entry, a Hold rule, a Note rule) is a floor of its own verdict, not an answer. A floor never ends evaluation: evaluation continues with the next rule in order, then the next list of the scope, then the later steps. The result is the stricter of every floor met and the answer: the first match that decides or, where no match decides, the verdict the later steps give (Lockdown's Stop, the score in Guard, the scope's setting for something new). So a name the program chose can never put a Hold or a Note in place of a Stop.
- Worked example. For one agent there is a Hold rule on the host `code.example` and a Stop rule on `203.0.113.0/24`, and the host rule comes first, as the narrower destination. A flow to `203.0.113.7` that names `code.example` only in its TLS handshake meets the Hold rule as a floor and goes on. The Stop rule matches the address and decides, so the flow gets Stop. Had `code.example` been the flow's own name, the Hold rule would have decided: Hold.
- An unconfirmed match never lets a flow through: a May reach entry, a rule that passes, and a grant do not match on it.
- So no name a program supplies, and no fact it hides (a remote address, a port, a direction), can weaken a verdict. Two limits remain, both stated in §3.1: a program that does not name its destination is not matched by any entry on a name; and an entry on an IPv6 block that holds a NAT64 address treats it as the IPv6 address it is.

`MatchUse` in `SightPolicy` is that table, and the evaluator (M3-02) applies it. The evaluator compares session roots byte for byte, as the model compares agent keys and signatures, and `SessionRoot` itself compares and hashes its agent key byte for byte (M2-06).

1. **Paused.** The actor, or all agents, are paused → Stop (reason: "paused by you").
2. **Explicit rules.** A rule the person wrote for this actor and destination → its verdict. Rules are applied by subject first: a session, then an agent in a project, then an actor, then everyone. Then by destination: a host or an address, then a domain or a block of addresses, then a category, a service or the agent's model provider, then anywhere. Then the stricter verdict first. The order the person lists them in is kept for display only, so it never changes an answer.
3. **Time-boxed grants.** A grant for this session, or until a time such as one hour from now → Pass while it is live, from its issue up to its expiry. Every grant ends 24 hours after its issue at the latest, one until a time as well as one for a session: a grant is temporary, and a permission that lasts longer is a rule or a scope entry. "Allow once" is not a grant: it is the hold's answer for the flows joined to that hold. "Always" is a May reach entry.
4. **Mode Watch.** Everything else → Pass. Signals are still computed and stored, so the learning summary can show what Guard would have done. A pause (step 1) and the person's own Stop rules (step 2) come first, so they take effect in Watch; Watch never holds (`../decisions.md` #51).
5. **Scope.** If the actor has a scope and the destination is in its "never" list → Stop. In its "always ask" list → Hold. In its "may reach" list → Pass. The lists are checked in that order, strictest first, so adding a May reach entry can never make a verdict stricter.
6. **Outside scope, or no scope:**
   - Mode **Lockdown** → Stop, for agents, bots and any actor the person has given a scope. Other apps and macOS pass, as step 7 says for Guard (`../decisions.md` #51); otherwise Lockdown would stop the browser and software updates.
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

As built (`Preset` in `SightPolicy`; `PresetTests` holds a copy of this table):

- "This Mac only" and "loopback" are four entries, outbound: loopback (`127.0.0.0/8`, `::1/128`) and the unspecified addresses (`0.0.0.0`, `::`), which reach this Mac too when a program connects to them.
- "Inbound from this Mac only" is loopback alone, two entries, inbound. A packet whose source is the unspecified address comes from the network: a DHCP client sends from `0.0.0.0`, and so can any host on the local link. The two sets are named apart in the code (`AddressRange.thisMacAsDestination`, `AddressRange.thisMacAsSource`), and an entry takes the one for its own direction. Both are made from the blocks that define this Mac for the knowledge base too (`AddressClass.blocks` in `SightNet`, destinations.md §4).
- "Everything" is one `anywhere` entry. With "On something new: Note", first contacts are noted.
- "Services learned for this project during Watch" are not part of the preset: the learning summary adds them as plain entries (M3-13).
- "The services it is connected to" is an entry that matches nothing until something says which services those are.
- Custom starts with no entries, and the score decides until the person sets something else.

Categories come from the destination knowledge base (`destinations.json`). A category entry in a scope means "any service the knowledge base places in that category", so the scope stays short and updates as the knowledge base grows. The compiled decision table holds the knowledge base's domains and blocks once, each with its service and category, and a category entry is matched through them (§8.2).

An agent or bot with no default scope of its own starts on its registry entry's preset (`defaultScope`, actors-and-agents §3). An entry of kind `app` never gets one: an app has no scope unless the person gives it one.

**Learning.** In Watch mode the app records which destinations each agent uses per project. When the person turns Guard on, each agent gets the Coding agent preset plus its learned destinations, shown for confirmation in one screen. Nothing learned is added silently after that.

### 3.1 Matching

How one entry is compared with one destination. A scope's lists, a rule's destination and a grant all use it.

- **One rule for names.** Every name here is a `HostName`, the one host-name rule in `SightCore` (destinations.md §2), in one of its two forms: observed for names a provider gave, written for names in the policy. Every written name is an observed name in the same bytes, so a name in a rule can always meet a name a program gives. The name parsers (name-sources.md §2.3) and the registry's model hosts use the same rule.
- **Names a provider observed** reach matching only as a `HostName` in the observed form, which is made only from an `ObservedString`; nothing takes a `String`. Observed text is no name if it was cut, has a byte of 0x80 or above, is over 253 bytes once one final dot is dropped, has an empty label or one over 63 bytes, has a byte other than letters, digits, `-` and `_` between its dots, or reads as an address: its last label starts with a digit, as for names in the policy. That covers `203.0.113.7`, `0x7f000001` and `1.2.3.0x4`. Otherwise its ASCII letters are folded to lower case and one final dot is dropped. Text that is no name matches only address entries.
- **Every name given for a flow** that can match is kept, up to 16 from each source. Text that is no name, and names past 16, are left out and counted. The count changes no verdict: it is there to be shown.
- **What an entry on a name does, and does not, cover.** It covers a program that asks for that name. A program that never names its destination, or hides the name among others, is not matched by any entry on a name, whether the entry stops, holds, notes or allows: it meets only the address entries and what the scope does with anything new. So where a scope lets new destinations through, a Never entry on a name does not stop a program that avoids the name. Sight never claims otherwise.
- **Names in the policy** (`DomainName`, which holds a `HostName` in the written form) are canonical A-labels, made only by a parser: lower-case letters, digits and inner hyphens; labels of 1 to 63 bytes; at least two labels; at most 253 bytes; a last label that does not start with a digit; no wildcard, port or final dot. From typed text, ASCII letters are folded and one final dot is dropped first. Unicode is refused, never converted, so a Punycode look-alike is simply another name.
- **Domains and hosts.** A domain entry matches a name that equals it or ends with a dot followed by it. A host entry matches only an equal name. Bytes are compared from the end, without allocating; Swift's `String ==`, which treats the Kelvin sign as the letter K, is never used. So `evilcode.example`, `code.example.evil.example` and `code.exampl` miss `code.example`, `Code.Example.` hits it, and `code.example..` is no name.
- **Categories, services and the agent's own model provider** stand for domains, hosts and blocks: from the knowledge base, and from the registry's `modelHosts` as exact hosts. The compiler turns the model provider into host entries, and keeps a category or a service as one entry that is matched through the knowledge base's domains and blocks in the table (§8.2). What feeds the compiler from the knowledge base takes a category's or a service's domains only through `scopeDomains(in:)` and `scopeDomains(of:)` (destinations.md §6.4): the services' own domains, never a shared domain, and nothing while the public suffix list is not checked. A key the knowledge base does not know matches nothing.
- **What the compiler refuses**, because the model does not (§8.3): a public suffix as a domain (`co.uk`, and `github.io` from the list's private section), two scopes, rules or grants with one identifier, two scopes for one actor and project, and a project scope whose owner is not an agent.
- **Addresses.** Families must match, and the first bits up to the block's length must be equal; `/0` covers its whole family. A block's bits past its length must be zero. An IPv4-mapped IPv6 address (`::ffff:0:0/96`) is compared as its IPv4 address, and a block inside `::ffff:0:0/96` is held as the IPv4 block it maps.
- **NAT64.** For an entry that notes, holds or stops, an address in the well-known NAT64 prefix `64:ff9b::/96` also matches, unconfirmed, by the IPv4 address it carries: so a Never entry for an IPv4 address cannot be reached through NAT64 on an IPv6-only network, and a Note rule on an IPv4 block notes the NAT64 form too. The limits, in full:
  - An entry that lets a flow through (May reach, a rule that passes, a grant) never reads the IPv4 address inside.
  - An entry or a rule on an IPv6 block that holds the NAT64 address (`::/0`, `64:ff9b::/96`, or a block between them) is matched by it as the IPv6 address it is, whatever IPv4 address it carries. A May reach entry on such a block lets it through, and an Always ask entry or a Hold or Note rule on such a block can give it a weaker answer than the IPv4 address would get.
  - A network's own NAT64 prefix is not known to Sight and is not covered.
- **Ports and direction.** An entry with a port range matches only a remote port inside it, and an entry matches only flows of its own direction, outbound unless stated. A grant covers its exact host or address at any port, outbound only.
- **Facts that are not known.** Where the remote address, the port or the direction is not known, an entry that tightens (a Never or Always ask entry, a rule that notes, holds or stops) matches, unconfirmed, and an entry that lets a flow through does not. For the address that means every address or block entry that tightens, so a program cannot escape a Never block by making its destination unreadable. **Verify** in spike S1 how often the filter sees a flow with no remote address. The evaluator's pull request (M3-02) decides whether such a flow waits for its address instead.
- **Bound and claimed names** (the lead's ruling L1). A name the connecting program supplies can make a verdict stricter, never looser.
  - The flow's own name is bound. **Verify** in spike S1 that a program cannot give a flow a name apart from the address it connects to, through a proxy or otherwise.
  - A DNS answer is claimed for now. It becomes bound once the name sources (M2-08) record only answers the system's resolver received.
  - A TLS server name is claimed: the program writes it.
  - May reach entries, rules that pass, and grants match only a bound name or the address. Never and Always ask entries, and rules that note, hold or stop, also match a claimed name, unconfirmed: so it decides only a Stop and is only a floor for a Hold or a Note (§2).
  - A hold prompt never shows a claimed name as the destination (the hold lifecycle and the sentences, M3-03 and M3-06).
  - So an agent that opens `203.0.113.7` and names a code host in its TLS handshake does not ride a scope that lets it reach that code host. It can still send data to a service already in its scope (`security-privacy.md` §3).
  - The cost: a flow named only by its server name never matches May reach by name, so there are more Notes.
- **Agent keys.** Every agent key the policy holds (an actor, a rule's subject, a grant's session, a flow's session and each session it was started inside) is checked against the registry's rule for keys when it is made or decoded, and cannot be changed afterwards. A rule cannot name a key the registry would refuse, so a Stop rule cannot fail open on bad stored data.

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

The settings refuse a Note threshold above the Hold threshold, a hold timeout or cap of zero, and a timeout above its cap (M3-01). Bounds on the thresholds themselves come with the signals (M3-02), which define the score's range.

Rules of the scoring:

- A signal that cannot be evaluated contributes nothing. Never guess.
- Scores are never shown as a number, at any depth: people see the sentences, and each signal's strength as a word (`../decisions.md` #6 b, #50). Strong is a signal of 4 points or more, Medium 2 or 3, Light 1. The number and weights stay internal, for tests and replay.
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

What the app sends to the filter: the policy compiled with the knowledge base, the registry, the sessions the app knows and what each actor has already reached, in fixed-size records the filter reads without the app. Built in `SightPolicy` (M3-01 part 2): `PolicyCompiler` makes a `DecisionTable`, `TableEncoder` writes its bytes and `TableDecoder` reads them back. The evaluator (M3-02) reads the table, never the policy. The table stays on the Mac (`../decisions.md` #50).

### 8.1 The encoded form, version 1

Numbers are little-endian. Addresses and an identifier's 16 bytes are written most significant byte first, as on the network; an IPv4 address takes the first 4 of its 16 bytes and the rest are zero. Version 1 was fixed when M3-01 part 2 merged: a later change is a new version, and the filter reads only its own (#50 h).

- **Header, 64 bytes:** the mark `SGDT`; the version (1); the header's length (64); the table's length; a CRC-32 (IEEE, reflected, as zlib computes it) of every byte after that field; the policy's generation; the knowledge base's sequence and the first 8 bytes of its digest; the mode (1 Watch, 2 Guard, 3 Lockdown); what a timed-out hold becomes for agents and bots, and for apps (1 Pass, 2 Stop); flags (bit 0, all agents paused; bit 1, the public suffix list was not known, §8.2); the Note and Hold thresholds; the hold timeout and its cap in seconds; the number of sections (14); zeros.
- **Directory:** 14 entries of 12 bytes, one per section in order: its number, its record size, where it starts and how many records it holds. The sections follow it in this order, with no gap:

| # | Section | Record | At most | One record |
|---|---|---|---|---|
| 1 | strings | 1 byte | 1 MiB | The pool: each name and key once, as its kind, its length (1 to 255) and its bytes, sorted by kind and then by bytes. A name is held with its labels reversed (`example.code.api`) |
| 2 | actors | 12 | 1,024 | An agent by its key; an app by its team and signing identifier together, never one alone; macOS |
| 3 | services | 28 | 2,048 | A service's key and category, its scoring bits (moves data out; lowers the score) and up to 4 port ranges it uses besides 80 and 443 |
| 4 | classes | 28 | 65,536 | One domain (marked if shared) or block of the knowledge base, and its service |
| 5 | scopes | 76 | 4,096 | Owner, project or none, whether it is the registry's default, what it does with something new, the preset, the identifier, and how many entries each list has |
| 6 | nameEntries | 12 | 131,072 | A domain or a host |
| 7 | addressEntries | 28 | 131,072 | A block; one address is a block of its full length |
| 8 | groupEntries | 12 | 131,072 | Anywhere, a category or a service |
| 9 | rules | 64 | 4,096 | Identifier, subject (a session, an agent in a project, an actor, everyone), verdict, what the destination named, and how many entries it has |
| 10 | grants | 80 | 4,096 | Identifier, subject (a session or an actor), kind, one host or address, issue and expiry |
| 11 | sessions | 128 | 1,024 | A session the app knows: agent or bot, its project if known, up to 4 enclosing sessions, how many were left out, and whether the chain is complete |
| 12 | known | 24 | 65,536 | A service, a name or an address that an actor, or this Mac as a whole, has already reached |
| 13 | usualUpload | 16 | 1,024 | An actor's usual upload, in bytes |
| 14 | paused | 4 | 1,024 | An actor paused one by one |

- **At most 4 MiB in all.** The filter holds two tables while it swaps one for the other, so the limit bounds both its memory and the time a table takes to read.
- **Entries follow their owners.** Every entry carries the verdict of its list or rule, its direction, its ports, and flags. The entries of the three lists of each scope (Never, Always ask, May reach), scope by scope, come first, then each rule's in the order rules are applied (§2: subject, destination, the stricter verdict, then the identifier's bytes). A scope or a rule holds only its counts, so the counts must add up to each entry section exactly.
- **One order, one form.** Every section, and every list's entries, is in strictly ascending order of the record's fields, so the same record never appears twice. Zero never names a kind, and padding and fields a kind does not use are zero. A record refers to a string, an actor or a service by its place in its section. The same policy therefore always gives the same bytes: nothing depends on a hash seed, a clock or the order the policy lists things in. The record layouts are stated beside their types in `SightPolicy` (`TableActor`, `TableService`, `TableScope`, `TableEntries`, `TableRule`, `TableGrant`, `TableSession`, `TableHistory`), and `Tests/Fixtures/decision-table-v1.hex` holds a whole table as the test fixes it, byte for byte.

### 8.2 What the table says

- **What each entry may match on** is written out. Bits 1 to 3 of an entry's flags are set together for an entry that notes, holds or stops, and clear for one that passes: a name the program claimed, the IPv4 address read out of a NAT64 address, and a remote address, port or direction that is not known may match it, unconfirmed (§2, §3.1). The decoder refuses an entry whose flags are not what its verdict says. The evaluator applies `MatchUse`.
- **Categories and services are compiled once, into the `services` and `classes` sections**, not into each scope. A category entry is one record, and it matches a name that is, or is under, a domain of a service in that category, and an address in one of their blocks: exactly what `TargetExpansion` gives the model, every domain and block of every service in the category. A service entry works the same way for one service. A shared domain names its service but never widens a scope: no category or service entry matches through one. Expanding each category into each scope would not fit: in the stated large policy (§8.5) the Coding agent preset alone would put about 600 domains into each of 320 scopes, past the cap on entries.
- **The classes give the knowledge base's answer.** A name's longest class domain is the service the knowledge base's own lookup gives, shared or not (a property test over random knowledge bases); scoring reads the service's scoring bits and ports there.
- **The agent's own model provider** compiles to its registry's model hosts as host entries; no registry entry has model hosts yet (settle them, M2-17, before Guard applies a scope to an agent). "The services it is connected to" compiles to nothing.
- **Registry defaults.** An agent or bot the registry names that has no default scope in the policy gets its registry preset (`defaultScope`) as a scope marked as the registry's, with an identifier of zeros. An entry of kind `app` never does: an app has no scope unless the person gives it one.
- **Sessions** are pushed by the app, so the filter knows a session's project (actors-and-agents §4, `../decisions.md` #60) and the sessions it was started inside. A session whose chain is not complete, or had sessions left out, has bounds that are not fully known: the evaluator treats it as the stricter case (M3-02).
- **History.** `known` holds, per actor and for this Mac, the services, names (the registrable domain, or the exact host until the knowledge base's lookup is in) and addresses already reached (ruling L8); `usualUpload` holds each actor's usual upload. The signals' pull request (M3-02) decides how a flow is looked up in them.
- **The suffix list not known.** If the public suffix list was refused or not read when the table was compiled, no domain can be shown not to be a public suffix. Then nothing is refused for it, the header's bit 1 is set, and every domain entry that lets a flow through (May reach, a rule that passes) is compiled as an exact host; one that notes, holds or stops stays a domain, which can only cover more. While the bit is set, the evaluator matches a category or service entry that lets a flow through to a class domain only as an exact host, and no score is lowered through a class. So a list that is not known never passes as "not a suffix", and never loosens a verdict.

### 8.3 What the compiler refuses

`PolicyCompiler` refuses, with a `CompileRefusal` that carries nothing of the names it was given, and the app keeps the last table it sent:

- **A public suffix as a domain**, in any domain entry of a scope or a rule, whatever its verdict, and among a service's domains: under both sections of the list, so `co.uk` and `github.io` are both refused (destinations.md §1.1, §3). A domain entry covers every name under it, and a private-section suffix is where a company's customers each get a name of their own. An exact host on a suffix covers only itself and is accepted. A shared domain may be a private-section suffix, which is what shared domains are for, but not an ICANN-section one. A single label never gets this far: `DomainName` refuses it.
- **Two scopes, two rules or two grants with one identifier.**
- **Two scopes for one actor and project**, two default scopes included, and **a scope for a project whose owner is not an agent**: only an agent's sessions have a project.
- **A session listed twice**, and **a chain the table cannot hold**: more than 4 enclosing sessions, or a negative count left out.
- **The knowledge base**, where `DestinationClasses` is made: two services with one key; a domain or block listed twice, in one service or in two; a service with no domain, shared domain or block; more than 4 port ranges; more than 2,048 services.
- **Anything past a section's cap, or past 4 MiB in all.**

Settings with a Note threshold above the Hold threshold, a zero hold time, or a timeout above its cap cannot reach the compiler: `PolicySettings` refuses them where it is made (M3-01), and the decoder refuses them again in a table. Bounds on the thresholds themselves come with the signals (§4).

### 8.4 How the filter reads it

`TableDecoder` reads the bytes as hostile, in the discipline of the strict reader for data files, and every check comes before the data it guards is read:

1. **The size,** at most 4 MiB, before anything is copied.
2. **The header:** the mark; the version, exactly 1 (an older or newer one is refused); the lengths; the checksum; every value (known codes and flags, zeros, settings that `PolicySettings` accepts).
3. **The directory, in full:** each section once and in order, with this version's record size, a count under its cap, a start right where the section before it ends, and an end inside the table, all in overflow-checked arithmetic; the last section ends the table. Only then is anything allocated, and never more than a section's count.
4. **The records:** known codes and flags, zero padding, every reference in range and of the right kind, every string by its kind's rule (a name by the host-name rule again; in the written form where an entry, a grant or a class names it), blocks, ports and grants by the model's own rules, every section and list in strictly ascending order, the entry counts adding up, each entry of its list's verdict, every string, actor and service used, and identifiers once each.
5. **Last,** encoding what was read must give the input bytes again.

It reads through a bounds-checked reader over the bytes, with no pointer and no recursion, and nothing it is given can make it trap. A refusal is a `TableRefusal` that names the rule and carries nothing from the bytes, and the filter keeps its last good table (M3-15). The tests cut a valid table at every length, flip a bit at every byte (and again with the checksum made right), feed random bytes, and make random changes with the checksum made right, with `SIGHT_FUZZ_SEED` and `SIGHT_FUZZ_COUNT` for a longer run; nothing traps, and whatever is read encodes back to exactly its bytes. Each refusal has its own case.

### 8.5 Measured

The stated large policy: 64 agents with 5 scopes each (a default and four projects) of 300 entries, every list starting from the Coding agent preset, names drawn from 6,000 shared among the agents; a knowledge base of 300 services with 6 domains each; 1,000 rules; 1,000 grants; 30,000 known destinations. Measured on 10 December 2026 on one Mac (Apple silicon, release build, other work running), four runs of `TableCostTests` (`SIGHT_MEASURE=policy`, release build with `-enable-testing`):

| Measure | Measured |
|---|---|
| Encoded size | 3,071,446 bytes, 73 per cent of 4 MiB (strings 578 KB, name entries 790 KB, address entries 678 KB, known 720 KB) |
| Compiling | 111 to 118 ms |
| Encoding | 7.6 to 7.7 ms |
| Decoding, every check and the re-encoding included | median of 11: 33.8 to 34.6 ms; 33.4 ms at fastest, 36.9 ms at slowest |

The plan had estimated 1.3 MB; the difference is mostly the 16-byte address field of every address entry and the `known` section. The limit still leaves a quarter free, and a policy that does not fit is refused, never cut.

### 8.6 The evaluator

The evaluator (M3-02) is a pure function of the table, the flow key, the signals and the moment it is asked: `(table, flowKey, signals, now) → decision`. It lives in `SightPolicy`, has no I/O, and is the single most heavily tested function in the product.

## 9. Review queue

- Notes are grouped by actor and by destination, so "Claude Code reached 2 new services" is one card.
- Batch actions: Add to scope (for the actor and project), Allow for this session, Stop these (adds to Never).
- Every action has Undo until the queue view is left.
- Items expire from the queue into history seven days after they were first seen, without being decided, and at most 1,000 wait, so the queue cannot grow without bound (`../decisions.md` #50).

## 10. Tests

- **Table tests** for the evaluator: every row of §2 and every preset, including precedence ties.
- **Replay tests:** recorded flow logs from real agent sessions run through the evaluator, asserting the count of Holds and Notes stays inside the targets. These are the regression suite for threshold changes.
- **Property tests:** the same input always yields the same verdict; adding an allow entry never turns a Pass into a Stop; Watch never holds, and stops only for a pause or a Stop rule (`../decisions.md` #51).
- **Integration** (test Mac): hold then allow, hold then timeout, pause during an upload, filter restart with holds pending.
