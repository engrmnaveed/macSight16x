// SPDX-License-Identifier: Apache-2.0

import SwiftUI

/// The app's entry point: a menu bar app with no Dock icon. `AppDelegate` owns the menu bar item.
@main
struct SightApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate

    var body: some Scene {
        // An app needs at least one scene. The Settings window is built by its own ticket (E1 to E6).
        Settings {
            EmptyView()
        }
    }
}
