// SPDX-License-Identifier: Apache-2.0

import Foundation

/// The words that stand where a name would, when the name reads as another's or has nothing readable left
/// (`WordsKey` says how they are looked up). All are proposals; the plan for M2-10 (part 4) and copy guide §5's
/// "No readable name" are where they come from. "A program named …" is true of an app and of a command-line tool alike,
/// and matches "a program with no readable name" (the lead's ruling S7 on M2-10).
enum PhraseKey: WordsKey {
    /// "A program named macOS", where a sentence starts.
    case programNamedAtStart
    /// "a program named macOS", inside a sentence.
    case programNamed
    /// "A program with no readable name", where a sentence starts.
    case noReadableNameAtStart
    /// "a program with no readable name", inside a sentence.
    case noReadableName
    /// "a service with no readable name", where a destination goes.
    case serviceWithNoReadableName

    func resource(_ first: String, _: String, _: String, _: String) -> LocalizedStringResource {
        switch self {
        case .programNamedAtStart:
            LocalizedStringResource(
                "A program named \(first)",
                comment: "Starts a sentence about a program whose name reads as another's. The argument is its name."
            )
        case .programNamed:
            LocalizedStringResource(
                "a program named \(first)",
                comment: "Inside a sentence, a program whose name reads as another's. The argument is its name."
            )
        case .noReadableNameAtStart:
            LocalizedStringResource(
                "A program with no readable name",
                comment: "Starts a sentence about a program whose name has nothing readable left."
            )
        case .noReadableName:
            LocalizedStringResource(
                "a program with no readable name",
                comment: "Inside a sentence, a program whose name has nothing readable left."
            )
        case .serviceWithNoReadableName:
            LocalizedStringResource(
                "a service with no readable name",
                comment: "Inside a sentence, where a destination goes, a service whose name has nothing readable left."
            )
        }
    }
}
