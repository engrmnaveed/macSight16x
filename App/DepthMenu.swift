// SPDX-License-Identifier: Apache-2.0

import Observation
import SightUI
import SwiftUI

/// The main window's state while the window is open, for the menu bar to read: `MainWindowController` sets it when the
/// window opens and clears it when the window closes, and the View menu's depth items (`DepthCommands`) exist only
/// while it is set (EXP-3).
@MainActor
@Observable
final class MainWindowHandle {
    /// The open window's state, or `nil` while no main window is open.
    var state: MainWindowState?
}

/// The View menu's "Show More Detail" (Command-plus) and "Show Less Detail" (Command-minus): one step deeper or
/// shallower in the section the window shows, whichever it is. An item is disabled at the end of the range, and both
/// are left out while the main window is closed. The items are plain text, with no image.
struct DepthCommands: Commands {
    let handle: MainWindowHandle

    var body: some Commands {
        CommandGroup(after: .toolbar) {
            if let state = handle.state {
                ForEach(DepthCommand.allCases, id: \.self) { command in
                    Button(command.title) {
                        command.perform(in: state)
                    }
                    .keyboardShortcut(command.shortcut)
                    .disabled(!command.isEnabled(in: state))
                }
            }
        }
    }
}
