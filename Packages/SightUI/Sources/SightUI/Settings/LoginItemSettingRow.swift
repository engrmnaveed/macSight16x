// SPDX-License-Identifier: Apache-2.0

import SwiftUI

/// The row "Open 16x Sight at login" (E1): its line, the way to System Settings when macOS stands in the way, and its
/// switch. The Settings window shows it, and the first run can.
struct LoginItemSettingRow: View {
    let row: LoginItemRow
    /// Asks for the switch's other state.
    let set: @MainActor (Bool) -> Void
    /// Opens System Settings at the login items.
    let openLoginItems: @MainActor () -> Void

    var body: some View {
        SettingsRow(title: SettingsText.loginItem, caption: row.words, probe: "login") {
            if row.offersLoginItems {
                Button(SettingsText.openLoginItems, action: openLoginItems)
                    .buttonStyle(.sightPlain)
                    .fixedSize()
                    .frameProbe("login.open")
            }
            // The Tab key leads to the switch alone, so it says the line too, such as why it cannot be used.
            SettingsSwitch(label: SettingsText.loginItem, isOn: row.isOn, set: set)
                .disabled(!row.canChange)
                .accessibilityHint(row.words)
                .frameProbe("login.switch")
        }
    }
}
