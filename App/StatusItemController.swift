// SPDX-License-Identifier: Apache-2.0

import AppKit

/// Owns the menu bar item. A placeholder title and a menu with Quit until the meter (A0, A1) is built.
@MainActor
final class StatusItemController {
    private let statusItem: NSStatusItem

    init() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        statusItem.button?.title = ShellText.statusItemTitle
        statusItem.button?.setAccessibilityLabel(ShellText.statusItemAccessibilityLabel)
        statusItem.menu = Self.makeMenu()
    }

    private static func makeMenu() -> NSMenu {
        let menu = NSMenu()
        let quit = NSMenuItem(
            title: ShellText.quit,
            action: #selector(NSApplication.terminate(_:)),
            keyEquivalent: "q"
        )
        quit.target = NSApplication.shared
        menu.addItem(quit)
        return menu
    }
}
