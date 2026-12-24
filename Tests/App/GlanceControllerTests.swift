// SPDX-License-Identifier: Apache-2.0

import AppKit
import SightPresentation
@testable import SightUI
import Testing

/// Glance's route and keys through the app's own controller and panel (docs/engineering/views.md §6.4, §6.11): that a
/// click, a tile, the back button, Escape and each thing that closes Glance reach what decides, and that what it
/// decides is done. What decides, and what is drawn, have tests of their own in their packages.
///
/// One at a time: a change of Space is told to every controller in the process.
@Suite(.serialized, .timeLimit(.minutes(5)))
@MainActor
struct GlanceControllerTests {
    // MARK: - The route

    @Test func `a click on the item opens Glance on the strip, and a second one closes it`() async throws {
        let glance = GlanceOnTheSampleDay()
        #expect(!glance.feed.isOpen && glance.controller.shown == nil)
        try await glance.open()
        #expect(glance.feed.isOpen)
        #expect(try glance.actions.tiles == DropdownKind.tiles)
        glance.item.onPrimaryClick?()
        #expect(!glance.feed.isOpen && glance.feed.content == nil)
    }

    @Test func `closed by a second click before it has opened, Glance stays closed`() async {
        let glance = GlanceOnTheSampleDay()
        glance.item.onPrimaryClick?()
        glance.item.onPrimaryClick?()
        await glance.settle()
        #expect(!glance.feed.isOpen && glance.controller.shown == nil)
    }

    @Test(arguments: GlanceVitalsTile.Kind.allCases)
    func `a tile leads to its dropdown, and the back button to the strip`(tile: GlanceVitalsTile.Kind) async throws {
        let glance = GlanceOnTheSampleDay()
        try await glance.open()
        try await glance.press(tile)
        try glance.actions.onBack()
        await glance.settle()
        #expect(glance.feed.isOpen && glance.feed.route == .strip && glance.feed.content != nil)
    }

    // MARK: - The keys

    @Test func `a press of Escape goes back from a dropdown, and closes Glance on the strip`() async throws {
        let glance = GlanceOnTheSampleDay()
        try await glance.open()
        try await glance.press(.memory)
        try glance.pressEscape()
        await glance.settle()
        #expect(glance.feed.isOpen && glance.feed.route == .strip)
        try glance.pressEscape()
        #expect(!glance.feed.isOpen)
    }

    // MARK: - What closes it

    /// Something that closes Glance from the strip and from a dropdown alike.
    enum Closing: CaseIterable {
        case lostKey, menu, space, displays, meterHidden
    }

    @Test(arguments: Closing.allCases, [nil, GlanceVitalsTile.Kind.cpu])
    func `it closes, and opens on the strip the next time`(
        by closing: Closing, from tile: GlanceVitalsTile.Kind?
    ) async throws {
        let glance = GlanceOnTheSampleDay()
        try await glance.open()
        if let tile {
            try await glance.press(tile)
        }
        switch closing {
        case .lostKey:
            try glance.panel.resignKey()
        case .menu:
            glance.item.onMenuOpening?()
        case .space:
            NSWorkspace.shared.notificationCenter.post(
                name: NSWorkspace.activeSpaceDidChangeNotification, object: nil
            )
        case .displays:
            NotificationCenter.default.post(name: NSApplication.didChangeScreenParametersNotification, object: nil)
        case .meterHidden:
            var visibility = MeterVisibility()
            visibility.screensAreAwake = false
            glance.controller.meterVisibilityChanged(visibility)
        }
        #expect(!glance.feed.isOpen && glance.feed.content == nil)
        #expect(glance.item.highlights.last == false)
        try await glance.open()
    }

    @Test func `a meter that can still be seen leaves Glance open`() async throws {
        let glance = GlanceOnTheSampleDay()
        try await glance.open()
        glance.controller.meterVisibilityChanged(MeterVisibility())
        #expect(glance.feed.isOpen)
    }

    // MARK: - The way to the main window

    @Test func `a footer closes Glance first, then says where the main window opens`() async throws {
        let glance = GlanceOnTheSampleDay()
        var opened: [WindowEntry] = []
        glance.controller.onOpenWindow = {
            #expect(!glance.feed.isOpen)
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
        #expect(!glance.feed.isOpen)
    }

    @Test func `with no main window to open there is no footer`() async throws {
        let glance = GlanceOnTheSampleDay()
        try await glance.open()
        #expect(try glance.actions.openApp == nil)
    }

    // MARK: - The tests themselves

    @Test func `the panel is made and never shown`() async throws {
        let glance = GlanceOnTheSampleDay()
        try await glance.open()
        try await glance.press(.network)
        #expect(try !glance.panel.isVisible && !glance.panel.isKeyWindow)
        #expect(!glance.item.highlights.contains(true))
    }
}
