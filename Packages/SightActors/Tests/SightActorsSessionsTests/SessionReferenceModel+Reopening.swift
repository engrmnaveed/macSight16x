// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsCore
import SightCore

/// Second openings, stated plainly (actors-and-agents §4, "A second opening"), for a provider with exact times.
///
/// What the new stream opens with is kept aside until its first event after the marker, whose moment (for a gap, its
/// end) is when observing is known to have resumed. Then the opening is read as a resync, after one gap from the
/// latest moment the stream before it gave to that moment, which counts with the owner's reason; and the event comes
/// after it. A resync the stream before it did not finish is as if that stream had gone silent at the resync's gap.
extension SessionReferenceModel {
    /// A second opening not read yet.
    struct Reopening {
        var reason: GapReason
        var records: [ProcessEvent] = []
        /// Whether its marker has come.
        var isWhole = false
    }

    /// The provider's stream ended, and the owner subscribes again.
    mutating func subscribeAgain(after reason: GapReason) {
        settle()
        reopening = Reopening(reason: reason)
    }

    /// Takes an event of a second opening, or the first after its marker, which has the opening read before it.
    mutating func apply(_ event: ProcessEvent, in opening: Reopening) {
        guard opening.isWhole else {
            if event == .resynchronized {
                reopening?.isWhole = true
            } else {
                reopening?.records.append(event)
            }
            return
        }
        let resumed = if case let .gap(gap) = event {
            gap.to
        } else {
            SessionStreamHistory.moment(of: event)
        }
        reopening = nil
        inResync = false
        if let resumed, let from = table.latest,
           let silent = ObservationGap(from: from, to: max(from, resumed), reason: .subscriberFellBehind)
        {
            take(silent, countedAs: ObservationGap(from: silent.from, to: silent.to, reason: opening.reason))
            for record in opening.records {
                apply(record)
            }
            apply(.resynchronized)
        }
        apply(event)
    }
}
