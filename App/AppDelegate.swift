// SPDX-License-Identifier: Apache-2.0

import AppKit

/// Puts the menu bar item in place once the app has finished launching.
@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private var statusItemController: StatusItemController?

    func applicationDidFinishLaunching(_: Notification) {
        statusItemController = StatusItemController()
    }
}
