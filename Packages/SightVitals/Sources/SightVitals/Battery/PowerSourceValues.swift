// SPDX-License-Identifier: Apache-2.0

import CoreFoundation
import Foundation

/// Typed reads of one power source dictionary, one documented key at a time.
///
/// The dictionaries come from another process (the power management daemon), so a value is used only when it has
/// the type `IOKit/ps/IOPSKeys.h` gives for its key: a number that is a boolean is not an integer, and the other
/// way round. Nothing reads the whole dictionary, so keys this source does not name, such as serial numbers, are
/// never copied out of it.
struct PowerSourceValues {
    private let value: (String) -> Any?

    /// Reads values through a lookup by key: an `NSDictionary` from IOKit, or a fixture.
    init(lookup: @escaping (String) -> Any?) {
        value = lookup
    }

    /// The integer under a key, or `nil` when the key is missing or its value is not a whole number.
    func integer(_ key: String) -> Int? {
        guard let number = value(key) as? NSNumber,
              CFGetTypeID(number) == CFNumberGetTypeID(),
              !CFNumberIsFloatType(number)
        else { return nil }
        return Int(exactly: number)
    }

    /// The boolean under a key, or `nil` when the key is missing or its value is not a boolean.
    func boolean(_ key: String) -> Bool? {
        guard let number = value(key) as? NSNumber, CFGetTypeID(number) == CFBooleanGetTypeID() else { return nil }
        return number.boolValue
    }

    /// The text under a key, or `nil` when the key is missing or its value is not text. Untrusted: compare it with
    /// our own constants, or wrap it in an `ObservedString`.
    func text(_ key: String) -> String? {
        value(key) as? String
    }
}
