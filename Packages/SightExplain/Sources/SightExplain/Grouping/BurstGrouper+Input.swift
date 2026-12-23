// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore

public extension BurstGrouper {
    /// One thing the grouper reads, as the store gives it in its time order (architecture §16.2).
    enum Input: Sendable {
        /// A connection as it now stands: new, changed or ended. The same connection comes again each time it
        /// changes, with the same identifier, and nothing comes for it after the record that ends it.
        case connection(ConnectionActivity)

        /// A stretch in which a stream could not observe. A gap of the connection stream seals every open burst at
        /// its start, but a held line. A gap of the process stream seals nothing, and is accepted so (the lead's
        /// ruling W7): connections were still observed through it, so no burst would state that one was or was not
        /// made, and who made them is the adapter's to say (M2-07), marking in the subject's basis an attribution made
        /// without process coverage, which a burst carries at its weakest.
        case gap(StreamGap)

        /// A stretch in which connections were learned of only at looks. The grouper passes over it: the connections
        /// seen in it are grouped as any other, and each says how it was seen. What a day's or a session's totals may
        /// claim depends on it (`CoveredTime`). The same stretch comes again when it is over, and its place among the
        /// inputs says nothing.
        case lookedOnly(LookedOnly)

        /// How far the streams have been read. Only the connection stream's moment counts: a burst is sealed for
        /// being quiet, or for its span, only once that stream has been read past the time it would be sealed. A
        /// watermark that reads it to before a moment already applied changes nothing.
        case watermark(Watermark)
    }
}

extension BurstGrouper.Input: PlaceholderPrinting {
    /// A fixed placeholder. The names and the addresses are never printed.
    public static let placeholder = "<grouping input>"
}

extension BurstGrouper.Input {
    /// The moment the input reports in the connection stream's time, or `nil` for one that says nothing the grouper
    /// reads of that stream: a gap of the process stream, a watermark that has not read the connection stream, or a
    /// stretch seen only at looks.
    var moment: Date? {
        switch self {
        case let .connection(record):
            record.latestActivity
        case let .gap(gap):
            gap.stream == .connections ? gap.gap.from : nil
        case let .watermark(watermark):
            if case let .known(through) = watermark.observedThrough(.connections) {
                through
            } else {
                nil
            }
        case .lookedOnly:
            nil
        }
    }

    /// The order of inputs that share a moment: the connections a look saw, then a gap that starts at it, then the
    /// watermark that says the stream was read through it.
    var rank: Int {
        switch self {
        case .connection: 0
        case .gap: 1
        case .watermark: 2
        // It has no moment, so it is never sorted.
        case .lookedOnly: 3
        }
    }
}

extension ConnectionActivity {
    /// The latest moment the record reports: its end, or its last sighting when it has not ended or its end is not
    /// after that. An end that is not a number is not taken.
    var latestActivity: Date {
        if let end, end.time > lastSeen {
            end.time
        } else {
            lastSeen
        }
    }
}
