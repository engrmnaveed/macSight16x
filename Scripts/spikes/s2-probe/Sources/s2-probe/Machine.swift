// SPDX-License-Identifier: Apache-2.0

import Darwin
import Foundation
import IOKit

/// The tested Mac, described by model family, chip and macOS version only.
/// Never the serial number, the host name, the model identifier or anything about the person.
struct MachineDescription {
    let family: String
    let chip: String
    let macOS: String
    let coreLevels: [String]
    let hasBattery: Bool

    static func current() -> MachineDescription {
        let version = ProcessInfo.processInfo.operatingSystemVersion
        var macOS = "macOS \(version.majorVersion).\(version.minorVersion)"
        if version.patchVersion > 0 { macOS += ".\(version.patchVersion)" }
        var levels: [String] = []
        let levelCount = sysctlInt("hw.nperflevels") ?? 0
        for level in 0 ..< levelCount {
            let name = sysctlString("hw.perflevel\(level).name") ?? "level \(level)"
            let cores = sysctlInt("hw.perflevel\(level).physicalcpu") ?? 0
            levels.append("\(cores) \(sanitized(name))")
        }
        return MachineDescription(
            family: modelFamily(),
            chip: sanitized(sysctlString("machdep.cpu.brand_string") ?? "unknown chip"),
            macOS: macOS,
            coreLevels: levels,
            hasBattery: !matchingServices(className: "AppleSmartBattery").isEmpty
        )
    }

    /// "MacBook Pro (14-inch, …)" -> "MacBook Pro". Read from the device tree's `product-name`
    /// (an undocumented property, used here only to label the report). Falls back to "Mac".
    private static func modelFamily() -> String {
        let entry = IORegistryEntryFromPath(kIOMainPortDefault, "IODeviceTree:/product")
        guard entry != 0 else { return "Mac" }
        defer { IOObjectRelease(entry) }
        guard let data = registryProperty(entry, "product-name") as? Data else { return "Mac" }
        let text = String(decoding: data.prefix { $0 != 0 }, as: UTF8.self)
        let family = text.components(separatedBy: " (").first ?? text
        return family.isEmpty ? "Mac" : sanitized(family, limit: 40)
    }
}

func sysctlString(_ name: String) -> String? {
    var size = 0
    guard sysctlbyname(name, nil, &size, nil, 0) == 0, size > 0 else { return nil }
    var buffer = [UInt8](repeating: 0, count: size)
    guard sysctlbyname(name, &buffer, &size, nil, 0) == 0 else { return nil }
    return String(decoding: buffer.prefix { $0 != 0 }, as: UTF8.self)
}

func sysctlInt(_ name: String) -> Int? {
    var value: Int32 = 0
    var size = MemoryLayout<Int32>.size
    guard sysctlbyname(name, &value, &size, nil, 0) == 0 else { return nil }
    return Int(value)
}

/// The pid of a running process with this exact short name, or nil. Uses the short BSD info
/// (`PROC_PIDT_SHORTBSDINFO`), which is readable for processes of every account.
func pid(named target: String) -> pid_t? {
    let capacity = Int(proc_listallpids(nil, 0)) + 64
    var pids = [pid_t](repeating: 0, count: capacity)
    let count = Int(proc_listallpids(&pids, Int32(capacity * MemoryLayout<pid_t>.size)))
    for pid in pids.prefix(max(0, count)) where pid > 0 {
        var info = proc_bsdshortinfo()
        let size = Int32(MemoryLayout<proc_bsdshortinfo>.size)
        guard proc_pidinfo(pid, PROC_PIDT_SHORTBSDINFO, 1, &info, size) == size else { continue }
        if withUnsafeBytes(of: info.pbsi_comm, { String(decoding: $0.prefix { $0 != 0 }, as: UTF8.self) }) == target {
            return pid
        }
    }
    return nil
}
