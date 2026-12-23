// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
import SightNet

/// What the providers of the connections counted cover, added up in any order.
struct LedgerCoverageTally: Sendable {
    private(set) var existence: Set<Coverage> = []
    private(set) var names: Set<Coverage> = []
    private(set) var bytes: Set<Coverage> = []
    private(set) var longestInterval: Duration?

    mutating func count(_ connection: LedgerConnection) {
        existence.insert(connection.coverage.existence)
        names.insert(connection.coverage.hostName)
        bytes.insert(connection.coverage.bytes)
        if let interval = connection.interval {
            longestInterval = max(longestInterval ?? interval, interval)
        }
    }
}

/// How far the connection stream was read, by watermarks in any order: the latest moment one gave, else why none did.
struct LedgerReading: Sendable {
    private var through: Date?
    private var unknown = BurstTally.Unknown()

    mutating func note(_ watermark: Watermark) {
        switch watermark.observedThrough(.connections) {
        case let .known(time) where !time.timeIntervalSinceReferenceDate.isNaN:
            through = max(through ?? time, time)
        case .known: break
        case let .unknown(reason): unknown.count(reason, 1)
        }
    }

    var value: Observed<Date> {
        through.map(Observed.known) ?? .unknown(unknown.reason ?? .notReported)
    }
}

/// A gap of the day, and how many times it was given.
struct LedgerGap: LedgerListed {
    /// The order gaps are listed in: by when they started, then by when they ended and why.
    struct Key: Comparable {
        let gap: ObservationGap

        static func < (one: Key, two: Key) -> Bool {
            (one.gap.from, one.gap.to, one.gap.reason.rawValue) < (two.gap.from, two.gap.to, two.gap.reason.rawValue)
        }
    }

    let key: Key
    private(set) var count = 1

    init(_ gap: ObservationGap) {
        key = Key(gap: gap)
    }

    mutating func merge(_ other: LedgerGap) {
        count += other.count
    }
}

extension LedgerNames<LedgerGap> {
    /// Whether a listed gap began in a connection's life: from its first sighting on, and before its end if it has one.
    func beganDuring(_ connection: LedgerConnection) -> Bool {
        // The gaps are in the order they began, so the first that did not begin before the connection decides.
        var low = 0
        var high = items.count
        while low < high {
            let middle = (low + high) / 2
            if items[middle].key.gap.from < connection.firstSeen {
                low = middle + 1
            } else {
                high = middle
            }
        }
        guard low < items.count else { return false }
        return connection.isOpen || items[low].key.gap.from < connection.lastActivity
    }
}
