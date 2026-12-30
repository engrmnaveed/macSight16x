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
        count(connection.coverage, every: connection.interval)
    }

    /// Counts what a connection's provider covers, and the time between two of its looks if it looks at intervals.
    mutating func count(_ coverage: ConnectionCoverage, every interval: Duration?) {
        existence.insert(coverage.existence)
        processes.insert(coverage.process)
        names.insert(coverage.hostName)
        bytes.insert(coverage.bytes)
        if let interval {
            longestInterval = max(longestInterval ?? interval, interval)
        }
    }
}

/// How far a stream was read, the connections' unless another is asked for, by watermarks in any order: the latest
/// moment one gave, else why none did.
struct LedgerReading: Sendable, Equatable {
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

/// A time in which Sight was at one of its two limits (`StreamGap.looksWentOn`), as long as any account of it says it
/// was, and how many times it was given. One that goes on is told again as it grows, from the same start.
struct LedgerLimitTime: LedgerListed {
    /// The order they are listed in: by when they began, then by which limit it was.
    struct Key: Comparable {
        let from: Date
        let reasonOrder: String

        static func < (one: Key, two: Key) -> Bool {
            (one.from, one.reasonOrder) < (two.from, two.reasonOrder)
        }
    }

    private(set) var gap: StreamGap
    private(set) var count = 1

    var key: Key {
        Key(from: gap.from, reasonOrder: gap.reasonOrder)
    }

    init(_ gap: StreamGap) {
        self.gap = gap
    }

    mutating func merge(_ other: LedgerLimitTime) {
        gap = other.gap.to > gap.to ? other.gap : gap
        count += other.count
    }
}

/// A gap of the day, and how many times it was given.
struct LedgerGap: LedgerListed {
    /// The order gaps are listed in: by when they started, then by when they ended and why.
    struct Key: Comparable {
        let gap: StreamGap

        static func < (one: Key, two: Key) -> Bool {
            (one.gap.from, one.gap.to, one.gap.reasonOrder) < (two.gap.from, two.gap.to, two.gap.reasonOrder)
        }
    }

    let key: Key
    private(set) var count = 1

    init(_ gap: StreamGap) {
        key = Key(gap: gap)
    }

    mutating func merge(_ other: LedgerGap) {
        count += other.count
    }
}
