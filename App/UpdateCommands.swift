// SPDX-License-Identifier: Apache-2.0

import Observation
import SightExplain
import SightPresentation
import SwiftUI

/// The app's updates, for the menu bar to read: `AppDelegate` sets them once they are made.
@MainActor
@Observable
final class UpdatesHandle {
    /// The updates of this run, or `nil` before the app has finished launching and in an app that has none.
    var updates: AppUpdates?
}

/// The app menu's line about updates, under "About": the words of `UpdateModel.menuLine`, and no line while there is
/// none.
struct UpdateCommands: Commands {
    let handle: UpdatesHandle

    var body: some Commands {
        CommandGroup(after: .appInfo) {
            if let updates = handle.updates, let line = updates.model.menuLine {
                Button(line.text) { updates.press(.update) }
                    .disabled(!line.isEnabled)
            }
        }
    }
}
