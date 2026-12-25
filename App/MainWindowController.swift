// SPDX-License-Identifier: Apache-2.0

import AppKit
import SightExplain
import SightPresentation
import SightUI

/// The sections' ways to make their feeds, one field a section: a section that joins the window adds a field here and
/// one line where `AppDelegate` makes the window's controller.
struct SectionFeedMakers {
    /// Makes Now's feed beside a window's own Activity feed, whose lines it shows.
    var now: @MainActor (ActivityFeed) -> NowFeed
    /// Makes Activity's feed.
    var activity: @MainActor () -> ActivityFeed
    /// Makes Agents' feed.
    var agents: @MainActor () -> AgentsFeed
    /// Makes Network's feed.
    var network: @MainActor () -> NetworkFeed
    /// Makes System's feed at a range.
    var system: @MainActor (SystemRange) -> SystemFeed
}

/// Opens and closes the main window (docs/engineering/views.md §7, architecture.md §7).
///
/// One titled, resizable window with full-size content, made when it first opens and released when it closes, so the
/// app holds nothing of it while closed (NFR-2). Its content is `MainWindowContent` in a hosting controller that
/// bridges the SwiftUI toolbar items and title into the window's own toolbar and title (`MainWindow`), and where it
/// stands on the screen is set and kept here. It never opens at launch; it opens from
/// Glance's "Open 16x Sight" and "Open System" (`WindowEntry`), the item's menu, and the app being opened again while
/// it runs. While it is open Sight is a regular app, with a Dock icon and a menu bar, and when the last of its windows
/// closes it goes back to the menu bar only (`OpenWindows`). Command-W closes it and never quits the app
/// (`SightWindow`).
///
/// The window's frame is kept by AppKit under `frameName`; the first open is 1180 × 760, centered. The section shown is
/// kept in the user's defaults in live mode, never in demo mode, which always opens on System; depth and range last
/// only while the app runs (`MainWindowState`), and System always opens on its overview. System's content is fed by a
/// `SystemFeed` made with the window and let go with it (`SystemSectionController`), Now's by a `NowFeed`
/// (`NowSectionController`), Activity's by an `ActivityFeed` (`ActivitySectionController`), Agents' by an `AgentsFeed`
/// (`AgentsSectionController`) and Network's by a `NetworkFeed` (`NetworkSectionController`).
@MainActor
final class MainWindowController: NSObject, NSWindowDelegate {
    /// The name AppKit keeps the window's frame under in the user's defaults.
    private static let frameName = "MainWindow"

    /// The key the section shown is kept under in the user's defaults.
    private static let sectionKey = "MainWindow.section"

    private let state: MainWindowState
    private let subtitle: String?
    private let defaults: UserDefaults
    private let system: SystemSectionController
    private let now: NowSectionController
    private let activity: ActivitySectionController
    private let agents: AgentsSectionController
    private let network: NetworkSectionController
    private let handle: MainWindowHandle
    private let isDemo: Bool
    /// The count of Sight's windows, which also says which of them was in front last.
    let windows: OpenWindows
    private var window: MainWindow?

    /// Makes the controller, with the section kept from the last live run and the sections' ways to make their feeds.
    /// In demo mode the window's subtitle says the data is sample data, not this Mac's (copy guide §5). `day` decides
    /// the depths the sections offer (views.md §7.9), in demo mode too.
    init(
        isDemo: Bool,
        day: WindowDay,
        handle: MainWindowHandle,
        windows: OpenWindows,
        defaults: UserDefaults = .standard,
        feeds: SectionFeedMakers
    ) {
        self.defaults = defaults
        self.handle = handle
        self.windows = windows
        self.isDemo = isDemo
        // Demo mode neither reads nor writes the section kept (views.md §7.1): it opens on System, and a live run never
        // opens on what a demo run left.
        let kept = isDemo ? nil : defaults.string(forKey: Self.sectionKey)
        let state = MainWindowState(section: MainSection.restored(kept), day: day)
        self.state = state
        subtitle = isDemo ? StatusItemText.demoModeNotice : nil
        let system = SystemSectionController(state: state, makeFeed: feeds.system)
        self.system = system
        let now = NowSectionController(makeFeed: feeds.now)
        self.now = now
        let activity = ActivitySectionController(state: state, makeFeed: feeds.activity)
        self.activity = activity
        let agents = AgentsSectionController(makeFeed: feeds.agents)
        self.agents = agents
        let network = NetworkSectionController(makeFeed: feeds.network)
        self.network = network
        // The other sections follow what System's controller hears of the window, the app and the displays: each
        // observer is told, in the order listed, each time System's controller works the presence out. A section
        // that joins the window adds one line here.
        let presenceObservers: [@MainActor (SystemPresence) -> Void] = [
            { [weak now] in now?.presenceChanged($0) },
            { [weak activity] in activity?.presenceChanged($0) },
            { [weak agents] in agents?.presenceChanged($0) },
            { [weak network] in network?.presenceChanged($0) },
        ]
        system.onPresenceChange = { presence in
            for observer in presenceObservers {
                observer(presence)
            }
        }
        super.init()
    }

    /// Shows the window and makes Sight the active app: opens it if it is closed, brings it to the front if it is
    /// open, and out of the Dock if it was minimized. It is never made twice: an open window is moved to where the
    /// command leads (`WindowEntry`): "Open 16x Sight" leaves it where it is, or opens it at the section it last
    /// showed, and "Open System" shows System at the page the command names.
    func show(_ entry: WindowEntry = .app) {
        // A closed window opens on System's overview, never inside the CPU detail; the command then moves it, before
        // the window and its feed are made, so the feed starts with the page that will be seen.
        if window == nil {
            state.prepareForOpening()
        }
        state.open(entry)
        let window = window ?? makeWindow()
        self.window = window
        // The View menu's depth items exist from here, until the window closes.
        handle.state = state
        windows.opened(.main)
        NSApplication.shared.activate()
        if window.isMiniaturized {
            window.deminiaturize(nil)
        }
        window.makeKeyAndOrderFront(nil)
        system.windowShown(window)
    }

    // MARK: NSWindowDelegate

    func windowDidBecomeKey(_: Notification) {
        windows.cameForward(.main)
    }

    /// Keeps the section, in live mode only, stops the sections' feeds, lets the window and its content go, and puts
    /// Sight back in the menu bar only.
    func windowWillClose(_: Notification) {
        if !isDemo {
            defaults.set(state.section.rawValue, forKey: Self.sectionKey)
        }
        system.windowClosing()
        now.windowClosing()
        activity.windowClosing()
        agents.windowClosing()
        network.windowClosing()
        let closing = window
        closing?.saveFrame(usingName: Self.frameName)
        window = nil
        handle.state = nil
        windows.closed(.main)
        // Once the close has finished, the window lets its content go, so nothing of it is kept while it is closed,
        // and gives up the frame's name, so the window made at the next opening can take it.
        Task { @MainActor in
            closing?.setFrameAutosaveName("")
            closing?.delegate = nil
            closing?.contentViewController = nil
        }
    }

    /// Minimized to the Dock: System's page cannot be seen, so its claim is released, and no other section ticks.
    func windowDidMiniaturize(_: Notification) {
        system.windowMinimized(true)
    }

    /// Back from the Dock: System's page can be seen again.
    func windowDidDeminiaturize(_: Notification) {
        system.windowMinimized(false)
    }

    /// The displays went to sleep or woke, or the session was switched out or back: every section follows, so nothing
    /// is built or worded while nothing can be seen.
    func visibilityChanged(_ visibility: MeterVisibility) {
        system.visibilityChanged(visibility)
    }

    /// The hold prompt's window came or went: Now's status says so in that turn, and in the next window if none is
    /// open.
    func holdPromptStands(_ stands: Bool) {
        now.holdPromptStands(stands)
    }

    // MARK: Making the window

    private func makeWindow() -> MainWindow {
        let systemFeed = system.feedForNewWindow()
        // Now's lines are those of the window's own Activity.
        let activityFeed = activity.feedForNewWindow()
        let feeds = MainWindowFeeds(
            system: systemFeed,
            now: now.feedForNewWindow(beside: activityFeed),
            activity: activityFeed,
            agents: agents.feedForNewWindow(),
            network: network.feedForNewWindow()
        )
        let content = MainWindowContent(state: state, subtitle: subtitle, feeds: feeds)
        let window = MainWindow.make(showing: content, state: state, subtitle: subtitle)
        window.delegate = self
        place(window)
        return window
    }

    /// Puts the window where it was last, or at the first size, centered, on a first open. AppKit keeps a titled
    /// window's frame on a screen as it is shown.
    private func place(_ window: NSWindow) {
        if !window.setFrameUsingName(Self.frameName) {
            let visible = (NSScreen.main ?? NSScreen.screens.first)?.visibleFrame.size ?? WindowLayout.firstSize
            window.setContentSize(WindowLayout.firstSize(fitting: visible))
            window.center()
        }
        window.setFrameAutosaveName(Self.frameName)
    }
}
