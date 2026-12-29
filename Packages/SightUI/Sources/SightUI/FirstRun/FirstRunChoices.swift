// SPDX-License-Identifier: Apache-2.0

import SwiftUI

/// The choices on the first run's last screen, in one card: opening at login, and, for a copy that asks for updates,
/// checking for them by itself with what a check sends.
///
/// Settings has the same two (views.md §17.5, §19.7), and each looks and reads here as it does there.
public struct FirstRunChoices: View {
    private let loginItem: LoginItemRow
    private let updates: UpdateSettings.Switch?
    private let actions: FirstRunChoiceActions

    /// Makes the card, with no row for updates where there is no switch for them.
    public init(loginItem: LoginItemRow, updates: UpdateSettings.Switch?, actions: FirstRunChoiceActions) {
        self.loginItem = loginItem
        self.updates = updates
        self.actions = actions
    }

    public var body: some View {
        VStack(spacing: 0) {
            LoginItemSettingRow(
                row: loginItem, set: actions.setLoginItem, openLoginItems: actions.openLoginItems
            )
            if let updates {
                SettingsRow(title: updates.label, caption: updates.line, probe: "updates.automatic") {
                    // The Tab key leads to the switch alone, so it says what a check sends too.
                    SettingsSwitch(label: updates.label, isOn: updates.isOn, set: actions.setAutomaticUpdates)
                        .disabled(!updates.canChange)
                        .accessibilityHint(updates.line)
                        .frameProbe("updates.switch")
                }
                .topHairline()
            }
        }
        .systemCard()
    }
}
