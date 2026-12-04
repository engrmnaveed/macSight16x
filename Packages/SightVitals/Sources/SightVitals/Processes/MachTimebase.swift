// SPDX-License-Identifier: Apache-2.0

import Darwin

/// Turns Mach time units into nanoseconds.
///
/// `proc_pid_rusage` gives CPU times in Mach time units, not nanoseconds (`<sys/resource.h>`). On Apple silicon a
/// unit is 125/3 ns; `mach_timebase_info` (`<mach/mach_time.h>`) gives the ratio.
struct MachTimebase: Sendable, Hashable {
    /// Nanoseconds per unit, as a fraction: `numerator / denominator`.
    let numerator: UInt32
    let denominator: UInt32

    /// This Mac's ratio, or `nil` when the system did not give a usable one.
    static let current: MachTimebase? = {
        var info = mach_timebase_info()
        guard mach_timebase_info(&info) == KERN_SUCCESS else { return nil }
        return MachTimebase(numerator: info.numer, denominator: info.denom)
    }()

    /// A ratio, or `nil` when either part is zero.
    init?(numerator: UInt32, denominator: UInt32) {
        guard numerator > 0, denominator > 0 else { return nil }
        self.numerator = numerator
        self.denominator = denominator
    }

    /// The units in nanoseconds, rounded down. A result too large to hold is the largest value.
    func nanoseconds(_ units: UInt64) -> UInt64 {
        let product = units.multipliedFullWidth(by: UInt64(numerator))
        guard product.high < UInt64(denominator) else { return .max }
        return UInt64(denominator).dividingFullWidth(product).quotient
    }
}
