// SPDX-License-Identifier: Apache-2.0

import SightExplain
import SwiftUI

/// The app's entry point: a menu bar app with no Dock icon until one of its windows opens. `AppDelegate` owns the menu
/// bar item, the main window, the Settings window, the help window, the update window and the first run's.
@main
struct SightApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate

    var body: some Scene {
        // An app needs at least one scene, and this one never opens: the Settings window is AppKit's, since it also
        // opens from the menu bar item (docs/engineering/architecture.md §7).
        Settings {
            EmptyView()
        }
        .commands {
            // The app menu's Settings… and Command-comma open Sight's own window, not the empty scene above. The app
            // menu is there while a window of Sight's is open.
            CommandGroup(replacing: .appSettings) {
                Button(StatusItemText.openSettings) {
                    appDelegate.showSettings()
                }
                .keyboardShortcut(",", modifiers: .command)
            }
            // The system's About panel, with the commit the build was made from in its version line (M1-27).
            CommandGroup(replacing: .appInfo) {
                Button(AboutText.menuItem) {
                    AboutPanel.show(isDemo: appDelegate.demo != nil)
                }
            }
            // "Check for updates…", or the newer version by its number (M6-02).
            UpdateCommands(handle: appDelegate.updatesHandle)
            // View > Show More Detail and Show Less Detail, Command-plus and Command-minus, while the window is open.
            DepthCommands(handle: appDelegate.windowHandle)
            // Help > 16x Sight Help, Command-? (M6-04).
            HelpCommands { appDelegate.showHelp() }
        }
    }
}
