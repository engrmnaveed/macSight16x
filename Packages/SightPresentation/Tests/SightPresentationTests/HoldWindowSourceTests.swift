// SPDX-License-Identifier: Apache-2.0

import Foundation
import Testing

/// What the hold prompt's window is and must never do, read from the app's two sources of it (views.md §12.14). No
/// package has the app's windows, and a test puts none on a screen. So these tests hold the lines that make the window
/// one that takes no keyboard. They do not show that macOS does as it is told: a person does (views.md §12.14, "What no
/// test holds").
struct HoldWindowSourceTests {
    private static let window = "HoldPromptWindow.swift"
    private static let controller = "HoldPromptController.swift"

    /// The lines of a source of the app's that are not comments, without their indentation.
    private static func code(_ file: String) throws -> [String] {
        let text = try String(contentsOf: ActivityDemoTests.root.appending(path: "App/\(file)"), encoding: .utf8)
        return text.split(separator: "\n").map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.hasPrefix("//") }
    }

    /// What would take the keyboard or the front from the app the person works in, read a key, draw like the system,
    /// look at other apps' windows, or write a hold's words somewhere.
    private static let refused = [
        "makeKey", "makeMain", "becomeKey", "becomeMain", "activate(", "makeFirstResponder", "becomesKeyOnlyIfNeeded",
        "keyDown", "performKeyEquivalent", "cancelOperation", "MonitorForEvents", "NSAlert", "runModal", "CGWindowList",
        "CGEvent", ".titled", ".closable", "SightLog", "print(", "debugPrint(", "NSLog", "UserDefaults", "Pasteboard",
    ]

    @Test(arguments: [window, controller])
    func `neither source takes the keyboard, the front or a key, nor writes a word down`(_ file: String) throws {
        for line in try Self.code(file) {
            for spelling in Self.refused {
                #expect(!line.contains(spelling), "\(file): \(line)")
            }
        }
    }

    @Test func `the window can be neither the key nor the main one`() throws {
        let code = try Self.code(Self.window).joined(separator: "\n")
        for name in ["canBecomeKey", "canBecomeMain"] {
            #expect(code.contains("override var \(name): Bool {\nfalse\n}"), "\(name)")
        }
        #expect(code.contains("styleMask: [.borderless, .nonactivatingPanel],"))
    }

    /// Each set once, to this, in the window's own source: over a full-screen app and on every Space, taking clicks
    /// where it is clear, staying when the app is hidden, and telling VoiceOver what it is and nothing of the hold.
    @Test(arguments: [
        ("static let promptLevel", "NSWindow.Level.statusBar"),
        ("level", "Self.promptLevel"),
        ("collectionBehavior", "[.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]"),
        ("ignoresMouseEvents", "false"),
        ("hidesOnDeactivate", "false"),
        ("canHide", "false"),
        ("worksWhenModal", "true"),
        ("isMovable", "false"),
        ("animationBehavior", ".none"),
        ("title", "HoldWindow.accessibilityLabel"),
    ])
    func `the window's properties are as decided`(property: String, value: String) throws {
        let all = try Self.code(Self.window) + Self.code(Self.controller)
        #expect(all.filter { $0.hasPrefix("\(property) = ") || $0.contains(".\(property) = ") }
            == ["\(property) = \(value)"])
    }

    /// Left to itself AppKit gives a borderless, non-activating panel the subrole of a system dialog.
    @Test func `nobody is told that it is a dialog of the system's`() throws {
        #expect(try Self.code(Self.window).filter { $0.contains("setAccessibility") } == [
            "setAccessibilityLabel(HoldWindow.accessibilityLabel)", "setAccessibilitySubrole(.floatingWindow)",
        ])
    }

    /// The one way it comes, which makes no window the key one, and each report it passes on.
    @Test func `it comes to the front without the keyboard, and what macOS says of it is reported`() throws {
        let code = try Self.code(Self.controller)
        #expect(code.filter { $0.contains("order") && $0.contains("(") } == [
            "window.orderFrontRegardless()", "made?.window.orderOut(nil)",
        ])
        for notification in [
            "NSWindow.didMoveNotification", "NSWindow.didChangeOcclusionStateNotification",
            "NSApplication.didChangeScreenParametersNotification",
        ] {
            #expect(code.count { $0.contains(notification) } == 1, "\(notification)")
        }
        #expect(code.contains("feed.windowIsSeen(window.occlusionState.contains(.visible))"))
    }
}
