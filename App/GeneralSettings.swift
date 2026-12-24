// SPDX-License-Identifier: Apache-2.0

import AppKit
import SightPresentation
import SightUI
import SwiftUI

/// The General tab, joined to the choices and to what macOS says of opening at login.
struct GeneralSettings: View {
    @Bindable var settings: AppSettings
    let loginItem: LoginItemModel
    let notices: Notices?

    var body: some View {
        GeneralSettingsView(
            loginItem: loginItem.row,
            appearance: $settings.appearance,
            notices: notices,
            actions: GeneralSettingsActions(
                setLoginItem: { [loginItem] isOn in Task { await loginItem.set(isOn) } },
                openLoginItems: { [loginItem] in loginItem.openSystemSettings() }
            )
        )
        .reads(loginItem)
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
