// SPDX-License-Identifier: Apache-2.0

import SightCore
import SightVitals

/// One metric's readings in one minute of the demo history, as the store's minute table keeps them
/// (`docs/engineering/store.md` §3 and §4), and what a bucket made of such minutes holds.
struct MinuteCell: Equatable {
    /// Known readings.
    let readings: Int
    /// Readings that came back unknown, or were not finite numbers.
    let unknown: Int
    /// The mean, lowest, highest and last of the known readings. Meaningless when there are none.
    let mean: Double
    let lowest: Double
    let highest: Double
    let latest: Double

    /// A minute in which no read was due.
    var isQuiet: Bool {
        readings == 0 && unknown == 0
    }

    /// The readings of a minute, added up in time order.
    struct Tally {
        private var sum = 0.0
        private var readings = 0
        private var unknown = 0
        private var lowest = Double.infinity
        private var highest = -Double.infinity
        private var latest = 0.0

        /// Counts one reading. A value that is not a finite number counts as unknown: no store can keep it.
        mutating func add(_ reading: Observed<Double>) {
            guard case let .known(value) = reading, value.isFinite else {
                unknown += 1
                return
            }
            sum += value
            readings += 1
            lowest = min(lowest, value)
            highest = max(highest, value)
            latest = value
        }

        /// The minute the readings make.
        var cell: MinuteCell {
            MinuteCell(
                readings: readings,
                unknown: unknown,
                mean: readings > 0 ? sum / Double(readings) : 0,
                lowest: readings > 0 ? lowest : 0,
                highest: readings > 0 ? highest : 0,
                latest: latest
            )
        }
    }

    /// What a chart shows for a minute: its summary, a quiet minute, or nothing known. A minute that was not recorded
    /// is unknown.
    static func content(of cell: MinuteCell?) -> HistoryBucket.Content {
        guard let cell else { return .unknown(.notReported) }
        if cell.isQuiet {
            return .noReadDue
        }
        guard cell.readings > 0 else { return .unknown(.notReported) }
        return .summary(BucketSummary(
            average: cell.mean,
            minimum: cell.lowest,
            maximum: cell.highest,
            last: cell.latest,
            coverage: Double(cell.readings) / Double(cell.readings + cell.unknown)
        ))
    }

    /// What a chart shows for a quarter hour or an hour made of minutes, `nil` for one not recorded: the mean of the
    /// means of the minutes with a known reading, their lowest and highest, the last reading of the latest of them,
    /// and the share of the bucket's minutes, less its quiet ones, that have one. A bucket whose every minute was
    /// quiet is itself quiet; one with no known reading is unknown.
    static func content(combining cells: [MinuteCell?], bucketMinutes: Int) -> HistoryBucket.Content {
        let rows = cells.compactMap(\.self)
        let known = rows.filter { $0.readings > 0 }
        let quiet = rows.count(where: \.isQuiet)
        guard let latest = known.last else {
            return quiet >= bucketMinutes ? .noReadDue : .unknown(.notReported)
        }
        let mean = known.reduce(0) { $0 + $1.mean } / Double(known.count)
        return .summary(BucketSummary(
            average: mean,
            minimum: known.map(\.lowest).min() ?? latest.lowest,
            maximum: known.map(\.highest).max() ?? latest.highest,
            last: latest.latest,
            coverage: Double(known.count) / Double(max(known.count, bucketMinutes - quiet))
        ))
    }
}
