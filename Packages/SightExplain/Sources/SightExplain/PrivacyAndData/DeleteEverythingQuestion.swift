// SPDX-License-Identifier: Apache-2.0

import Foundation

/// The question before everything Sight recorded is deleted (M6-16).
///
/// It names all that goes and all that stays before the person answers. Return and Escape both cancel, so nobody
/// deletes their record by pressing a key at a question they have not read.
public struct DeleteEverythingQuestion: Sendable, Hashable {
    /// What is asked.
    public let title = Words.title

    /// What goes, what stays, and that it is for good, a line each.
    public let lines = [Words.goes, Words.stays, Words.forGood]

    /// The button that deletes.
    public let confirm = Words.confirm

    /// The button that changes nothing.
    public let cancel = Words.cancel

    /// Makes the question.
    public init() {}
}

private enum Words {
    static let title = String(
        localized: "Delete everything Sight recorded?",
        comment: "Title of the question before all the app recorded is deleted."
    )
    static let goes = String(
        localized: """
        What each program was connected to and when, agents' sessions, and this Mac's vitals are deleted for this \
        account. Sight starts again from now.
        """,
        comment: "Question before everything is deleted: what goes."
    )
    static let stays = String(
        localized: "Your settings and your list of browsers stay. Sight also keeps the time you did this.",
        comment: "Question before everything is deleted: what stays."
    )
    static let forGood = String(
        localized: "This can't be undone. A backup made earlier may still have a copy.",
        comment: "Question before everything is deleted: there is no way back, except by a backup."
    )
    static let confirm = String(
        localized: "Delete everything",
        comment: "Question before everything is deleted: the button that deletes."
    )
    static let cancel = String(
        localized: "Cancel",
        comment: "Question before everything is deleted: the button that changes nothing."
    )
}
