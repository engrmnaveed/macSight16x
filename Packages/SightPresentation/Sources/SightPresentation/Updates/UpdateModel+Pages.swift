// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
import SightExplain
import SightUI

/// What the model says, as the values that the views of `SightUI` draw (M6-02, docs/engineering/views.md §19.5, §19.6).
public extension UpdateModel {
    /// The update window's page, or `nil` while the window is closed.
    func windowPage(now: Date, formatter: SightFormatter) -> UpdatePage<UpdateAction>? {
        windowContent(now: now, formatter: formatter).map(UpdatePage.init)
    }

    /// The card in Settings. What its button does is `settingsRow`'s action.
    func updateSettings(now: Date, formatter: SightFormatter) -> UpdateSettings {
        let row = settingsRow(now: now, formatter: formatter)
        return UpdateSettings(
            automatic: automaticSwitch(),
            version: UpdateText.versionTitle(setup.running),
            line: row.text,
            button: row.action.map { UpdateSettings.Button(title: $0.title, isEnabled: row.isEnabled) }
        )
    }

    /// The switch for automatic checks with what a check sends, or `nil` where a copy has none. It stands where the
    /// model does, or at what a person chose on the first run's last screen, which the model hears of as they leave it.
    func automaticSwitch(chosen: Bool? = nil) -> UpdateSettings.Switch? {
        guard hasSwitch else { return nil }
        return UpdateSettings.Switch(
            label: UpdateText.checkAutomatically, line: UpdateText.whatACheckSends, isOn: chosen ?? isAutomatic,
            canChange: isSwitchEnabled
        )
    }

    /// The line at the foot of Glance, or `nil` while no newer version is known. Where its button could do nothing the
    /// line has none.
    var glanceUpdate: GlanceUpdate? {
        glanceLine.map { GlanceUpdate(text: $0.text, button: $0.isEnabled ? $0.action?.title : nil) }
    }
}

private extension UpdatePage where Action == UpdateAction {
    /// The first button that goes on is the main one. The one that ends it stands beside it, and Escape presses it.
    init(_ content: UpdateWindowContent) {
        let goingOn = content.actions.filter { !$0.isClosing }.map { Button(title: $0.title, action: $0) }
        let share: Double? = if case let .share(share) = content.progress {
            share
        } else {
            nil
        }
        self.init(
            headline: content.headline,
            detail: content.detail,
            notes: content.notes.map {
                Notes(heading: UpdateText.whatChanged, spokenName: UpdateText.releaseNotes, lines: $0.lines)
            },
            explanation: content.explanation,
            share: share,
            buttons: Buttons(
                main: goingOn.first,
                isMainArmed: content.isArmed,
                others: Array(goingOn.dropFirst()),
                closing: content.actions.first(where: \.isClosing).map { Button(title: $0.title, action: $0) }
            )
        )
    }
}

private extension UpdateAction {
    /// Whether it does what closing the window does.
    var isClosing: Bool {
        switch self {
        case .notNow, .cancel, .close: true
        case .checkNow, .update, .updateAndReopen, .tryAgain, .openDownloadPage: false
        }
    }
}
