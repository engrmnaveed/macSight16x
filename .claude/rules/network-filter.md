---
paths:
  - "Extensions/NetworkFilter/**"
  - "Packages/SightPolicy/**"
  - "Packages/SightActors/**"
  - "Packages/SightNet/**"
  - "Packages/SightIPC/**"
  - "Scripts/spikes/s1-filter/**"
---

# Network filter and policy code

Read `docs/engineering/architecture.md` §5 and `docs/engineering/policy-engine.md` before changing anything here.

- A content filter fails closed. A crash drops connections and a hang stalls them. Treat every line in the filter as code that can take the network down.
- `handleNewFlow` is synchronous: no awaits, no file or database access, no XPC round trip, no unbounded loops, no allocation beyond small values. Target under 1 ms for cached decisions.
- No third-party packages in the filter target. Only `SightCore`, `SightIPC`, `SightActors` (Core), `SightNet`, `SightPolicy`.
- With `SIGHT_WATCH_ONLY=1` the filter must be unable to return drop or pause. Enforce this at compile time, not with a runtime flag.
- The policy evaluator is a pure function of the decision table, the flow key and the signals. No clocks, no globals, no I/O. Every branch has a table test.
- A signal that cannot be evaluated contributes nothing. Never infer an actor or a destination name; record "unattributed" or "name hidden".
- Caches are bounded. The journal is bounded and counts what it drops.
- Parsers (DNS, TLS ClientHello) are bounds-checked and have fuzz targets. No unchecked pointer arithmetic.
- XPC: verify the peer's team ID and signing identifier before the first message. Version every payload.
- Never install, activate, load or run this extension on the development machine: build only (`CLAUDE.md` hard rule 1). Ask the human to run it on the test Mac.
