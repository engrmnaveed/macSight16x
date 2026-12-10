// SPDX-License-Identifier: Apache-2.0

/// Why the strict reader for data files refused a file's structure. Each case is fixed text and carries nothing from
/// the file.
///
/// These are the structural refusals only, the same for every kind of data file. What a field means, and the
/// refusals for that, belong to the reader of each kind, which puts each of these as one of its own.
public enum DataFileRefusal: Error, Sendable, Hashable, CaseIterable, PubliclyLoggable {
    /// The file is larger than `DataFileLimits.fileBytes`.
    case tooLarge
    /// The file is not UTF-8 text.
    case notUTF8
    /// The file is not JSON, or has something after its one value.
    case notJSON
    /// Objects and arrays are nested deeper than `DataFileLimits.depth`.
    case nestedTooDeep
    /// An object names the same key twice. JSON readers differ on which one counts, and a reviewer may have read the
    /// other.
    case duplicateKey
    /// An object has more members than `DataFileLimits.objectMembers`.
    case tooManyMembers
    /// A string is longer than `DataFileLimits.stringBytes`, or a number longer than `DataFileLimits.numberBytes`.
    case textTooLong
}
