// SPDX-License-Identifier: Apache-2.0

/// Reads the battery's entry in the I/O registry, for what the documented power sources interface leaves out.
///
/// The registry calls are public; the entry's class and keys are not documented (docs/decisions.md #42 A and #59). One
/// key is asked for at a time, never the entry's whole list, so the entry's keys that identify the battery are not
/// copied out. The two dictionaries inside it come whole, and only the allowed keys are taken from them.
enum BatteryRegistryReader {
    /// The class of the entry. Not documented.
    private static let entryClass = "AppleSmartBattery"

    /// Reads this Mac's entry once, or returns `nil` when it has none.
    static func read() -> BatteryRegistrySnapshot? {
        read(from: { DeviceRegistry.firstEntry(ofClass: $0) })
    }

    /// Reads the entry once from a registry, or returns `nil` when that has none.
    static func read(from find: DeviceRegistry.Finder) -> BatteryRegistrySnapshot? {
        find(entryClass).map { BatteryRegistrySnapshot($0) }
    }
}
