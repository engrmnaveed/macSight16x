// SPDX-License-Identifier: Apache-2.0

import Foundation

/// The amount in the Data today column, as the words that say what it is (B9; copy guide §7). `SightUI` formats
/// nothing: the words arrive as the formatter wrote them, and the kind says only how they are drawn. A count that is
/// not known is never shown as zero.
public struct NetworkAmount: Sendable, Hashable {
    /// What the words say of the amount.
    public enum Kind: Sendable, Hashable, CaseIterable {
        /// A size: "13 MB", the total for a service, or what was sent to a place Sight does not recognize.
        case exact
        /// "At least 14 MB": some of the counts are missing.
        case atLeast
        /// "Not known": no count is known. Never shown as zero.
        case notKnown
        /// "Nothing sent": every connection's sent count is known to be zero.
        case nothingSent
    }

    /// What the words say of the amount.
    public let kind: Kind

    /// The cell's words, as the formatter wrote them.
    public let text: String

    /// Makes an amount.
    public init(kind: Kind, text: String) {
        self.kind = kind
        self.text = text
    }
}
