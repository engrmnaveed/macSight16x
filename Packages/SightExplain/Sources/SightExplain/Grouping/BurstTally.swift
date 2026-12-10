// SPDX-License-Identifier: Apache-2.0

import SightCore

/// Counts of what a burst's connections add, by kind, kept so that a connection can be added and taken out again.
enum BurstTally {
    /// How many figures are not known, by why. A figure Sight cannot ever have (`notCovered`) is the reason given when
    /// there is one.
    struct Unknown: Equatable, Sendable {
        var notCovered = 0
        var notReported = 0

        var reason: UnknownReason? {
            if notCovered > 0 {
                .notCovered
            } else if notReported > 0 {
                .notReported
            } else {
                nil
            }
        }

        mutating func count(_ reason: UnknownReason, _ step: Int) {
            switch reason {
            case .notCovered: notCovered += step
            case .notReported: notReported += step
            }
        }
    }

    /// A yes-or-no fact over the connections: how many said yes, and how many did not know.
    struct Fact: Equatable, Sendable {
        var yes = 0
        var unknown = Unknown()

        mutating func count(_ fact: Observed<Bool>, _ step: Int) {
            switch fact {
            case .known(true): yes += step
            case .known(false): break
            case let .unknown(reason): unknown.count(reason, step)
            }
        }

        /// Known true when any connection said yes; unknown when none did and one did not know; known false otherwise.
        var value: Observed<Bool> {
            if yes > 0 {
                .known(true)
            } else if let reason = unknown.reason {
                .unknown(reason)
            } else {
                .known(false)
            }
        }
    }

    /// A sum that cannot overflow: 2^64 values of at most 2^64 each fit, and a reader takes it at most `UInt64.max`.
    struct Sum: Equatable, Sendable {
        var total: UInt128 = 0
        var unknown = Unknown()

        mutating func count(_ value: Observed<UInt64>, _ step: Int) {
            switch value {
            case let .known(number):
                if step > 0 {
                    total += UInt128(number)
                } else {
                    total -= UInt128(number)
                }
            case let .unknown(reason):
                unknown.count(reason, step)
            }
        }

        var saturated: UInt64 {
            UInt64(clamping: total)
        }
    }
}
