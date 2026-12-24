// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
import SightNet

/// What the providers of the connections counted cover, added up in any order.
struct LedgerCoverageTally: Sendable {
    private(set) var existence: Set<Coverage> = []
    private(set) var processes: Set<Coverage> = []
    private(set) var names: Set<Coverage> = []
    private(set) var bytes: Set<Coverage> = []
    private(set) var longestInterval: Duration?

    mutating func count(_ connection: LedgerConnection) {
        existence.insert(connection.coverage.existence)
        processes.insert(connection.coverage.process)
        names.insert(connection.coverage.hostName)
        bytes.insert(connection.coverage.bytes)
        if let interval = connection.interval {
            longestInterval = max(longestInterval ?? interval, interval)
        }
    }
}

/// How far a stream was read, the connections' unless another is asked for, by watermarks in any order: the latest
/// moment one gave, else why none did.
struct LedgerReading: Sendable {
    /// Whether any watermark was given, one that says the stream was not read too.
    private(set) var isGiven = false
    private let stream: StreamKind
    private var through: Date?
    private var unknown = BurstTally.Unknown()

    init(_ watermarks: [Watermark] = [], of stream: StreamKind = .connections) {
        self.stream = stream
        for watermark in watermarks {
            note(watermark)
        }
    }

    mutating func note(_ watermark: Watermark) {
        isGiven = true
        switch watermark.observedThrough(stream) {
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

/// A stretch seen only at looks, as every account of it together says it was, and how many times it was given.
struct LedgerLooks: LedgerListed {
    private(set) var stretch: LookedOnly
    private(set) var count = 1

    var key: Date {
        stretch.from
    }

    init(_ stretch: LookedOnly) {
        self.stretch = stretch
    }

    mutating func merge(_ other: LedgerLooks) {
        stretch = stretch.joined(with: other.stretch)
        count += other.count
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
