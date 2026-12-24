// SPDX-License-Identifier: Apache-2.0

import SwiftUI

/// The rows of the card for updates in Settings (E1): the switch for automatic checks with what a check sends, and the
/// version that runs with what is known of a newer one.
struct UpdateSettingsRows: View {
    let updates: UpdateSettings
    /// Asks for the switch's other state.
    let setAutomatic: @MainActor (Bool) -> Void
    /// The button of the version's row was pressed.
    let press: @MainActor () -> Void

    var body: some View {
        if let automatic = updates.automatic {
            SettingsRow(title: automatic.label, caption: automatic.line, probe: "updates.automatic") {
                // The Tab key leads to the switch alone, so it says what a check sends too.
                SettingsSwitch(label: automatic.label, isOn: automatic.isOn, set: setAutomatic)
                    .disabled(!automatic.canChange)
                    .accessibilityHint(automatic.line)
                    .frameProbe("updates.switch")
            }
            version.topHairline()
        } else {
            version
        }
    }

    private var version: some View {
        SettingsRow(title: updates.version, caption: updates.line, probe: "updates.version") {
            if let button = updates.button {
                Button(button.title, action: press)
                    .buttonStyle(.sightPlain)
                    .fixedSize()
                    .disabled(!button.isEnabled)
                    .opacity(button.isEnabled ? 1 : WindowLayout.disabledSegmentOpacity)
                    // "Check now" and "Update…" say nothing of what is known.
                    .accessibilityHint(updates.line)
                    .frameProbe("updates.button")
            }
        }
    }
}
