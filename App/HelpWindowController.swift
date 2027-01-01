// SPDX-License-Identifier: Apache-2.0

import AppKit
import SightExplain
import SightPresentation
import SightUI
import SwiftUI

/// Opens and closes the help window (docs/engineering/views.md §21.3).
///
/// One window, made when it is opened and let go when it closes, as the Settings window is. It opens by a press alone,
/// in the middle of the screen and on its first page, and saves nothing.
@MainActor
final class HelpWindowController: NSObject, NSWindowDelegate {
    private let facts: HelpFacts
    private let windows: OpenWindows
    private let subtitle: String?
    private let openDownloadPage: @MainActor () -> Void
    private let putInFront: @MainActor (HelpWindow) -> Void
    private var window: HelpWindow?

    /// Makes the controller over what is so of this copy, the count of Sight's windows, and what the button on a page
    /// does. A test gives a `putInFront` of its own, so that its window is never shown.
    init(
        facts: HelpFacts, windows: OpenWindows, isDemo: Bool = false, openDownloadPage: @escaping @MainActor () -> Void,
        putInFront: @escaping @MainActor (HelpWindow) -> Void = HelpWindowController.showInFront
    ) {
        self.facts = facts
        self.windows = windows
        subtitle = isDemo ? StatusItemText.demoModeNotice : nil
        self.openDownloadPage = openDownloadPage
        self.putInFront = putInFront
        super.init()
    }

    /// Shows the window: opens it if it is closed, and brings it to the front if it is open, on the page it is on.
    func show() {
        let window = window ?? makeWindow()
        self.window = window
        windows.opened(.help)
        putInFront(window)
    }

    /// Makes Sight the active app with the window in front, and out of the Dock if it was minimized.
    private static func showInFront(_ window: HelpWindow) {
        NSApplication.shared.activate()
        if window.isMiniaturized {
            window.deminiaturize(nil)
        }
        window.makeKeyAndOrderFront(nil)
    }

    private func makeWindow() -> HelpWindow {
        let pages = HelpPages(facts, formatter: EnvironmentValues().sightFormatter)
        let window = HelpWindow.make(
            showing: HelpWindowRoot(content: HelpContent(pages), openDownloadPage: openDownloadPage)
                .environment(\.sightDemoNotice, subtitle)
        )
        window.subtitle = subtitle ?? ""
        window.delegate = self
        return window
    }

    // MARK: NSWindowDelegate

    func windowDidBecomeKey(_: Notification) {
        windows.cameForward(.help)
    }

    /// Lets the window and its content go, and Sight back to the menu bar when no other window is open.
    func windowWillClose(_: Notification) {
        let closing = window
        window = nil
        windows.closed(.help)
        // Once the close has finished, the window lets its content go, so nothing of it is kept while it is closed.
        Task { @MainActor in
            closing?.delegate = nil
            closing?.contentViewController = nil
        }
    }
}

/// The window's content, with the page that is shown: the first one, until the person chooses another.
private struct HelpWindowRoot: View {
    let content: HelpContent<HelpPage.Subject>
    let openDownloadPage: @MainActor () -> Void
    @State private var page = HelpPage.Subject.shows

    var body: some View {
        HelpWindowView(content, selection: $page, openDownloadPage: openDownloadPage)
    }
}
