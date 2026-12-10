// SPDX-License-Identifier: Apache-2.0

import AppKit
import SightDemo
import SightPresentation

/// Puts the menu bar meter and Glance in place once the app has finished launching, live or in demo mode when the
/// launch argument asks for it, and stops the sampler and closes the history store when the app quits.
@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    /// How long quitting waits for the sampler to stop and the history store to close.
    private static let stopLimit: Duration = .seconds(2)

    private var statusItemController: StatusItemController?
    private var presenter: MeterPresenter<StatusItemController>?
    private var feed: MeterFeed<StatusItemController>?
    private var wiring: VitalsWiring?
    private var workspaceWatch: WorkspaceWatch?
    private var glance: GlanceController?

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
        let wiring = VitalsWiring(
            demo: demo.map { session in
                DemoVitalsInput(provider: session.vitals, now: { [clock = session.clock] in clock.now })
            },
            storeSession: HistoryStore.session(reading:)
        )
        let controller = StatusItemController(showsDemoData: wiring.isDemo)
        let presenter = MeterPresenter(
            display: controller,
            isDemo: wiring.isDemo,
            increasedContrast: WorkspaceWatch.increasedContrast
        )
        let feed = MeterFeed(provider: wiring.provider, now: wiring.now, presenter: presenter)
        // Glance opens from the item's plain click, from the same provider, and closes when the meter cannot be seen.
        let glance = GlanceController(wiring: wiring, presenter: presenter, meter: feed, statusItem: controller)
        workspaceWatch = WorkspaceWatch(
            visibilityChanged: { [weak feed, weak glance] in
                feed?.setVisibility($0)
                glance?.meterVisibilityChanged($0)
            },
            increasedContrastChanged: { [weak presenter] in presenter?.setIncreasedContrast($0) }
        )
        self.glance = glance
        statusItemController = controller
        self.presenter = presenter
        self.feed = feed
        self.wiring = wiring
        wiring.start()
        feed.start()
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
