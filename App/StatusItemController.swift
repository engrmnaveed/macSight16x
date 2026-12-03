// SPDX-License-Identifier: Apache-2.0

import AppKit

/// Owns the menu bar item. A placeholder title and a menu with Quit until the meter (A0, A1) is built.
@MainActor
final class StatusItemController {
    private let statusItem: NSStatusItem

    /// Makes the menu bar item. In demo mode the menu says that what the app shows is sample data.
    init(showsDemoData: Bool) {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        statusItem.button?.title = ShellText.statusItemTitle
        statusItem.button?.setAccessibilityLabel(
            showsDemoData ? ShellText.statusItemAccessibilityLabelInDemoMode : ShellText.statusItemAccessibilityLabel
        )
        statusItem.menu = Self.makeMenu(showsDemoData: showsDemoData)
    }

    private static func makeMenu(showsDemoData: Bool) -> NSMenu {
        let menu = NSMenu()
        if showsDemoData {
            let notice = NSMenuItem(title: ShellText.demoModeNotice, action: nil, keyEquivalent: "")
            notice.isEnabled = false
            menu.addItem(notice)
            menu.addItem(.separator())
        }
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
