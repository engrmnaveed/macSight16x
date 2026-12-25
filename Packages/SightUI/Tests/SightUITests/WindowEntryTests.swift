// SPDX-License-Identifier: Apache-2.0

@testable import SightUI
import Testing

/// The ways into the main window from outside it (views.md §7.2): which command leads to which section and page, from
/// each place the window can be, and the commands' words.
struct WindowEntryTests {
    /// The places the window can be when a command is given: closed (it opens at the section it last showed, on
    /// System's overview, `prepareForOpening`), open at Activity, open at System's overview, open at the CPU detail.
    private static let toOverview = WindowEntry.system(.overview)
    private static let closedAtSystem = WindowPlace(section: .system, systemRoute: .overview)
    private static let closedAtActivity = WindowPlace(section: .activity, systemRoute: .overview)
    private static let atActivity = WindowPlace(section: .activity, systemRoute: .overview)
    private static let atNow = WindowPlace(section: .now, systemRoute: .overview)
    private static let atAgents = WindowPlace(section: .agents, systemRoute: .overview)
    private static let atNetwork = WindowPlace(section: .network, systemRoute: .overview)
    private static let atOverview = WindowPlace(section: .system, systemRoute: .overview)
    private static let atCPU = WindowPlace(section: .system, systemRoute: .cpu)

    private struct Row: CustomTestStringConvertible, Sendable {
        let name: String
        let entry: WindowEntry
        let start: WindowPlace
        let result: WindowPlace
        var testDescription: String {
            name
        }
    }

    private static let rows: [Row] = [
        // "Open 16x Sight": the section it last showed; an open window is left where it is.
        Row(name: "app, closed, last at System", entry: .app, start: closedAtSystem, result: closedAtSystem),
        Row(name: "app, closed, last at Activity", entry: .app, start: closedAtActivity, result: closedAtActivity),
        Row(name: "app, open at Activity", entry: .app, start: atActivity, result: atActivity),
        Row(name: "app, at Now, open or closed", entry: .app, start: atNow, result: atNow),
        Row(name: "app, at Agents, open or closed", entry: .app, start: atAgents, result: atAgents),
        Row(name: "app, at Network, open or closed", entry: .app, start: atNetwork, result: atNetwork),
        Row(name: "app, open at the overview", entry: .app, start: atOverview, result: atOverview),
        Row(name: "app, open at the CPU detail", entry: .app, start: atCPU, result: atCPU),
        // "Open System" from the memory dropdown (or any but CPU's): the overview, wherever the window is.
        Row(name: "overview, closed, last System", entry: toOverview, start: closedAtSystem, result: atOverview),
        Row(name: "overview, closed, last Activity", entry: toOverview, start: closedAtActivity, result: atOverview),
        Row(name: "overview, open at Activity", entry: toOverview, start: atActivity, result: atOverview),
        Row(name: "overview, at Now", entry: toOverview, start: atNow, result: atOverview),
        Row(name: "overview, at Agents", entry: toOverview, start: atAgents, result: atOverview),
        Row(name: "overview, at Network", entry: toOverview, start: atNetwork, result: atOverview),
        Row(name: "overview, open at the overview", entry: toOverview, start: atOverview, result: atOverview),
        Row(name: "overview, open at the CPU detail", entry: toOverview, start: atCPU, result: atOverview),
        // "Open System" from the CPU dropdown: the CPU detail, wherever the window is.
        Row(name: "CPU, closed, last at System", entry: .system(.cpu), start: closedAtSystem, result: atCPU),
        Row(name: "CPU, closed, last at Activity", entry: .system(.cpu), start: closedAtActivity, result: atCPU),
        Row(name: "CPU, open at Activity", entry: .system(.cpu), start: atActivity, result: atCPU),
        Row(name: "CPU, at Now", entry: .system(.cpu), start: atNow, result: atCPU),
        Row(name: "CPU, at Agents", entry: .system(.cpu), start: atAgents, result: atCPU),
        Row(name: "CPU, at Network", entry: .system(.cpu), start: atNetwork, result: atCPU),
        Row(name: "CPU, open at the overview", entry: .system(.cpu), start: atOverview, result: atCPU),
        Row(name: "CPU, open at the CPU detail", entry: .system(.cpu), start: atCPU, result: atCPU),
        // "11 more services in Agents": the Agents section, wherever the window is. System keeps its page.
        Row(name: "Agents, closed, last at System", entry: .agents, start: closedAtSystem, result: atAgents),
        Row(name: "Agents, open at Activity", entry: .agents, start: atActivity, result: atAgents),
        Row(name: "Agents, at Now", entry: .agents, start: atNow, result: atAgents),
        Row(name: "Agents, at Agents", entry: .agents, start: atAgents, result: atAgents),
        Row(name: "Agents, at Network", entry: .agents, start: atNetwork, result: atAgents),
        Row(
            name: "Agents, open at the CPU detail", entry: .agents, start: atCPU,
            result: WindowPlace(section: .agents, systemRoute: .cpu)
        ),
    ]

    @Test(arguments: rows)
    private func `each command leads to one place from each place`(_ row: Row) {
        #expect(row.entry.place(from: row.start, sections: MainSection.built) == row.result)
    }

    /// The same table through the window's state, which is what the app calls: the section, the page, and that
    /// a command given twice changes nothing more (a second window is never made, and a second command is no move).
    @Test(arguments: rows) @MainActor
    private func `the state follows the command and a second one changes nothing`(_ row: Row) {
        let state = MainWindowState(section: row.start.section)
        if row.start.systemRoute == .cpu {
            state.showCPUDetail()
        }
        state.open(row.entry)
        #expect(state.place == row.result)
        state.open(row.entry)
        #expect(state.place == row.result)
    }

    /// A window closed at the CPU detail opens on System's overview before any command reaches it.
    @Test @MainActor func `a closed window opens at its last section on the overview, then takes the command`() {
        let state = MainWindowState(section: .system)
        state.showCPUDetail()
        state.prepareForOpening()
        state.open(.app)
        #expect(state.place == WindowPlace(section: .system, systemRoute: .overview))
        state.prepareForOpening()
        state.open(.system(.cpu))
        #expect(state.place == WindowPlace(section: .system, systemRoute: .cpu))
    }

    /// Range and depth are the state's, so a command that moves the window leaves them where they were.
    @Test @MainActor func `a command leaves the range and the depth alone`() {
        let state = MainWindowState(section: .activity)
        state.systemRange = .week
        state.select(.system)
        state.setDepth(.detail)
        state.select(.activity)
        state.open(.system(.cpu))
        #expect(state.systemRange == .week)
        #expect(state.depth == .detail)
        #expect(state.title == "CPU")
    }

    /// A section that is not offered is never where a command leaves the window.
    @Test @MainActor func `a state without System is left where it is`() {
        let state = MainWindowState(section: .activity, sections: [.activity])
        state.open(.system(.cpu))
        #expect(state.place == WindowPlace(section: .activity, systemRoute: .overview))
        #expect(WindowEntry.system(.cpu).place(from: Self.atActivity, sections: [.activity]) == Self.atActivity)
        #expect(WindowEntry.agents.place(from: Self.atActivity, sections: [.system, .activity]) == Self.atActivity)
    }

    // MARK: The dropdowns

    /// The CPU dropdown opens B17, the only metric with a page of its own; the others open the overview, B16.
    @Test func `each dropdown names the page its Open System opens`() {
        #expect(MetricDropdown.cpu(DropdownSamples.cpu).systemEntry == .system(.cpu))
        #expect(MetricDropdown.memory(DropdownSamples.memory).systemEntry == .system(.overview))
        #expect(MetricDropdown.network(NetworkDropdownSamples.network).systemEntry == .system(.overview))
        #expect(MetricDropdown.disk(DiskDropdownSamples.disk).systemEntry == .system(.overview))
        #expect(MetricDropdown.battery(BatteryDropdownSamples.battery).systemEntry == .system(.overview))
    }

    // MARK: Words

    /// The commands' words, as the copy guide has them (§5): Glance's footer button, and the dropdown's.
    @Test func `the commands are worded as the copy guide has them`() {
        #expect(GlanceText.openApp == "Open 16x Sight")
        #expect(DropdownText.openSystem == "Open System")
    }
}
