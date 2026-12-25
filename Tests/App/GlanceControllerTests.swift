// SPDX-License-Identifier: Apache-2.0

import AppKit
import SightPresentation
@testable import SightUI
import Testing

/// Glance's route and keys through the app's own controller and panel (docs/engineering/views.md §6.4, §6.11): that a
/// click, a tile, the back button, Escape and each thing that closes Glance reach what decides, and that what it
/// decides is done. What decides, and what is drawn, have tests of their own in their packages.
///
/// One at a time: a change of Space is told to every controller in the process. So is one that the person at the Mac
/// makes while the tests run, and a change of the displays: either closes Glance there, and can fail a test.
@Suite(.serialized, .timeLimit(.minutes(5)))
@MainActor
struct GlanceControllerTests {
    // MARK: - The route

    @Test func `a click on the item opens Glance on the strip, and a second one closes it`() async throws {
        let glance = GlanceOnTheSampleDay()
        #expect(glance.standing == .closed)
        #expect(glance.hasPanel == false)
        try await glance.open()
        #expect(try glance.actions.tiles == DropdownKind.tiles)
        glance.item.onPrimaryClick?()
        #expect(glance.standing == .closed)
    }

    @Test func `closed by a second click before it has opened, Glance stays closed`() async {
        let glance = GlanceOnTheSampleDay()
        glance.item.onPrimaryClick?()
        glance.item.onPrimaryClick?()
        await glance.settle()
        #expect(glance.standing == .closed)
        #expect(glance.hasPanel == false)
    }

    @Test(arguments: GlanceVitalsTile.Kind.allCases)
    func `a tile leads to its dropdown, and the back button to the strip`(tile: GlanceVitalsTile.Kind) async throws {
        let glance = GlanceOnTheSampleDay()
        try await glance.open()
        try await glance.press(tile)
        try glance.actions.onBack()
        await glance.settle()
        #expect(glance.standing == .open(.strip))
    }

    // MARK: - Escape

    @Test(arguments: GlanceOnTheSampleDay.Escape.allCases)
    func `it goes back from a dropdown, and closes Glance on the strip`(
        by way: GlanceOnTheSampleDay.Escape
    ) async throws {
        let glance = GlanceOnTheSampleDay()
        try await glance.open()
        try await glance.press(.memory)
        try glance.escape(by: way)
        await glance.settle()
        #expect(glance.standing == .open(.strip))
        try glance.escape(by: way)
        #expect(glance.standing == .closed)
    }

    // MARK: - What closes it

    @Test(arguments: GlanceOnTheSampleDay.Closing.allCases, [nil, GlanceVitalsTile.Kind.cpu])
    func `it closes, and opens on the strip the next time`(
        by closing: GlanceOnTheSampleDay.Closing, from tile: GlanceVitalsTile.Kind?
    ) async throws {
        let glance = GlanceOnTheSampleDay()
        try await glance.open()
        if let tile {
            try await glance.press(tile)
        }
        try glance.happens(closing)
        #expect(glance.standing == .closed)
        #expect(glance.item.highlights.last == false)
        try await glance.open()
    }

    /// Each is reported whether Glance is open or not: a menu that opens, or a display that goes to sleep, must never
    /// bring it up.
    @Test(arguments: GlanceOnTheSampleDay.Closing.allCases)
    func `what closes Glance leaves a closed one closed`(_ closing: GlanceOnTheSampleDay.Closing) async throws {
        let glance = GlanceOnTheSampleDay()
        try await glance.open()
        glance.item.onPrimaryClick?()
        try glance.happens(closing)
        await glance.settle()
        #expect(glance.standing == .closed)
    }

    @Test func `a meter that can still be seen leaves Glance open`() async throws {
        let glance = GlanceOnTheSampleDay()
        try await glance.open()
        glance.controller.meterVisibilityChanged(MeterVisibility())
        #expect(glance.standing == .open(.strip))
    }

    /// The panel asks it when it loses the keyboard. Without it a click on the item, meant to close Glance, would close
    /// it and open it again.
    @Test func `the panel knows the item's window from any other`() async throws {
        let glance = GlanceOnTheSampleDay()
        let (own, other) = (NSWindow(), NSWindow())
        glance.item.window = own
        try await glance.open()
        let isItemWindow = try #require(try glance.panel.isItemWindow)
        #expect(isItemWindow(own) == true)
        #expect(isItemWindow(other) == false)
    }

    // MARK: - The way to the update window

    /// The button of the line that says a newer version is there. The updater is asked for its answer again, as from
    /// every place where the window is opened.
    @Test func `"Update…" closes Glance first, then asks for the update window, once`() async throws {
        let glance = GlanceOnTheSampleDay()
        let updater = PlayedUpdater()
        var shown = 0
        glance.controller.updates = try .played(by: updater, showWindow: {
            #expect(glance.standing == .closed)
            shown += 1
        })
        try await glance.open()
        let openUpdate = try #require(try glance.actions.onOpenUpdate)
        #expect(updater.calls == [])
        openUpdate()
        #expect(shown == 1)
        #expect(glance.standing == .closed)
        #expect(updater.calls == ["start", "check"])
    }

    // MARK: - The way to the main window

    @Test func `a footer closes Glance first, then says where the main window opens`() async throws {
        let glance = GlanceOnTheSampleDay()
        var opened: [WindowEntry] = []
        glance.controller.onOpenWindow = {
            #expect(glance.standing == .closed)
            opened.append($0)
        }
        try await glance.open()
        let openApp = try glance.actions.openApp
        openApp?()
        #expect(opened == [.app])

        try await glance.open()
        try await glance.press(.cpu)
        let dropdown = try #require(glance.feed.dropdown)
        let openSystem = try glance.actions.openSystem(from: dropdown)
        openSystem?()
        #expect(opened == [.app, .system(.cpu)])
        #expect(glance.standing == .closed)
    }

    @Test func `with no main window to open there is no footer`() async throws {
        let glance = GlanceOnTheSampleDay()
        try await glance.open()
        #expect(try glance.actions.openApp == nil)
    }

    // MARK: - The keys with Command

    @Test(arguments: PressedKey.command)
    func `the Q key with Command quits`(held: NSEvent.ModifierFlags) async throws {
        let glance = GlanceOnTheSampleDay()
        try await glance.open()
        #expect(try glance.press(.letterQ, held: held) == true)
        #expect(glance.quits == 1)
    }

    @Test(arguments: PressedKey.notCommandAlone)
    func `the Q key with other keys does not quit`(held: NSEvent.ModifierFlags) async throws {
        let glance = GlanceOnTheSampleDay()
        try await glance.open()
        #expect(try glance.press(.letterQ, held: held) == false)
        #expect(glance.quits == 0)
    }

    /// The key goes by what the layout gives with Command, as in a menu: in a layout that is not Latin the same key by
    /// itself gives another letter, and many give the capital while Caps Lock is on.
    @Test func `in another layout the key is the one that gives the letter with Command`() async throws {
        let glance = GlanceOnTheSampleDay()
        var opened = 0
        glance.controller.onOpenSettings = { opened += 1 }
        try await glance.open()
        #expect(try glance.press(PressedKey("q", bare: "й", code: 12), held: .command) == true)
        #expect(try glance.press(PressedKey("Q", bare: "q", code: 12), held: [.command, .capsLock]) == true)
        #expect(glance.quits == 2)
        // "Dvorak – QWERTY ⌘": X by the letter with Command, Q by itself; and W, which is the comma by itself.
        #expect(try glance.press(PressedKey("x", bare: "q", code: 7), held: .command) == false)
        #expect(try glance.press(PressedKey("w", bare: ",", code: 13), held: .command) == false)
        #expect(glance.quits == 2)
        #expect(opened == 0)
        #expect(try glance.press(PressedKey(",", bare: "б", code: 43), held: .command) == true)
        #expect(opened == 1)
    }

    @Test(arguments: [nil, GlanceVitalsTile.Kind.cpu], PressedKey.command)
    func `the comma with Command closes Glance first, then opens Settings`(
        from tile: GlanceVitalsTile.Kind?, held: NSEvent.ModifierFlags
    ) async throws {
        let glance = GlanceOnTheSampleDay()
        var opened = 0
        glance.controller.onOpenSettings = {
            #expect(glance.standing == .closed)
            opened += 1
        }
        try await glance.open()
        if let tile {
            try await glance.press(tile)
        }
        #expect(try glance.press(.comma, held: held) == true)
        #expect(opened == 1)
        #expect(glance.standing == .closed)
    }

    @Test(arguments: PressedKey.notCommandAlone)
    func `a comma with other keys is left alone`(held: NSEvent.ModifierFlags) async throws {
        let glance = GlanceOnTheSampleDay()
        glance.controller.onOpenSettings = { Issue.record("Settings was opened") }
        try await glance.open()
        #expect(try glance.press(.comma, held: held) == false)
        #expect(glance.standing == .open(.strip))
    }

    @Test func `with no Settings to open, Command-comma is left alone`() async throws {
        let glance = GlanceOnTheSampleDay()
        try await glance.open()
        #expect(try glance.press(.comma, held: .command) == false)
        #expect(glance.standing == .open(.strip))
    }

    // MARK: - The tests themselves

    @Test func `the panel is made and never shown`() async throws {
        let glance = GlanceOnTheSampleDay()
        try await glance.open()
        try await glance.press(.network)
        #expect(try glance.panel.isVisible == false)
        #expect(try glance.panel.isKeyWindow == false)
        #expect(glance.item.highlights.contains(true) == false)
    }
}
