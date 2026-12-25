// SPDX-License-Identifier: Apache-2.0

import Foundation
import Testing

// Reads: App

/// How the app joins its menu bar item to `StatusItemPresses`, read from the source (docs/engineering/architecture.md
/// §7). No test puts an item in the menu bar of the Mac it runs on. That a quit is answered after the menu is for a
/// person to see (views.md §6.3).
@Suite(.hangCeiling)
struct StatusItemSourceTests {
    private static let file = "StatusItemController.swift"

    /// Each block stands in the file whole, in its order and once.
    @Test(arguments: [
        // The menu tells when it has closed, so that it is taken off the item again.
        [
            "super.init()",
            "menu.delegate = self",
        ],
        // The button's action comes as a mouse button goes down, and for both of them.
        [
            "button.target = self",
            "button.action = #selector(pressed(_:))",
            "button.sendAction(on: [.leftMouseDown, .rightMouseDown])",
        ],
        // Each of VoiceOver's actions does what it is called.
        [
            "button.setAccessibilityCustomActions([",
            "NSAccessibilityCustomAction(",
            "name: StatusItemText.showMenu,",
            "target: self,",
            "selector: #selector(showMenuForAccessibility)",
            "),",
            "NSAccessibilityCustomAction(",
            "name: StatusItemText.openApp,",
            "target: self,",
            "selector: #selector(openAppForAccessibility)",
            "),",
            "NSAccessibilityCustomAction(",
            "name: StatusItemText.quit,",
            "target: self,",
            "selector: #selector(quitForAccessibility)",
            "),",
            "])",
        ],
        // A quit asked for from a task would never be answered.
        [
            "@objc private func quitForAccessibility() -> Bool {",
            "StatusItemPresses.afterPress { NSApplication.shared.terminate(nil) }",
            "return true",
            "}",
        ],
        // The button's action says only what pressed it.
        [
            "@objc private func pressed(_: NSStatusBarButton) {",
            "presses.take(Self.press(of: NSApp.currentEvent))",
            "}",
        ],
        [
            "guard let event, [.leftMouseDown, .rightMouseDown].contains(event.type) else { return .other }",
            "return .mouse(",
            "isSecondary: event.type == .rightMouseDown,",
            "withControl: event.modifierFlags.contains(.control)",
            ")",
        ],
        [
            "private lazy var presses = StatusItemPresses(",
            "onPrimaryClick: { [weak self] in self?.onPrimaryClick?() },",
            "openMenu: { [weak self] in self?.showMenu() }",
            ")",
        ],
        [
            "@objc private func showMenuForAccessibility() -> Bool {",
            "presses.askForMenu()",
            "return true",
            "}",
        ],
        // Glance is told before the menu opens, and the item has the menu only while it is open.
        [
            "private func showMenu() {",
            "onMenuOpening?()",
            "statusItem.menu = menu",
            "statusItem.button?.performClick(nil)",
            "}",
            "func menuDidClose(_: NSMenu) {",
            "statusItem.menu = nil",
            "}",
        ],
    ])
    func `the item's presses and its menu are joined`(block: [String]) throws {
        let code = try HoldWindowSourceTests.code(Self.file)
        let count = code.indices.count { code[$0...].starts(with: block) }
        #expect(count == 1, "once and whole:\n\(block.joined(separator: "\n"))")
    }

    /// A second way to the menu could open it inside a press, as a menu of the button's own would be, and a second way
    /// to quit could ask from a task. The item is given its menu once and gives it back once; the menu's own Quit is
    /// the other `terminate`.
    @Test(arguments: [
        ("showMenu()", 2), ("performClick(", 1), (".popUp", 0), (".menu = ", 2), (".sendAction(", 1),
        (".delegate = ", 1), ("terminate(", 2),
    ])
    func `one function opens the menu, one place calls it, and one asks to quit`(text: String, count: Int) throws {
        #expect(try HoldWindowSourceTests.code(Self.file).count { $0.contains(text) } == count)
    }

    /// Glance's panel takes Command-Q itself. The app's own tests press it with a quit of their own in this place: the
    /// real one would end them. Here, that it is the real one and that nothing in the app puts another there: no other
    /// line has its name, however it would be written.
    @Test func `a quit asked for in Glance is the app's quit`() throws {
        #expect(try SettingsWindowSourceTests.lines { $0.contains("onQuit") } == [
            "GlancePanel.swift: var onQuit: () -> Void = { NSApplication.shared.terminate(nil) }",
            "GlancePanel.swift: onQuit()",
        ])
    }
}
