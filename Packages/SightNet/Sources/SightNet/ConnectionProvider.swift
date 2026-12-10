// SPDX-License-Identifier: Apache-2.0

/// A source of connections: the sampling provider, the content filter's client, or demo fixtures.
///
/// Everything above the seam reads connections through this protocol and does not know which provider is
/// running. An actor, a class fed by callbacks from another process, and a plain value can all conform.
///
/// Every stream that `events()` returns keeps this contract, which `ConnectionStreamAudit` checks
/// (`docs/engineering/architecture.md` §16.2):
///
/// - It starts with `appeared` for every connection the provider knows to be open, each with the `firstSeen` the
///   provider first gave it. A subscriber that joins late gets no earlier history.
/// - A connection is reported `appeared`, then `updated` each time one of its facts changes and never only to say
///   it is still open, then `ended` once, with its final record. Nothing is reported for it before it appeared or
///   after it ended, and its identifier is never used again.
/// - Each record has `firstSeen` ≤ `lastSeen` ≤ its end, and `lastSeen` never moves back. `firstSeen`,
///   `firstSeenIsStart`, `source`, `process` and `transport` stay as the connection was first reported.
/// - Every record names this provider and agrees with its capabilities (`ProviderCapabilities.contradictions(in:)`).
/// - A gap is sent once observing has resumed, so its end is exact. Nothing before it in the stream reports a
///   moment after it began, nothing after it a moment before it ended, and gaps do not overlap.
/// - A subscriber that falls more than `ProviderStream.bufferLimit` events behind gets a `fellBehind` gap over what
///   it lost, then `appeared` again for every connection still open, which it reads as an update. A connection
///   open before that gap and not reported again ended inside it.
public protocol ConnectionProvider: Sendable {
    /// What this provider can tell right now. It can be less than the provider's planned table.
    func capabilities() async -> ProviderCapabilities

    /// A new stream of what the provider sees. It starts with every connection the provider knows to be
    /// open, then reports changes. It does not fail: a provider that cannot observe reports a gap.
    func events() -> AsyncStream<ConnectionEvent>

    /// Tells the provider what matters most right now. A provider that is told about every connection as it
    /// happens can ignore it.
    func setAttention(_ attention: Attention) async
}
