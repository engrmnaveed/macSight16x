// SPDX-License-Identifier: Apache-2.0

/// A source of connections: the sampling provider, the content filter's client, or demo fixtures.
///
/// Everything above the seam reads connections through this protocol and does not know which provider is
/// running. An actor, a class fed by callbacks from another process, and a plain value can all conform.
///
/// Every stream that `events()` returns keeps the contract below. `ConnectionStreamAudit` checks it, and every
/// provider's tests run its streams through that audit (`docs/engineering/architecture.md` §16.2).
///
/// **Time.** A provider stamps every event from a clock that cannot go back: the wall-clock time when the provider
/// started, plus the time elapsed since then on the monotonic clock that counts through sleep. It never reads the
/// wall clock again, so a wall clock set back or forward does not move a stream; the store maps stream time to its
/// own (M2-07). Outside a resync, the moments a stream reports never go back. An `appeared` or `updated` reports its
/// record's `lastSeen`, an `ended` its end time, and a gap its start and then its end. A provider that looks at
/// intervals (`interval` is not `nil`) stamps every event of one look with that look's one time.
///
/// **The opening.** A stream starts with `appeared` for every connection the provider holds open, each with the
/// `firstSeen` it was first given, in order of the moments they report. A subscriber that joins late gets no earlier
/// history.
///
/// **One life per identifier.** A connection is reported `appeared`, then `updated` each time a fact other than
/// `lastSeen` changes and never only to say it is still open, then `ended` once, with its final record. Nothing is
/// reported for it before it appeared or after it ended, and its identifier is never used again. In every record
/// `firstSeen` ≤ `lastSeen` ≤ its end; `lastSeen` never moves back; and `firstSeen`, `firstSeenIsStart`, `source`,
/// `process` and `transport` stay as first reported. A connection of a process the provider can no longer read
/// stays open, its facts ageing, until the look that finds it or its process gone ends it, not exactly.
///
/// **Honest records.** Every record names this provider and passes `ProviderCapabilities.contradictions(in:)`.
///
/// **A limit on what is open.** A stream holds at most `ProviderStream.openRecordLimit` open connections. A provider
/// that holds more reports no new one until one it reported ends, counts the rest in
/// `ProviderCapabilities.connectionsOverLimit`, and never reports them, open or ended.
///
/// **Gaps.** A gap is sent once observing has resumed, so its end is exact. A gap with any reason but
/// `subscriberFellBehind` says the provider itself lost the span, as when a look overran or the filter's journal
/// overflowed: the stream simply continues, and what was open before it stays open.
///
/// **Falling behind.** A subscriber holds at most `ProviderStream.bufferLimit` events it has not read. When its
/// buffer is full, everything not yet delivered to it is discarded, never the oldest alone, and it then receives:
/// 1. A gap with the reason `subscriberFellBehind`, from the moment of the last event it was given (or the stream's
///    start) to the moment the resync describes.
/// 2. The resync: `appeared` for every connection open at that moment, as it stands then, which reads as an
///    update; and, while room is left, `ended` with the final record of a connection the subscriber held that
///    closed in the lost span. Nothing else. Its records restate what is known, so the moments they report may come
///    before the gap's end, never after it. It carries at most `ProviderStream.openRecordLimit` records in all, so
///    the gap, the resync and the marker fit one buffer.
/// 3. `resynchronized`, the marker that ends the resync.
///
/// A connection the subscriber held open before that gap that the resync neither reported again nor ended ended
/// inside the gap: its end time is not known more exactly than the gap, and its final counts are not known. A
/// subscriber that falls behind again during a resync voids it: a new gap, from the end of the one before, and a new
/// resync from the beginning. Only a resync that reaches its marker counts.
///
/// Nothing orders this stream against the process stream: a consumer joins the two on `ProcessKey`.
public protocol ConnectionProvider: Sendable {
    /// What this provider can tell right now. It can be less than the provider's planned table.
    func capabilities() async -> ProviderCapabilities

    /// A new stream of what the provider sees, under the contract above. It does not fail: a provider that cannot
    /// observe reports a gap.
    func events() -> AsyncStream<ConnectionEvent>

    /// Tells the provider what matters most for connections right now. It takes effect from the provider's next
    /// look, never in the middle of one, and so does the interval its capabilities report. A provider that also
    /// serves the process seam keeps what each seam asked for and looks at the two combined
    /// (`Attention.combined(with:)`), so one caller cannot lower what the other asked for. A provider that is told
    /// about every connection as it happens can ignore it.
    func setConnectionAttention(_ attention: Attention) async
}
