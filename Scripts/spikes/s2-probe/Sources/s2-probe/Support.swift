// SPDX-License-Identifier: Apache-2.0

import Darwin
import Foundation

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

/// Strings that come from the system (sensor names, registry values) are treated as untrusted:
/// limit the length and replace control, format and bidirectional-override characters.
func sanitized(_ text: String, limit: Int = 64) -> String {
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

func milliseconds(_ seconds: Double) -> String {
    String(format: "%.3f ms", seconds * 1000)
}

extension Array where Element == Double {
    var mean: Double { isEmpty ? 0 : reduce(0, +) / Double(count) }

    func percentile(_ fraction: Double) -> Double {
        guard !isEmpty else { return 0 }
        let ordered = sorted()
        let position = Swift.min(
            ordered.count - 1,
            Swift.max(0, Int((fraction * Double(ordered.count)).rounded(.up)) - 1)
        )
        return ordered[position]
    }
}

/// Name of a `kern_return_t` / `IOReturn`, for printing.
func kernName(_ code: Int32) -> String {
    switch code {
    case 0: return "ok"
    case Int32(bitPattern: 0xE00002C2): return "kIOReturnBadArgument"
    case Int32(bitPattern: 0xE00002C7): return "kIOReturnUnsupported"
    case Int32(bitPattern: 0xE00002C1): return "kIOReturnNotPrivileged"
    case Int32(bitPattern: 0xE00002E2): return "kIOReturnNotPermitted"
    case Int32(bitPattern: 0xE00002F0): return "kIOReturnNotFound"
    case Int32(bitPattern: 0xE00002BC): return "kIOReturnError"
    default: return String(format: "0x%08x", UInt32(bitPattern: code))
    }
}

// MARK: - CPU time of this process, from proc_pid_rusage

/// Resource usage of this process, read with `proc_pid_rusage` (documented in <libproc.h>).
struct OwnUsage {
    /// User plus system CPU time, in nanoseconds.
    let cpuNanoseconds: Double
    let wakeups: UInt64
    let energyNanojoules: UInt64

    static func now() -> OwnUsage {
        guard let info = rusage(of: getpid()) else {
            return OwnUsage(cpuNanoseconds: 0, wakeups: 0, energyNanojoules: 0)
        }
        let raw = Double(info.ri_user_time) + Double(info.ri_system_time)
        return OwnUsage(
            cpuNanoseconds: raw * RusageUnits.nanosecondsPerUnit,
            wakeups: info.ri_pkg_idle_wkups &+ info.ri_interrupt_wkups,
            energyNanojoules: info.ri_energy_nj
        )
    }
}

func rusage(of pid: pid_t) -> rusage_info_v6? {
    var info = rusage_info_v6()
    let status = withUnsafeMutablePointer(to: &info) { pointer in
        pointer.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) { rebound in
            proc_pid_rusage(pid, RUSAGE_INFO_V6, rebound)
        }
    }
    return status == 0 ? info : nil
}

/// The unit of `ri_user_time` and `ri_system_time`.
///
/// <sys/resource.h> does not state the unit. Rather than assume nanoseconds or Mach
/// absolute-time units, the probe burns a little CPU once and compares against `getrusage`,
/// whose unit (microseconds) is not in doubt, then uses whichever of the two fits.
enum RusageUnits {
    static let nanosecondsPerUnit: Double = calibrate()

    /// Human-readable description of what calibration found.
    static var description: String {
        let timebase = machTimebase()
        let label = abs(nanosecondsPerUnit - 1) < 0.01 ? "nanoseconds" : "Mach time units"
        return String(
            format: "%@ (%.4f ns per unit; Mach timebase %u/%u)",
            label, nanosecondsPerUnit, timebase.numer, timebase.denom
        )
    }

    private static func machTimebase() -> mach_timebase_info_data_t {
        var timebase = mach_timebase_info_data_t()
        mach_timebase_info(&timebase)
        return timebase
    }

    private static func getrusageNanoseconds() -> Double {
        var usage = Darwin.rusage()
        getrusage(RUSAGE_SELF, &usage)
        let user = Double(usage.ru_utime.tv_sec) * 1e9 + Double(usage.ru_utime.tv_usec) * 1e3
        let system = Double(usage.ru_stime.tv_sec) * 1e9 + Double(usage.ru_stime.tv_usec) * 1e3
        return user + system
    }

    private static func rawUnits() -> Double {
        guard let info = rusage(of: getpid()) else { return 0 }
        return Double(info.ri_user_time) + Double(info.ri_system_time)
    }

    private static func calibrate() -> Double {
        let timebase = machTimebase()
        let machRatio = Double(timebase.numer) / Double(max(timebase.denom, 1))
        let rawBefore = rawUnits()
        let nsBefore = getrusageNanoseconds()
        // Spin for about 50 ms of CPU time.
        var accumulator = 0.0
        let start = monotonicSeconds()
        while monotonicSeconds() - start < 0.05 {
            for value in 0 ..< 1000 {
                accumulator += sin(Double(value))
            }
        }
        if accumulator.isNaN { print("") }
        let rawDelta = rawUnits() - rawBefore
        let nsDelta = getrusageNanoseconds() - nsBefore
        guard rawDelta > 0 else { return 1 }
        let observed = nsDelta / rawDelta
        // Choose whichever candidate is closer on a log scale.
        return abs(log(observed)) < abs(log(observed / machRatio)) ? 1 : machRatio
    }
}

// MARK: - Small Core Foundation helpers

func cfNumber(_ value: Any?) -> Double? {
    if let number = value as? NSNumber { return number.doubleValue }
    return nil
}

/// Reads one property of an IORegistry entry (documented call: `IORegistryEntryCreateCFProperty`).
func registryProperty(_ entry: io_registry_entry_t, _ key: String) -> Any? {
    IORegistryEntryCreateCFProperty(entry, key as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue()
}

/// Every service matching an IOKit class name, as retained objects the caller releases.
func matchingServices(className: String) -> [io_object_t] {
    var iterator: io_iterator_t = 0
    guard IOServiceGetMatchingServices(kIOMainPortDefault, IOServiceMatching(className), &iterator) == KERN_SUCCESS
    else { return [] }
    defer { IOObjectRelease(iterator) }
    var services: [io_object_t] = []
    while case let service = IOIteratorNext(iterator), service != 0 {
        services.append(service)
    }
    return services
}
