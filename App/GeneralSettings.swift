// SPDX-License-Identifier: Apache-2.0

import AppKit
import SightPresentation
import SightUI
import SwiftUI

/// The General tab, joined to the choices, to what macOS says of opening at login, and to the updates.
struct GeneralSettings: View {
    @Bindable var settings: AppSettings
    let loginItem: LoginItemModel
    let updates: AppUpdates?
    let now: @Sendable () -> Date
    let notices: Notices?
    @Environment(\.sightFormatter) private var formatter

    var body: some View {
        // Again each minute, for the words about the last check.
        TimedContent(now: now) { time in
            GeneralSettingsView(
                loginItem: loginItem.row,
                appearance: $settings.appearance,
                updates: updates?.model.updateSettings(now: time, formatter: formatter),
                notices: notices,
                actions: actions
            )
        }
        .reads(loginItem)
    }

    private var actions: GeneralSettingsActions {
        GeneralSettingsActions(
            setLoginItem: { [loginItem] isOn in Task { await loginItem.set(isOn) } },
            openLoginItems: { [loginItem] in loginItem.openSystemSettings() },
            setAutomaticUpdates: { [updates] in updates?.handle(.turned(isAutomatic: $0)) },
            pressUpdates: { [updates] in updates?.pressSettingsRow() }
        )
    }
}

extension View {
    /// Keeps the row for opening at login true while this view is on screen: it is read when the view appears, and
    /// again each time Sight becomes the active app, as when the person comes back from System Settings.
    func reads(_ loginItem: LoginItemModel) -> some View {
        task {
            await loginItem.windowOpened()
            let activations = NotificationCenter.default
                .notifications(named: NSApplication.didBecomeActiveNotification)
                .map { _ in }
            for await _ in activations {
                await loginItem.refresh()
            }
        }
    }
}
