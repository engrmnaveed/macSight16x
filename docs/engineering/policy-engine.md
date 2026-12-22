# Policy engine: scopes, signals and verdicts

How 16x Sight will decide what happens to a connection. Requirements: SCP-1 to SCP-14. The design goal is a firewall that almost never asks, and that can always say why.

The policy model and the matching of one entry against one destination (§3, §3.1), the compiler and the decision table it makes (§8), and the signals and their score (§4) are built in `SightPolicy` (M3-01, M3-02). The rest is the planned design, and the scoring values in §4 are starting points to be tuned.

## 1. Inputs and outputs

**Input** for each new flow: actor and session (from attribution), destination (the names given for it, each either bound to the address or only claimed by the program (§3.1), the address, port, protocol and direction), the current mode, and whatever signals are available.

**Output:** one of four verdicts, with a reason.

| Verdict | Effect on the connection | Effect on the person |
|---|---|---|
| **Pass** | Allowed | None |
| **Note** | Allowed | Added to the review queue |
| **Hold** | Paused, at its start or once it is under way (§5) | Hold prompt, with a countdown |
| **Stop** | Dropped | A quiet notice, and an entry: in review where Sight stopped it from a setting, in history where the person's own command did (§9) |

## 2. Order of evaluation

First match wins, with one exception: a match that is only a floor. How one entry is matched is in §3.1. A match of an entry or a rule is confirmed when it rests on the address or a name bound to it, and on a known port and direction. Otherwise it is unconfirmed: it rests on a name the program supplied, on an IPv4 address read out of a NAT64 address, or on a remote address, port or direction that is not known. Then:

- A confirmed match decides: its verdict is the answer.
- An unconfirmed match decides only when it stops (a Never entry, a Stop rule).
- An unconfirmed match that holds or notes (an Always ask entry, a Hold rule, a Note rule) is a floor of its own verdict, not an answer. A floor never ends evaluation: evaluation continues with the next rule in order, then the next list of the scope, then the later steps. The result is the stricter of every floor met and the answer: the first match that decides or, where no match decides, the verdict the later steps give (Lockdown's Stop, the score in Guard, the scope's setting for something new). So a name the program chose can never put a Hold or a Note in place of a Stop.
- Worked example. For one agent there is a Hold rule on the host `code.example` and a Stop rule on `203.0.113.0/24`, and the host rule comes first, as the narrower destination. A flow to `203.0.113.7` that names `code.example` only in its TLS handshake meets the Hold rule as a floor and goes on. The Stop rule matches the address and decides, so the flow gets Stop. Had `code.example` been the flow's own name, the Hold rule would have decided: Hold.
- An unconfirmed match never lets a flow through: a May reach entry, a rule that passes, and a grant do not match on it.
- So no name a program supplies, and no fact it hides (a remote address, a port, a direction), can weaken a verdict. Three limits remain. Two are stated in §3.1: a program that does not name its destination is not matched by any entry on a name; and an entry on an IPv6 block that holds a NAT64 address treats it as the IPv6 address it is. The third is in the score (§4): a flow with no bound name to an address the actor has already reached is not new. So a program that hides the name of a new site at a known address, or whose name for it is only claimed, gets the address's score: with the starting points an agent's flow is then noted (5), where the same flow with its name bound would be held (6). Where the address lies in a block of a service that lowers the score, the −2 counts by the address as well: the flow then passes (2), and is noted (5) at an address not reached before. That cannot happen yet, since the knowledge base gives no service a block of addresses.

`MatchUse` in `SightPolicy` is that table, and the evaluator (M3-02) applies it. The evaluator compares session roots byte for byte, as the model compares agent keys and signatures, and `SessionRoot` itself compares and hashes its agent key byte for byte (M2-06).

1. **Paused.** The actor, or all agents, are paused → Stop (reason: "paused by you").
2. **Explicit rules.** A rule the person wrote for this actor and destination → its verdict. Rules are applied by subject first: a session, then an agent in a project, then an actor, then everyone. Then by destination: a host or an address, then a domain or a block of addresses, then a category, a service or the agent's model provider, then anywhere. Then the stricter verdict first. The order the person lists them in is kept for display only, so it never changes an answer.
3. **Time-boxed grants.** A grant for this session, or until a time such as one hour from now → Pass while it is live, from its issue up to its expiry. A grant given for a session ends when that session ends, or at its expiry, whichever comes first (actors-and-agents §4). Every grant ends 24 hours after its issue at the latest, one until a time as well as one for a session: a grant is temporary, and a permission that lasts longer is a rule or a scope entry. "Allow once" is not a grant: it is the hold's answer for the flows joined to that hold. "Always" is a May reach entry.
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
- "Score decides between Note and Hold": with §4's starting points, an agent's first contact with a named destination that Sight does not recognize and that no app has contacted is held (2 + 2 + 1 + 1). One Sight recognizes, or that another app has contacted, is noted. One that is both, and is a model provider, a code host or a package registry, passes (2 + 2 − 2). How often that holds an agent at work is measured on recorded sessions (M3-05), before any point is changed.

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
- **Categories, services and the agent's own model provider** stand for domains, hosts and blocks: from the knowledge base, and from the registry's `modelHosts` as exact hosts. The compiler turns the model provider into host entries, and keeps a category or a service as one entry that is matched through the knowledge base's domains and blocks in the table (§8.2). They stand for the services' own domains, never a shared domain. While the public suffix list is not known, a Never entry and a Stop rule still cover every name under them, and an entry that lets flows through matches only a name that is itself one of them (§8.2). A key the knowledge base does not know matches nothing.
- **What is refused before a policy is saved**, because the model does not refuse it (§8.3). By admission: two scopes, rules or grants with one identifier, two scopes for one actor and project, and a project scope whose owner is not an agent. By `PolicyCompiler.admit(_:changedFrom:)` alone, and only for a new entry: a public suffix as a domain (`co.uk`, and `github.io` from the list's private section) in any entry but a Never entry or a Stop rule. A compile refuses no entry for that: of the entries on a suffix that a policy has already, it leaves out one that lets flows through, and keeps one that notes or holds.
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
| Destination is new for this Mac | +1 | "No app on this Mac other than a browser has contacted it before" |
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

The settings refuse a threshold below 1 or above 22, a Note threshold above the Hold threshold, a hold timeout or cap of zero, and a timeout above its cap. 22 is the sum of the points that add, the highest score there can be, and comes from the points table in the code (`SignalKind`), so it follows any change to it: a threshold past it would never be reached, and one of 0 would note or hold a flow nothing was noticed about. Two things follow:

- Until file reads are seen (M5), the highest score that can occur is 18, so a Hold threshold from 19 to 22 never holds anything.
- If the points are ever lowered, a stored policy whose threshold is above the new sum is refused whole, its pauses with it. What saves a policy and what reads one (M3-07, M3-14) need a rule for that before any point is changed.

**What each signal rests on** (M3-02). `PolicyEvaluator.signals` in `SightPolicy` works the signals out from the flow's key, the decision table (§8) and four facts its caller measures: the bytes sent so far, the devices on the local network contacted in the last minute, whether the screen is locked and how long the Mac has been idle. The rule behind all of them: what can only raise the score may rest on anything given for the destination; what can lower it, or keep a signal from counting, rests only on a name bound to the address (§3.1) or, where there is none, on the address. So a name a program claims can add to a score and never takes from it (`FlowSignalsPropertyTests`).

- **New for this actor, and for this Mac.** Read from the table's history (§8.2) by the bound names, every one of which must have been reached, or by the address where there is none. A name is read as history is keyed: as an exact host; else by its service, where its longest class domain is that service's own; else by a registrable domain above it, never at or above a domain many customers share. An agent, a bot or macOS that the table does not name has reached nothing. For an app the person gave no scope, and for a program nothing names, no history is kept: whether a destination is new for it cannot be told, and that signal contributes nothing.
  - **A claimed name counts in neither direction.** It never makes a destination look reached, since a program can claim any name. Nor does it make an address that was reached look new: the history never takes a claimed name, so a flow named only by a claim, as every DNS answer is until name sources can tell a true one (M2-08), would look new, and be held, at every visit. A person who meets that hold every time learns to click through holds. What this leaves open is the third limit of §2. An address enters the history only for a flow that had no bound name (M3-14), so that a site reached by its name vouches for no other site at the same address.
  - **A browser's history is kept nowhere** (`../decisions.md` #98), so for a browser's own flows neither signal is scored and nothing about newness is said, also when the person gave it a scope. The flow's key says so (`FlowKey.historyIsNotKept`), and whoever builds the key (M3-14) sets it only for a program outside every agent's session whose verified signature is on that decision's list. Anything not known means that history is kept and newness is scored, so no program gains by looking like a browser. This Mac's own history holds nothing a browser contacted, and its sentence says so.
  - **"New" is said only of a history that is whole.** It is not where known destinations were left out of the table to fit (header bit 2), or while the suffix list is not known (bit 1): only exact hosts and addresses then count as reached (§8.7), and a service or a registrable domain that is in the table cannot be read. The signals count all the same, the stricter side, and the sentences say that the destination may be new.
  - Whole means that nothing was left out of the table, not that the app remembers for ever: contacts are erased 30 days after the last one (architecture §8), so "New for this agent" can be said of a destination it last contacted more than a month ago. The words do not say that yet.
- **A kind of service that moves data out** counts by the longest class domain of any name given, claimed ones and shared domains included, and by the block of the address or of the IPv4 address inside a NAT64 one. Its sentence cannot say that it rests on a claimed name alone, or that the flow goes to this Mac; no category of the knowledge base sets it yet (`../decisions.md` #56 e), and it needs its own words before one does.
- **A bare address** is one with no bound name. A claimed name does not take the signal away, but "It has no name" would then be untrue, so the sentence is the copy guide's for a name Sight can't confirm (copy guide §5).
- **Unrecognized** is a destination of which one bound name, or with none the address, is not known to be a service's own. Where the knowledge base has no service for any of them, the sentence is "Sight doesn't recognize it". Where it has one, the screens name that service, so the sentence is another (`Unrecognized.ownerNotCertain`): a customer's name on a shared domain says nothing of whose it is, two names can be one service's and nobody's, and while the suffix list is not known no name shows whose it is.
- **The upload** has two limits, and says which it passed. Over 10 MB (10,000,000 bytes) counts for any destination. Over five times the actor's usual counts only for a destination new for the actor, and only where the usual is known; where the table left usual uploads out to fit (header bit 3), an actor with none counts as usually sending nothing, and no sentence compares with that. So the third limit of §2 reaches this signal too: a flow with no bound name to an address already reached is not new, and only the 10 MB count for it.
- **A non-standard port** is a remote port other than 80, 443 and the ports of the destination's own service. An inbound flow's remote port is only the one the other side was given, so it says nothing.
- **Many hosts on the local network** is 10 different addresses or more within a minute. The number is provisional until the replay of recorded sessions sets it (M3-05).
- **Nobody at the Mac** needs one of its two facts: the screen locked, or the Mac idle for more than ten minutes.
- **The −2** needs every bound name, or with none the address, to belong to a service in one of the three categories, by the service's own domain or block. It never applies through a shared domain, while the suffix list is not known, or to a flow to this Mac. A bound name that the program's own TLS server name contradicts still counts here and for newness, though decision #61 (c) takes away its power to loosen: the evaluator's piece of M3-02 builds that once, for matching and for the signals.
- **The sensitive read** waits for M5, which sees file reads. Until then it is never evaluated.
- **This Mac itself** (loopback, and the unspecified addresses as the far end of an outbound flow: `AddressClass`, destinations.md §4) is never new, bare, unrecognized or on an unusual port: an agent that opens its own development server is not going anywhere new. Nor does it lower the score: a name on a loopback address comes from a hosts file, a local resolver or a proxy, and is no sign of the service it names. The other signals, the rules and the scopes apply to it as to any address. An address of this Mac on a network is not told apart from any other.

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

1. The filter pauses the flow and sends `holdRequested` with the actor, the destination, the reason and the hold's terms: how long it waits once shown (30 seconds by default), its cap, and what it becomes when nobody answers.
2. The app shows the hold prompt (C1) and a Needs-you notification if the prompt is not visible.
3. The person chooses: Keep stopped, Allow once, Allow for this session, or Add to scope. The app calls `resolveHold`.
4. No answer by the deadline: agents and bots are stopped; person-driven apps pass. Both defaults are settings.
5. Either way a review item records what happened and offers the other choice for next time (§9).

The rules below are built as `HoldQueue` in `SightPolicy` (M3-03), a value with no clock: every call takes the moment it is made. The filter and the app each run one, and come to the same ends however often each looks. The pause itself, the messages and the prompt are later tickets (M3-17, M3-14, M3-10).

**What binds a hold.** One subject, one account and one destination, fixed by its first flow. While a flow is held its actor and its destination do not change: a name or a session learned later is applied once the hold has ended.

- The subject is the session, else the signed app, else macOS. A program that nothing trusted names is told apart by its process, and if that is not known either, each of its flows is alone.
- The destination is what an answer would cover: a port of this Mac, else the host by a name bound to the address (§3.1), else the address. A name the program only claims is never the destination, on the prompt or in an answer. With neither a bound name nor an address, each flow is alone.
- A flow of the same subject, account and destination joins the hold, whatever its reason. A hold takes at most 32 flows; the next one opens another hold on the same prompt.

**The prompt.** At most one is on screen. It asks about one hold and shares it with the other holds of the same actor, account and destination: other sessions of the agent, or flows past the 32. Holds for other destinations queue behind it. At most 64 holds wait; past that, step 4 applies at once.

**The time.** The countdown starts when the hold is shown, and a hold ends 60 seconds after its pause at the latest, shown or not. Deadlines are read from the steady clock, so setting the Mac's clock moves none. An answer at the deadline or after it, and a second answer to one hold, change nothing.

**What ends a hold.** An answer; its deadline or its cap; a pause that covers its actor, which stops it; and the app no longer being connected, when step 4 applies at once, as it does for a new hold with no app. No other change to the policy touches a hold that waits, which is at most 60 seconds. If the program gives up, the hold waits on to its deadline so that a retry can join it. The prompt says so: "The program may give up and retry."

**The choices.** Each changes exactly this:

| Choice | What goes through or stops | What changes in the policy | What is asked next |
|---|---|---|---|
| Keep stopped | Every hold on the prompt is stopped | Nothing | Nothing for the same destination: a retry is stopped too (below) |
| Allow once | The flows of the hold the prompt names pass | Nothing: it is not a grant | The next flow is held again |
| Allow for this session | That session's holds for the destination pass | One grant: that session, that destination, until the session ends or 24 hours | Another session of the agent is asked about |
| Add to scope | That session's holds for the destination pass | One May reach entry in the scope of the actor and project | A hold of another session that already waits is still asked about |

- An allowing answer covers only the session the prompt names. Keep stopped covers every hold on the prompt.
- Only a choice that would change the outcome is offered, and `resolveHold` refuses any other. Allow for this session needs a session, an outbound flow and a destination a grant can name; it is offered for a hold from a rule too, since a live grant answers one (§2). Add to scope needs an actor the policy can name and a hold that an entry would have prevented: not one from a rule, from Always ask or from an enclosing session, which are read before May reach or stand whatever it says. Allow once needs a flow that still waits.
- **Open, for the owner at M3-10:** how the prompt looks when fewer than C1's three choices are offered, or when its "Add to scope…" link is not. No view is built yet.
- A project with no scope of its own gets a copy of the scope in effect for it (the actor's default scope, else its preset), and the entry goes in the copy, so no other project changes. With no project known, the entry goes in the default scope.
- A grant names no port, so one for a service on this Mac covers every port at that address. A scope entry covers the one port.
- **The order.** The app makes the changed policy (`Policy.applying`), which leaves the one in effect as it is, has it checked, saves it and sends it, and only then answers the hold, so a flow that comes a moment later is not held again. If the changed policy is refused, nothing was saved or answered and the hold still waits. If the hold had ended by the time the answer came, the app takes the change back.

**Keep stopped covers retries.** A program that is refused usually tries again, and asking each time would wear the person down. So a later flow with the same subject, account and destination is stopped at once, with no prompt.

- It lasts until that session ends or, for a program with no session, for one hour from the answer.
- It covers a flow the evaluator would hold, and one that only the score or a setting would let through. An upload is held only once it is under way (§5), so otherwise every retry would send as much again before it was held. A flow the person let through by a rule, a grant or a scope entry is not stopped, and nothing is in Watch.
- Two things end it: its horizon, and the person allowing that destination, on a prompt or in review. A pause does not end it, and neither does lifting one.
- A timeout is not an answer. A flow stopped because nobody answered leaves no such memory, so the person is asked when they are back.
- Each stop is counted on the review item the answer left, which goes on offering the other choice.
- It is kept in the filter's memory, never in the decision table, so it is gone if the filter restarts. At most 256 answers are kept; past that the oldest is forgotten, and the person is asked about that one again.
- `HoldQueue.placement` is the one place that decides whether a flow to be held gets the earlier answer, joins a hold, opens one, or gets the default at once.

**What may be said and stored.**

- A hold at the start of a flow reads "tried to reach {Service}". An amount is given only for a flow held once it was under way, with what had already left (`../decisions.md` #50). Nothing says that no data left unless that is known. **Verify** in spike S1 that a flow held at its start has sent nothing.
- The prompt may name the site a browser's hold is about, for as long as the hold waits, so that the person can decide. Nothing stored or journaled about it says where it went or which rule held it, so its review item says only that something was held and how it ended, and offers nothing (`../decisions.md` #98). A browser inside an agent's or a bot's session is that session's activity and is kept like any other.
- A hold of another account's program is stored with its address, and with no name and no rule that would give the name away (`../decisions.md` #62 a). Its review item offers what the address allows.

Target: one hold or fewer per day for a typical builder. If recorded sessions show more, raise thresholds before shipping.

## 7. Pause

- **Pause an actor** or **pause all agents:** new flows are stopped; observed flows are stopped at their next callback.
- **Freeze** (optional): also suspend the session's processes so nothing continues on disk. Same-user processes can be suspended by the app; the helper is only needed for other users'.
- A pause needs no confirmation, and takes effect when the filter has the table that carries it. Beside a very large policy that can take a second or more (§8.5). Resume is one click. A paused state survives restart and is shown in the menu bar until cleared.
- **At most 320 actors are paused one by one** (M3-22, §8.5): every agent and bot a registry can list, and 64 more. The next is refused with the count and the limit, and nothing changes. The names of very many apps can reach the pauses' share of the string pool first. **Pausing all agents is never refused**, whatever is paused already and however large the policy is: it is one bit of the table. So **a view that shows that a single pause was refused must offer "Pause all agents" there.** It pauses every confirmed agent and bot, and no app.

## 8. The decision table

What the app sends to the filter: the policy compiled with the knowledge base, the registry, the sessions the app knows and what each actor has already reached, in fixed-size records the filter reads without the app. Built in `SightPolicy` (M3-01 part 2): `PolicyCompiler` makes a `DecisionTable`, `TableEncoder` writes its bytes and `TableDecoder` reads them back. The evaluator (M3-02) reads the table, never the policy. The table stays on the Mac (`../decisions.md` #50).

### 8.1 The encoded form, version 1

Numbers are little-endian. Addresses and an identifier's 16 bytes are written most significant byte first, as on the network; an IPv4 address takes the first 4 of its 16 bytes and the rest are zero. Records are not aligned: every field is read byte by byte at its offset. Version 1 was fixed when M3-01 part 2 merged: a later change is a new version, and the filter reads only its own (#50 h).

- **Header, 80 bytes:** the mark `SGDT`; the version (1); the header's length (80); the table's length; a CRC-32 (IEEE, reflected, as zlib computes it) of every byte after that field; the table's generation; the knowledge base's sequence and the first 8 bytes of its digest; the agent registry's sequence and the first 8 bytes of its digest; the mode (1 Watch, 2 Guard, 3 Lockdown); what a timed-out hold becomes for agents and bots, and for apps (1 Pass, 2 Stop); flags (bit 0, all agents paused; bit 1, the public suffix list was not known; bit 2, known destinations were left out to fit; bit 3, usual uploads were left out to fit; bit 4, sessions were left out; all §8.2); the Note and Hold thresholds; the hold timeout and its cap in seconds; the number of sections (15); 10 zero bytes. The spare bytes and flag bits are zero, and the decoder refuses any other value: a later use of them is version 2.
- **The generation is the table's, not the policy's.** A table changes with the sessions, the history, the knowledge base, the registry and the suffix list as much as with the policy, and the app sends one for every new session. So the compiler takes the generation from its caller and never makes one up: the app raises it with every table it compiles and sends, and the filter takes a table only if its generation is higher than that of the table it holds (§8.4).
- **Directory:** 15 entries of 12 bytes, one per section in order: its number, its record size, where it starts and how many records it holds. The sections follow it in this order, with no gap:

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
| 11 | sessions | 128 | 1,024 | A session the app knows: agent or bot, its project if known, up to 4 enclosing sessions (never itself, none twice), how many were left out (only when all 4 are listed), and whether the chain is complete |
| 12 | knownNames | 12 | 65,536 | A service, a registrable domain (which covers every name under it) or an exact host (which covers only itself) that an actor, or this Mac as a whole, has already reached |
| 13 | knownAddresses | 24 | 65,536 | An address that an actor, or this Mac as a whole, has already reached |
| 14 | usualUpload | 16 | 1,024 | An actor's usual upload, in bytes |
| 15 | paused | 4 | 1,024 | An actor paused one by one |

- **At most 4 MiB in all.** The filter holds two tables while it swaps one for the other, so the limit bounds both its memory and the time a table takes to read.
- **Entries follow their owners.** Every entry carries the verdict of its list or rule, its direction, its ports, and flags (bit 0, it has ports; bits 1 to 3 and 4, what it may match on, §8.2). The entries of the three lists of each scope (Never, Always ask, May reach), scope by scope, come first, then each rule's in the order rules are applied (§2: subject, destination, the stricter verdict, then the identifier's bytes). A scope or a rule holds only its counts, so the counts must add up to each entry section exactly.
- **One order, one form.** Every section, and every list's entries, is in strictly ascending order of the record's fields, so the same record never appears twice. Zero never names a kind, and padding and fields a kind does not use are zero. A record refers to a string, an actor or a service by its place in its section. The same policy therefore always gives the same bytes: nothing depends on a hash seed, a clock or the order the policy lists things in. The record layouts are stated beside their types in `SightPolicy` (`TableHeader`, `TableActor`, `TableService`, `TableScope`, `TableEntries`, `TableRule`, `TableGrant`, `TableSession`, `TableHistory`), and `Tests/Fixtures/decision-table-v1.hex` holds a whole table as the test fixes it, byte for byte.

### 8.2 What the table says

- **What each entry may match on** is written out. Bits 1 to 3 of an entry's flags are set together for an entry that notes, holds or stops, and clear for one that passes: a name the program claimed, the IPv4 address read out of a NAT64 address, and a remote address, port or direction that is not known may match it, unconfirmed (§2, §3.1). Bit 4 is set on a domain entry, and on a category or service entry, exactly when the suffix list was not known (header bit 1): a name under the entry's domain, or under a class domain, then matches it only unconfirmed, while the name itself and an address match as usual. The decoder refuses an entry whose flags are not what its verdict, its kind and the header say. The evaluator applies `MatchUse`.
- **Categories and services are compiled once, into the `services` and `classes` sections**, not into each scope. A category entry is one record, and it matches a name that is, or is under, a domain of a service in that category, and an address in one of their blocks: exactly what `TargetExpansion` gives the model, every domain and block of every service in the category. A service entry works the same way for one service. A shared domain names its service but never widens a scope: no category or service entry matches through one. Expanding each category into each scope would not fit: in the stated large policy (§8.5) the Coding agent preset alone would put about 600 domains into each of 320 scopes, past the cap on entries.
- **The classes give the knowledge base's answer.** A name's longest class domain is the service the knowledge base's own lookup gives (a property test over random knowledge bases, read with the bundled list and with a list not read, M3-22 part a); scoring reads the service's scoring bits and ports there. Whether the domain is shared is what the file says of it, which is the lookup's answer too while the list is known. While it is not, the lookup calls every match shared, for screens (destinations §6.5), and the table says the same in header bit 1 instead.
- **The compiler is fed from the knowledge base that was read** (`DestinationClasses(knowledgeBase:digest:)`, `PolicyCompiler(registry:registryIdentity:knowledgeBase:knowledgeBaseDigest:)`). Every service of the file is a service of the table, with its own and its shared domains as the file lists them, whatever the state of the suffix list: none is left out, and the services, the classes and the strings are the same records whether the list is known or not. The public suffix list is the one the knowledge base was read against, so that header bit 1 speaks of the very domains the classes hold; the initializer that takes classes and a list apart is for tests. The table's identity of the knowledge base is its sequence and the first 8 bytes of the digest the caller gives; a knowledge base that lists nothing (sequence 0, no file) has identity none. A category scores as lowering the score if it is model providers, code hosting or package registries (§4) and no category is set to move data out, which waits on the owner (`../decisions.md` #56 e). Schema 1 has no block and no port, so none is compiled. A service key or a domain that the policy's rules refuse is a refusal (§8.3), never a service or domain left out; the knowledge base's reader holds the same rules, so it does not happen with a file it read.
- **The agent's own model provider** compiles to its registry's model hosts as host entries; no registry entry has model hosts yet (settle them, M2-17, before Guard applies a scope to an agent). "The services it is connected to" compiles to nothing.
- **Registry defaults.** An agent or bot the registry names that has no default scope in the policy gets its registry preset (`defaultScope`) as a scope marked as the registry's, with an identifier of zeros. An entry of kind `app` never does: an app has no scope unless the person gives it one.
- **Sessions** are pushed by the app, so the filter knows a session's project (actors-and-agents §4, `../decisions.md` #60) and the sessions it was started inside. A session whose chain is not complete, or had sessions left out, has bounds that are not fully known: the evaluator treats it as the stricter case (M3-02). In the table a chain lists neither its own session nor one session twice, and says sessions were left out only when all four of its places are used. The compiler puts every chain the app gives in that form, and never refuses one: an enclosing session that is the session itself, or one listed again, is dropped and counted as left out; past four, the outermost is kept with the nearest three and the rest counted, as `SessionChain` does; a negative count is no count. Each of these leaves the chain not complete. Sessions left out with fewer than four listed, as a chain cut short when a process came back to an agent it ran before says, are held as not complete with none left out, which the evaluator reads the same. One session given twice is held once; a root given with two different sessions is left out, since the table cannot say which is right.
- **A session that is not in the table.** A session can be missing because it was left out at a cap, because its root was given twice with different sessions, or because the app has not pushed it yet. The table then does not say which project it works in. For a flow of such a session the evaluator does not fall back to the agent's default scope alone, which can be looser than the project's scope the session would have had: **it applies the strictest of the agent's scopes, across all its projects, and a pause of that agent.** (A pause names an actor and never one session: section 15 of §8.1, `Policy.Paused`.) Its bounds are not fully known. The smallest case: an agent's default scope is Trusted, and its scope for project P is Model only with On something new: Stop. In Guard, a flow of a session in P to a destination outside the model provider and this Mac gets Stop when the session is in the table, and must not get Pass when it is not, which the default scope alone would give.
- **History** (ruling L8). For this Mac as a whole and for each actor whose flows can be scored (agents and bots, and any app other than a browser that the person gave a scope), and for macOS, `knownNames` holds the services and the registrable domains already reached, and `knownAddresses` the addresses. macOS too passes without a score while it has no scope (§2, step 7); its history is kept all the same, so that it is there when the person gives it one. An app with no scope passes without a score, so what it reached, and its usual upload, are not kept. The compiler finds each name's registrable domain with the suffix list, under both sections, so a customer's name under a hosting suffix (`example.github.io`) is its own. A name with none (a public suffix, a single label), any name while the list is not known, a name on a domain the knowledge base says many customers share, where that domain is the registrable domain or lies beneath it, and a name whose registrable domain has a public suffix beneath it, are held as an exact host. So `someone.pages.example`, with `pages.example` shared, is a record of that one page: seen again it is not new, and it stands neither for another customer's page nor for the provider's own names (M3-02). The last of those kinds is how `amazonaws.com`, above `s3.amazonaws.com`, never becomes a record covering other customers' names: for `sts.amazonaws.com` the table holds `sts.amazonaws.com`, while for `x.y.s3.amazonaws.com` it holds `y.s3.amazonaws.com`, which has nothing beneath it. The table therefore keeps the exact hosts an actor reached directly under such a domain (`console.amazonaws.com`) or on a shared one, for each actor's record and for this Mac's own, which makes newness stricter and never looser (M3-20, decision #89, which amends #66 f). A registrable-domain record covers every name under it; an exact-host record covers only itself, and nothing walks up from one. `usualUpload` holds each scored actor's usual upload.
- **What the app observed never stops a compile.** What is wrong with the person's own policy is refused where it is saved (§8.3), and the knowledge base's and the registry's own faults are refused by their readers, before the compiler sees them. The sessions and the history come from observing, not from what the person wrote, so they are left out or marked, never a reason to refuse: what the app observed never costs a pause. (The policy is admitted before it is saved, within its shares of every section and of the 4 MiB, so the table always has room for it and for every pause: §8.5.) The policy must fit on its own; the sessions, then the history, take the room left, and what does not fit is left out in a fixed order, so the same inputs always keep the same records:
  1. Sessions first, kept in the table's order of their roots (agent, pid, start time, rule) and left out from the end of it.
  2. Actors that only history names take the free places left among the actors: those with a usual upload first, then the others, each in the table's actor order. The history of an actor with no place is left out.
  3. Known records are kept by kind (services, registrable domains, exact hosts, addresses), then by actor in the table's order with this Mac last, then by value, and left out from the end of that order: addresses first, and within a kind this Mac's records before any actor's.
  4. Usual uploads only if nothing known is left, from the end of the actor order.

  A session left out counts as one whose bounds are not fully known, the stricter case; header bit 4 says some were left out, for room or because a root was given twice. Leaving out a known destination only makes it look new, the stricter side; header bit 2 says some were left out. A missing usual upload would loosen the upload signal (only its 10 MB part would apply), so header bit 3 says some were left out, and an actor with none in the table then counts as usually uploading nothing. So "all agents paused" compiles with 1,025 sessions, with 65,537 known destinations, and with more than 1,024 actors named only by history.
- **The suffix list not known.** If the public suffix list was refused or not read when the table was compiled, no domain can be shown not to be a public suffix. Then nothing is refused or left out for being one (§8.3), and the header's bit 1 is set. Every domain entry that lets a flow through (May reach, a rule that passes) is compiled as an exact host, and the decoder refuses a passing domain entry while the bit is set. One that notes, holds or stops stays a domain with bit 4 set, as does every category and service entry: a name under the domain, or under a class domain, then matches only unconfirmed. So a Stop still decides for every name under its domain, while a Note or a Hold there is only a floor: it can raise a verdict and never decides ahead of a later Stop. Only a Stop, or the exact name, decides. (Without this, a Hold rule on `co.uk` would have held `evil.co.uk` ahead of a Never entry for it, and an Always ask entry on `co.uk` would have held `anyone.co.uk` where On new says Stop.) A category or service entry that lets a flow through matches a class domain only as the exact name, its blocks as usual, and no score is lowered through a class. So a list that is not known never passes as "not a suffix", and for a policy that names no public suffix, no entry on a category, a service or a name matches more loosely than with the list known. A property test holds this over random knowledge bases and policies, with no history, grant or session, and with the score left out (no class lowers the score while bit 1 is set, §8.7). It is said of what entries match, not of a whole decision, which also reads the history and the grants: that is the evaluator's to settle (M3-02).

  What an entry on a category or a service does while the list is not known:

  | Entry | A name that is an own domain | A name under an own domain | A shared domain, or a name under one only |
  |---|---|---|---|
  | Never, a rule that stops | Stops | Stops | No match |
  | Always ask, a rule that holds | Holds | A floor: at least Hold, and a later Stop still stops | No match |
  | A rule that notes | Notes | A floor: at least Note | No match |
  | May reach, a rule that passes | Passes | No match, and evaluation goes on | No match |

  With the list known the middle column is as the first. The last column is the same in both states: a Never on a service stops no name that is only under its shared domains, since it would stop every customer under them.

### 8.3 What the compiler refuses

**The rule (M3-22): a compile that refuses, for any reason, must never cost the filter its pauses.** It is kept in three ways:

1. What is wrong with a policy is refused where the person saves it, before it is stored.
2. Nothing that comes later makes an admitted policy refuse. The most that any knowledge base and any registry can take of the table is set aside (§8.5), and an entry that a newer suffix list puts on a public suffix is left out of the table, not refused.
3. If a compile refuses all the same, or a stored policy is not admitted, the app puts the current pauses into the last table compiled for a stored policy (the backstop, below).

Every refusal is a `CompileRefusal`, which carries nothing of the names it was given.

**A policy is admitted before it is saved.** The public `compile` takes only an `AdmittedPolicy`, which is made from a `Policy` by one initializer that checks what the policy alone can show, in this order:

- **Its identifiers and scopes.** Two scopes, two rules or two grants with one identifier; two scopes for one actor and project, two default scopes included; a scope for a project whose owner is not an agent, since only an agent's sessions have a project.
- **Its pauses' shares.** More than 320 actors paused one by one (`tooManyPausedActors`), or pauses that cost the string pool more than their share (`pausesTooCostlyForTable`).
- **The shares of its scopes, rules and grants.** More records of a section than the policy's share (`tooManyInPolicy`), strings past its share of the pool (`policyTooCostlyForTable`), or more bytes in all (`policyTooLargeForTable`).

The refusals for a share say how much there would have been, and against which limit. To change the policy, the app changes a `Policy`, **admits it, compiles it, and only then stores it and sends the table**, so a refusal at either step changes nothing: neither what is stored nor the table in force. The one exception is an admitted pause whose compile refuses: it is stored, and the backstop carries it (§8.7). `AdmittedPolicy` is not `Codable`, so a policy read from storage or imported is admitted again. Admission reads no registry, no knowledge base and no clock: a grant that has expired counts until the app takes it out, so the app takes expired grants out before it shows that a policy is full.

**A public suffix as a domain.** A domain entry covers every name under it, and under a public suffix those names belong to people who have nothing to do with each other: `co.uk`, and also `github.io`, where a company's customers each get a name of their own (destinations.md §1.1, §3).

- **A new one is refused at save**, by `PolicyCompiler.admit(_:changedFrom:)`, which has the list: a May reach or Always ask entry, or a rule that passes, notes or holds (`domainIsPublicSuffix`). Every change the person makes goes through it. An entry is new unless the saved policy has the same entry in the same list of a scope of the same actor, or in a rule for the same subject with the same verdict. So an entry that became a suffix after it was saved never makes another change refused, a pause least of all.
- **One that is in the policy already never makes a compile refuse.** An entry that lets flows through is left out of the table, whether or not the app asked anything first; what decides in its place is never looser. An entry that notes, holds or stops stays in the table exactly as before, since without it a looser entry could decide.
- **The app tells the person** which entries are concerned: `PolicyCompiler.entriesOnPublicSuffixes(in:)` lists them, each with its place and whether it is still in force. That is how the person learns of it; it is not what keeps the table safe.
- **An entry that is left out is not narrowed to the exact host instead.** In a rule, the decoder refuses a table whose rule names a domain and holds a host, so the filter would refuse the whole table and every pause in it. And a rule rewritten to name the host would come before a Stop rule on the same domain (§2), so it would let through what the person stopped.
- A Never entry and a Stop rule may name a suffix: it can only narrow what passes, and is how a person stops a whole hosting suffix. An exact host on a suffix covers only itself and is accepted. A single label never gets this far: `DomainName` refuses it.
- While the suffix list is not known, nothing is refused, listed or left out for being a suffix; §8.2 says how domain entries are then held.
- Among a service's domains, a suffix is a fault of the knowledge base, which its reader refuses. A shared domain may be a private-section suffix, which is what shared domains are for, but not an ICANN-section one.

**The backstop.** `DecisionTable.replacingPauses(with:generation:)` gives a table with the current pauses in place of its own. It reads that table and the pauses alone, not the policy or a data file, so nothing wrong with those can stop it. If the pauses need the room, history and then sessions are left out in §8.2's order, which is the stricter side, and the header says so.

- **It starts from the last table compiled for a stored policy, not from the last one sent.** A change is admitted, compiled, stored and then sent. If the filter could not be reached at that moment, the last table sent lacks, for example, a Stop that the person saw saved, and a backstop must never be looser than what the person was told is in force. So the app keeps that table's bytes with the policy (§8.7).
- **What it refuses.** For a table made from an admitted policy, only pauses past their shares, which no admitted policy has. A table made by anything else may also have no room for the pauses (`tooManyRecords`, `tooLarge`).
- **`pausingAllAgents(generation:)` is the answer to any refusal of it**, and to a stored policy whose pauses cannot be read. It pauses every confirmed agent and bot in the same table and can refuse nothing: it changes one bit of the header. It pauses no app that the table did not pause.

**While the backstop is in force, what applies is the kept table's rules with today's pauses.** Every change is compiled before it is stored, so those are the rules of the policy that was stored with that table. What came later does not apply: a change whose compile was refused, which was not stored and which the person was told of; a newer registry, knowledge base or suffix list; and what was observed since. A grant still ends at its time. If the stored policy itself is no longer admitted, because something else wrote it or a version with larger shares did, it can differ from what applies. A view must say plainly which rules apply, and must not show the policy on the screen as the one in force.

**A pause sent without a table.** Architecture §9 also lists `setPaused`, which M3-14 may build: a pause that reaches the filter without waiting for a compile. It would not replace the backstop, because the filter takes its pauses from the next table it is given, and from its last table after a restart, so a table without them would undo the pause. If it is built, this is the rule:

- **It carries the whole current set of pauses, and replaces what the filter held; it never adds to it.** The set is every actor paused one by one, within the same shares, and whether all agents are paused. So one message always means one state, and the next message puts right one that was lost: no old pause stays behind. A table replaces the pauses the filter held in the same way.
- This takes the place of an earlier ruling on M3-22, that a pause travels both ways, in the table and in this call, and counts if either names it. With two sources that count, a pause the person had ended would stay in force until both had said so.
- It says which table's generation it follows, so an older call never undoes a newer table, and the table that comes after it holds the same pauses.

What else is refused:

- **The knowledge base**, where `DestinationClasses` is made: two services with one key; a domain or block listed twice, in one service or in two; a service with no domain, shared domain or block; more than 4 port ranges; more than 2,048 services. Where it is made from a knowledge base that was read: a service key or a domain the policy's own rules refuse (never left out), and a digest of fewer than 8 bytes for a file.
- **A table past a section's cap, or past 4 MiB** (`tooManyRecords`, `tooLarge`), without any session or history. It never happens to an admitted policy beside a knowledge base and a registry that their readers accepted, since the shares add up to no more than the caps (§8.5). Sessions and history never make the compiler refuse: what does not fit is left out, and a chain out of its form is held as not complete (§8.2).
- **A table it made that the decoder would refuse for what its lists mean**: a rule whose entries are not what its destination names, or a passing domain entry while the suffix list is not known. This never happens either: the compiler makes each rule's entries from its destination, and holds such an entry as a host.

Settings with a Note threshold above the Hold threshold, a zero hold time, or a timeout above its cap cannot reach the compiler: `PolicySettings` refuses them where it is made (M3-01), and the decoder refuses them again in a table. Bounds on the thresholds themselves come with the signals (§4).

### 8.4 How the filter reads it

`TableDecoder` reads the bytes as hostile, in the discipline of the strict reader for data files, and every check comes before the data it guards is read:

1. **The size,** at most 4 MiB, before anything is copied.
2. **The header:** the mark; the version, exactly 1 (an older or newer one is refused); the lengths; the checksum; every value (known codes and flags, zeros, settings that `PolicySettings` accepts).
3. **The directory, in full:** each section once and in order, with this version's record size, a count under its cap, a start right where the section before it ends, and an end inside the table, all in overflow-checked arithmetic; the last section ends the table.
4. **What the counts alone show,** before anything is allocated: no more services than classes, and no more actors or strings than records that could refer to one (the pool is walked once, without allocating, to count its strings). Only then is anything allocated, and never more than a section's count. The scopes and rules, which are small, are read before the entries, so the entry counts are checked before any entry is read.
5. **The records:** known codes and flags, zero padding, every reference in range and of the right kind, every string by its kind's rule (a name by the host-name rule again; in the written form where an entry, a grant or a class names it; a registrable domain of at least two labels), blocks, ports and grants by the model's own rules, every section and list in strictly ascending order, the entry counts adding up, each entry of its list's verdict and with the flags its verdict, its kind and the header call for, each rule's entries exactly what its destination names (one entry of the destination's kind, or the model provider's hosts, or none for connected services, all with one direction and port range), no passing domain entry while the suffix list is not known, each session's chain in its form, every string, actor and service used, and identifiers once each.
6. **Last,** encoding what was read must give the input bytes again.

It reads through a bounds-checked reader over the bytes, with no pointer and no recursion, and nothing it is given can make it trap. A refusal is a `TableRefusal` that names the rule and carries nothing from the bytes, so it can be logged in the clear, and the filter keeps its last good table (M3-15). The tests cut a valid table at every length, flip a bit at every byte (and again with the checksum made right), feed random bytes, and make random changes with the checksum made right, with `SIGHT_FUZZ_SEED` and `SIGHT_FUZZ_COUNT` for a longer run; nothing traps, and whatever is read encodes back to exactly its bytes. Each refusal has its own case.

**The loader** (M3-14, M3-15) takes a table only if its generation is higher than that of the table it holds, and keeps its last good table on any refusal. The app keeps the last generation it sent across its own restarts, and the connection tells the app the generation the filter holds, so the app can always go above it; otherwise a restarted app's tables, pauses included, would all be refused as older.

### 8.5 Measured

The stated large policy: 64 agents with 5 scopes each (a default and four projects) of 300 entries, every list starting from the Coding agent preset, names drawn from 6,000 shared among the agents; a knowledge base of 300 services with 6 domains each; 1,000 rules; 1,000 grants; 30,000 known destinations, of which 22,500 names, each under a registrable domain of its own, and 7,500 addresses. Measured on 11 December 2026 on one Mac (Apple silicon, release build, other work running), four runs of `TableCostTests` (`SIGHT_MEASURE=policy`, release build with `-enable-testing`):

| Measure | Measured |
|---|---|
| Encoded size | 2,711,474 bytes, 64 per cent of 4 MiB, nothing left out |
| By section | header and directory 260 bytes; strings 487,734; actors 804; services 8,400; classes 50,400; scopes 24,548; name entries 789,624; address entries 678,300; group entries 68,172; rules 64,000; grants 80,000; sessions 8,192; known names 270,000; known addresses 180,000; usual uploads 1,024; paused 16 |
| Compiling | 107 to 120 ms |
| Encoding | 7.0 to 7.6 ms |
| Decoding, every check and the re-encoding included | median of 11: 28.7 to 29.8 ms; 28.3 ms at fastest, 30.9 ms at slowest. Again for the pool as one run of bytes (M3-21, 16 December, with more load), ten runs of each in turn. Before: medians of 31.5 to 35.0 ms, 33.1 ms at the middle of the ten. After: 29.6 to 37.0 ms in eight runs, and 51.2 and 73.3 ms in two that other work slowed throughout (their encoding was twice as slow too); 31.8 ms at the middle of the ten |
| Decoding the costliest valid table (M3-21) | 3,286,183 bytes, a 1 MiB pool of 183,678 strings: at most 10.9 MB above the bytes while decoding, 4.2 MB held in 467 heap blocks (21.3 MB, and 17.2 MB in 184,142 blocks, before); medians of 11 in four runs, 31.8 to 46.5 ms, 36.3 ms at the middle (42.8 to 45.8 ms, 44.6 at the middle, before) |

The plan had estimated 1.3 MB; the difference is mostly the 16-byte address field of every address entry. Splitting the known destinations by kind saved 270 KB against one 24-byte record for all of them. A policy that does not fit on its own is refused; history that does not fit is left out (§8.2).

**Decoding hostile bytes.** Bytes are read whole, at most 4 MiB. The review's costliest input, a 1 MiB pool of 183,204 short keys that nothing refers to beside 3 MiB of address entries, is refused by the counts before any string is read, in 9 ms with a peak footprint of 10.4 MB, which is holding the input (it was 32.7 MB). The costliest input left passes the counts by having every string referred to. Built through the compiler, it is a valid table of 3,286,183 bytes whose 1 MiB pool holds 183,678 service keys of 1 to 4 bytes, referred to by 131,072 service entries in 437 project scopes and by 52,605 known services. While each string was an allocation of its own, decoding it took 21.3 MB above the footprint just before, with the bytes held, and the decoded table held 17.2 MB in 184,142 heap blocks.

**The pool as one run of bytes (M3-21).** A table holds its pool as `TablePool`: the bytes of every string in one array, with nothing between them, and one 4-byte word for each string that packs where its bytes start, its kind and its length. The decoder walks the pool once to count its strings before allocating anything, as before (§8.4, step 4), then reserves both arrays at their size and adds each string as it checks it. A string's bytes are copied once, from the input into the run; after that a string is read as a view of the run, never copied again. The encoder writes each string's kind and length from its word, not from the bytes read, so a word that reads another string gives other bytes and the decoder's last check refuses the table (`notCanonical`). The form did not change: the golden file, every refusal and their order are as before, and a comparison made once for this change, not kept as a test, gave the same answer before and after on 60,343 cut and changed tables (the fixture, a random table, and both ends of the costliest table's pool). The costliest table above now decodes **within 12 MB above its bytes** (10.9 MB measured) and the decoded table holds 4.2 MB. A valid table of 4 MiB (131,000 address entries, 30,000 group entries, 5,950 known names) is now the costlier of the two: 13.7 to 14.1 MB above its bytes while decoding, as before (14.0 MB), and 5.9 MB held (6.6 MB before), taken by its records, not its strings. A million reads of a string's kind, length and bytes take 7 to 9 ms and leave no heap block in use. Whether some other valid table costs the decoder more than these two is not shown: **Verify**, with M3-15's measurements in the filter.

How it was measured: `TableDecodeCostTests`, on 16 December 2026 on one Mac (Apple silicon, release build with `-enable-testing`, other work running). A first run (`SIGHT_MEASURE=policy`) compiles both tables, times their decoding and reads the heap a decoded table holds with `malloc_zone_statistics`; then each table's bytes are decoded once in a fresh process (`SIGHT_MEASURE=policy-memory`), three runs a table before and after, measured by the process's peak footprint above its footprint just before decoding, with the bytes already held (`proc_pid_rusage`, as `PcapngCostTests` measures). Those runs fail past the figures stated here: 12 MB while decoding and 6 MB held for the costliest table, 16 MB and 8 MB for the 4 MiB one, and 1,000 heap blocks held for either. The package's own tests, always run, check the shape instead of a figure: a decoded table holds no more arrays with 5,000 strings than with 10, and a string's bytes are a view of the pool's run.

**With the knowledge base's own reader (M3-22 part a)**, one run on 16 December 2026 in a release build (`SIGHT_MEASURE=policy`, `DestinationClassesCostTests`): the fullest file the schema lists by count, 2,048 services of 8 domains of 22 to 25 bytes (872 KB, read in 28 ms), becomes classes in 104 ms, and compiles with the stated large policy in 154 ms to 3,583,472 bytes (85 per cent of 4 MiB) with a pool of 902,436 bytes (86 per cent of 1 MiB).

**The string pool's budget (M3-22).** The pool holds 1 MiB for the whole table, and a pause must always reach the filter, so each input that puts strings into the pool gets a share of it, fixed in code and checked where that input is accepted, so that inputs which were each accepted fit together. Before any limit, the knowledge base file with the most pool bytes its reader accepted (101 services of 32 own and 8 shared domains of 253 bytes, 1,048,575 bytes) filled 1,025,471 bytes of the pool by itself. Each input is counted alone, with each of its own strings once (by kind and bytes, as the pool keeps them): as its bytes and two more, the string's kind and length. A string two inputs share is never taken off either count, since a later file that dropped it would then push an accepted input past its share; sharing only leaves more room, so the sum of the shares is a true bound. The shares (pool 1,048,576 bytes):

| Share | Bytes | Where it is checked |
|---|---|---|
| The knowledge base: each service's key, each category once, each domain and shared domain | 491,520 (480 KiB) | its reader, `DestinationRefusal.tooCostlyForTable` (destinations §6.1) |
| The registry: the key of each agent and bot, and each model host of any entry, once | 32,768 (32 KiB) | its reader, `RegistryRefusal.tooCostlyForTable` (actors-and-agents §3) |
| The Coding agent preset's three categories, which a registry default names | 49 | fixed, in code |
| The policy's scopes, rules and grants: each actor, category, service, domain and host they name, once | 425,984 (416 KiB) | `AdmittedPolicy`, where the app saves the policy, `CompileRefusal.policyTooCostlyForTable` (§8.3) |
| The policy's pauses: each paused agent's key, and each paused app's team and signing identifier, once | 32,768 (32 KiB) | the same, `CompileRefusal.pausesTooCostlyForTable` |
| Sessions and history | what is left: at least 65,487 when every input is at its share | never refused; left out in §8.2's order |

**What the policy's shares hold.** `TablePoolBudget` names every share. The policy's 416 KiB holds the review's 6,000 names of 68 bytes (420,015 bytes) with 5,969 to spare. An address, a block, anywhere, connected services and macOS name no string and cost nothing, and the hosts of an agent's own model provider are in the registry's share. The pauses' 32 KiB holds every agent and bot a registry can list, at the longest keys (256 of 66 bytes, 16,896 in all), and beside them 59 apps at the longest names (269 bytes each: a team of its own and a signing identifier of 255 bytes). With no agent paused, it holds 121 such apps. It does not hold 1,024 of them, the most the table's paused section may list, which would need 275,456 bytes. Pausing all agents is a bit of the header and names no string, so it is never refused for the pool. The two shares are apart, so a pause is never refused for the pool because the scopes, rules or grants are large. An actor that is paused and has a scope counts in both, so taking its scope out never makes the pauses too costly. The room in the pool is not the only limit: at most 320 actors are paused one by one, as the next part says.

The knowledge base's 480 KiB is the lowest round figure that still reads the plan's full file, 2,048 services of 8 domains of 22 to 25 bytes, which costs 461,156 bytes (30,364 to spare). The registry's 32 KiB holds a registry at its entry cap, 256 entries with keys of about 12 bytes and three model hosts of about 25 bytes each (about 24,000 bytes), with room. The stated large policy's own strings cost 153,369 bytes, which the policy's 416 KiB holds 2.8 times over. Each reader counts as it reads, and a test holds each count to what the compile adds to the pool, to the byte: the knowledge base's to what the adapter adds (`DestinationClassesPropertyTests`), and the registry's, for random registries of agents, bots and apps on every preset, to what compiling the registry adds beside the preset's 49 bytes (`RegistryTablePoolTests`). The policy's two counts are held the same way, for random policies, to what compiling the policy with an empty registry and no knowledge base puts into the pool (`PolicyTablePoolTests`). The bundled registry costs **20 bytes** (the keys of its two agents; its five apps' keys are not counted, and no entry lists a model host yet), and compiled with an empty policy puts 69 bytes into the pool, the preset's 49 with them. No knowledge base file is bundled.

For the largest knowledge base file the reader accepts in each shape that is worst for the pool, with the stated large policy and the fixture registry (`DestinationClassesLargeTests`, measured on 16 December 2026), the pool binds in every shape:

| Shape of the largest file | Knowledge base | With the stated large policy | Left for history |
|---|---|---|---|
| The fewest, longest names: 71 services of 40 domains of 170 bytes (508 KB file) | 491,520 | 644,922 | 403,654 |
| The most, shortest names: 16,384 domains of 27 bytes in 512 services (607 KB file) | 491,520 | 644,922 | 403,654 |
| The most services: 2,048 with keys of 64 bytes and 8 domains of 19 bytes (961 KB file) | 491,520 | 644,922 | 403,654 |

The largest file of 2,048 services of 8 domains with keys such as `service-1234` has names of at most 26 bytes (903 KB). The test requires at least 128 KiB (131,072 bytes) left for history in each shape; the least left is 403,654 (174,278 at the first part's 704 KiB). With a registry at exactly its share as well (8 agents on the Coding agent preset, seven of them with keys of 64 bytes and 16 model hosts of 253 bytes), the stated large policy and a knowledge base of the shortest names at its share take 677,608 bytes and leave 370,968 for history; the compile with the policy's sessions and history carries all 4 pauses with 969,276 bytes of pool (`DestinationClassesPoolShareTests`). History that does not fit in what is left is left out as §8.2 says.

The two cases the first part's review found are closed. Its registry of 58 agents with 16 model hosts of 240 bytes each (225,668 bytes of the pool) is refused by the registry's reader at its ninth entry; restated at the registry's share, as above, it compiles with every pause. Its policy of 6,000 Never domains of 68 bytes (420,015 bytes) compiles beside a knowledge base at 480 KiB with its pause, where at 704 KiB only 327,680 bytes were left and the compile was refused.

**Every share of the pool full at once** (`TablePoolBudgetTests`, 23 December 2026): a knowledge base, a registry, a policy and its pauses, each at its share to the byte and none naming a string another does, but for the preset's three categories, which the knowledge base lists too. The pool then holds exactly 983,040 bytes, the sum of the shares less those 49, and every pause is in the table. With the stated large policy's sessions and history as well, history is left out to fit and every pause is still there when the table is read back from its bytes. The tables take 1,090,312 to 1,873,076 bytes without history, for the three shapes above, each with a policy of the fewest, longest names and 122 apps paused, and with one of about 30,000 names of 12 bytes and 316 agents and apps paused.

**Every other section and the 4 MiB (M3-22).** The pool is one of fifteen sections, and the table as a whole has a limit too, so each of them is divided the same way (`TableBudget`). The readers of the knowledge base and of the registry bound what a file may hold; the most that any file they accept can take is set aside, whatever the files in use take, and the policy and its pauses get fixed shares of the rest. In records, but for the pool, which is in bytes:

| Section | Cap | Knowledge base | Registry | Policy | Pauses | Left |
|---|---|---|---|---|---|---|
| Strings (bytes) | 1,048,576 | 491,520 | 32,817 | 425,984 | 32,768 | 65,487 |
| Actors | 1,024 | 0 | 256 | 384 | 320 | 64 |
| Services | 2,048 | 2,048 | 0 | 0 | 0 | 0 |
| Classes | 65,536 | 16,384 | 0 | 0 | 0 | 49,152 |
| Scopes | 4,096 | 0 | 256 | 3,840 | 0 | 0 |
| Name entries | 131,072 | 0 | 4,096 | 126,976 | 0 | 0 |
| Address entries | 131,072 | 0 | 1,024 | 130,048 | 0 | 0 |
| Group entries | 131,072 | 0 | 768 | 130,304 | 0 | 0 |
| Rules, and grants, each | 4,096 | 0 | 0 | 4,096 | 0 | 0 |
| Paused | 1,024 | 0 | 0 | 0 | 320 | 704 |
| **Bytes in all** | 4,194,304 | 1,007,616 | 142,385 | 2,883,584 | 37,888 | 122,571 |

The bytes also leave 260 for the header and directory. Sessions and history have no share: they take what is left of the bytes, the pool and the actors, up to their sections' own caps. Admission counts none of them. The compile measures each history record as the table will hold it, a name kept as the exact host at all its bytes, so keeping more names that way (§8.2) leaves less history in a large table and never makes a compile refuse.

- **The policy's 2,883,584 bytes (2.75 MiB)** hold the stated large policy, which takes 1,919,653 of them, one and a half times. The records of every section do not fit in them together, so the bytes are checked apart (`policyTooLargeForTable`): a policy of addresses alone reaches its bytes at about 103,000 of them. What a policy takes is counted from the policy alone, as the most it can compile to with any data file: an agent's own model provider counts as 16 names, the most a registry entry may list, and an entry on a public suffix counts though it is left out. A property test holds the count to be never less than what compiling adds (`PolicyTableRecordsTests`).
- **At most 320 actors are paused one by one:** the 256 agents and bots a registry can list, and 64 more. The next is refused with the count and the limit (§7).
- **All of these figures, and the pool's two shares, may be raised from the first release and never lowered.** The same goes for how a policy is counted: what an entry, a scope, a rule, a grant or a pause costs must never grow, and admission must never become stricter, or a policy an older version admitted would be refused. "The services it is connected to" costs nothing only because it compiles to nothing. Whoever makes it name something must give those records and strings a share of their own, as the registry has for model hosts, and never count them as the policy's. Every raise comes out of what is left, 122,571 bytes and 65,487 of the pool, and so out of the sessions and history kept in the largest tables. A policy saved by a version with larger shares may not be admitted by an older one, which then uses the backstop (§8.3).
- **Blocks of addresses in a later knowledge-base schema count within the 16,384 domains a file may list**, so they need no room of their own: a block is a class of 28 bytes, as a domain is, and schema 1 has none.

**Every section at its share at once** (`TableBudgetTests`, 23 December 2026): the largest knowledge base, the largest registry, and a policy at its share of the actors, scopes, rules, grants, pool and bytes, with 320 actors paused. The table takes 4,071,684 bytes, exactly the sum of the shares less the 49 bytes that two inputs share, and with the stated large policy's sessions and history 4,188,628, with all 64 sessions kept and history left out to fit. Every pause is in the table read back from its bytes, for a policy of mostly names, of mostly entries that name nothing, and of mostly addresses. With more sessions, even those may not all fit: the 1,024 a table can list take 131,072 bytes, and 122,571 are left. An agent's session that is left out is held to the strictest of the agent's scopes (§8.2). That is the safe side, but the person will notice it.

**What a pause costs the app** (`PauseCostTests`, `SIGHT_MEASURE=policy`, release build, five runs on 23 December 2026 on one Mac with other work running, which slowed two of them; the range of the runs' medians of five):

| Step | The stated large policy | The largest admitted |
|---|---|---|
| Admitting a change, with the suffix list | 68 to 135 ms | 237 to 631 ms |
| Compiling | 165 to 414 ms | 574 to 1,384 ms |
| The backstop: the pauses into the last table | 107 to 230 ms | 378 to 831 ms |
| Pausing every agent in the last table | under 0.001 ms | under 0.001 ms |

So beside a very large policy, a pause can take the app a noticeable part of a second, or more, before anything is sent. The app does this work off the main thread, and does not show a pause as in force before the filter has the table (M3-14, M3-18).

### 8.6 The evaluator

The evaluator (M3-02) is a pure function of the table, the flow key, the signals and the moment it is asked: `(table, flowKey, signals, now) → decision`. It lives in `SightPolicy`, has no I/O, and is the single most heavily tested function in the product. `TableReference`, in the package's tests, reads a table from its records alone and evaluates it plainly; the evaluator's pull request reuses it as its reference.

### 8.7 What the next pull requests must take from the table

- **The compiler and the app (M3-14, M3-18):**
  - **Admit, compile, store (§8.3).** Every change to the policy, a pause included, goes through `PolicyCompiler.admit(_:changedFrom:)` and then through the compiler before it is stored; a refusal at either step changes nothing and is shown to the person, except that a pause is kept when only the compile refuses (the third point says how). When admission refuses a single pause, the pauses' share is full, and the view offers "Pause all agents", which is never refused and pauses no app (§7). A policy read from storage or imported goes through `AdmittedPolicy.init`. An answer to a hold that changes the policy (M3-03) goes the same way, and the hold is answered only once the changed policy is admitted, compiled, stored and sent.
  - **Work off the main thread, and never show a pause as in force before the filter has the table that carries it.** Beside a very large policy, admitting and compiling can take over a second (§8.5).
  - **Keep the bytes of the last table compiled for the stored policy** (M3-07 stores them, M3-14 sends from them), across a restart too. An admitted policy is not refused for room or for a newer data file (§8.5), so a compile that refuses is a fault. The app then sends that table with the current pauses (`replacingPauses(with:generation:)`, or `pausingAllAgents(generation:)` on any refusal of it), at a generation above that table's and above any sent since.
    - **Which bytes:** the whole table as `TableEncoder` wrote it, not the last one sent, which can lack a change the person saw saved (§8.3). They are stored in the same step as the policy they were compiled from, so that neither is ever there without the other, and a later compile of that policy replaces them. A backstop's own table need not be kept: these bytes and the current pauses give it again.
    - **The pauses are stored even when the compile refuses.** They are the one change that is, since the backstop can carry them without a compile. Otherwise the app's next start would bring back the pauses stored before.
    - **The bytes name what actors have reached.** So after an erase the app compiles again, and the new bytes take the old ones' place.
    - **They are read back as untrusted**, by `TableDecoder`. If the app does not have them, or they no longer decode, it sends nothing, and the filter keeps the table it has.
    - **A second version of the encoded form must deal with them.** The app and the filter read only their own version, so bytes kept in version 1 are of no use after an update to version 2.
  - **Say which policy is in force.** While the backstop is in force, that is the kept table's rules with today's pauses, and the view says so (§8.3). After an update, the app asks `entriesOnPublicSuffixes(in:)` and tells the person which entries are no longer in force. There the view offers Never, or exact hosts: turning a saved Allow on a suffix into Always ask, or a saved Note rule into Hold, is a new entry on a suffix and is refused, though it is stricter.
  - **History** takes what the pool, the actors and the bytes have left (§8.5): it is left out as §8.2 says, many exact hosts under one suffix compete for that room, and what is left out only makes a destination look new.
  - **While the suffix list is not known, an entry on a category or a service still works** (the table in §8.2). A Never on one stops its own domains and every name under them. Two things to know:
    - The names that are themselves own domains can be reached in this state, where before M3-22's last part no entry reached any: May reach on code hosting lets them through, and an Always ask on it holds them, ahead of an "On something new" that stops. That is what the person asked for, and what happens with the list known. No name under them is let through.
    - A knowledge base file that lists, as a service's own domain, a public suffix (`github.io`) or a domain above one (`amazonaws.com`) is refused while the list is known, and read while it is not. An entry that lets flows through then takes that domain as an exact host only. An Always ask holds that exact name ahead of a later Stop, as it does for any own domain, and a Never stops every name under it. No knowledge base file is bundled yet, and so no test on one exists. The first one (M2-09) brings a test that checks it against the bundled list, which will keep such a file out of a release.
  - **A Never on a service stops no name that is only under its shared domains**, with the list known or not (§8.2). The scope editor must say so.
- **Signals (M3-02, built: §4, `PolicyEvaluator+Signals.swift`; `TableReference+Signals.swift` reads the same plainly, and the two agree over random tables and flows):**
  - Look up `knownNames` per kind: a registrable-domain record covers the flow's name and every name under it, so walk up from the flow's name to it; an exact-host record covers only that name, and nothing walks up from one. A registrable domain that has a public suffix beneath it (`amazonaws.com`, with `s3.amazonaws.com` beneath it) would also cover a name under that suffix (`x.s3.amazonaws.com`), which the filter cannot tell without the suffix list. So the compiler stores the exact host (the exact-host kind) for such a name, since nothing walks up from an exact host (M3-20; the compiler asks the list `publicSuffix(beneath:)`, and a list that is not known gives the exact host too). `TableReference+Known.swift` states the walk, and the evaluator reads the records the same way. No registrable-domain record in `knownNames` covers a name whose registrable domain is another. Stop the walk at a shared class domain.
  - Newness and the −2 never go through a shared domain. While bit 1 is set (the suffix list is not known), only an exact host and an address count as reached, which is what §8.2 keeps then, and no class lowers a score, makes a destination recognized or excuses a port.
  - **Whoever first gives a service blocks of addresses** must leave out a range that holds customers' sites under their own domains, or not let it lower the score: a flow with no bound name to any site in that range would otherwise get the service's −2 (§4), and with it the case the third limit of §2 describes.
  - A name on a shared domain (`someone.pages.example`, where `pages.example` is shared) is kept as the exact host (§8.2), so the same page is not new the next time, while another customer's page and the provider's own names under that domain are. Two limits remain, both on the stricter side: a name beneath a page that was reached (`a.someone.pages.example`) is a record of its own and looks new once; and a customer's many pages each take a record, so they compete for the room history has and are left out in §8.2's order.
  - The history and the table must be made with the same knowledge base: a name the app keyed before its service was listed is read by the service afterwards, so it looks new once (M3-14).
  - A missing usual upload loosens (only the 10 MB part applies), so the compiler never leaves out `usualUpload` while a known destination could go instead; when header bit 3 says some were left out, an actor with none counts as usually uploading nothing.
- **Evaluator (M3-02):**
  - Category and service entries match *any* class domain the name is under, never only the longest; the longest is for scoring only. Matching by longest loosens a Never: file-drop on `example.net` must still stop `api.example.net` when a code host owns `api.example.net`.
  - Bit 4 (§8.2): a name under the entry's domain or a class domain matches only unconfirmed, so a Note or a Hold there is only a floor.
  - A session not in the table (left out at a cap, given twice with different sessions, or not yet pushed by the app, §8.2) counts as bounds not fully known. For its flows the evaluator does not fall back to the agent's default scope alone, which can be looser than the project's scope the session would have had: it applies the strictest of the agent's scopes, across all its projects, and a pause of that agent. The example in §8.2 is its first test: with a default scope of Trusted and a scope of Model only with On something new: Stop for project P, a session in P gets Stop when it is in the table, and must not get Pass when it is not.
  - Watch (§2, step 4) has two readings that differ where a narrower Pass, Note or Hold rule shadows a Stop rule, "skip any deciding rule that is not a Stop" (the Stop behind it applies) and "apply the rules in order and keep only a Stop" (the narrower rule decides, so nothing is stopped); neither is looser than the rules applied as in Guard, and the evaluator's pull request must pick one and say so.
- **The filter's loader (M3-14, M3-15):**
  - Read at most 4 MiB + 1 bytes, and decode off the flow path.
  - Budget, besides the bytes read, about 14 MB while a table is decoded and about 6 MB for each decoded table held, two while a table is swapped for another: the most measured, for a 4 MiB table of address entries (§8.5). **Verify** both points that follow. Whether another valid table costs more is not shown. And that hostile input which passes the counts costs no more than a valid table is reasoned, not measured: every allocation is sized by a count checked before it, so such input takes no more than a valid table with the same counts. Of that input one shape was measured since M3-21, a 1 MiB pool whose every string is referred to, which takes 10.9 MB to decode and holds 4.2 MB.
  - The generation per §8.1 and §8.4.
  - A version 1 reader refuses version 2 (`newerVersion`) and keeps its last table. So the connection between app and filter must carry the version the filter reads, and the app must send a table in that version: otherwise, after an update, every change, pauses included, is refused until the extension is replaced.

## 9. Review queue

- **What is queued:** a Note, every hold that ended by an answer or by its default, and a stop Sight made from a setting (Lockdown outside the scope, a scope's setting for something new). A stop by the person's own command (a pause, a Never entry, a Stop rule) goes to history: there is nothing to decide.
- **What an item of a hold offers** (`ReviewItem`, M3-03): the other choice, for next time. If the flows were stopped, or the next one will be held again: Add to scope, Allow for this session, Allow for one hour (`../decisions.md` #51 d). If they went through: Stop. Only what would change the next answer is offered. A hold from the person's own rule offers no scope change, since rules are read before scopes. An item about a program the policy cannot name, or about a browser, offers nothing.
- The retries that Keep stopped covers (§6) are counted on its item and make none of their own.
- Notes are grouped by actor and by destination, so "Claude Code reached 2 new services" is one card.
- Batch actions: Add to scope (for the actor and project), Allow for this session, Stop these (adds to Never).
- Every action has Undo until the queue view is left.
- Items expire from the queue into history seven days after they were first seen, without being decided, and at most 1,000 wait, so the queue cannot grow without bound (`../decisions.md` #50).

## 10. Tests

- **Table tests** for the evaluator: every row of §2 and every preset, including precedence ties.
- **Replay tests:** recorded flow logs from real agent sessions run through the evaluator, asserting the count of Holds and Notes stays inside the targets. These are the regression suite for threshold changes.
- **Property tests:** the same input always yields the same verdict; adding an allow entry never turns a Pass into a Stop; Watch never holds, and stops only for a pause or a Stop rule (`../decisions.md` #51).
- **Integration** (test Mac): hold then allow, hold then timeout, pause during an upload, filter restart with holds pending.

## 11. Open questions

1. **What binds a hold: settled (M3-03).** The burst grouper keys a held line by the actor and its session, the destination and the hold, so it assumes that while a connection is held its destination naming and its subject do not change, and that one `HoldID` has one actor, one session and one destination key. The hold lifecycle holds to both (§6, `HoldKey`), and a seeded test joins flows of few actors to few destinations and finds one of each to a hold. Sessions of one agent share a prompt, never a hold. The filter's part, that a held flow keeps the name and the actor it was held with, is M3-17's to build.
2. **What binds a session that is not in the table (M3-02).** §8.2 states the rule the evaluator follows: the strictest of the agent's scopes across all its projects, and every pause of that agent. That rule is binding on the evaluator's pull request. Still open: how soon the app must push a new session so that its first flows do not meet the stricter case, which a per-project scope needs as well (M3-02); the table reads the same for a session left out and one not yet pushed.
3. **Which reading of Watch (M3-02).** §8.7 states the two, which differ only where a narrower Pass, Note or Hold rule shadows a Stop rule. The evaluator's pull request picks one and states it here.
