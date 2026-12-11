// SPDX-License-Identifier: Apache-2.0

import Foundation

/// The words that stand where a name would, when the name reads as another's or has nothing readable left, and the
/// quotation marks around a name that holds sentence punctuation (`WordsKey` says how they are looked up). All are
/// proposals; the plan for M2-10 (part 4) and copy guide §5's "No readable name" are where they come from. "A program
/// named …" is true of an app and of a command-line tool alike, and matches "a program with no readable name" (the
/// lead's ruling S7 on M2-10).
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
    /// "“Dr. Cleaner”": an observed name in the package's own quotation marks, where it stands outside the package's
    /// brackets: in both readings when it shows punctuation, and in the plain reading also when it is of more than one
    /// word (the lead's rulings N2, G2 and G4 on M2-10). A reading puts the marks around the name's place
    /// (`NameMarker.quotationMarks()`), so the key is looked up with a marker for its argument. Proposal: U+201C and
    /// U+201D, the marks US English uses. A translation may use other marks only if they are quotation marks of the
    /// class every name is cut before (`SentenceName+Marks.swift`), so that no name can hold them.
    case quoted

    func resource(_ first: String, _: String, _: String, _: String) -> LocalizedStringResource {
        switch self {
        case .quoted:
            LocalizedStringResource(
                "\u{201C}\(first)\u{201D}",
                comment: "A name with sentence punctuation, in quotation marks. The argument is the name."
            )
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
