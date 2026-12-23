// SPDX-License-Identifier: Apache-2.0

extension SystemFeed {
    /// What a round of the feed's work is asked for. Whatever it is, the round makes the lists from a pass that waits.
    struct Work: OptionSet, Sendable {
        let rawValue: Int
        /// The sampler has woken: publish what it recorded since the last round.
        static let newReadings = Work(rawValue: 1)
        /// Read the hour, and work the charts out again, from the store when they need it.
        static let charts = Work(rawValue: 2)
        /// Publish the lists of a pass that should not wait for the next wakeup.
        static let lists = Work(rawValue: 4)
        /// The store has answered: work the charts out from its answer.
        static let history = Work(rawValue: 8)

        /// Whether the round publishes without waiting for an answer of the store: something other than the charts
        /// asked for it.
        var mustPublish: Bool {
            !isDisjoint(with: [.newReadings, .lists])
        }
    }

    // MARK: - For tests and measurement

    /// How often the charts were worked out.
    var chartsWorkedOut: Int {
        charts.timesWorkedOut
    }

    /// How many reads of the store were started.
    var storeReads: Int {
        charts.storeReads
    }

    /// Whether an answer of the store is awaited.
    var isReadingStore: Bool {
        charts.isReadingStore
    }
}
