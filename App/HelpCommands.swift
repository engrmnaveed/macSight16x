// SPDX-License-Identifier: Apache-2.0

import SightExplain
import SwiftUI

/// The Help menu's "16x Sight Help", in the place of the system's own item, which would look for a help book. The menu
/// is there while a window of Sight's is open, and what else macOS puts in it stays.
struct HelpCommands: Commands {
    /// Opens the help window, or brings it to the front.
    let open: @MainActor () -> Void

    var body: some Commands {
        CommandGroup(replacing: .help) {
            HelpMenuItem(open: open)
        }
    }
}

/// The item itself, with the key that a Mac app's help has.
struct HelpMenuItem: View {
    let open: @MainActor () -> Void

    var body: some View {
        Button(HelpPages.title, action: open)
            .keyboardShortcut("?", modifiers: .command)
    }
}
