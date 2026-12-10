// SPDX-License-Identifier: Apache-2.0

import SightCore

/// The most a registry file may hold. A file past any limit is refused whole.
///
/// The first group bounds what reading the file can cost, whatever it holds, and is what the strict reader for data
/// files is given (`structure`); the second is the schema's.
public enum RegistryLimits {
    /// The first group, as the strict reader for data files takes them.
    static let structure = DataFileLimits(
        fileBytes: fileBytes,
        depth: depth,
        stringBytes: stringBytes,
        numberBytes: numberBytes,
        objectMembers: objectMembers
    )

    /// The largest file, in bytes: 256 KiB. Its size is checked before anything else is read.
    public static let fileBytes = 262_144

    /// The deepest nesting of objects and arrays. A schema 1 file nests five deep.
    public static let depth = 8

    /// The longest string, in UTF-8 bytes once its escapes are read. Keys count too.
    public static let stringBytes = 256

    /// The longest number, in characters.
    public static let numberBytes = 32

    /// The most members one object may have. It bounds the check for repeated keys.
    public static let objectMembers = 32

    /// The most entries one file may list.
    public static let entries = 256

    /// The most match rules one entry may have.
    public static let rules = 8

    /// The most model hosts one entry may list.
    public static let modelHosts = 16

    /// The longest agent key, in bytes.
    public static let keyBytes = 64

    /// The longest name or vendor, in UTF-8 bytes.
    public static let displayBytes = 64
}
