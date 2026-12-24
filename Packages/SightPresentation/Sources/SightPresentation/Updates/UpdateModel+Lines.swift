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

    /// The updates row in Settings (E1). It is always there, and says why when this copy cannot be updated.
    func settingsRow(now: Date, formatter: SightFormatter) -> UpdateLine {
        let version = UpdateText.version(setup.running)
        func line(_ text: String, _ action: UpdateAction?, isEnabled: Bool = true) -> UpdateLine {
            UpdateLine(text: "\(version) \(text)", action: action, isEnabled: isEnabled && takesPresses)
        }
        if let limit = setup.limit, setup.launch != .demo {
            return line(UpdateText.limit(limit), nil)
        }
        if let newer {
            let text = updateFault.map { UpdateText.fault($0, release: newer, running: setup.running) }
                ?? UpdateText.isAvailable(newer, over: setup.running)
            return line(text, updateFault == .accountMayNotReplace ? .openDownloadPage : .update)
        }
        if isChecking {
            return line(UpdateText.checking, .checkNow, isEnabled: false)
        }
        return line(lastAnswer(now: now, formatter: formatter), .checkNow)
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
            return [said, last].compactMap(\.self).joined(separator: " ")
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
}
