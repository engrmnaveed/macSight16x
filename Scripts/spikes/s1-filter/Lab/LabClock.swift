// SPDX-License-Identifier: Apache-2.0

import Foundation
@testable import S1Shared

/// The clock the lab paces itself and times its work with. The tests hand in a clock of their own, so that pacing and
/// rates are checked with no real waiting.
protocol LabClock: Sendable {
    /// Nanoseconds on a clock that only goes forward.
    func nowNs() -> UInt64
    /// Waits until the clock reads `deadline`, or returns at once if it already has.
    func sleep(untilNs deadline: UInt64)
}

/// The Mac's clock: `CLOCK_UPTIME_RAW`, the one the filter times itself with.
struct SystemClock: LabClock {
    func nowNs() -> UInt64 {
        uptimeNanoseconds()
    }

    func sleep(untilNs deadline: UInt64) {
        let now = nowNs()
        guard deadline > now else {
            return
        }
        Thread.sleep(forTimeInterval: Double(deadline - now) / 1e9)
    }
}

/// Fixed amounts of time, in nanoseconds.
enum Nanoseconds {
    static let millisecond: UInt64 = 1_000_000
    static let second: UInt64 = 1_000_000_000

    static func milliseconds(_ count: Int) -> UInt64 {
        UInt64(max(0, count)) * millisecond
    }

    /// Nanoseconds as whole milliseconds, for a report.
    static func asMilliseconds(_ nanoseconds: UInt64) -> Int {
        Int(clamping: nanoseconds / millisecond)
    }
}

/// When each of a fixed number of events is due, at a fixed rate from a start.
struct Pacer: Sendable, Equatable {
    let startNs: UInt64
    let perSecond: Int

    var intervalNs: UInt64 {
        Nanoseconds.second / UInt64(max(1, perSecond))
    }

    /// When event `index` is due.
    func dueNs(_ index: Int) -> UInt64 {
        startNs &+ UInt64(max(0, index)) &* intervalNs
    }

    /// The second of the plan event `index` falls in.
    func second(of index: Int) -> Int {
        max(0, index) / max(1, perSecond)
    }
}

/// Rates from a count and a time.
enum Rate {
    /// `bytes` over `elapsedNs`, in bytes a second; 0 when no time passed.
    static func perSecond(_ bytes: UInt64, elapsedNs: UInt64) -> UInt64 {
        guard elapsedNs > 0 else {
            return 0
        }
        let (high, low) = bytes.multipliedFullWidth(by: Nanoseconds.second)
        guard high < elapsedNs else {
            return UInt64.max
        }
        return elapsedNs.dividingFullWidth((high, low)).quotient
    }
}
