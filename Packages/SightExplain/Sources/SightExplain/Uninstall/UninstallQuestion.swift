// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore

/// The one question asked before Sight is uninstalled (M6-03): what goes, and whether what it recorded goes too.
///
/// It has two choices for the data and no tick box, so that nobody deletes their record, or leaves it behind, by
/// clicking through. None is chosen in advance. Where the app can't be moved, the question says so and asks about the
/// settings alone. In demo mode it is shown whole, and only Cancel can be chosen.
public struct UninstallQuestion: Sendable, Hashable {
    /// What the person may answer.
    public enum Answer: Sendable, Hashable, CaseIterable {
        /// Remove Sight, and delete what it recorded.
        case deleteData
        /// Remove Sight, and leave what it recorded where it is.
        case keepData
        /// Change nothing. Escape says it too.
        case cancel
    }

    /// An answer, with what follows from it.
    public struct Choice: Sendable, Hashable {
        /// Which answer it is.
        public let answer: Answer
        /// What its button says.
        public let label: String
        /// What follows from it.
        public let consequence: String
        /// Whether it can be chosen.
        public let isOffered: Bool
    }

    /// What is asked.
    public let title: String

    /// What goes and what stays, a line each.
    public let lines: [String]

    /// The answers, in the order drawn.
    public let choices: [Choice]

    /// Why some answers can't be chosen, or `nil` where all can.
    public let note: String?

    /// Makes the question for an app that can or can't be moved.
    public init(app: UninstallApp, isDemo: Bool) {
        title = app.canMove ? Words.uninstall : Words.removeSettings
        lines = [Self.appLine(app), Words.settings, Words.record]
            + (app == .movesForEveryAccount ? [Words.otherAccounts] : [])
        choices = [
            Choice(
                answer: .deleteData,
                label: app.canMove ? Words.uninstallAndDelete : Words.removeAndDelete,
                consequence: Words.deleteConsequence,
                isOffered: !isDemo
            ),
            Choice(
                answer: .keepData,
                label: app.canMove ? Words.uninstallAndKeep : Words.removeAndKeep,
                consequence: app.canMove ? Words.keepConsequence : Words.keepConsequenceAppStays,
                isOffered: !isDemo
            ),
            Choice(answer: .cancel, label: Words.cancel, consequence: Words.cancelConsequence, isOffered: true),
        ]
        note = isDemo ? Words.demo : nil
    }

    private static func appLine(_ app: UninstallApp) -> String {
        switch app {
        case .moves, .movesForEveryAccount: Words.appMoves
        case .staysForThisAccount: Words.appStaysForThisAccount
        case .staysReadOnly: Words.appStaysReadOnly
        case .staysWithoutTrash: Words.appStaysWithoutTrash
        }
    }
}

/// The question's words.
private enum Words {
    static let uninstall = String(
        localized: "Uninstall \(SightProduct.name)?",
        comment: "Title of the question before the app is uninstalled. The argument is the product name."
    )
    static let removeSettings = String(
        localized: "Remove Sight's settings from this account?",
        comment: "Title of the question before uninstalling, where the app itself can't be moved to the Trash."
    )
    static let appMoves = String(
        localized: "The app moves to the Trash.",
        comment: "Question before uninstalling: what happens to the app."
    )
    static let appStaysForThisAccount = String(
        localized: "The app stays: this account can't remove it. An administrator can.",
        comment: "Question before uninstalling: the account may not move the app."
    )
    static let appStaysReadOnly = String(
        localized: "The app stays: it runs from a place that can't be changed, such as a disk image.",
        comment: "Question before uninstalling: the app is on something that can only be read."
    )
    static let appStaysWithoutTrash = String(
        localized: "The app stays: the disk it is on has no Trash. You can delete it yourself in Finder.",
        comment: "Question before uninstalling: the app is on a disk with no Trash, such as one on the network."
    )
    static let settings = String(
        localized: "Its settings are deleted, and it no longer opens at login.",
        comment: "Question before uninstalling: what happens to the app's settings and its login item."
    )
    /// The answers about programs join the list with the question that takes them, in a later version.
    static let record = String(
        localized: """
        What it recorded is yours to delete or keep: what each program was connected to and when, agents' sessions, \
        and this Mac's vitals.
        """,
        comment: "Question before uninstalling: what the app recorded, which the choices below delete or keep."
    )
    static let otherAccounts = String(
        localized: "Other accounts on this Mac lose the app too. What Sight recorded for them stays.",
        comment: "Question before uninstalling, where the app is one that every account on the Mac opens."
    )
    static let uninstallAndDelete = String(
        localized: "Uninstall and delete the data",
        comment: "Question before uninstalling: button that removes the app and what it recorded."
    )
    static let uninstallAndKeep = String(
        localized: "Uninstall and keep the data",
        comment: "Question before uninstalling: button that removes the app and leaves what it recorded."
    )
    static let removeAndDelete = String(
        localized: "Remove the settings and delete the data",
        comment: "Question where the app stays: button that removes the settings and what the app recorded."
    )
    static let removeAndKeep = String(
        localized: "Remove the settings and keep the data",
        comment: "Question where the app stays: button that removes the settings and leaves what the app recorded."
    )
    static let deleteConsequence = String(
        localized: "This can't be undone. A backup made earlier may still have a copy.",
        comment: "Under the button that deletes what the app recorded."
    )
    static let keepConsequence = String(
        localized: """
        It stays in your Library folder, and Sight finds it if you install it again. Until then nothing in it is \
        deleted, however old it gets.
        """,
        comment: "Under the button that uninstalls and keeps what the app recorded."
    )
    static let keepConsequenceAppStays = String(
        localized: """
        It stays in your Library folder, and Sight finds it if you open it again. Until then nothing in it is \
        deleted, however old it gets.
        """,
        comment: "Under the button that keeps what the app recorded, where the app itself stays."
    )
    static let cancel = String(
        localized: "Cancel",
        comment: "Question before uninstalling: button that changes nothing."
    )
    static let cancelConsequence = String(
        localized: "Nothing changes.",
        comment: "Under the Cancel button of the question before uninstalling."
    )
    static let demo = String(
        localized: "Demo mode removes nothing.",
        comment: "Question before uninstalling, in demo mode, where the choices that remove something are off."
    )
}
