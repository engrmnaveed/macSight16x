// SPDX-License-Identifier: Apache-2.0

/// Why the fields of an object in a data file were refused (`DataFileFields`). Each case is fixed text and carries
/// nothing from the file.
///
/// The reader of each kind of data file puts each of these as one of its own, as it does the structural refusals.
public enum DataFileFieldRefusal: Error, Sendable, Hashable, CaseIterable, PubliclyLoggable {
    /// An object has a field the schema does not define.
    case unknownField
    /// An object lacks a field the schema requires.
    case missingField
    /// A field holds the wrong type of value, such as `null` or text where a number belongs.
    case wrongType
}
