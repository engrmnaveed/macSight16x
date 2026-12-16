// SPDX-License-Identifier: Apache-2.0

import AppKit
import SightCore
import SightDemo
import SightPresentation

/// Puts the menu bar meter, Glance and the main window's controller in place once the app has finished launching,
/// live or in demo mode when the launch argument asks for it, and stops the sampler and closes the history store when
/// the app quits.
///
/// The main window never opens at launch (copy guide E1: "No window opens."). It opens three ways: Glance's "Open 16x
/// Sight", the item's menu, and the app being opened again while it runs.
@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    /// How long quitting waits for the sampler to stop and the history store to close.
    private static let stopLimit: Duration = .seconds(2)

    private var statusItemController: StatusItemController?
    private var presenter: MeterPresenter<StatusItemController>?
    private var feed: MeterFeed<StatusItemController>?
    private var wiring: VitalsWiring?
    private var board: AttentionBoard?
    private var workspaceWatch: WorkspaceWatch?
    private var glance: GlanceController?
    private var mainWindow: MainWindowController?

    /// The main window's state while the window is open, which the View menu's depth items read (`DepthCommands`).
    let windowHandle = MainWindowHandle()

    /// The sample day and its providers when the app was started in demo mode, otherwise `nil`. Screens read
    /// connections, processes and vitals from here; outside demo mode connections and processes have no provider yet
    /// (M2).
    private(set) var demo: DemoSession?

    func applicationDidFinishLaunching(_: Notification) {
        if DemoMode.isRequested(in: ProcessInfo.processInfo.arguments) {
            let session = DemoSession(scenario: DemoScenario(now: DemoScenario.sampleNow(in: .current)))
            // Played to 10:02 before anything subscribes, so the meter reads the hour as it stands at "now".
            session.start()
            demo = session
        }
        // Demo mode's vitals, thirty days of history and per-process figures share the session's clock and its table
        // of sample vitals (architecture §15.1), so the System section shows the sample day whole.
        let wiring = VitalsWiring(
            demo: demo.map { session in
                DemoVitalsInput(
                    provider: session.vitals,
                    now: { [clock = session.clock] in clock.now },
                    history: session.history,
                    processes: session.processUsage
                )
            },
            storeSession: HistoryStore.session(reading:publishing:)
        )
        // The one place that tells the samplers what is watched: the meter, Glance and the main window claim on it.
        let board = AttentionBoard(provider: wiring.provider, processes: wiring.processes, now: wiring.now)
        let controller = StatusItemController(showsDemoData: wiring.isDemo)
        let presenter = MeterPresenter(
            display: controller,
            isDemo: wiring.isDemo,
            increasedContrast: WorkspaceWatch.increasedContrast
        )
        let feed = MeterFeed(provider: wiring.provider, now: wiring.now, presenter: presenter, board: board)
        // Glance opens from the item's plain click, from the same provider, and closes when the meter cannot be seen.
        let glance = GlanceController(wiring: wiring, presenter: presenter, board: board, statusItem: controller)
        // The main window is made when it first opens, from Glance's footer or the item's menu. Its System section is
        // fed from the same provider, the history the store publishes and the per-process sampler, which runs only
        // while the window is open, and claims on the same board.
        let mainWindow = MainWindowController(
            isDemo: wiring.isDemo, handle: windowHandle, makeActivityFeed: Self.activityFeeds(demo: demo)
        ) { [wiring, board] range in
            wiring.makeSystemFeed(board: board, range: range)
        }
        glance.onOpenApp = { [weak mainWindow] in mainWindow?.show() }
        controller.onOpenApp = { [weak mainWindow] in mainWindow?.show() }
        self.mainWindow = mainWindow
        workspaceWatch = WorkspaceWatch(
            visibilityChanged: { [weak board, weak feed, weak glance, weak mainWindow] in
                // While the displays sleep or the session is switched out nothing Sight shows can be seen.
                board?.setVisibility($0)
                feed?.setVisibility($0)
                glance?.meterVisibilityChanged($0)
                mainWindow?.visibilityChanged($0)
            },
            increasedContrastChanged: { [weak presenter] in presenter?.setIncreasedContrast($0) }
        )
        self.glance = glance
        statusItemController = controller
        self.presenter = presenter
        self.feed = feed
        self.wiring = wiring
        self.board = board
        wiring.start()
        feed.start()
    }

    /// How the main window makes its Activity feed: in demo mode from the sample day, named with the registry its
    /// sentences reserve names from (`ActivityContext`, read once here); live mode has no source of connections yet
    /// (M2-07), so Activity says so.
    private static func activityFeeds(demo: DemoSession?) -> @MainActor () -> ActivityFeed {
        let context = ActivityContext.bundled()
        let source = demo.flatMap { activitySource(of: $0, context: context) }
        let demoClock = demo?.clock
        let now: @Sendable () -> Date = { demoClock?.now ?? Date.now }
        return { ActivityFeed(source: source, context: context.sentences, now: now) }
    }

    /// The sample day's activity as the timeline's source, named with the registry the sentences' reserved names come
    /// from. A sample table that is refused, which the demo's tests hold to never happen, leaves Activity with no
    /// source, and one log line says so.
    private static func activitySource(of session: DemoSession, context: ActivityContext) -> ActivitySource? {
        do {
            let activity = try DemoActivity(
                scenario: session.scenario,
                suffixes: context.sentences.suffixes,
                registry: context.registry
            )
            return ActivitySource { activity.inputs(through: $0) }
        } catch {
            SightLog(.app).error("The sample day's activity was refused: Activity has no source")
            return nil
        }
    }

    /// The app opened again while it runs (from Finder, Spotlight or its Dock icon): the main window shows, and nothing
    /// else happens.
    func applicationShouldHandleReopen(_: NSApplication, hasVisibleWindows _: Bool) -> Bool {
        mainWindow?.show()
        return false
    }

    /// Closing the main window never quits: Sight stays in the menu bar.
    func applicationShouldTerminateAfterLastWindowClosed(_: NSApplication) -> Bool {
        false
    }

    /// Stops feeding the meter, stops the sampler and closes the store, then lets the app quit: at once when they
    /// have ended, or after `stopLimit` if one of them does not return.
    func applicationShouldTerminate(_: NSApplication) -> NSApplication.TerminateReply {
        guard let wiring else { return .terminateNow }
        self.wiring = nil
        feed?.stop()
        Task {
            await wiring.stop(within: Self.stopLimit)
            NSApplication.shared.reply(toApplicationShouldTerminate: true)
        }
        return .terminateLater
    }
}
