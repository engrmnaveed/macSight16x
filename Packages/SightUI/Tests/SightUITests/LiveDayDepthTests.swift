// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
@testable import SightUI
import Testing

/// The depths a window of a live day offers (docs/engineering/views.md §7.9; M6-05): 1× alone in Now, Activity, Agents,
/// a session's page with it, and Network, with no dial in the toolbar and nothing for the View menu's two items to do.
/// System keeps its three. A live day is a day of looks (`WindowDay`), and so is the sample day with `--demo-sampled`.
/// What the sample day offers when it is seen in full is in `MainSectionTests` and `MainWindowStateTests`.
@MainActor
struct LiveDayDepthTests {
    /// The sections that offer 1× alone on a live day.
    nonisolated static let oneDepth: [MainSection] = [.now, .activity, .agents, .network]

    /// A live window's state, which may select every section, built or not.
    static func live(_ section: MainSection) -> MainWindowState {
        MainWindowState(section: section, sections: MainSection.allCases, day: .ofLooks)
    }

    // MARK: What is offered

    /// One section a line, so that whoever brings a deeper depth to a live day changes that section's own.
    @Test(arguments: [
        (MainSection.now, [Depth.glance]),
        (.activity, [.glance]),
        (.agents, [.glance]),
        (.network, [.glance]),
        (.access, Depth.allCases),
        (.scopes, Depth.allCases),
        (.system, Depth.allCases),
    ])
    func `each section's depths on a live day`(section: MainSection, depths: [Depth]) {
        #expect(section.depths(on: .ofLooks) == depths)
        #expect(Self.live(section).offeredDepths == depths)
    }

    /// A day seen in full shows what is built, so a live day never offers a depth that such a day does not.
    @Test(arguments: MainSection.allCases)
    func `a day seen in full offers what is built, and a live day no more than that`(section: MainSection) {
        #expect(section.depths(on: .seenInFull) == section.depths)
        #expect(MainWindowState(section: section, sections: MainSection.allCases).offeredDepths == section.depths)
        #expect(Set(section.depths(on: .ofLooks)).isSubset(of: section.depths))
    }

    // MARK: What can be done

    /// The keys are the two items' own, and a dimmed item leaves its key without effect.
    @Test(arguments: oneDepth)
    func `on a live day both of the View menu's items are dimmed, and nothing moves the depth`(section: MainSection) {
        let state = Self.live(section)
        #expect(!state.showsDepthDial)
        for command in DepthCommand.allCases {
            #expect(!command.isEnabled(in: state), "\(command)")
            command.perform(in: state)
            #expect(state.depth == .glance, "\(command)")
        }
        for depth in Depth.allCases {
            state.setDepth(depth)
            #expect(state.depth == .glance && state.depth(of: section) == .glance, "\(depth)")
        }
    }

    /// A session's page shares the depth of the section it is in.
    @Test func `a session's page offers 1× alone on a live day`() {
        let state = Self.live(.system)
        state.showAgentSession(SessionID(rawValue: UUID()))
        #expect(state.section == .agents && state.agentsRoute.isSession)
        #expect(state.offeredDepths == [.glance] && !state.showsDepthDial)
        for command in DepthCommand.allCases {
            #expect(!command.isEnabled(in: state), "\(command)")
        }
    }

    /// System's depth is its own on a live day too, and is where it was left when the person comes back to it.
    @Test func `on a live day System keeps its three depths, and the other sections do not take them`() {
        let state = Self.live(.system)
        #expect(state.showsDepthDial && state.depthNotOffered == nil)
        DepthCommand.deeper.perform(in: state)
        #expect(state.depth == .detail && state.canDeepen && state.canShallow)
        DepthCommand.deeper.perform(in: state)
        #expect(state.depth == .inspect && !state.canDeepen)
        for section in Self.oneDepth {
            state.select(section)
            #expect(state.depth == .glance && !state.canDeepen && !state.canShallow, "\(section)")
        }
        state.select(.system)
        #expect(state.depth == .inspect && state.showsDepthDial)
    }

    // MARK: The toolbar

    @Test(arguments: MainSection.built)
    func `a live window's toolbar holds the dial in System alone`(section: MainSection) {
        let toolbar = MainWindowToolbar(state: MainWindowState(section: section, day: .ofLooks), subtitle: nil).body
        #expect(MainWindowToolbarTests.holds(toolbar, "DepthDial") == (section == .system))
        #expect(MainWindowToolbarTests.holds(toolbar, "SystemRangeControl") == (section == .system))
        #expect(MainWindowToolbarTests.holds(toolbar, "WindowTitle"))
    }
}
