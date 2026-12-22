// SPDX-License-Identifier: Apache-2.0

import Foundation
import IOKit

/// Finds an entry of the I/O registry and hands it over to be read one key at a time, never whole.
///
/// It makes the registry calls (`IOKit/IOKitLib.h`) and nothing else. It holds no class and no key of its own: the
/// caller names both, so a test that stands in for it sees everything a source asks the registry for.
enum DeviceRegistry {
    /// Finds the first entry of a class, or `nil` when there is none.
    typealias Finder = @Sendable (_ className: String) -> KeyedValues?

    /// The first entry of this class, or of a class that inherits from it, in this Mac's registry. The registry does
    /// not say why it found none, so `nil` is also what a failed search gives.
    static func firstEntry(ofClass className: String) -> KeyedValues? {
        // IOServiceGetMatchingService takes over the matching dictionary, so it is not released here.
        guard let matching = IOServiceMatching(className) else { return nil }
        let service = IOServiceGetMatchingService(kIOMainPortDefault, matching)
        guard service != 0 else { return nil }
        let entry = Handle(service)
        return KeyedValues { key in
            // A Create function: the caller owns the result, so it is taken retained and released by Swift.
            IORegistryEntryCreateCFProperty(entry.service, key as CFString, kCFAllocatorDefault, 0)?
                .takeRetainedValue()
        }
    }

    /// Holds the entry for as long as its values can be asked for, and releases it after.
    private final class Handle {
        let service: io_service_t

        init(_ service: io_service_t) {
            self.service = service
        }

        deinit {
            IOObjectRelease(service)
        }
    }
}
