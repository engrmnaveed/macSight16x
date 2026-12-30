// SPDX-License-Identifier: Apache-2.0

import AppKit
import SightPresentation
@testable import SightUI
import SwiftUI
import Testing

/// The first run's window as the app makes it (docs/engineering/views.md §18.5): its size and its bar, that Return
/// leads through the screens and a held one does not, what its switches reach, and what closing it does. The window is
/// made and never shown.
@Suite(.timeLimit(.minutes(5)))
@MainActor
struct FirstRunWindowTests {
    /// Takes where the content stands in the window.
    private final class Report {
        var frame = CGRect.null
    }

    private static func begun() async throws -> FirstRunInItsWindow {
        let shown = try FirstRunInItsWindow()
        await shown.model.begin()
        return shown
    }

    // MARK: The window

    /// The frames draw 680 × 480 with the window's own three buttons over the content. It can be put aside and not
    /// resized.
    @Test func `the window is the frames' size, with its bar over the content`() async throws {
        let shown = try await Self.begun()
        let window = try #require(shown.window)
        #expect(window.frame.size == FirstRunLayout.size)
        #expect(window.contentView?.frame.size == FirstRunLayout.size)
        #expect(window.styleMask == [.titled, .closable, .miniaturizable, .fullSizeContentView])
        #expect(window.titlebarAppearsTransparent && window.titleVisibility == .hidden)
        #expect(window.title == "Welcome to 16x Sight")
        #expect(!window.isRestorable && window.frameAutosaveName.isEmpty)
    }

    /// The view draws the part under the bar itself. A content that kept clear of the bar would stand lower by its
    /// height, and lose its footer.
    @Test func `the content begins at the window's top edge`() {
        let report = Report()
        let window = FirstRunWindowController.makeWindow(showing: Color.clear
            .frame(width: FirstRunLayout.size.width, height: FirstRunLayout.size.height)
            .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { report.frame = $0 })
        for _ in 0 ..< 5 {
            window.layoutIfNeeded()
            RunLoop.main.run(until: .now)
        }
        #expect(report.frame == CGRect(origin: .zero, size: FirstRunLayout.size))
    }

    // MARK: Through the screens

    @Test func `the Return key leads through the four screens, and closes the window from the last`() async throws {
        let shown = try await Self.begun()
        for kind in FirstRunPage.Kind.allCases {
            #expect(shown.model.page?.kind == kind)
            #expect(shown.kept == Self.begunAlone && shown.updater.calls.isEmpty)
            #expect(try shown.pressReturn())
        }
        #expect(shown.kept == [FirstRunFlow.key: .number(1)])
        #expect(shown.updater.calls == ["start"])
    }

    /// What is kept from the moment the window opens until the last button is pressed.
    private static let begunAlone = [FirstRunFlow.key: SettingValue.number(0)]

    /// AppKit sends a key that is held down again and again, and each screen has its button on Return.
    @Test func `a held Return goes on by one screen`() async throws {
        let shown = try await Self.begun()
        try shown.pressReturn()
        for _ in 0 ..< 5 {
            try shown.pressReturn(staysDown: true)
        }
        #expect(shown.model.page?.kind == .vitals)
        #expect(shown.updater.calls.isEmpty)
    }

    /// Command-W, the red button, and AppKit, which closes every window as the app quits: on the last screen too none
    /// of them is its button. It comes back at the next start, and the updater is asked for nothing.
    @Test(arguments: [0, 3], [true, false])
    func `closed in any other way the first run is not done`(screens: Int, byKey: Bool) async throws {
        let shown = try await Self.begun()
        for _ in 0 ..< screens {
            try shown.pressReturn()
        }
        let window = try #require(shown.window)
        if byKey {
            #expect(try window.performKeyEquivalent(with: PressedKey.letterW.event(held: .command, in: window)))
        } else {
            window.close()
        }
        #expect(shown.kept == Self.begunAlone && shown.updater.calls.isEmpty)
        // The window has gone from the first run: Return in what is left of it leads nowhere.
        try shown.pressReturn()
        #expect(shown.model.page?.kind == FirstRunPage.Kind.allCases[screens])
        #expect(shown.kept == Self.begunAlone && shown.updater.calls.isEmpty)
    }

    // MARK: The choices

    @Test func `the two switches reach the login item and the updates`() async throws {
        let shown = try await Self.begun()
        for _ in 0 ..< 3 {
            try shown.pressReturn()
        }
        #expect(shown.switches.map(\.state) == [.off, .on])
        let (login, updates) = try (#require(shown.switches.first), #require(shown.switches.last))
        login.performClick(nil)
        updates.performClick(nil)
        while !shown.loginItem.isOn {
            await Task.yield()
        }
        #expect(shown.updater.calls == ["setAutomatic"], "it is stored as it is turned, and starts nothing")
        try shown.pressReturn()
        #expect(shown.kept == [FirstRunFlow.key: .number(1)])
        #expect(shown.updater.calls == ["setAutomatic"], "the person said no")
    }

    // MARK: The vitals

    /// Glance's own four tiles, as soon as the screen that shows them can be seen.
    @Test func `the second screen reads the vitals while the window can be seen`() async throws {
        let shown = try await Self.begun()
        try shown.pressReturn()
        #expect(shown.model.feed.vitals == nil, "the window was never on the screen")
        shown.model.setSeen(true)
        while shown.model.feed.vitals == nil {
            await Task.yield()
        }
        #expect(shown.model.feed.vitals?.tiles.map(\.kind) == [.cpu, .memory, .network, .battery])
        // AppKit says that the window is not on the screen, as when it is covered or minimized. This one never was.
        shown.controller.windowDidChangeOcclusionState(
            Notification(name: NSWindow.didChangeOcclusionStateNotification)
        )
        #expect(shown.model.feed.vitals == nil)
    }
}
