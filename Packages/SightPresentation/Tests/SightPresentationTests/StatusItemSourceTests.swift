// SPDX-License-Identifier: Apache-2.0

import Foundation
import Testing

// Reads: App

/// How the app joins its menu bar item to `StatusItemPresses`, read from the source (docs/engineering/architecture.md
/// §7). No test puts an item in the menu bar of the Mac it runs on. That a quit is answered after the menu is for a
/// person to see (views.md §6.3).
struct StatusItemSourceTests {
    private static let file = "StatusItemController.swift"

    /// Each block stands in the file whole, in its order and once.
    @Test(arguments: [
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

    /// A second way to the menu could open it inside a press.
    @Test(arguments: [("showMenu()", 2), ("performClick(", 1), (".popUp", 0)])
    func `one function opens the menu, and one place calls it`(text: String, count: Int) throws {
        #expect(try HoldWindowSourceTests.code(Self.file).count { $0.contains(text) } == count)
    }
}
