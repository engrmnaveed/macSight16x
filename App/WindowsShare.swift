// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightPresentation

/// What Sight's windows share, one of each: what the person chose, the row for opening at login, and the count of the
/// windows that are open (docs/engineering/views.md §17.3).
@MainActor
struct WindowsShare {
    /// The choices made in Settings.
    let settings: AppSettings

    /// The row for opening at login, which two windows can show.
    let loginItem: LoginItemModel

    /// The count of open windows, which every window's controller reports to.
    let windows: OpenWindows

    /// Makes them, at launch. Demo mode reads and writes no setting, and cannot reach the login items.
    init(isDemo: Bool) {
        settings = AppSettings(storage: isDemo ? nil : UserDefaults.standard, meterRows: MeterSources.rows)
        loginItem = LoginItemModel(service: isDemo ? nil : LoginItem())
        loginItem.onAnnounce = { Announcement.post($0) }
        windows = .ofTheApp()
    }
}
