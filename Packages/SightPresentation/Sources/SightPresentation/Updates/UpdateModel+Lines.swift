// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
import SightExplain

/// One line about updates, with what can be pressed beside it.
public struct UpdateLine: Sendable, Hashable {
    /// The words, from `UpdateText`.
    public let text: String

    /// What stands beside the words, or `nil` when there is nothing to press. In a menu the line itself is pressed.
    public let action: UpdateAction?

    /// Whether it can be pressed now. In demo mode, and while Sight is about to be removed, nothing about updates can.
    public let isEnabled: Bool

    /// Makes a line.
    public init(text: String, action: UpdateAction?, isEnabled: Bool) {
        self.text = text
        self.action = action
        self.isEnabled = isEnabled
    }
}

/// The places that speak of updates beside the update window. The menu bar meter is none of them: its corner means that
/// something needs the person, and an update does not.
public extension UpdateModel {
    /// How long after an answer Sight says that it is up to date: two days, so that one missed daily check does not
    /// change the line. An older answer is only dated. The update window keeps to the same.
    static let answerLasts: TimeInterval = 2 * 24 * 3600

    /// Whether an answer may still say what it said, and not only when it came. It has to be recent: a minute ahead is
    /// a clock that was set, and further ahead the answer's age is not known. And what stood in the way of a newer
    /// release has to stand there still, on the macOS and in the release that run now.
    internal func stillHolds(_ answer: UpdateAnswer, now: Date) -> Bool {
        guard (-60 ... Self.answerLasts).contains(now.timeIntervalSince(answer.date)) else { return false }
        return outOfReach(in: answer)?.stands(before: setup.running, on: setup.macOS) ?? true
    }

    /// Whether the switch for automatic checks and the sentence under it are shown (`UpdateText.whatACheckSends`). A
    /// copy that cannot be updated from inside has neither.
    var hasSwitch: Bool {
        setup.launch == .demo || setup.mayAsk
    }

    /// Whether the switch can be turned. In demo mode it only shows how it would stand: turned, it would jump back.
    /// While Sight is about to be removed it can be: the choice is stored, and holds if Sight stays.
    var isSwitchEnabled: Bool {
        setup.mayAsk
    }

    /// What the row of the version that runs says in Settings (E1), under its name (`UpdateText.versionTitle`). It is
    /// always there, and says why when this copy cannot be updated.
    ///
    /// "Check now" stays as it is while a check is under way, and a press asks nothing twice: a button that is disabled
    /// loses the keyboard's focus and does not get it back.
    func settingsRow(now: Date, formatter: SightFormatter) -> UpdateLine {
        let text = if let limit = shownLimit {
            UpdateText.limit(limit)
        } else if let newer {
            news(of: newer)
        } else if isChecking {
            UpdateText.checking
        } else {
            lastAnswer(now: now, formatter: formatter)
        }
        let action = settingsAction
        return UpdateLine(text: text, action: action, isEnabled: action != nil && takesPresses)
    }

    /// What the button of that row does, or `nil` where the row has none.
    internal var settingsAction: UpdateAction? {
        guard shownLimit == nil else { return nil }
        guard newer != nil else { return .checkNow }
        return updateFault == .accountMayNotReplace ? .openDownloadPage : .update
    }

    /// Why this copy cannot be updated from inside, where the row says so. Demo mode shows a sample in its place.
    private var shownLimit: UpdateLimit? {
        setup.launch == .demo ? nil : setup.limit
    }

    /// The line in the menu of the menu bar item and in the app's own menu, or `nil` while there is none. Pressing it
    /// opens the update window.
    ///
    /// Nothing beside it says what a check sends, so it is there only once the person has been told, or once the
    /// updater runs.
    var menuLine: UpdateLine? {
        guard isOffered else { return nil }
        let text = newer.map { UpdateText.updateTo($0, from: setup.running) } ?? UpdateText.checkForUpdates
        return UpdateLine(text: text, action: .update, isEnabled: takesPresses)
    }

    /// The line at the foot of Glance: only while a newer version is known.
    var glanceLine: UpdateLine? {
        guard isOffered, let newer else { return nil }
        return UpdateLine(
            text: UpdateText.isAvailable(newer, over: setup.running), action: .update, isEnabled: takesPresses
        )
    }

    private var isOffered: Bool {
        setup.launch == .demo || (setup.mayAsk && (isTold || isStarted || startsAgain))
    }

    private var takesPresses: Bool {
        setup.mayAsk && !isStopped
    }

    /// What the row says of a newer version that is known: that it is out, or what became of the update to it. A list
    /// that was not signed is said too, since a person should hear of that whatever else is known. A check that only
    /// had no answer is not: the version is still out, and "Update…" asks afresh.
    private func news(of newer: UpdateRelease) -> String {
        if let updateFault {
            return UpdateText.fault(updateFault, release: newer, running: setup.running)
        }
        let isOut = UpdateText.isAvailable(newer, over: setup.running)
        guard fault == .listNotSigned else { return isOut }
        return "\(isOut) \(UpdateText.fault(.listNotSigned, release: nil, running: setup.running))"
    }

    /// What went wrong with the update itself, as against with a check for one.
    private var updateFault: UpdateFault? {
        switch fault {
        case nil, .noAnswer, .listNotSigned: nil
        case .downloadFailed, .downloadNotSigned, .installFailed, .accountMayNotReplace: fault
        }
    }

    private func lastAnswer(now: Date, formatter: SightFormatter) -> String {
        let last = answer.map { UpdateText.lastChecked($0.date, now: now, formatter: formatter) }
        if let fault {
            let said = UpdateText.fault(fault, release: nil, running: setup.running)
            return [said, stillOutOfReach(now: now), last].compactMap(\.self).joined(separator: " ")
        }
        guard let answer, let last else { return UpdateText.notChecked }
        guard stillHolds(answer, now: now) else { return last }
        return "\(outOfReach(in: answer).map(words(for:)) ?? UpdateText.upToDate) \(last)"
    }

    /// The newer release that was out with an answer and could not be taken, or `nil` where there was none. Its words
    /// stand in the place of the ones for "nothing newer", which are not true then.
    internal func outOfReach(in answer: UpdateAnswer) -> UpdateOutOfReach? {
        answer.beyond.flatMap { $0.release.isNewer(than: setup.running) ? $0 : nil }
    }

    /// What is said of a newer release that this copy can't take.
    internal func words(for beyond: UpdateOutOfReach) -> String {
        UpdateText.outOfReach(beyond.release, beyond.obstacle, over: setup.running)
    }

    /// The same words for the release the last answer named, or `nil` where it named none or no longer holds. A check
    /// that failed since says nothing about that release, so they go on being said beside the fault.
    internal func stillOutOfReach(now: Date) -> String? {
        guard let answer, stillHolds(answer, now: now) else { return nil }
        return outOfReach(in: answer).map(words(for:))
    }
}
