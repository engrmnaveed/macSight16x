// SPDX-License-Identifier: Apache-2.0

import CoreFoundation
import Foundation

/// Typed reads of one power source dictionary, or of the battery's registry entry, one named key at a time.
///
/// The dictionaries come from another process (the power management daemon) and the entry from a driver, so a value is
/// used only when it has the type expected for its key, which for the documented keys is the one
/// `IOKit/ps/IOPSKeys.h` gives: a number that is a boolean is not an integer, and the other way round. Nothing walks
/// the whole dictionary, so keys the sources do not name, such as serial numbers, are never taken from it. A dictionary
/// inside a registry entry is handed over whole, and only the keys named are taken from that too.
struct PowerSourceValues {
    private let value: (String) -> Any?

    /// Reads values through a lookup by key: an `NSDictionary` from IOKit, a registry entry, or a fixture.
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

    /// The dictionary under a key, to be read one key at a time like this one, or `nil` when the key is missing or its
    /// value is not a dictionary.
    func dictionary(_ key: String) -> PowerSourceValues? {
        guard let dictionary = value(key) as? NSDictionary else { return nil }
        return PowerSourceValues { dictionary[$0] }
    }
}
