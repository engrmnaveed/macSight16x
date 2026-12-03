// SPDX-License-Identifier: Apache-2.0

import Darwin
import Foundation

/// Who owns a process, relative to the person running the probe.
enum OwnerClass: String, CaseIterable, Sendable {
    case sameUser = "same user"
    case root = "root"
    /// Service accounts such as the ones the window server or the DNS responder run under.
    case systemAccount = "system account"
    case otherPerson = "another person"
    case unknown = "unknown"

    static func of(uid: uid_t?) -> OwnerClass {
        guard let uid else { return .unknown }
        if uid == getuid() { return .sameUser }
        if uid == 0 { return .root }
        if uid < 500 { return .systemAccount }
        return .otherPerson
    }
}

/// A counting dictionary.
struct Tally<Key: Hashable> {
    private(set) var counts: [Key: Int] = [:]

    mutating func add(_ key: Key, _ amount: Int = 1) {
        counts[key, default: 0] += amount
    }

    subscript(key: Key) -> Int { counts[key] ?? 0 }

    var total: Int { counts.values.reduce(0, +) }
}

extension Tally where Key == String {
    /// "a 3, b 2" with the largest first.
    var summary: String {
        if counts.isEmpty { return "none" }
        return counts.sorted { $0.value == $1.value ? $0.key < $1.key : $0.value > $1.value }
            .map { "\($0.key) \($0.value)" }
            .joined(separator: ", ")
    }
}

/// Command-line options of the form `--flag` and `--name value`.
struct Options {
    private(set) var flags: Set<String> = []
    private(set) var values: [String: String] = [:]

    init(_ arguments: [String]) {
        var index = 0
        while index < arguments.count {
            let argument = arguments[index]
            if argument.hasPrefix("--") {
                let name = String(argument.dropFirst(2))
                if index + 1 < arguments.count, !arguments[index + 1].hasPrefix("--") {
                    values[name] = arguments[index + 1]
                    index += 1
                } else {
                    flags.insert(name)
                }
            }
            index += 1
        }
    }

    func has(_ flag: String) -> Bool { flags.contains(flag) }

    func double(_ name: String, default fallback: Double) -> Double {
        values[name].flatMap(Double.init) ?? fallback
    }

    func int(_ name: String, default fallback: Int) -> Int {
        values[name].flatMap(Int.init) ?? fallback
    }
}

enum Out {
    static func section(_ title: String) {
        print("")
        print("== \(title)")
    }

    static func row(_ label: String, _ value: Any) {
        let padded = label.padding(toLength: max(label.count, 44), withPad: " ", startingAt: 0)
        print("  \(padded) \(value)")
    }

    static func note(_ text: String) {
        print("  \(text)")
    }
}

/// Monotonic seconds, for intervals.
func monotonicSeconds() -> Double {
    Double(clock_gettime_nsec_np(CLOCK_UPTIME_RAW)) / 1_000_000_000
}

func errnoName(_ code: Int32) -> String {
    switch code {
    case 0: return "ok"
    case EPERM: return "EPERM (operation not permitted)"
    case ESRCH: return "ESRCH (no such process)"
    case EACCES: return "EACCES (permission denied)"
    case ENOENT: return "ENOENT (no such file)"
    case EINVAL: return "EINVAL"
    case EBADF: return "EBADF"
    default: return "errno \(code) (\(String(cString: strerror(code))))"
    }
}

/// Observed strings (process names, paths, labels) are untrusted. Before printing:
/// limit the length and replace control, format and bidirectional-override characters.
func sanitized(_ text: String, limit: Int = 96) -> String {
    var scalars = String.UnicodeScalarView()
    for scalar in text.unicodeScalars.prefix(limit) {
        switch scalar.properties.generalCategory {
        case .control, .format, .lineSeparator, .paragraphSeparator, .privateUse, .surrogate, .unassigned:
            scalars.append("?")
        default:
            scalars.append(scalar)
        }
    }
    return String(scalars)
}

func percent(_ part: Int, of whole: Int) -> String {
    guard whole > 0 else { return "n/a" }
    return String(format: "%.1f%%", 100 * Double(part) / Double(whole))
}

func percent(_ fraction: Double) -> String {
    String(format: "%.1f%%", 100 * fraction)
}

func milliseconds(_ seconds: Double) -> String {
    String(format: "%.2f ms", seconds * 1000)
}

extension Array where Element == Double {
    var mean: Double { isEmpty ? 0 : reduce(0, +) / Double(count) }

    func percentile(_ p: Double) -> Double {
        guard !isEmpty else { return 0 }
        let ordered = sorted()
        let position = Swift.min(ordered.count - 1, Swift.max(0, Int((p * Double(ordered.count)).rounded(.up)) - 1))
        return ordered[position]
    }
}

/// String from a fixed-size C character array imported as a tuple.
func string<T>(fromCArray value: T) -> String {
    withUnsafeBytes(of: value) { raw in
        String(decoding: raw.prefix { $0 != 0 }, as: UTF8.self)
    }
}

/// CPU time used by this process so far (user plus system), in seconds.
func ownCPUSeconds() -> Double {
    var usage = rusage()
    getrusage(RUSAGE_SELF, &usage)
    let user = Double(usage.ru_utime.tv_sec) + Double(usage.ru_utime.tv_usec) / 1_000_000
    let system = Double(usage.ru_stime.tv_sec) + Double(usage.ru_stime.tv_usec) / 1_000_000
    return user + system
}

struct OwnWakeups {
    let packageIdle: UInt64
    let interrupt: UInt64
    let energyNanojoules: UInt64
}

/// Wakeup counters and billed energy of this process, from `proc_pid_rusage` (documented in <libproc.h>).
func ownWakeups() -> OwnWakeups {
    var info = rusage_info_v6()
    let status = withUnsafeMutablePointer(to: &info) { pointer in
        pointer.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) { rebound in
            proc_pid_rusage(getpid(), RUSAGE_INFO_V6, rebound)
        }
    }
    guard status == 0 else { return OwnWakeups(packageIdle: 0, interrupt: 0, energyNanojoules: 0) }
    return OwnWakeups(
        packageIdle: info.ri_pkg_idle_wkups,
        interrupt: info.ri_interrupt_wkups,
        energyNanojoules: info.ri_energy_nj
    )
}
