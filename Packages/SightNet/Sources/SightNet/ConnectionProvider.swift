// SPDX-License-Identifier: Apache-2.0

/// A source of connections: the sampling provider, the content filter's client, or demo fixtures.
///
/// Everything above the seam reads connections through this protocol and does not know which provider is
/// running. An actor, a class fed by callbacks from another process, and a plain value can all conform.
///
/// Every stream that `events()` returns keeps the contract below. `ConnectionStreamAudit` checks it, and every
/// provider's tests run its streams through that audit (`docs/engineering/architecture.md` §16.2).
///
/// **Time.** A provider stamps every event from a clock that cannot go back: a base, the wall-clock time read once
/// when the provider object starts and shared by both seams of one object, plus the time elapsed since then on
/// `ContinuousClock`, the monotonic clock that counts through sleep (on this platform the clock store.md §7 names, so
/// stream time and store time advance together). It never reads the wall clock again, so a wall clock set back or
/// forward does not move a stream; the store maps stream time to its own (M2-07). Outside an opening and a resync, the
/// moments a stream reports never go back. An `appeared` or `updated` reports its record's `lastSeen`, an `ended` its
/// end time, a `lookedAt` its moment, and a gap its start and then its end; an `updated` whose record is not sighted
/// reports none of its own, though its `lastSeen` raises the floor for what follows (below). A reader applies events
/// in stream order and never sorts them by moment.
///
/// **Sighted.** A provider that looks at intervals says in every record whether its looks still see the connection
/// (`sighted`); a provider with exact times leaves it `nil`. It is true on an `appeared` outside an opening or a
/// resync. It turns false at the look that could not tell, every process known to hold the connection's socket being
/// one that look did not read whole, and true again at the look that sees the connection again. A round of a fork
/// watch, which reads only a few processes, may make it true and never false. A change of `sighted` is a fact that
/// changed, sent as `updated`; a sighting alone is not. An opening and a resync restate it as it stands. While a
/// connection is not sighted, its `lastSeen` is its last real sighting and does not move, so the `updated` that says
/// it is no longer sighted can carry a moment earlier than moments the stream has already reported: an `updated`
/// whose record is not sighted is not held to the time rule, though its `lastSeen` still never goes back and still
/// raises the floor for later events. An open, sighted connection's last sighting is the later of its record's
/// `lastSeen` and the latest look the reader has been told of in its stream (`lookedAt`): a round can admit a
/// connection, or see one again, after the latest look.
///
/// **Looks.** A provider that looks at intervals (`interval` is not `nil`) stamps every event of one look with that
/// look's one time, the moment the look began, but for the `updated` that says a connection is no longer sighted,
/// which carries the connection's last real sighting. After a look's events it sends `lookedAt` with that moment:
/// one event a look for each subscriber, never one a connection, so not a heartbeat (decision #52 (a) stands).
/// Nothing of that look follows it. A failed look and a round of a fork watch send none. A reader moves the latest
/// look it knows of by this event alone, never by `ProviderCapabilities.latestLook`, so it is never ahead of the
/// events it has taken. A subscription to such a provider begins at a look, never in the middle of one.
///
/// **The opening.** A stream starts with `appeared` for everything the provider holds open (a record waiting over
/// the limit is not open), each as it stands: with the `firstSeen` it was first given and its own last sighting. An
/// opening, like a resync, restates what is known, and ends with the same marker, `resynchronized`. A record the
/// latest completed look read carries that look's time; one it did not read (its key could not be read, a list cut at
/// its cap left it out, or its process's sockets were not read whole) keeps its older sighting. A provider with exact
/// times gives each record its own last sighting. For a provider that looks at intervals the opening is its latest
/// completed look, sent at once and not held for the next look, with that look's `lookedAt` as its last event before
/// the marker; a resync ends the same way. An opening lists a process after every ancestor of it
/// that it also lists, whatever their moments: ancestor order, not time order. Every event after the marker reports a
/// moment no earlier than the latest the opening carried. "One moment" is a rule for a look, never for an opening or
/// a resync. A subscriber that joins late gets no earlier history; the store holds that (M2-07).
///
/// **One life per identifier.** A connection is reported `appeared`, then `updated` each time a fact other than
/// `lastSeen` changes (`sighted` among them) and never only to say it is still open, then `ended` once, with its final
/// record. Nothing is reported for it before it appeared or after it ended, and its identifier is never used again.
/// In every record `firstSeen` ≤ `lastSeen` ≤ its end; `lastSeen` never moves back; and `firstSeen`,
/// `firstSeenIsStart`, `source`, `process`, `transport` and `direction` stay as first reported: a connection's
/// direction is fixed at first sight, and its `process` is the process that opened or accepted it, even after that
/// process lets go of a socket another process still holds, as after a fork: the connection continues, under the same
/// identifier. A connection of a process the provider can no longer read stays open, its facts ageing and no longer
/// sighted (`sighted`), until the look that finds it or its process gone ends it, not exactly. A process counts as
/// refused when any read of its sockets at a look was refused or is not supported, even if others were read: the
/// look then uses nothing of it, reporting none of its new
/// connections and ending none of its open ones, since what it could not read may be a connection still open or the
/// listener that tells a connection's direction. A process read only up to a cap is kept the same way but not counted
/// as refused. No event says so but its open connections' own, which are no longer sighted: when looks stopped at that
/// cap is in what the provider says of itself, beside the stream. A process whose owner could not be read, and one that
/// has left the scope while it holds connections the stream reported (as after an exec into a program that runs as
/// another account), are kept the same way and counted in `unreadableProcesses`.
///
/// **Honest records.** Every record names this provider and passes `ProviderCapabilities.contradictions(in:)`.
///
/// **A limit on what is open.** A stream holds at most `ProviderStream.openRecordLimit` open connections.
/// Over the limit, a record waits. While a stream holds `ProviderStream.openRecordLimit` open records, a record
/// that would be new is not reported. It is reported later, as `appeared`, if it is still open when one that was
/// reported has ended: for a provider that looks at intervals, at the look after the one that reports the end, since a
/// look admits only into the room left after the look before it; at once for one with exact times; oldest first by
/// first sighting; stamped with the moment it is admitted, which is its `lastSeen`. A record that
/// ended while it waited is never reported, open or ended. The count over the limit is how many are open and not
/// reported at the latest look (now, for a provider with exact times): a present figure, not a running total.
/// For connections that count is `ProviderCapabilities.connectionsOverLimit`.
///
/// **Gaps.** A gap is sent once observing has resumed, so its end is exact. A gap with any reason but
/// `subscriberFellBehind` says the provider itself lost the span, as when a look overran or the filter's journal
/// overflowed: the stream simply continues, and what was open before it stays open. For a provider that looks at
/// intervals, such a gap runs from the time of the last look that completed to the time of the look that follows the
/// lost span. A look that hit a cap but sent its events counts as completed: the gap starts at the time of the last
/// look whose events were sent, capped or not. No gap starts before the end of the gap before it.
///
/// **Falling behind.** A subscriber holds at most `ProviderStream.bufferLimit` events it has not read. "Delivered"
/// means returned to the subscriber from the stream (a provider holds the buffer itself, as a stream made with
/// `AsyncStream(unfolding:)` lets it). When the buffer is full, everything not yet delivered is discarded, never the
/// oldest alone. The gap and the resync below are produced when the subscriber next asks, so they always fit:
/// 1. A gap with the reason `subscriberFellBehind`, from the moment of the last event it was given (or the stream's
///    start) to the moment the resync describes. It covers the provider's own gaps inside the lost span: that is
///    intended, since it is what that subscriber knows.
/// 2. The resync: `appeared` for every connection open at that moment, as it stands then, which reads as an update;
///    and `ended` with the final record of a connection the subscriber held that closed in the lost span; and, from
///    a provider that looks at intervals, the latest look restated last (`lookedAt`). Nothing else. The provider
///    first decides what fits: every open connection, then final records while the resync stays within
///    `ProviderStream.openRecordLimit` records in all. A restated record carries what is known, so the moments the
///    resync reports may come before the gap's end, never after it.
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
