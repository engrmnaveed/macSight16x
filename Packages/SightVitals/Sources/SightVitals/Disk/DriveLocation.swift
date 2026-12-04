// SPDX-License-Identifier: Apache-2.0

/// Where a drive is, as its driver reports it under "Physical Interconnect Location"
/// (`IOKit/storage/IOStorageProtocolCharacteristics.h`).
public enum DriveLocation: String, Sendable, Codable, Hashable, CaseIterable {
    /// Inside the Mac ("Internal").
    case builtIn
    /// Attached to the Mac ("External").
    case external
    /// A device that can be either, such as a card in a slot ("Internal/External").
    case builtInOrExternal
    /// A file presented as a drive: a disk image ("File").
    case file
    /// Memory presented as a drive: a RAM disk ("RAM").
    case memory
}

extension DriveLocation {
    /// The location a driver's "Physical Interconnect Location" value names, or `nil` for a value the header does
    /// not define.
    init?(registryValue: String) {
        switch registryValue {
        case "Internal": self = .builtIn
        case "External": self = .external
        case "Internal/External": self = .builtInOrExternal
        case "File": self = .file
        case "RAM": self = .memory
        default: return nil
        }
    }
}
