// SPDX-License-Identifier: Apache-2.0

import SightCore

/// A source of processes: the sampling scanner, Endpoint Security later, or demo fixtures.
///
/// Everything above the seam reads processes through this protocol and does not know which provider is
/// running. An actor, a class fed by callbacks from another process, and a plain value can all conform.
///
/// Every stream that `events()` returns keeps this contract, which `ProcessStreamAudit` checks
/// (`docs/engineering/architecture.md` §16.2):
///
/// - It starts with `appeared` for every process the provider knows to be running, each with the `firstSeen` the
///   provider first gave it. A subscriber that joins late gets no earlier history.
/// - A process is reported `appeared`, then `changed` each time one of its facts changes and never only to say it
///   is still running, then `exited` once, with its final record. Nothing is reported for it before it appeared or
///   after it exited. A pid is reported for a new process only after the process that held it has exited.
/// - Each record has `firstSeen` ≤ `lastSeen` ≤ its exit, and `lastSeen` never moves back. `firstSeen`, `source`
///   and `parent` stay as the process was first reported.
/// - Within one look, whose events report the same moment, a process's event comes before the events of its
///   descendants. So a `changed` for an `exec` comes before the children reported after it, and the lineage
///   resolver can resolve a process before its descendants.
/// - Every record names this provider and agrees with its capabilities (`ProcessCapabilities.contradictions`).
/// - A gap is sent once observing has resumed, so its end is exact. Nothing before it in the stream reports a
///   moment after it began, nothing after it a moment before it ended, and gaps do not overlap.
/// - A subscriber that falls more than `ProviderStream.bufferLimit` events behind gets a `fellBehind` gap over what
///   it lost, then `appeared` again for every process still running, which it reads as a change. A process running
///   before that gap and not reported again exited inside it.
public protocol ProcessProvider: Sendable {
    /// What this provider can tell right now. It can be less than the provider's planned table.
    func capabilities() async -> ProcessCapabilities

    /// A new stream of what the provider sees. It starts with every process the provider knows to be
    /// running, then reports changes. It does not fail: a provider that cannot observe reports a gap.
    func events() -> AsyncStream<ProcessEvent>

    /// Tells the provider what matters most right now: a sampling provider looks more often while someone is
    /// watching, and watches the focus processes for children. A provider that is told about every process as it
    /// happens can ignore it.
    func setAttention(_ attention: Attention) async
}
