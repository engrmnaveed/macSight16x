// SPDX-License-Identifier: Apache-2.0

import SwiftUI

/// The app's entry point: a menu bar app with no Dock icon until its main window opens. `AppDelegate` owns the menu
/// bar item and the main window.
@main
struct SightApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate

    var body: some Scene {
        // An app needs at least one scene. The Settings window is built by its own ticket (E1 to E6).
        Settings {
            EmptyView()
        }
        .commands {
            // While the main window is open Sight has a menu bar; until the Settings window exists, its Settings item
            // and Command-, are left out, so nothing opens an empty window.
            CommandGroup(replacing: .appSettings) {}
        }
    }
}
