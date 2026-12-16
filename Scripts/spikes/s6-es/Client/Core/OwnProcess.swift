// SPDX-License-Identifier: Apache-2.0

import Darwin
#if SWIFT_PACKAGE
    @testable import S6Shared
#endif

/// The system's clocks. The continuous clock (`CLOCK_MONOTONIC_RAW`) counts time asleep and is read from memory the
/// kernel shares, with no system call.
struct SystemClock: SpikeClock {
    func continuousNanoseconds() -> UInt64 {
        clock_gettime_nsec_np(CLOCK_MONOTONIC_RAW)
    }

    func wallMilliseconds() -> Int64 {
        Int64(clamping: clock_gettime_nsec_np(CLOCK_REALTIME) / 1_000_000)
    }
}

/// The client's own CPU time and the most memory it has held, from `getrusage(2)` on itself. Memory held now is not
/// sampled (it would need a task port), so `residentBytes` stays zero.
struct OwnUsage: CostSampler {
    func sample() -> ClientCostRecord {
        var usage = rusage()
        guard getrusage(RUSAGE_SELF, &usage) == 0 else {
            return ClientCostRecord()
        }
        return ClientCostRecord(
            userCPUNs: Self.nanoseconds(usage.ru_utime),
            systemCPUNs: Self.nanoseconds(usage.ru_stime),
            residentBytes: 0,
            // In bytes on macOS (`getrusage(2)`).
            peakResidentBytes: UInt64(clamping: usage.ru_maxrss)
        )
    }

    static func nanoseconds(_ time: timeval) -> UInt64 {
        UInt64(clamping: time.tv_sec) &* 1_000_000_000 &+ UInt64(clamping: time.tv_usec) &* 1000
    }
}

/// The macOS version, from the system's text of it (`kern.osproductversion`, such as `27.2.1`), read once at start by
/// the entry. Anything but up to three numbers of digits joined by dots is zero.
enum OSVersionText {
    static func parse(_ text: [UInt8]) -> OSVersionRecord {
        guard (1 ... 32).contains(text.count) else {
            return OSVersionRecord()
        }
        var parts: [UInt64] = [0]
        var digits = 0
        for byte in text {
            if byte == 0x2E {
                guard digits > 0, parts.count < 3 else {
                    return OSVersionRecord()
                }
                parts.append(0)
                digits = 0
            } else if ObservedBytes.isDigit(byte), digits < 6 {
                parts[parts.count - 1] = parts[parts.count - 1] * 10 + UInt64(byte - 0x30)
                digits += 1
            } else {
                return OSVersionRecord()
            }
        }
        guard digits > 0 else {
            return OSVersionRecord()
        }
        parts += Array(repeating: 0, count: 3 - parts.count)
        return OSVersionRecord(major: parts[0], minor: parts[1], patch: parts[2])
    }
}
