// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightVitals

extension SystemFeed {
    // MARK: - What the sampler tells it

    /// A clock rollback can give distinct passes the same date. Count them in delivery order, ignoring
    /// a repeat of the newest snapshot. Ranking a pass can precede publishing it while history is due.
    struct Passes {
        private(set) var newest: ProcessSnapshot?
        private(set) var order = 0
        var ranked: Int?
        var shown: Int?

        @discardableResult
        mutating func accept(_ snapshot: ProcessSnapshot) -> Bool {
            guard snapshot != newest else { return false }
            newest = snapshot
            order += 1
            return true
        }
    }

    /// Takes one update from the sampler: a completed wakeup of the page's sources, a change of what a source it shows
    /// can tell, or an erase of the hour, asks for a new model.
    func take(_ update: VitalsUpdate) {
        guard let shown = page?.sources(at: depth) else { return }
        if wakeups.take(update) {
            request(.newReadings)
            return
        }
        switch update {
        case let .capabilitiesChanged(source, _), let .factsChanged(source):
            if shown.contains(source) {
                request(.newReadings)
            }
        case let .sampled(sample):
            // A source on its own rule makes a wakeup only when no source read every second can.
            if wakeups.expected.isEmpty, shown.contains(sample.source) {
                request(.newReadings)
            }
        case .missed:
            break
        case .historyErased:
            hourErased()
        }
    }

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

// MARK: - The hour erased

extension SystemFeed: HourHolder {
    /// Takes that the hour was erased, from the sampler while a page can be seen and from the wiring always. A page
    /// that shows a model of its own reads the hour again and has its charts from nothing, as when it was first shown:
    /// what the store last answered is from before too. Until that model comes the old one stays. If the page goes out
    /// of sight first, the old one goes with all else that was read.
    ///
    /// With no page in sight, or one whose first model is still to come, all that was kept to show again goes, as on
    /// closing. A round under way is dropped with what it had read.
    func hourErased() {
        epoch += 1
        erasedAt = now()
        charts.reset()
        if page == nil || isBeginning {
            letGoOfAll()
        } else {
            // Drop the old reads once. A new round can read the hour before its model is published.
            tails = SystemTails()
            isFromBeforeErase = true
        }
        request(.charts)
    }

    /// Whether each of these sources is watched, and since when there can be readings of it: since it was set to be
    /// watched, or since the hour was erased, if that was later. So a figure of which the erase left nothing is on its
    /// way, as at a first look, and is not given up as one that stopped (`UndocumentedFigure`).
    ///
    /// When the clock goes back past the erase or a watch, count from this round. Keep that start while the
    /// board gives the same date, or a silent source would be on its way anew at every wakeup.
    func watches(of sources: Set<MetricSourceID>, at time: Date) -> [MetricSourceID: MeterWatch] {
        if let erasedAt, erasedAt > time {
            self.erasedAt = time
        }
        return Dictionary(uniqueKeysWithValues: sources.map { source in
            var watch = board.watch(of: [source])
            watch.since = watch.since.map { original in
                var start = original
                if let adjusted = adjustedWatches[source], adjusted.original == original {
                    start = adjusted.start
                }
                if start > time {
                    start = time
                    adjustedWatches[source] = (original, start)
                }
                return max(start, erasedAt ?? start)
            }
            return (source, watch)
        })
    }
}
