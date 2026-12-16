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
    ///   records, at the new stream's first event after the marker, whose moment ends the gap (a gap's start, for a
    ///   gap). The opening is read then, before that event is applied.
    ///
    /// Until it is read the engine is in its run (`isInRun`): sessions stay as they were, no end is found, idle is not
    /// asked, and `settle()` does nothing; its owner only waits for the stream. It holds at most
    /// `ProviderStream.openRecordLimit` and one events of the opening, the most the stream contract allows and one; any
    /// past that is not held, so a process only they restated reads as left out of the opening.
    ///
    /// It settles the moment under way first, so call it only when no event of that moment can still come. An opening
    /// that has not reached its marker is taken as far as it went.
    mutating func beginOpening(after reason: GapReason) {
        if run == .opening {
            finishRun()
        }
        settle()
        heldOpening = []
        reopeningWaits = false
        run = .reopening(reason)
    }
}

extension SessionEngine {
    /// Takes an event of a second opening, or the first after its marker.
    mutating func takeInReopening(_ event: ProcessEvent, after reason: GapReason) {
        if reopeningWaits {
            // The first moment the new stream reports after the opening: observing had resumed by then.
            guard let resumed = Self.firstMoment(of: event) else { return }
            finishReopening(after: reason, resumedAt: resumed)
            apply(event)
            return
        }
        guard event == .resynchronized else {
            if heldOpening.count <= ProviderStream.openRecordLimit {
                heldOpening.append(event)
            }
            return
        }
        let carried = heldOpening.compactMap(Self.firstMoment).max()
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

    /// The moment an event reports first: a process event's moment, a gap's start; none for a marker.
    static func firstMoment(of event: ProcessEvent) -> Date? {
        switch event {
        case let .appeared(process), let .changed(process): process.lastSeen
        case let .exited(process): process.exit?.time ?? process.lastSeen
        case let .gap(gap): gap.from
        case .resynchronized: nil
        }
    }
}
