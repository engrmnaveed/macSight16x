// SPDX-License-Identifier: Apache-2.0

/// One JSON value as the structural pass read it: strings with their escapes read, numbers as their exact text.
///
/// A value is never deeper than `RegistryLimits.depth`, so taking one apart never recurses deeply.
enum JSONNode: Sendable, Equatable {
    /// An object's members, in the order the file gives them. No two have the same key.
    case object([JSONMember])
    /// An array's elements, in order.
    case array([JSONNode])
    /// A string, its escapes read.
    case string(String)
    /// A number, exactly as written.
    case number(String)
    /// `true` or `false`.
    case bool(Bool)
    /// `null`.
    case null
}

/// One member of a JSON object.
struct JSONMember: Sendable, Equatable {
    /// Its key, its escapes read.
    var key: String
    /// Its value.
    var value: JSONNode
}
