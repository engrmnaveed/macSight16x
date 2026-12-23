// SPDX-License-Identifier: Apache-2.0

import Foundation
@testable import SightUI
import SwiftUI
import Testing

/// That Glance's controls are connected to what they do, read from the sources (docs/engineering/views.md §6.11).
///
/// What each action does is tested where it is made (`GlanceActionsTests`, and `GlanceToggleTests` in
/// `SightPresentation`). That a button calls it, answers its key and takes the focus happens only in a window with
/// clicks and keys, which this package's tests do not have: they import no window framework, and an image takes no
/// click. So these tests hold the lines that connect them. A line that is taken out, emptied or pointed elsewhere fails
/// here; one that is rewritten is changed here too, knowingly. They do not show that the line works: a person does
/// (views.md §6.11, "What no test holds").
struct GlanceWiringSourceTests {
    /// The sources of `SightUI`.
    static let folder = URL(filePath: #filePath)
        .deletingLastPathComponent() // SightUITests
        .deletingLastPathComponent() // Tests
        .deletingLastPathComponent() // SightUI
        .appending(path: "Sources/SightUI")

    /// Lines that connect one control, in one source.
    struct Wiring: Sendable, CustomTestStringConvertible {
        let what: String
        let file: String
        let lines: [String]

        var testDescription: String {
            what
        }
    }

    private static let glance = "Glance/GlanceView.swift"
    private static let strip = "Glance/GlanceVitalsStrip.swift"
    private static let scaffold = "Dropdowns/DropdownScaffold.swift"

    static let wirings: [Wiring] = [
        Wiring(what: "the strip is given its tiles' actions and its footer's", file: glance, lines: [
            "tileActions: actions.tileActions(returnsTo: lastTile, remember: { lastTile = $0 }),",
            "onOpenApp: actions.openApp",
        ]),
        Wiring(what: "a dropdown is given its way back and its footer's", file: glance, lines: [
            "onBack: actions.onBack,",
            "onOpenSystem: actions.openSystem(from: dropdown)",
        ]),
        Wiring(what: "the strip hands both on", file: "Glance/GlanceVitalsView.swift", lines: [
            "GlanceVitalsStrip(tiles: model.tiles, window: model.window, actions: tileActions)",
            "GlanceFooter(onPauseAgents: onPauseAgents, onOpenApp: onOpenApp)",
        ]),
        Wiring(what: "a tile's button does the tile's action", file: strip, lines: [
            "action: actions?.action(for: tile.kind)",
            "Button(action: action) { content }",
        ]),
        Wiring(what: "a tile takes the focus as the strip appears", file: strip, lines: [
            ".focused($focusedTile, equals: tile.kind)",
            ".accessibilityFocused($readTile, equals: tile.kind)",
            "focusedTile = actions?.focused(among: tiles)",
            "readTile = actions?.returnedTo(among: tiles)",
        ]),
        Wiring(what: "the strip's footer opens the window", file: "Glance/GlanceRegions.swift", lines: [
            "Button(GlanceText.openApp, action: onOpenApp)",
        ]),
        Wiring(what: "the back button goes back, and answers its key", file: scaffold, lines: [
            "Button(action: onBack) {",
            ".keyboardShortcut(DropdownKeys.back)",
        ]),
        Wiring(what: "the back button takes the focus, and VoiceOver the header", file: scaffold, lines: [
            ".focused($backIsFocused)",
            ".accessibilityFocused($headerIsRead)",
            "backIsFocused = true",
            "headerIsRead = true",
        ]),
        Wiring(what: "a dropdown's footer opens System", file: scaffold, lines: [
            "Button(DropdownText.openSystem, action: onOpenSystem)",
        ]),
    ]

    /// The dropdowns, each of which hands both callbacks on to the scaffold they share.
    static let dropdowns = [
        "CPUDropdownView", "MemoryDropdownView", "NetworkDropdownView", "DiskDropdownView", "BatteryDropdownView",
    ]

    /// A source's lines of code, without the spaces around them, comments left out.
    static func code(_ file: String) throws -> [String] {
        try String(contentsOf: folder.appending(path: file), encoding: .utf8)
            .split(separator: "\n")
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.hasPrefix("//") }
    }

    @Test(arguments: wirings)
    func `each control is connected to what it does`(wiring: Wiring) throws {
        let code = try Self.code(wiring.file)
        for line in wiring.lines {
            #expect(code.count { $0 == line } == 1, "\(wiring.file): \(line)")
        }
    }

    @Test(arguments: dropdowns)
    func `each dropdown hands on its way back and its footer's`(name: String) throws {
        let code = try Self.code("Dropdowns/\(name).swift")
        #expect(code.count { $0 == "onBack: onBack," } == 1)
        #expect(code.count { $0 == "onOpenSystem: onOpenSystem" } == 1)
    }

    /// Every dropdown Glance can show is given both.
    @Test func `the dropdown chosen is given its way back and its footer's`() throws {
        let made = try Self.code("Dropdowns/MetricDropdown.swift").filter { $0.contains("DropdownView(model") }
        #expect(!made.isEmpty)
        for line in made {
            #expect(line.hasSuffix("DropdownView(model, onBack: onBack, onOpenSystem: onOpenSystem)"), "\(line)")
        }
    }

    /// Back is Command-[ across macOS.
    @MainActor
    @Test func `the back button's key is Command-[`() {
        #expect(DropdownKeys.back.key == "[")
        #expect(DropdownKeys.back.modifiers == .command)
    }
}
