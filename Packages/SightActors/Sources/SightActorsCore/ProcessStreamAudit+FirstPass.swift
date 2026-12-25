// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore

extension ProcessStreamAudit {
    /// What a stream has said of the first pass over the signatures (`ProcessEvent.firstPassEnded`): it is told
    /// once, outside a run, and again as the first event after the marker of each resync that follows.
    struct FirstPass: Sendable {
        /// The moment it was last told at, or `nil` if it never was.
        private(set) var toldAt: Date?
        /// Whether it was told since the latest run.
        private var isTold = false
        /// Whether the next event must tell it: a resync has just ended, and it was told before that.
        private var isOwed = false

        /// Notes that the stream tells it at `moment`, and returns whether it told it already.
        mutating func tell(at moment: Date) -> Bool {
            guard !isTold else { return true }
            toldAt = moment
            isTold = true
            return false
        }

        /// Notes the marker of a run.
        mutating func noteRunEnded() {
            isTold = false
            isOwed = toldAt != nil
        }

        /// Whether it had to be told by now and is not, with `event` as the stream's next. A gap that starts another
        /// resync puts it off: a subscriber can fall behind at the marker.
        mutating func isMissed(by event: ProcessEvent) -> Bool {
            guard isOwed else { return false }
            isOwed = false
            switch event {
            case .firstPassEnded: return false
            case let .gap(gap): return !gap.reason.startsResync
            case .appeared, .changed, .exited, .resynchronized: return true
            }
        }
    }
}
