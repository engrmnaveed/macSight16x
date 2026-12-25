// SPDX-License-Identifier: Apache-2.0

import SightCore

/// A source of processes: the sampling scanner, Endpoint Security later, or demo fixtures.
///
/// Everything above the seam reads processes through this protocol and does not know which provider is
/// running. An actor, a class fed by callbacks from another process, and a plain value can all conform.
///
/// Every stream that `events()` returns keeps the contract below. `ProcessStreamAudit` checks it, and every
/// provider's tests run its streams through that audit (`docs/engineering/architecture.md` §16.2).
///
/// **Time.** A provider stamps every event from a clock that cannot go back: a base, the wall-clock time read once
/// when the provider object starts and shared by both seams of one object, plus the time elapsed since then on
/// `ContinuousClock`, the monotonic clock that counts through sleep (on this platform the clock store.md §7 names, so
/// stream time and store time advance together). It never reads the wall clock again, so a wall clock set back or
/// forward does not move a stream; the store maps stream time to its own (M2-07). Outside an opening and a resync, the
/// moments a stream reports never go back. An `appeared` or `changed` reports its record's `lastSeen`, an `exited` its
/// exit time, and a gap its start and then its end. A process's start time, in its `ProcessKey`, is the kernel's
/// wall-clock value: it identifies the process and is never compared with stream time.
///
/// **Looks.** A provider that looks at intervals (`ProcessCapabilities.interval` is not `nil`) stamps every event of
/// one look with that look's one time, the moment the look began, exits included. A subscription to such a provider
/// begins at a look, never in the middle of one. Within a look, a process's event comes before the events of its
/// descendants: the `changed` of an `exec` before the children it started, and a parent's exit before its
/// children's. A consumer that applies a look in order so always has a process's own news for that look before it
/// handles its descendants, and the lineage resolver can resolve a process before them (decision #39 (e)). A
/// provider with exact times (`interval` is `nil`) has no looks: outside an opening or a resync, its events that
/// share a moment are not ordered by ancestry.
///
/// **The opening.** A stream starts with `appeared` for everything the provider holds open (a record waiting over
/// the limit is not open), each as it stands: with the `firstSeen` it was first given and its own last sighting. An
/// opening, like a resync, restates what is known, and ends with the same marker, `resynchronized`. A record the
/// latest completed look read carries that look's time; one it did not read (its key could not be read, a list cut at
/// its cap left it out, or its process's sockets were not read whole) keeps its older sighting. A provider with exact
/// times gives each record its own last sighting. For a provider that looks at intervals the opening is its latest
/// completed look, sent at once and not held for the next look. An opening lists a process after every ancestor of it
/// that it also lists, whatever their moments: ancestor order, not time order. Every event after the marker reports a
/// moment no earlier than the latest the opening carried. "One moment" is a rule for a look, never for an opening or
/// a resync. A subscriber that joins late gets no earlier history; the store holds that (M2-07).
///
/// **One life per key.** A process is reported `appeared`, then `changed` each time a fact other than `lastSeen`
/// changes and never only to say it is still running, then `exited` once, with its final record. Nothing is reported
/// for it before it appeared or after it exited. A pid is reported for a new process only after the process that
/// held it has exited. In every record `firstSeen` ≤ `lastSeen` ≤ its exit; `lastSeen` never moves back; and
/// `firstSeen`, `source` and `parent` stay as first reported.
///
/// **Honest records.** Every record names this provider and passes
/// `ProcessCapabilities.contradictions(in:ownedByPerson:)`.
///
/// **A limit on what is running.** A stream holds at most `ProviderStream.openRecordLimit` running processes.
/// Over the limit, a record waits. While a stream holds `ProviderStream.openRecordLimit` open records, a record
/// that would be new is not reported. It is reported later, as `appeared`, if it is still open when one that was
/// reported has ended: for a provider that looks at intervals, at the look after the one that reports the end, since a
/// look admits only into the room left after the look before it; at once for one with exact times; oldest first by
/// first sighting; stamped with the moment it is admitted, which is its `lastSeen`. A record that
/// ended while it waited is never reported, open or ended. The count over the limit is how many are open and not
/// reported at the latest look (now, for a provider with exact times): a present figure, not a running total.
/// For processes that count is `ProcessCapabilities.processesOverLimit`.
///
/// **Gaps.** A gap is sent once observing has resumed, so its end is exact. A gap with any reason but
/// `subscriberFellBehind` says the provider itself lost the span, as when a look overran: the stream simply
/// continues, and what was running before it is still running. For a provider that looks at intervals, such a gap
/// runs from the time of the last look that completed to the time of the look that follows the lost span. A look that
/// hit a cap but sent its events counts as completed: the gap starts at the time of the last look whose events were
/// sent, capped or not. No gap starts before the end of the gap before it.
///
/// **Falling behind.** A subscriber holds at most `ProviderStream.bufferLimit` events it has not read. "Delivered"
/// means returned to the subscriber from the stream (a provider holds the buffer itself, as a stream made with
/// `AsyncStream(unfolding:)` lets it). When the buffer is full, everything not yet delivered is discarded, never the
/// oldest alone. The gap and the resync below are produced when the subscriber next asks, so they always fit:
/// 1. A gap with the reason `subscriberFellBehind`, from the moment of the last event it was given (or the stream's
///    start) to the moment the resync describes. It covers the provider's own gaps inside the lost span: that is
///    intended, since it is what that subscriber knows.
/// 2. The resync: `appeared` for every process running at that moment, as it stands then, which reads as a change;
///    and `exited` with the final record of a process the subscriber held that exited in the lost span. Nothing
///    else. The provider first decides what fits: every running process, then final records while the resync stays
///    within `ProviderStream.openRecordLimit` records in all. Then it sends all of it in ancestor order, exits and
///    reports together, for every provider: a parent's exit before its child's report. A restated record carries
///    what is known, so the moments the resync reports may come before the gap's end, never after it.
/// 3. `resynchronized`, the marker that ends the resync, and right after it that the first pass is over, if it is.
///
/// A process the subscriber held as running before that gap that the resync neither reported again nor ended exited
/// inside the gap: its exit time is not known more exactly than the gap. A subscriber that falls behind again during
/// a resync voids it: a new gap, from the end of the one before, and a new resync from the beginning. Only a resync
/// that reaches its marker counts.
///
/// **The first pass over the signatures.** An agent is known by its signature, which a provider may read only after it
/// has reported the process. `firstPassEnded` says that nothing more is to come of that kind for any process the
/// provider found running when it began to observe: each is gone, has no path to ask by, has a signature the stream has
/// reported, or runs a program whose signature could not be read.
/// - It is told once in a stream, never inside an opening or a resync, with the moment of the look that reports the
///   last of them and after every other event of that look.
/// - A stream that starts once it is over tells it right after the opening's marker, and so does one of a provider that
///   has every signature from the start.
/// - A stream that told it tells it again right after the marker of each resync that follows, and one that lost it by
///   falling behind is told there. Nothing comes between but the gap of another resync. A provider that restates it
///   keeps one place of a subscriber's buffer for it, and so holds one open record fewer than
///   `ProviderStream.openRecordLimit`.
/// - A provider that cannot tell never sends it, and a check that never returns holds it back for good.
///
/// Nothing orders this stream against the connection stream: a consumer joins the two on `ProcessKey`.
public protocol ProcessProvider: Sendable {
    /// What this provider can tell right now. It can be less than the provider's planned table.
    func capabilities() async -> ProcessCapabilities

    /// A new stream of what the provider sees, under the contract above. It does not fail: a provider that cannot
    /// observe reports a gap.
    func events() -> AsyncStream<ProcessEvent>

    /// Tells the provider what matters most for processes right now: a sampling provider looks more often while
    /// someone is watching, and watches the focus processes for children. It takes effect from the provider's next
    /// look, never in the middle of one, and so does the interval its capabilities report. A provider that also
    /// serves the connection seam keeps what each seam asked for and looks at the two combined
    /// (`Attention.combined(with:)`), so one caller cannot lower what the other asked for. A provider that is told
    /// about every process as it happens can ignore it.
    func setProcessAttention(_ attention: Attention) async
}
