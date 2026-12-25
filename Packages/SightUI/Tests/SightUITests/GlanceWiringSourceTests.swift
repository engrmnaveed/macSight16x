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
/// click. So these tests hold the code that connects them, each control as one block of lines that follow each other:
/// a line taken out, emptied, changed, added between them or moved to another control fails here, and a control that is
/// rewritten is changed here too, knowingly. Two rules hold for every source of Glance and its dropdowns: the back
/// button alone has a key, and nothing is disabled or made deaf to clicks. They do not show that the code works: a
/// person does (views.md §6.11, "What no test holds").
struct GlanceWiringSourceTests {
    /// The sources of `SightUI`.
    static let folder = URL(filePath: #filePath)
        .deletingLastPathComponent() // SightUITests
        .deletingLastPathComponent() // Tests
        .deletingLastPathComponent() // SightUI
        .appending(path: "Sources/SightUI")

    /// The code that connects one control, in one source: blocks of lines, each whole and in its order.
    struct Wiring: Sendable, CustomTestStringConvertible {
        let what: String
        let file: String
        let blocks: [String]

        var testDescription: String {
            what
        }
    }

    private static let glance = "Glance/GlanceView.swift"
    private static let strip = "Glance/GlanceVitalsStrip.swift"
    private static let scaffold = "Dropdowns/DropdownScaffold.swift"

    static let wirings: [Wiring] = [
        Wiring(what: "the strip is given its tiles' actions, its footer's and the agents'", file: glance, blocks: [
            #"""
            case let .strip(model):
                GlanceVitalsView(
                    model: model,
                    waitsForStatus: actors?.isLoading == true && !isStatusKnown && needsYou == nil,
                    tileActions: actions.tileActions(returnsTo: lastTile, remember: { lastTile = $0 }),
                    onOpenApp: actions.openApp,
                    accessory: EmptyView(),
                    needsYou: needsYou,
                    middle: actors.flatMap { GlanceActorsRegion($0, actions: actions.actors) }?.equatable(),
                    update: updateRow
                )
                .environment(\.glanceHeightLimit, heightLimit - 2 * GlanceWindow.rim)
            case let .dropdown(dropdown):
            """#,
        ]),
        Wiring(what: "the line for a newer version is there only with what its button does", file: glance, blocks: [
            """
            guard let update, let open = actions.onOpenUpdate else { return nil }
            return GlanceUpdateRow(update: update, open: open)
            """,
        ]),
        Wiring(what: "that line's button does it", file: "Glance/GlanceUpdate.swift", blocks: [
            """
            if let button = update.button {
                Button(button, action: open)
                    .buttonStyle(.sightQuiet)
                    .accessibilityHint(update.text)
                    .frameProbe("update.button")
            }
            """,
        ]),
        Wiring(what: "a dropdown is given its way back and its footer's", file: glance, blocks: [
            #"""
            case let .dropdown(dropdown):
                MetricDropdownView(
                    dropdown,
                    onBack: actions.onBack,
                    onOpenSystem: actions.openSystem(from: dropdown)
                )
                .environment(\.dropdownHeightLimit, heightLimit - 2 * GlanceWindow.rim)
            }
            """#,
        ]),
        Wiring(what: "the strip hands both on", file: "Glance/GlanceVitalsView.swift", blocks: [
            """
            GlanceVitalsStrip(tiles: model.tiles, window: model.window, actions: tileActions)
                .frameProbe("strip")
            """,
            """
            GlanceFooter(onPauseAgents: onPauseAgents, onOpenApp: onOpenApp)
                .frameProbe("footer")
            }
            """,
        ]),
        Wiring(what: "a tile's button does the tile's action", file: strip, blocks: [
            """
            GlanceVitalsTileView(
                tile: tile,
                index: index,
                window: window,
                action: actions?.action(for: tile.kind)
            )
            """,
            """
            if let action {
                Button(action: action) { content }
                    .buttonStyle(VitalsTileButtonStyle())
                    .accessibilityLabel(accessibility.label)
                    .accessibilityValue(accessibility.value)
                    .helpTag(help)
            } else {
            """,
        ]),
        Wiring(what: "a tile takes the focus as the strip appears", file: strip, blocks: [
            """
                action: actions?.action(for: tile.kind)
            )
            .focused($focusedTile, equals: tile.kind)
            .readingFocus($readTile, equals: tile.kind)
            """,
            """
            .onAppear {
                focusedTile = actions?.focused(among: tiles)
                readTile = actions?.returnedTo(among: tiles)
            }
            """,
        ]),
        Wiring(what: "a tile's focus ring has its own shape, inside the tile", file: strip, blocks: [
            """
            configuration.label
                .background(isHovered || configuration.isPressed ? SightColor.surface3 : .clear)
                .contentShape(.focusEffect, GlanceVitalsTileView.focusShape)
            """,
        ]),
        Wiring(what: "the strip's footer opens the window", file: "Glance/GlanceRegions.swift", blocks: [
            """
            if let onOpenApp {
                Button(GlanceText.openApp, action: onOpenApp)
                    .buttonStyle(.sightPlain)
                    .frameProbe("footer.openApp")
            }
            """,
        ]),
        Wiring(what: "the back button goes back, answers its key and can take the focus", file: scaffold, blocks: [
            """
            if let onBack {
                Button(action: onBack) {
                    Image(systemName: "chevron.left")
                        .font(TypeStyle.control.font)
                }
                .buttonStyle(.sightQuietGlyph)
                .keyboardShortcut(DropdownKeys.back)
                .focused($backIsFocused)
                .spoken(DropdownSpoken.back)
                .frameProbe("header.back")
            }
            """,
        ]),
        Wiring(what: "the back button takes the focus, and VoiceOver the header", file: scaffold, blocks: [
            """
            .onAppear {
                guard onBack != nil else { return }
                backIsFocused = true
                headerIsRead = true
            }
            """,
            """
            DropdownHeaderContent(title: title, detail: detail, value: value.withoutTrend)
                .equatable()
                .readingFocus($headerIsRead)
            }
            """,
        ]),
        Wiring(what: "VoiceOver's focus goes through SwiftUI's own", file: "Components/ReadingFocus.swift", blocks: [
            """
            if isGiven {
                focused.frameProbe("readingFocus")
            } else {
                content
            }
            """,
            "ReadingFocus(content: self, focused: accessibilityFocused(isFocused))",
            "ReadingFocus(content: self, focused: accessibilityFocused(focused, equals: value))",
        ]),
        Wiring(what: "a dropdown's footer opens System", file: scaffold, blocks: [
            """
            if let onOpenSystem {
                HairlineDivider()
                HStack(spacing: 0) {
                    Spacer(minLength: 0)
                    Button(DropdownText.openSystem, action: onOpenSystem)
                        .buttonStyle(.sightQuiet)
                        .frameProbe("footer.openSystem")
                }
            """,
        ]),
    ]

    /// The dropdowns, each of which hands both callbacks on to the scaffold they share.
    static let dropdowns = [
        "CPUDropdownView", "MemoryDropdownView", "NetworkDropdownView", "DiskDropdownView", "BatteryDropdownView",
    ]

    /// Lines of code without the spaces around them, comments and empty lines left out.
    static func lines(_ text: String) -> [String] {
        text.split(separator: "\n")
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty && !$0.hasPrefix("//") }
    }

    /// A source's lines of code.
    static func code(_ file: String) throws -> [String] {
        try lines(String(contentsOf: folder.appending(path: file), encoding: .utf8))
    }

    /// How many times a block stands in the code, whole and in its order.
    static func count(_ block: String, in code: [String]) -> Int {
        let block = lines(block)
        return code.indices.count { code[$0...].starts(with: block) }
    }

    /// Every source of Glance and its dropdowns, with its lines of code.
    static func everySource() throws -> [(file: String, code: [String])] {
        try ["Glance", "Dropdowns"].flatMap { part in
            try FileManager.default.contentsOfDirectory(atPath: folder.appending(path: part).path)
                .filter { $0.hasSuffix(".swift") }
                .map { try ("\(part)/\($0)", code("\(part)/\($0)")) }
        }
    }

    @Test(arguments: wirings)
    func `each control is connected to what it does`(wiring: Wiring) throws {
        let code = try Self.code(wiring.file)
        for block in wiring.blocks {
            #expect(Self.count(block, in: code) == 1, "\(wiring.file) no longer has, once and whole:\n\(block)")
        }
    }

    @Test(arguments: dropdowns)
    func `each dropdown hands on its way back and its footer's`(name: String) throws {
        let handedOn = """
            onBack: onBack,
            onOpenSystem: onOpenSystem
        ) {
        """
        #expect(try Self.count(handedOn, in: Self.code("Dropdowns/\(name).swift")) == 1)
    }

    /// Every dropdown Glance can show is given both.
    @Test func `the dropdown chosen is given its way back and its footer's`() throws {
        let made = try Self.code("Dropdowns/MetricDropdown.swift").filter { $0.contains("DropdownView(model") }
        #expect(made.count == Self.dropdowns.count)
        for line in made {
            #expect(line.hasSuffix("DropdownView(model, onBack: onBack, onOpenSystem: onOpenSystem)"), "\(line)")
        }
    }

    /// The back button's block, above, has the one key there is, so no other control answers it.
    @Test func `the back button alone has a key`() throws {
        let sources = try Self.everySource()
        let keys = sources.flatMap { source in
            source.code.filter { $0.contains("keyboardShortcut(") }.map { "\(source.file): \($0)" }
        }
        #expect(keys == ["\(Self.scaffold): .keyboardShortcut(DropdownKeys.back)"])
    }

    /// A control is not shown when there is nothing for it to do, so none is ever shown dead: not by a line of its own,
    /// and not by one on what it stands in.
    @Test func `nothing in Glance is disabled or deaf to clicks`() throws {
        let sources = try Self.everySource()
        #expect(sources.count > Self.dropdowns.count)
        for source in sources {
            let dead = source.code.filter { $0.contains(".disabled(") || $0.contains(".allowsHitTesting(") }
            #expect(dead.isEmpty, "\(source.file): \(dead)")
        }
    }

    /// Back is Command-[ across macOS.
    @MainActor
    @Test func `the back button's key is Command-[`() {
        #expect(DropdownKeys.back.key == "[")
        #expect(DropdownKeys.back.modifiers == .command)
    }
}
