// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsCore
import SightCore

public extension SessionEngine {
    /// Tells the engine that the next events are a new stream's, from its opening on, as when its owner subscribes to
    /// the provider again, after a gap of `reason`. The new stream comes from the same provider, on the same clock; a
    /// stream from another one needs a new engine.
    ///
    /// The opening is held, and read as a resync after a gap from the latest moment the engine had to the moment
    /// observing is known to have resumed: what it restates is resolved as news of that moment, and a process running
    /// before that it leaves out exited inside the gap. When observing resumed is known:
    /// - from a provider that looks at intervals (`startsAreExact` false), whose opening is its latest look, at the
    ///   opening's marker: the latest moment the opening carries is now;
    /// - from a provider with exact times, whose records carry their own last sightings, and from an opening with no
    ///   records, at the new stream's first event after the marker, of any kind, whose moment ends the gap: for a gap,
    ///   its end, since a gap is sent once observing has resumed and its start can come before the subscription. The
    ///   opening is read then, before that event is applied.
    ///
    /// Until it is read the engine is in its run (`isInRun`): sessions stay as they were, no end is found, idle is not
    /// asked, and `settle()` does nothing; its owner only waits for the stream. With a provider with exact times or an
    /// empty opening that wait lasts until the new stream's first event, with no upper bound on a quiet stream; while
    /// `isInRun` is true a reader shows every session as not known since the engine's latest moment, never as running
    /// now, idle or ended. It holds at most
    /// `ProviderStream.openRecordLimit` and one events of the opening, the most the stream contract allows and one; any
    /// past that is not held, so a process only they restated reads as left out of the opening.
    ///
    /// It settles the moment under way first, so call it only when no event of that moment can still come. An opening
    /// that has not reached its marker is taken as far as it went. That the first pass over the signatures is over is
    /// for the new stream to say again (`isFirstPassOver`).
    mutating func beginOpening(after reason: GapReason) {
        if run == .opening {
            finishRun()
        }
        settle()
        firstPass = .notTold
        heldOpening = []
        reopeningWaits = false
        run = .reopening(reason)
    }
}

extension SessionEngine {
    /// Takes an event of a second opening, or the first after its marker.
    mutating func takeInReopening(_ event: ProcessEvent, after reason: GapReason) {
        if reopeningWaits {
            // The new stream's first event after the opening: observing had resumed by its moment.
            guard let resumed = Self.resumedBy(event) else { return }
            let before = moment
            finishReopening(after: reason, resumedAt: resumed)
            if case .gap = event {
                // A gap closes the moment before it, never the one it ends at: an event of that very moment may come.
                moment = before
            }
            apply(event)
            return
        }
        guard event == .resynchronized else {
            if heldOpening.count <= ProviderStream.openRecordLimit {
                heldOpening.append(event)
            }
            return
        }
        let carried = heldOpening.compactMap(Self.resumedBy).max()
        if !startsAreExact, let carried {
            finishReopening(after: reason, resumedAt: carried)
        } else {
            reopeningWaits = true
        }
    }

    /// Reads a second opening as a resync after a gap of `reason` that ends at `resumed`: a gap that starts one in the
    /// table, counted with the owner's reason, then the opening's records, then the marker.
    mutating func finishReopening(after reason: GapReason, resumedAt resumed: Date) {
        let held = heldOpening
        heldOpening = []
        reopeningWaits = false
        run = nil
        let from = table.latest ?? resumed
        let to = max(from, resumed)
        guard let fellBehind = ObservationGap(from: from, to: to, reason: .subscriberFellBehind),
              let counted = ObservationGap(from: from, to: to, reason: reason) else { return }
        take(fellBehind, countedAs: counted)
        for event in held {
            apply(event)
        }
        apply(.resynchronized)
    }

    /// A moment by which an event shows observing had resumed: a process event's moment, or a gap's end, since a gap is
    /// sent once observing has resumed and its start can come before the subscription; none for a marker.
    static func resumedBy(_ event: ProcessEvent) -> Date? {
        switch event {
        case let .appeared(process), let .changed(process): process.lastSeen
        case let .exited(process): process.exit?.time ?? process.lastSeen
        case let .gap(gap): gap.to
        case let .firstPassEnded(moment): moment
        case .resynchronized: nil
        }
    }
}
