// SPDX-License-Identifier: Apache-2.0

import Foundation

/// "Removing Sight": what the uninstall does, in the words of its own question, and what is left without it (M6-04).
///
/// The places to delete by hand are those the uninstall goes by, and come from nowhere else, so the page can't name
/// one that the uninstall does not know.
enum HelpRemoving {
    static func sections(_ facts: HelpFacts) -> [HelpSection] {
        let canUninstall = facts.canUninstall
        // The question as it is where every account opens the app, since only then does it say what that means.
        let question = UninstallQuestion(app: .movesForEveryAccount, isDemo: false)
        let ending = UninstallNotice(.finished(app: .inTrash, record: .deleted, leftovers: []))
        return [
            HelpSection(nil, canUninstall ? [.text(Words.whereToUninstall)] + question.lines.map(HelpBlock.text) : []),
            HelpSection(Words.choice, canUninstall ? question.choices.filter { $0.answer != .cancel }.map {
                .row(name: $0.label, text: $0.consequence)
            } : []),
            HelpSection(Words.goodToKnow, canUninstall ? [
                .text(Words.updateUnderWay, if: facts.updates != nil),
                ending.caption.map(HelpBlock.text),
            ] : []),
            HelpSection(Words.trashAlone, [
                .text(Words.whatTheTrashLeaves),
                .text(Words.uninstallFirst, if: canUninstall),
                .text(Words.byHand),
                .place("~/\(UninstallNotice.recordFolder)"),
            ] + UninstallLeftover.allCases.map { .place("~/Library/\($0.pathInLibrary)") }),
        ].compactMap(\.self)
    }
}

private enum Words {
    static let whereToUninstall = String(
        localized: """
        In Settings, under Advanced, choose “\(UninstallText.rowButton)”. Sight asks before it does anything.
        """,
        comment: """
        Help, Removing Sight: the first sentences. “Advanced” is the name of a tab in the app's Settings, and the \
        argument the words of a button there.
        """
    )
    static let choice = String(
        localized: "Your choice",
        comment: "Help, Removing Sight: heading over the two buttons of the question, each with what it does."
    )
    static let goodToKnow = String(
        localized: "Good to know",
        comment: "Help, Removing Sight: heading of the remarks."
    )
    static let updateUnderWay = String(
        localized: """
        If an update is on its way when you uninstall, it's canceled first. If it's being installed already, Sight \
        asks you to try again when it has finished.
        """,
        comment: "Help, Removing Sight, under “Good to know”. What Sight then says is in the uninstall's last window."
    )

    // MARK: Without the uninstall

    static let trashAlone = String(
        localized: "If you only move the app to the Trash",
        comment: "Help, Removing Sight: heading."
    )
    static let whatTheTrashLeaves = String(
        localized: "Sight's settings and what it recorded stay on this Mac.",
        comment: "Help, Removing Sight, under “If you only move the app to the Trash”."
    )
    static let uninstallFirst = String(
        localized: "To remove them as well, uninstall from Sight's settings while the app is still there.",
        comment: "Help, Removing Sight, under “If you only move the app to the Trash”. “Them” are settings and record."
    )
    static let byHand = String(
        localized: """
        If the app is gone already, you can delete these yourself. The first is what Sight recorded, the others are \
        its settings and what macOS kept for it. Some may not be there.
        """,
        comment: "Help, Removing Sight: before the paths of a folder and of a few files, a line each."
    )
}
