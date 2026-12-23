// SPDX-License-Identifier: Apache-2.0

import Darwin
import Foundation

// What the spike writes down. Every report, from the filter or the host, is built from the two kinds below, numbers
// and Booleans: no text of any kind, so no host name, address, path, user name or identifier can end up in one. The one
// exception, from format 4, is the file names of the programs in the `chrome` bucket, each cut to 32 bytes of a fixed
// set of characters (`ObservedName`), in one place (`FilterSnapshot.chromePrograms`). ReportSchemaTests walks a fully
// filled report and fails if a field of any other kind is added, or that text anywhere else.

/// A record in a report: numbers, Booleans, fixed enumerations and other records only, never text (but the one
/// `ObservedName` place above).
protocol ReportRecord: Codable, Sendable, Equatable {}

/// A fixed enumeration in a report. Its case names are the only text a report holds.
protocol ReportEnum: Codable, Sendable, Equatable, CaseIterable, RawRepresentable where RawValue == String {}

/// The version of the report format. A reader refuses a report of another version.
///
/// 2: identification at flow time (`FilterSnapshot.flowTime`) and the background reader (`queuedRead` and its
/// histograms), the calls of `handleNewFlow` running at once, the `mDNSResponderHelper` bucket, and each bucket's
/// distinct processes and path shapes; no start is read at flow time, so format 1's start counts are gone.
///
/// 3: the data modes (the mode in force, its scope and the time it has left, the modes set), the data callbacks'
/// counts, bytes by port class and by bucket, and time, and the settings applied again at the host's request.
///
/// 4: the first-bytes mode's counts by bucket, the inbound chunks and bytes of the flows to port 53 and 853 by bucket,
/// each bucket's UDP flows by port, the lab port's flows one row each, the `chrome` bucket's programs by name, and the
/// host's events for its second snapshot and for a request with no reply.
///
/// 5: the statistics modes: the statistics reports with and without counts, unheld and unasked, the closes without
/// counts by what such reports had given before, their ages, the time a report takes, the lab port's rows with their
/// statistics reports and the time of their close, and the filter's own process number. A host and a filter of
/// different versions cannot read each other's reports: build and install them together.
enum ReportFormat {
    static let version = 5
}

/// One moment, on three clocks.
struct ClockReading: ReportRecord {
    /// Milliseconds since 1 January 1970 UTC.
    var wallMs: Int64 = 0
    /// Nanoseconds since the Mac started, counting time asleep (`CLOCK_MONOTONIC_RAW`).
    var continuousNs: UInt64 = 0
    /// Nanoseconds since the Mac started, not counting time asleep (`CLOCK_UPTIME_RAW`).
    var uptimeNs: UInt64 = 0

    /// The clocks now.
    static func now() -> ClockReading {
        ClockReading(
            wallMs: Int64(clamping: clock_gettime_nsec_np(CLOCK_REALTIME) / 1_000_000),
            continuousNs: clock_gettime_nsec_np(CLOCK_MONOTONIC_RAW),
            uptimeNs: clock_gettime_nsec_np(CLOCK_UPTIME_RAW)
        )
    }
}

/// Nanoseconds on the clock the hot path times itself with. Reads no memory but the clock's.
@inline(__always)
func uptimeNanoseconds() -> UInt64 {
    clock_gettime_nsec_np(CLOCK_UPTIME_RAW)
}

/// The macOS version a report was made on.
struct OSVersionRecord: ReportRecord {
    var major = 0
    var minor = 0
    var patch = 0

    /// This Mac's version.
    static func current() -> OSVersionRecord {
        let version = ProcessInfo.processInfo.operatingSystemVersion
        return OSVersionRecord(major: version.majorVersion, minor: version.minorVersion, patch: version.patchVersion)
    }
}

/// A build's version as the spike's build script stamps it: the UTC date and time of the build, `yyyymmdd.HHMMSS`.
struct BuildStamp: ReportRecord {
    var date: Int64 = 0
    var time: Int64 = 0

    /// The stamp in a bundle version, or `nil` when the version is not of that form (a build made without the script).
    static func parse(_ version: String?) -> BuildStamp? {
        guard let version, version.utf8.count <= 20 else {
            return nil
        }
        let parts = version.split(separator: ".", omittingEmptySubsequences: false)
        guard parts.count == 2, parts[0].utf8.count == 8, parts[1].utf8.count == 6,
              parts.allSatisfy({ $0.utf8.allSatisfy { $0 >= UInt8(ascii: "0") && $0 <= UInt8(ascii: "9") } }),
              let date = Int64(parts[0]), let time = Int64(parts[1])
        else {
            return nil
        }
        return BuildStamp(date: date, time: time)
    }

    /// The stamp as one number, `yyyymmddHHMMSS`, for an event's detail.
    var number: Int64 {
        date * 1_000_000 + time
    }
}

/// What a process has used, from `getrusage`.
struct UsageRecord: ReportRecord {
    var userCPUNs: UInt64 = 0
    var systemCPUNs: UInt64 = 0
    /// The most memory the process has held at once, in bytes.
    var peakResidentBytes: UInt64 = 0

    /// This process's use so far.
    static func current() -> UsageRecord {
        var usage = rusage()
        guard getrusage(RUSAGE_SELF, &usage) == 0 else {
            return UsageRecord()
        }
        return UsageRecord(
            userCPUNs: nanoseconds(usage.ru_utime),
            systemCPUNs: nanoseconds(usage.ru_stime),
            peakResidentBytes: UInt64(clamping: usage.ru_maxrss)
        )
    }

    private static func nanoseconds(_ time: timeval) -> UInt64 {
        UInt64(clamping: time.tv_sec) &* 1_000_000_000 &+ UInt64(clamping: time.tv_usec) &* 1000
    }
}
