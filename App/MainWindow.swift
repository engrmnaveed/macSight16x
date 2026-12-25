// SPDX-License-Identifier: Apache-2.0

import AppKit
import SightPresentation
import SightUI
import SwiftUI

/// The feeds of the main window's sections, each made with the window and let go with it.
struct MainWindowFeeds {
    let system: SystemFeed
    let now: NowFeed
    let activity: ActivityFeed
    let agents: AgentsFeed
    let network: NetworkFeed
}

/// What the main window shows: `MainWindowView` with each section over its feed.
///
/// System shows its overview (B16), or the CPU detail (B17) opened from its CPU panel; Now its page (B1), whose agents
/// and lines are the Unavailable state with no source of connections (F1); Activity its timeline (B3), or the
/// Unavailable state with no source of connections (F2); Agents its list (B6), or the Unavailable state with no source
/// of sessions (F3); Network the day's destinations (B9), or the Unavailable state (F4).
struct MainWindowContent: View {
    let state: MainWindowState
    let subtitle: String?
    let feeds: MainWindowFeeds

    var body: some View {
        MainWindowView(state: state, subtitle: subtitle) { [state, feeds] section in
            switch section {
            case .system: SystemSection(feed: feeds.system, state: state)
            case .now: NowSection(feed: feeds.now, state: state)
            case .activity: ActivitySection(feed: feeds.activity, state: state)
            case .agents: AgentsSection(feed: feeds.agents)
            case .network: NetworkSection(feed: feeds.network)
            default: SectionPlaceholder()
            }
        }
    }
}

/// The main window: answers Escape itself, so the key works whatever in the window holds the keyboard's focus.
///
/// It is made here with its content and reads and keeps nothing of the person's: where it stands is
/// `MainWindowController`'s. So the tests of the app can make one, which they never show.
final class MainWindow: SightWindow {
    /// Called for Escape that nothing in the window took; says whether it did anything.
    private var onEscape: (@MainActor () -> Bool)?

    /// How small the window can be made, with its toolbar in it: never less than `WindowLayout.minimumSize`. SwiftUI
    /// sets it to nothing as it first lays the content out, and again later, so the window takes no smaller one,
    /// whoever sets it.
    override var contentMinSize: NSSize {
        get { super.contentMinSize }
        set {
            let least = WindowLayout.minimumSize
            super.contentMinSize = NSSize(
                width: max(newValue.width, least.width), height: max(newValue.height, least.height)
            )
        }
    }

    /// Makes the window over its content at the first size, not yet placed or shown.
    static func make(
        showing content: some View, state: MainWindowState, subtitle: String?
    ) -> MainWindow {
        let hosting = NSHostingController(rootView: content)
        // The window's size is set here and kept by AppKit, not taken from the content.
        hosting.sizingOptions = []
        // SwiftUI's toolbar items and title become the window's own (views.md §7, **Verify**).
        hosting.sceneBridgingOptions = [.toolbars, .title]

        let window = MainWindow(
            contentRect: NSRect(origin: .zero, size: WindowLayout.firstSize),
            styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
            backing: .buffered,
            defer: true
        )
        window.contentViewController = hosting
        // Escape goes back from a detail page, or closes Activity's detail strip, whatever in the window holds the
        // keyboard's focus (views.md §11.6, §13.11).
        window.onEscape = { [state] in state.goBackOnEscape() }
        window.contentMinSize = WindowLayout.minimumSize
        window.toolbarStyle = .unified
        // Sight draws the title and subtitle in the toolbar in its own type; the window keeps them for the Window menu
        // and VoiceOver. SwiftUI keeps them current from here on.
        window.title = state.title
        window.subtitle = subtitle ?? ""
        window.titleVisibility = .hidden
        // The toolbar's hairline is the content area's own, in `line`.
        window.titlebarSeparatorStyle = .none
        return window
    }

    /// AppKit sends this for Escape, and for Command-period, once no view in the window has taken the key: to the
    /// first responder, then up the responder chain to the window. With nowhere to go back to, nothing happens.
    override func cancelOperation(_: Any?) {
        _ = onEscape?()
    }
}
