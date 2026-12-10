// SPDX-License-Identifier: Apache-2.0

import SightCore

/// The most a knowledge base file (`destinations.json`) may hold. A file past any limit is refused whole
/// (destinations.md §6).
///
/// The first group bounds what reading the file can cost, whatever it holds, and is what the strict reader for data
/// files is given (`structure`); the second is the schema's.
public enum DestinationLimits {
    /// The first group, as the strict reader for data files takes them.
    static let structure = DataFileLimits(
        fileBytes: fileBytes,
        depth: depth,
        stringBytes: stringBytes,
        numberBytes: numberBytes,
        objectMembers: objectMembers
    )

    /// The largest file, in bytes: 1 MiB. Its size is checked before anything else is read.
    public static let fileBytes = 1_048_576

    /// The deepest nesting of objects and arrays. A schema 1 file nests four deep.
    public static let depth = 8

    /// The longest string, in UTF-8 bytes once its escapes are read. Keys count too.
    public static let stringBytes = 256

    /// The longest number, in characters.
    public static let numberBytes = 32

    /// The most members one object may have. It bounds the check for repeated keys.
    public static let objectMembers = 32

    /// The most services one file may list.
    public static let services = 2048

    /// The most domains one file may list, shared domains included.
    public static let domainsInFile = 16384

    /// The most domains one service may list, not counting its shared domains. It must list at least one.
    public static let domains = 32

    /// The most shared domains one service may list.
    public static let sharedDomains = 8

    /// The most sources one service may cite. It must cite at least one.
    public static let sources = 4

    /// The longest source, in bytes.
    public static let sourceBytes = 256

    /// The longest service key, in bytes.
    public static let keyBytes = 64

    /// The longest name or owner, in UTF-8 bytes.
    public static let nameBytes = 64

    /// The longest description, in UTF-8 bytes.
    public static let descriptionBytes = 160
}
