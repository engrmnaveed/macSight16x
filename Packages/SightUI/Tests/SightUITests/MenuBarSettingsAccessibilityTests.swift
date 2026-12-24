// SPDX-License-Identifier: Apache-2.0

@testable import SightUI
import SwiftUI
import Testing

/// The Menu bar tab as a person who uses VoiceOver meets it (docs/engineering/views.md §17.7), read from the
/// accessibility tree the view gives, with the system's switches in it as a window has them.
@Suite(.readsAccessibilityTree) @MainActor
struct MenuBarSettingsAccessibilityTests {
    /// The two choices, as the app keeps them.
    @MainActor
    private final class Chosen {
        var meter: MeterArrangement
        var pace = MeterPace.everySecond

        init(_ meter: MeterArrangement) {
            self.meter = meter
        }

        var view: some View {
            MenuBarSettingsView(
                meter: Binding(get: { self.meter }, set: { self.meter = $0 }),
                pace: Binding(get: { self.pace }, set: { self.pace = $0 })
            )
            .environment(\.drawsSystemControls, true)
        }
    }

    /// The tab over a choice, read again after each change of it.
    @MainActor
    private struct Tab {
        let chosen: Chosen
        let tree: AccessibilityTree

        init(_ meter: MeterArrangement = MeterArrangement(offering: SettingsPreviewContent.meterRows)) {
            chosen = Chosen(meter)
            tree = AccessibilityTree(chosen.view, size: CGSize(width: SettingsLayout.width, height: 600))
        }

        /// The row of a name, as it is read.
        func row(_ name: String) throws -> AccessibilityTree.Element {
            try #require(tree.elements.first { $0.role == "AXStaticText" && $0.label == name })
        }

        /// The switch of a row.
        func control(_ name: String) throws -> AccessibilityTree.Element {
            try #require(tree.elements.first { $0.role == "AXCheckBox" && $0.label == "Show the \(name) row" })
        }

        /// Each row with the place it says.
        var places: [String] {
            tree.elements.filter { $0.value.wholeMatch(of: /[0-9]+ of [0-9]+/) != nil }
                .map { "\($0.label) \($0.value)" }
        }

        func refresh() {
            tree.show(chosen.view)
        }
    }

    // MARK: What is read

    @Test func `the tab is read in order, each row with its place before its switch`() {
        #expect(Tab().tree.elements.map(\.words) == [
            "AXImage | Preview of the meter | CPU, Memory, Network",
            "AXStaticText | " + SettingsText.previewNote,
            "AXHeading | Meter rows",
            "AXStaticText | CPU | 1 of 3",
            "AXCheckBox | Show the CPU row",
            "AXStaticText | Memory | 2 of 3",
            "AXCheckBox | Show the Memory row",
            "AXStaticText | Network | 3 of 3",
            "AXCheckBox | Show the Network row",
            "AXStaticText | Drag to arrange. At least one row stays on.",
            "AXHeading | Refresh",
            "AXStaticText | Update every | " + SettingsText.updateEveryCaption,
            "AXGroup | Update every",
            "AXButton | 1 second",
            "AXButton | 5 seconds",
        ])
    }

    /// The place is the one in this list, with the rows that are off counted: "Move up" always changes it.
    @Test func `a row that is off keeps its place, and the preview leaves it out`() {
        let tab = Tab(MeterArrangement(hidden: [.cpu], offering: SettingsPreviewContent.meterRows))
        #expect(tab.places == ["CPU 1 of 3", "Memory 2 of 3", "Network 3 of 3"])
        #expect(tab.tree.elements.first?.value == "Memory, Network")
    }

    // MARK: On and off

    @Test func `a switch takes its row off the meter, and the last one on cannot be used`() throws {
        let tab = Tab()
        for name in ["CPU", "Network"] {
            #expect(try tab.control(name).isOn == true)
            try tab.control(name).press()
            tab.refresh()
            #expect(try tab.control(name).isOn == false)
        }
        #expect(tab.chosen.meter.shown.filter(tab.chosen.meter.isListed) == [.memory])
        let last = try tab.control("Memory")
        #expect(last.isOn == true && !last.isEnabled)
        last.press()
        #expect(tab.chosen.meter.isShown(.memory))
    }

    // MARK: Order

    @Test func `a row offers the moves it can make, and makes them`() throws {
        let tab = Tab()
        // SwiftUI gives them in an order of its own.
        let actions = try ["CPU", "Memory", "Network"].map { try Set(tab.row($0).actions) }
        #expect(actions == [["Move down"], ["Move up", "Move down"], ["Move up"]])
        #expect(try tab.row("Network").perform("Move up"))
        tab.refresh()
        #expect(tab.places == ["CPU 1 of 3", "Network 2 of 3", "Memory 3 of 3"])
        #expect(try tab.row("CPU").perform("Move down"))
        tab.refresh()
        #expect(tab.places == ["Network 1 of 3", "CPU 2 of 3", "Memory 3 of 3"])
        #expect(tab.chosen.meter.listed == [.network, .cpu, .memory])
    }

    @Test func `a row alone in the list has nowhere to go`() throws {
        let tab = Tab(MeterArrangement(offering: [.memory]))
        #expect(tab.places == ["Memory 1 of 1"])
        #expect(try tab.row("Memory").actions.isEmpty)
        #expect(try !tab.control("Memory").isEnabled)
    }

    // MARK: The rate

    @Test func `each segment chooses its rate`() {
        let tab = Tab()
        #expect(tab.tree.button("5 seconds")?.press() == true)
        #expect(tab.chosen.pace == .everyFiveSeconds)
        tab.refresh()
        #expect(tab.tree.button("1 second")?.press() == true)
        #expect(tab.chosen.pace == .everySecond)
    }
}
