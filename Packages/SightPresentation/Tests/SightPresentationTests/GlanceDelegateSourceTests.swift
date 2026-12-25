// SPDX-License-Identifier: Apache-2.0

import Testing

// Reads: App

/// What the app's delegate gives Glance to read its agents from, read from its source (docs/engineering/views.md
/// §16.3). The tests of the app's own code hold what Glance does with it, and leave out the delegate, which starts
/// everything (§5.5).
struct GlanceDelegateSourceTests {
    private typealias App = SettingsWindowSourceTests

    /// Demo mode's day and what makes its agents' feeds are each made once, so that Glance and the Agents section
    /// cannot tell two days. Both are made of the demo session and of nothing else, so live mode gives Glance none.
    @Test func `one source of agents is for Glance and the Agents section, in demo mode alone`() throws {
        #expect(try App.lines { $0.contains("DemoDay(") }.count == 1)
        #expect(try App.lines { $0.contains("DemoAgentsFeeds(") }.count == 1)
        for lines in [
            ["let day = demo.map { DemoDay(session: $0, observer: DemoMode.observer(in: arguments)) }"],
            ["let agents = day.map { DemoAgentsFeeds(day: $0, vitals: wiring.provider) }"],
            [
                "let glance = GlanceController(",
                "wiring: wiring, presenter: presenter, board: board, agents: agents, statusItem: controller", ")",
            ],
            ["feeds: Self.sectionFeeds(day, agents, wiring, board)"],
            ["agents: { agents?.makeFeed() ?? .unavailable() },"],
        ] {
            #expect(try App.holds(lines, in: "AppDelegate.swift"), "\(lines[0])")
        }
    }
}
