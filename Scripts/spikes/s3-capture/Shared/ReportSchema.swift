// SPDX-License-Identifier: Apache-2.0

import Darwin
import Foundation

// What the spike writes down. Both tools' reports are built from 64-bit numbers, Booleans, fixed cases and records of
// those, and nothing else: no text, no bytes and no 32-bit number, so no address, host name, program name, port or
// process number can be put in one without a change of type. The tests walk a filled report of each tool and fail on a
// field of any other kind, or on a field named after one of those.

/// A record in a report: numbers, Booleans, fixed cases and other records only.
package protocol ReportRecord: Codable, Sendable, Equatable {}

/// A fixed enumeration in a report. Its case names are the only text a report holds.
package protocol ReportEnum: Codable, Sendable, Hashable, CaseIterable, RawRepresentable where RawValue == String {}

/// One moment, on two clocks.
package struct ClockReading: ReportRecord {
    /// Milliseconds since 1 January 1970 UTC.
    package var wallMs: Int64 = 0
    /// Nanoseconds since the Mac started, not counting time asleep.
    package var uptimeNs: UInt64 = 0

    package init() {}

    /// The clocks now.
    package static func now() -> ClockReading {
        var reading = ClockReading()
        reading.wallMs = Int64(clamping: clock_gettime_nsec_np(CLOCK_REALTIME) / 1_000_000)
        reading.uptimeNs = uptimeNanoseconds()
        return reading
    }
}

/// Nanoseconds since the Mac started, not counting time asleep: the clock every deadline here is on.
package func uptimeNanoseconds() -> UInt64 {
    clock_gettime_nsec_np(CLOCK_UPTIME_RAW)
}

/// The macOS version a report was made on.
package struct OSVersionRecord: ReportRecord {
    package var major: Int64 = 0
    package var minor: Int64 = 0
    package var patch: Int64 = 0

    package init() {}

    /// This Mac's version.
    package static func current() -> OSVersionRecord {
        let version = ProcessInfo.processInfo.operatingSystemVersion
        var record = OSVersionRecord()
        record.major = Int64(version.majorVersion)
        record.minor = Int64(version.minorVersion)
        record.patch = Int64(version.patchVersion)
        return record
    }
}

/// What the tool itself has used so far.
package struct UsageRecord: ReportRecord {
    package var userCPUNs: UInt64 = 0
    package var systemCPUNs: UInt64 = 0
    /// The most memory held at once, in bytes.
    package var peakResidentBytes: UInt64 = 0

    package init() {}

    /// This process's use so far.
    package static func current() -> UsageRecord {
        var usage = rusage()
        var record = UsageRecord()
        guard getrusage(RUSAGE_SELF, &usage) == 0 else {
            return record
        }
        record.userCPUNs = nanoseconds(usage.ru_utime)
        record.systemCPUNs = nanoseconds(usage.ru_stime)
        record.peakResidentBytes = UInt64(clamping: usage.ru_maxrss)
        return record
    }

    private static func nanoseconds(_ time: timeval) -> UInt64 {
        UInt64(clamping: time.tv_sec) &* 1_000_000_000 &+ UInt64(clamping: time.tv_usec) &* 1000
    }
}

/// A report as JSON, its keys in one order.
package enum ReportJSON {
    package static func encode(_ report: some ReportRecord) -> Data? {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        guard var json = try? encoder.encode(report) else {
            return nil
        }
        json.append(UInt8(ascii: "\n"))
        return json
    }
}
