// SPDX-License-Identifier: Apache-2.0

import Foundation
import IOKit

/// Reads the battery's entry in the I/O registry, for what the documented power sources interface leaves out.
///
/// The registry calls are public; the entry's class and keys are not documented (docs/decisions.md #42 A and #59). One
/// key is asked for at a time, never the entry's whole list, so the entry's keys that identify the battery are not
/// copied out. The two dictionaries inside it come whole, and only the allowed keys are taken from them.
enum BatteryRegistryReader {
    /// The class of the entry. Not documented.
    private static let entryClass = "AppleSmartBattery"

    /// Reads the entry once, or returns `nil` when this Mac has none.
    static func read() -> BatteryRegistrySnapshot? {
        // IOServiceGetMatchingService takes over the matching dictionary, so it is not released here.
        guard let matching = IOServiceMatching(entryClass) else { return nil }
        let entry = IOServiceGetMatchingService(kIOMainPortDefault, matching)
        guard entry != 0 else { return nil }
        defer { IOObjectRelease(entry) }
        return BatteryRegistrySnapshot(PowerSourceValues { key in
            // A Create function: the caller owns the result, so it is taken retained and released by Swift.
            IORegistryEntryCreateCFProperty(entry, key as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue()
        })
    }
}
