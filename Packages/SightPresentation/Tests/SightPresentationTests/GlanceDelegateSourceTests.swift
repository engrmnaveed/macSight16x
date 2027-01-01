// SPDX-License-Identifier: Apache-2.0

import Testing

// Reads: App

/// What the app's delegate gives Glance to read its agents from, and whom it tells that nothing can be seen, read from
/// its source (docs/engineering/views.md §16.3, §6.4). The tests of the app's own code hold what Glance does with
/// both, and leave out the delegate, which starts everything (§5.5).
@Suite(.hangCeiling)
struct GlanceDelegateSourceTests {
    private typealias App = SettingsWindowSourceTests

    /// Demo mode's day and what makes its agents' feeds are each made once, so that Glance, the Agents section and the
    /// Now section (`MainWindowSourceTests`) cannot tell two days. Both are made of the demo session and of nothing
    /// else, so live mode gives Glance none.
    @Test func `each mode gives Glance and the Agents section one source of agents`() throws {
        #expect(try App.lines { $0.contains("DemoDay(") }.count == 1)
        #expect(try App.lines { $0.contains("DemoAgentsFeeds(") }.count == 1)
        for lines in [
            ["let day = demo.map { DemoDay(session: $0, observer: DemoMode.observer(in: arguments)) }"],
            ["let agents = day.map { DemoAgentsFeeds(day: $0, vitals: wiring.provider) }"],
            [
                "let glance = GlanceController(",
                "wiring: wiring, presenter: presenter, board: board, agents: agents,",
                "live: pages?.makeGlance(), statusItem: controller", ")",
            ],
            ["board: board, feeds: pages?.sections ?? Self.sectionFeeds(day, agents, wiring, board)"],
            ["agents: { agents?.makeFeed() ?? .unavailable() },"],
        ] {
            #expect(try App.holds(lines, in: "AppDelegate.swift"), "\(lines[0])")
        }
    }

    /// Whoever is left out goes on as if it could be seen while the displays sleep: Glance would stay open, the meter
    /// be drawn, and the samplers read for nobody. The watch is told of by what the delegate holds, so it is made after
    /// all of it, and before anything starts.
    @Test func `all that shows something is told when none of it can be seen`() throws {
        for lines in [
            [
                "private func watchWorkspace() -> WorkspaceWatch {",
                "WorkspaceWatch(",
                "visibilityChanged: { [weak self] in",
                "self?.board?.setVisibility($0)",
                "self?.feed?.setVisibility($0)",
                "self?.glance?.meterVisibilityChanged($0)",
                "self?.mainWindow?.visibilityChanged($0)",
                "self?.holdPrompt?.visibilityChanged($0)",
                "self?.firstRunWindow?.visibilityChanged($0)",
                "},",
                "increasedContrastChanged: { [weak self] in self?.presenter?.setIncreasedContrast($0) },",
                "clockChanged: { [weak self] in self?.pages?.clockChanged(woke: $0) }",
                ")",
                "}",
            ],
            [
                "self.glance = glance",
                "statusItemController = controller",
                "self.presenter = presenter",
                "self.feed = feed",
                "self.wiring = wiring",
                "self.board = board",
                "self.holdPrompt = holdPrompt",
                "workspaceWatch = watchWorkspace()",
                "wiring.start()",
            ],
            ["self.mainWindow = mainWindow"],
        ] {
            #expect(try App.holds(lines, in: "AppDelegate.swift"), "\(lines[0])")
        }
    }
}
