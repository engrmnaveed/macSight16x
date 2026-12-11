// SPDX-License-Identifier: Apache-2.0

import Foundation

/// The words for how many connections a line had, which go in a sentence's slot (`WordsKey` says how they are looked
/// up; `ConnectionCount` says which). All are proposals (the lead's ruling R5 on M2-10).
enum CountPhrase: WordsKey {
    /// "a connection": one, or a count Sight does not know, of which there is at least one.
    case aConnection
    /// "the connection", what Sight held when the line had one (B10).
    case theConnection
    /// "3 connections". The argument is the formatter's count.
    case connections
    /// "at least 3 connections", where a gap fell inside a hold. The argument is the formatter's count.
    case atLeastConnections

    func resource(_ first: String, _: String, _: String, _: String) -> LocalizedStringResource {
        switch self {
        case .aConnection:
            LocalizedStringResource("a connection", comment: "One connection, or at least one, inside a sentence.")
        case .theConnection:
            LocalizedStringResource("the connection", comment: "The one connection a sentence is about.")
        case .connections:
            LocalizedStringResource(
                "\(first) connections",
                comment: "A count of connections inside a sentence (2 or more). The argument is the count."
            )
        case .atLeastConnections:
            LocalizedStringResource(
                "at least \(first) connections",
                comment: "A count of connections that may be short of the whole (2 or more). The argument is the count."
            )
        }
    }
}
