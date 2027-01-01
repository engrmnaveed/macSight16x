// SPDX-License-Identifier: Apache-2.0

import SightCore
@testable import SightUI
import SwiftUI
import Testing

/// What the window's shell shows and what VoiceOver reads for it, pinned word for word (the plan's §8 and §9 and
/// artboard 00). Whether each view attaches its words is checked in the accessibility pass (M1-17); the key the back
/// button answers is pinned as a constant, as `DropdownScaffoldTests` pins the dropdowns'.
@MainActor
struct WindowTextTests {
    @Test func `the sidebar is named Sections`() {
        #expect(WindowText.sections == "Sections")
    }

    @Test func `the dial is named Depth and its segments Glance, Detail and Inspect, with help tags`() {
        #expect(WindowSpoken.depthDial == "Depth")
        #expect(Depth.allCases.map { WindowSpoken.segment($0.name, help: $0.help) } == [
            SpokenElement(label: "Glance", hint: "Glance. Sentences."),
            SpokenElement(label: "Detail", hint: "Detail. Rows."),
            SpokenElement(label: "Inspect", hint: "Inspect. The instrument."),
        ])
    }

    @Test func `the range control is named for every chart, and its values are read in full`() {
        #expect(WindowSpoken.rangeControl == "Range for every chart")
        #expect(SystemRange.allCases.map(\.shown) == ["1 h", "24 h", "7 d", "30 d"])
        #expect(SystemRange.allCases.map(\.spoken) == ["1 hour", "24 hours", "7 days", "30 days"])
        #expect(SystemRange.allCases.map { WindowSpoken.segment($0.spoken, help: nil) } == [
            SpokenElement(label: "1 hour"),
            SpokenElement(label: "24 hours"),
            SpokenElement(label: "7 days"),
            SpokenElement(label: "30 days"),
        ])
    }

    /// The ranges PRD VIT-8 asks for, longest last: the frames draw three, the PRD outranks them (a lead's ruling).
    @Test func `the ranges are an hour, a day, a week and thirty days`() {
        #expect(SystemRange.allCases.map(\.seconds) == [3600, 86400, 604_800, 2_592_000])
    }

    @Test func `the back button reads Back to System and answers Command-[`() {
        #expect(WindowSpoken.back(to: "System") == SpokenElement(label: "Back to System"))
        #expect(WindowKeys.back.key == KeyEquivalent("["))
        #expect(WindowKeys.back.modifiers == .command)
    }

    /// The Agents session page's back button is the frame's "Back to all agents" (the lead's ruling Q21; a proposal
    /// beside the pattern's "Back to Agents", views.md §14.0).
    @Test func `the Agents back button reads Back to all agents`() {
        #expect(WindowText.allAgents == "all agents")
        #expect(WindowText.back(to: WindowText.allAgents) == "Back to all agents")
        #expect(WindowSpoken.back(to: WindowText.allAgents) == SpokenElement(label: "Back to all agents"))
    }

    /// The words are proposals, awaiting the owner's word (views.md §7.9); this pins them so a change is deliberate.
    @Test func `the depth items read Show More Detail and Show Less Detail, on Command-plus and Command-minus`() {
        #expect(DepthCommand.allCases == [.deeper, .shallower])
        #expect(DepthCommand.allCases.map(\.title) == ["Show More Detail", "Show Less Detail"])
        #expect(WindowKeys.deeper.key == KeyEquivalent("+"))
        #expect(WindowKeys.deeper.modifiers == .command)
        #expect(WindowKeys.shallower.key == KeyEquivalent("-"))
        #expect(WindowKeys.shallower.modifiers == .command)
        #expect(DepthCommand.deeper.shortcut == WindowKeys.deeper)
        #expect(DepthCommand.shallower.shortcut == WindowKeys.shallower)
    }

    @Test func `the CPU detail's title is CPU`() {
        #expect(WindowText.cpuTitle == "CPU")
    }

    /// The title reads as one heading with the subtitle after it, as the window's title and subtitle do.
    @Test func `the title reads with its subtitle`() {
        #expect(WindowSpoken.title("System", subtitle: nil) == SpokenElement(label: "System"))
        #expect(WindowSpoken.title("System", subtitle: "Demo mode: sample data and planned features") == SpokenElement(
            label: "System",
            value: "Demo mode: sample data and planned features"
        ))
    }
}
