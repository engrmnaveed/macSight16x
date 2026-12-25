// SPDX-License-Identifier: Apache-2.0

import AppKit
import SightActorsCore
import SightCore
import SightExplain
import SightNet
import SightPresentation
@testable import SightUI
import SwiftUI
import Testing

/// The help window as the app makes it, with every page and every sentence that version 1.0 can have. It is never
/// shown.
///
/// Places are given from the window's top left.
@MainActor
final class HelpWindowOfEveryPage {
    let window: HelpWindow
    private let chosen: Chosen
    private let report = Report()

    /// Which page is shown.
    @Observable
    final class Chosen {
        var page = HelpPage.Subject.shows
    }

    /// Takes where the named parts of the window stand, as they are laid out.
    private final class Report {
        var parts: [String: CGRect] = [:]
    }

    /// The pages of a copy that has every part, with an address that no copy asks.
    static let pages = HelpPages(
        HelpFacts(
            looks: HelpFacts.Looks(connections: .sampling, processes: .sampling, whileAPageIsOpen: .seconds(1)),
            hasTriedProxiesAndVPNs: true, showsNow: true, hasFirstRun: true,
            updates: HelpFacts.Updates(host: "updates.example"), hasPrivacyAndData: true, canUninstall: true,
            meter: .ofTheMenuBar
        ),
        formatter: SightFormatter(
            locale: Locale(identifier: "en_US"), calendar: Calendar(identifier: .gregorian), timeZone: .gmt
        )
    )

    init(size: CGSize) {
        let chosen = Chosen()
        self.chosen = chosen
        window = HelpWindow.make(showing: Root(chosen: chosen)
            .coordinateSpace(.named(FrameProbe.space))
            .environment(\.frameProbesEnabled, true)
            .onPreferenceChange(FrameProbe.Key.self) { [report] parts in
                // Reported while the window is laid out, which is on the main actor.
                MainActor.assumeIsolated { report.parts = parts }
            })
        window.setContentSize(size)
        settle()
        giveTheListItsWidth()
        settle()
    }

    /// Puts the line between the list and the page where the view asks for it. SwiftUI leaves the list at 144 pt in a
    /// window that is never shown, the main window's too.
    private func giveTheListItsWidth() {
        let splits = views.compactMap { $0 as? NSSplitView }
        #expect(splits.count == 1)
        splits.first?.setPosition(HelpLayout.sidebarWidth, ofDividerAt: 0)
    }

    private struct Root: View {
        @Bindable var chosen: Chosen

        var body: some View {
            HelpWindowView(
                HelpContent(HelpWindowOfEveryPage.pages), selection: $chosen.page, openDownloadPage: {}
            )
        }
    }

    /// Shows a page, as a click on its name does.
    func show(_ page: HelpPage.Subject) {
        chosen.page = page
        settle()
    }

    /// Lays the window out, and again for what was set while it was laid out.
    private func settle() {
        for _ in 0 ..< 5 {
            window.layoutIfNeeded()
            RunLoop.main.run(until: .now)
        }
    }

    // MARK: - Where things stand

    /// The parts that the views name.
    var parts: [String: CGRect] {
        report.parts
    }

    /// The room under the title strip, beside the list too.
    var underTheTitle: CGRect {
        fromTheTop(window.contentLayoutRect)
    }

    /// The rows of the list at the side: its sentences, and the pages between them.
    var listRows: [CGRect] {
        get throws {
            let tables = views.compactMap { $0 as? NSTableView }
            let table = try #require(tables.count == 1 ? tables.first : nil)
            return (0 ..< table.numberOfRows).map { fromTheTop(table.convert(table.rect(ofRow: $0), to: nil)) }
        }
    }

    /// Which page is shown.
    var page: HelpPage.Subject {
        chosen.page
    }

    // MARK: - The keyboard

    /// Gives the list the keyboard, as a click on one of its rows does.
    func giveTheListTheKeyboard() throws {
        let table = try #require(views.first { $0 is NSTableView })
        try #require(window.makeFirstResponder(table))
        settle()
    }

    /// Presses a key, as macOS tells a window of it. It marks the arrows and the keys for pages as keys with a function
    /// and as the keypad's.
    func press(_ key: PressedKey, held: NSEvent.ModifierFlags = []) throws {
        let marks: NSEvent.ModifierFlags = key.bare == PressedKey.space.bare ? [] : [.function, .numericPad]
        try window.sendEvent(key.event(held: held.union(marks), in: window))
        settle()
    }

    /// A press of a key, for later.
    func pressing(_ key: PressedKey, held: NSEvent.ModifierFlags = []) -> () throws -> Void {
        { try self.press(key, held: held) }
    }

    /// Scrolls the page to its last line, as a person does with the mouse.
    func scrollToTheEnd() throws {
        // The list has a scroll view too, over its table.
        let pages = views.compactMap { $0 as? NSScrollView }.filter { !($0.documentView is NSTableView) }
        let page = try #require(pages.count == 1 ? pages.first : nil)
        let height = try #require(page.documentView).frame.height
        let last = max(height - page.contentView.bounds.height, 0)
        page.contentView.scroll(to: CGPoint(x: page.contentView.bounds.minX, y: last))
        page.reflectScrolledClipView(page.contentView)
        settle()
    }

    private var views: [NSView] {
        var found = [window.contentView].compactMap(\.self)
        var next = 0
        while next < found.count {
            found += found[next].subviews
            next += 1
        }
        return found
    }

    private func fromTheTop(_ rect: CGRect) -> CGRect {
        let height = window.contentView?.frame.height ?? 0
        return CGRect(x: rect.minX, y: height - rect.maxY, width: rect.width, height: rect.height)
    }
}
