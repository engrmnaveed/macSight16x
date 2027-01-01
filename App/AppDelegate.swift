// SPDX-License-Identifier: Apache-2.0

import AppKit
import SightDemo
import SightExplain
import SightPresentation
import SightUI
import SightVitals

/// Puts the menu bar meter, Glance and the main window's controller in place once the app has finished launching,
/// live or in demo mode when the launch argument asks for it, and stops the sampler and closes the history store when
/// the app quits.
///
/// The main window never opens at launch (copy guide E1: "No window opens."). It opens from Glance ("Open 16x Sight" on
/// the strip, "Open System" in a dropdown), from the item's menu, and by the app being opened again while it runs and
/// none of its windows is open. The Settings window, the help window and the update window open by a press alone. Two
/// windows come by themselves: the first run's, until a person has been through it (`FirstRunFlow` says when), and the
/// hold prompt. In demo mode a launch argument asks for each (`--demo-first-run`, `--demo-hold`).
@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    /// How long quitting waits for updates to end, the sampler to stop and the history store to close.
    private static let stopLimit: Duration = .seconds(2)

    private var statusItemController: StatusItemController?
    private var presenter: MeterPresenter<StatusItemController>?
    private var feed: MeterFeed<StatusItemController>?
    private var wiring: VitalsWiring?
    private var pages: RecordingPages?
    private let termination = Termination()
    private var board: AttentionBoard?
    private var workspaceWatch: WorkspaceWatch?
    private var glance: GlanceController?
    private var mainWindow: MainWindowController?
    private var settingsWindow: SettingsWindowController?
    private var helpWindow: HelpWindowController?
    private var updateWindow: UpdateWindowController?
    private var firstRunWindow: FirstRunWindowController?
    private var appearance: AppAppearance?
    private var holdPrompt: HoldPromptController?

    /// The main window's state while the window is open, which the View menu's depth items read (`DepthCommands`).
    let windowHandle = MainWindowHandle()

    /// The updates of this run, which the app menu's line reads (`UpdateCommands`).
    let updatesHandle = UpdatesHandle()

    /// The sample day and its providers when the app was started in demo mode, otherwise `nil`.
    private(set) var demo: DemoSession?

    func applicationDidFinishLaunching(_: Notification) {
        let arguments = ProcessInfo.processInfo.arguments
        demo = Self.demoSession(arguments)
        // What the windows share. The appearance is set before anything of Sight's is drawn.
        let shared = WindowsShare(isDemo: demo != nil)
        appearance = AppAppearance(settings: shared.settings)
        // What the sections, Glance and the hold prompt read of the sample day, one for all of them.
        let day = demo.map { DemoDay(session: $0, observer: DemoMode.observer(in: arguments)) }
        let wiring = VitalsWiring(demo: demo.map(Self.vitals))
        // The one place that tells the samplers what is watched: the meter, Glance and the main window claim on it.
        let board = AttentionBoard(provider: wiring.provider, processes: wiring.processes, now: wiring.now)
        let pages = wiring.isDemo ? nil : RecordingPages.live(wiring, board)
        self.pages = pages
        launch(arguments, shared, day, wiring, board)
    }

    private func launch(
        _ arguments: [String], _ shared: WindowsShare, _ day: DemoDay?, _ wiring: VitalsWiring, _ board: AttentionBoard
    ) {
        let controller = StatusItemController(showsDemoData: wiring.isDemo)
        let presenter = MeterPresenter(
            display: controller,
            isDemo: wiring.isDemo,
            readsConnections: pages != nil,
            increasedContrast: WorkspaceWatch.increasedContrast
        )
        let feed = wiring.makeMeterFeed(board: board, presenter: presenter)
        let agents = day.map { DemoAgentsFeeds(day: $0, vitals: wiring.provider) }
        // Glance opens from the item's plain click, from the same provider, and closes when the meter cannot be seen.
        let glance = GlanceController(
            wiring: wiring, presenter: presenter, board: board, agents: agents,
            live: pages?.makeGlance(), statusItem: controller
        )
        pages?.join(feed, glance)
        // The main window is made when it first opens, from Glance's footer or the item's menu. Its System section is
        // fed from the same provider, the history the store publishes and the per-process sampler, which runs only
        // while the window or Glance is open, and claims on the same board.
        let mainWindow = MainWindowController(
            isDemo: wiring.isDemo, day: WindowDay(sample: day), handle: windowHandle, windows: shared.windows,
            board: board, feeds: pages?.sections ?? Self.sectionFeeds(day, agents, wiring, board)
        )
        glance.onOpenWindow = { [weak mainWindow] in mainWindow?.show($0) }
        controller.onOpenApp = { [weak mainWindow] in mainWindow?.show() }
        self.mainWindow = mainWindow
        let updates = makeUpdates(wiring, windows: shared.windows)
        glance.updates = updates
        controller.updates = updates
        let settings = SettingsWindowController(shared, updates, day, live: pages?.privacy, now: wiring.now)
        settingsWindow = joined(settings, to: controller, glance)
        helpWindow = makeHelp(for: controller, windows: shared.windows, updateLimit: updates?.model.setup.limit)
        let firstRunFeed = wiring.makeFirstRunFeed(board: board) { [weak presenter] in presenter?.picture }
        firstRunWindow = makeFirstRun(arguments, shared, updates, firstRunFeed)
        let holdPrompt = DemoMode.showsHold(in: arguments) ? Self.holdPrompt(day, under: controller) : nil
        // Glance and the Now page each have a header, and neither may say that all is quiet beside the prompt.
        holdPrompt?.onStanding = { [weak glance, weak mainWindow] in
            glance?.holdPromptStands(at: $0)
            mainWindow?.holdPromptStands($0 != nil)
        }
        self.glance = glance
        statusItemController = controller
        self.presenter = presenter
        self.feed = feed
        self.wiring = wiring
        self.board = board
        self.holdPrompt = holdPrompt
        workspaceWatch = watchWorkspace()
        wiring.start()
        feed.start(following: shared.settings)
        if let pages {
            Task { await pages.owner.start() }
        }
        // Last, once everything that shows them is in place. It opens the first run where that is to be shown, and has
        // the updater start only where the person was told what a check sends (views.md §18.1, §19.1).
        firstRunWindow?.begin()
    }

    /// The first run (M1-16), with its window. Demo mode shows it only when a launch argument asks for it, and is given
    /// nothing to keep it in.
    private func makeFirstRun(
        _ arguments: [String], _ shared: WindowsShare, _ updates: AppUpdates?, _ feed: FirstRunFeed
    ) -> FirstRunWindowController {
        let isDemo = demo != nil
        let model = FirstRunModel(
            mode: isDemo ? .demo(isAskedFor: DemoMode.showsFirstRun(in: arguments)) : .live,
            ready: { [pages] in await pages?.ready() ?? false },
            isInPlaceThatLasts: AppPlace.lasts,
            storage: isDemo ? nil : UserDefaults.standard,
            loginItem: shared.loginItem,
            updates: updates,
            feed: feed,
            acts: FirstRunModel.Acts(
                showWindow: { [weak self] in self?.firstRunWindow?.show() },
                closeWindow: { [weak self] in self?.firstRunWindow?.close() },
                chooseUpdates: { [weak updates] in updates?.handle(.chosen(isAutomatic: $0)) },
                sayTold: { [weak updates] in updates?.handle(.told) }
            )
        )
        return FirstRunWindowController(model: model, loginItem: shared.loginItem, windows: shared.windows)
    }

    /// Updates (M6-02), with their window. What they ask of the app is done here: they open and close that window, open
    /// the page for downloads, and have the answer to "Check now" said.
    private func makeUpdates(_ wiring: VitalsWiring, windows: OpenWindows) -> AppUpdates? {
        let updates = AppUpdates.ofTheApp(isDemo: wiring.isDemo, now: wiring.now, acts: AppUpdates.Acts(
            showWindow: { [weak self] in self?.updateWindow?.show() },
            closeWindow: { [weak self] in self?.updateWindow?.close() },
            openDownloadPage: { AppUpdates.openDownloadPage() },
            sayAnswer: { [weak self] in self?.settingsWindow?.sayUpdates() }
        ))
        updateWindow = updates.map { UpdateWindowController(updates: $0, now: wiring.now, windows: windows) }
        updatesHandle.updates = updates
        return updates
    }

    /// The help (M6-04), with its window: the same in demo mode as in live mode.
    private func makeHelp(
        for item: StatusItemController, windows: OpenWindows, updateLimit: UpdateLimit?
    ) -> HelpWindowController {
        item.onOpenHelp = { [weak self] in self?.showHelp() }
        return HelpWindowController(
            facts: .ofTheApp(updateHost: AppUpdates.host, updateLimit: updateLimit), windows: windows,
            isDemo: demo != nil,
            openDownloadPage: { AppUpdates.openDownloadPage() }
        )
    }

    /// Tells all that shows something when none of it can be seen, while the displays sleep or the session is switched
    /// out, and the meter when Increase Contrast changes. It tells what this object holds at that moment, so it is made
    /// once all of it is there.
    private func watchWorkspace() -> WorkspaceWatch {
        WorkspaceWatch(
            visibilityChanged: { [weak self] in
                self?.board?.setVisibility($0)
                self?.feed?.setVisibility($0)
                self?.glance?.meterVisibilityChanged($0)
                self?.mainWindow?.visibilityChanged($0)
                self?.holdPrompt?.visibilityChanged($0)
                self?.firstRunWindow?.visibilityChanged($0)
            },
            increasedContrastChanged: { [weak self] in self?.presenter?.setIncreasedContrast($0) },
            clockChanged: { [weak self] in self?.pages?.clockChanged(woke: $0) }
        )
    }

    /// The sample day, when the launch arguments ask for demo mode. It is played to 10:02 before anything subscribes,
    /// so the meter reads the hour as it stands at "now"; or to 09:40:13, where the hold prompt is up.
    private static func demoSession(_ arguments: [String]) -> DemoSession? {
        guard let mac = DemoMode.mac(in: arguments) else { return nil }
        let session = DemoSession(scenario: DemoScenario(now: DemoScenario.sampleNow(in: .current)), mac: mac)
        if DemoMode.showsHold(in: arguments) {
            session.startAtHold()
        } else {
            session.start()
        }
        return session
    }

    /// Demo mode's vitals, thirty days of history and per-process figures. They share the session's clock and its table
    /// of sample vitals (architecture §15.1), so the System section shows the sample day whole.
    private static func vitals(of session: DemoSession) -> DemoVitalsInput {
        DemoVitalsInput(
            provider: session.vitals,
            now: { [clock = session.clock] in clock.now },
            history: session.history,
            processes: session.processUsage
        )
    }

    /// The hold prompt of demo mode (`--demo-hold`), the only one there is: live mode has no filter yet, so nothing is
    /// held. It comes once the menu bar has had time to give the item its place, which the prompt stands under.
    private static func holdPrompt(_ day: DemoDay?, under item: StatusItemController) -> HoldPromptController? {
        guard let feed = day.flatMap(DemoHoldFeed.make) else { return nil }
        let prompt = HoldPromptController(feed: feed, statusItem: item)
        Task { [weak prompt] in
            try? await Task.sleep(for: .seconds(1))
            prompt?.start()
        }
        return prompt
    }

    /// How each section of the main window makes its feed: one field a section, so a section that joins adds one line
    /// here. In demo mode the sections that read the sample day share one (`DemoDay`).
    private static func sectionFeeds(
        _ day: DemoDay?, _ agents: DemoAgentsFeeds?, _ wiring: VitalsWiring, _ board: AttentionBoard
    ) -> SectionFeedMakers {
        let now = NowFeeds(wiring: wiring, board: board, agents: agents)
        return SectionFeedMakers(
            now: { now.makeFeed(beside: $0) },
            activity: activityFeeds(day, wiring.provider),
            agents: { agents?.makeFeed() ?? .unavailable() },
            network: networkFeeds(day, wiring.provider),
            system: { [wiring, board] in wiring.makeSystemFeed(board: board, range: $0) }
        )
    }

    /// How the main window makes its Activity feed in demo mode. Demo mode feeds it
    /// from the sample day (`DemoActivityFeeds`), which reads them the first time a window is made, and reads whether
    /// the Mac is offline from the network path the vitals provider records.
    private static func activityFeeds(_ day: DemoDay?, _ vitals: any VitalsProvider)
        -> @MainActor () -> ActivityFeed
    {
        guard let day else {
            return { ActivityFeed.unavailable() }
        }
        let feeds = DemoActivityFeeds(day: day, vitals: vitals)
        return { feeds.makeFeed() }
    }

    /// How demo mode feeds Network from the sample day.
    private static func networkFeeds(_ day: DemoDay?, _ vitals: any VitalsProvider)
        -> @MainActor () -> NetworkFeed
    {
        guard let day else {
            return { NetworkFeed.unavailable() }
        }
        let feeds = DemoNetworkFeeds(day: day, vitals: vitals)
        return { feeds.makeFeed() }
    }

    /// Settings, which the item's menu opens, and Command-comma in Glance. The app menu opens the same one
    /// (`showSettings()`).
    private func joined(
        _ settingsWindow: SettingsWindowController, to item: StatusItemController, _ glance: GlanceController
    ) -> SettingsWindowController {
        item.onOpenSettings = { [weak settingsWindow] in settingsWindow?.show() }
        glance.onOpenSettings = { [weak settingsWindow] in settingsWindow?.show() }
        return settingsWindow
    }

    /// Opens the Settings window, or brings it to the front: what the app menu's Settings… and Command-comma do.
    func showSettings() {
        settingsWindow?.show()
    }

    /// Opens the help window, or brings it to the front: what the Help menu's item and Command-? do (`HelpCommands`).
    func showHelp() {
        helpWindow?.show()
    }

    /// The app opened again while it runs (from Finder, Spotlight or its Dock icon): the window that was in front last
    /// comes forward, and only when no window of Sight's is open does the main one open. macOS's own answer about
    /// visible windows is not used, since it counts panels too.
    func applicationShouldHandleReopen(_: NSApplication, hasVisibleWindows _: Bool) -> Bool {
        switch mainWindow?.windows.front {
        case .settings: settingsWindow?.show()
        case .help: helpWindow?.show()
        case .update: updateWindow?.show()
        case .firstRun: firstRunWindow?.show()
        case .main, nil: mainWindow?.show()
        }
        return false
    }

    /// Closing the main window never quits: Sight stays in the menu bar.
    func applicationShouldTerminateAfterLastWindowClosed(_: NSApplication) -> Bool {
        false
    }

    /// Stops feeding the meter, ends what is under way about updates, stops the sampler and closes the store, then lets
    /// the app quit: at once when they have ended, or after `stopLimit` if one of them does not return.
    ///
    /// Without the end of updates, a version that is ready would be installed as Sight quits, also one that the person
    /// has not answered yet. One that is being installed needs this quit, and goes on.
    func applicationShouldTerminate(_: NSApplication) -> NSApplication.TerminateReply {
        guard let wiring else { return .terminateNow }
        return termination.request { [self] in
            feed?.stop()
            async let recordingEnd: Void? = pages?.stop()
            async let updatesEnd = updatesHandle.updates?.stopUpdates(within: Self.stopLimit)
            await wiring.stop(within: Self.stopLimit)
            _ = await (updatesEnd, recordingEnd)
            NSApplication.shared.reply(toApplicationShouldTerminate: true)
        }
    }
}

private extension RecordingPages {
    func join(_ feed: MeterFeed<StatusItemController>, _ glance: GlanceController) {
        feed.countAgents { [self] in await count() }
        glance.onOpening = { [owner] in Task { await owner.glanceOpens() } }
    }

    static func live(_ wiring: VitalsWiring, _ board: AttentionBoard) -> RecordingPages? {
        guard !wiring.isDemo else { return nil }
        guard let parts = RealParts.live(wiring) else {
            wiring.history.close()
            return nil
        }
        return RecordingPages(wiring, board, parts, list: { .init($0) })
    }
}
