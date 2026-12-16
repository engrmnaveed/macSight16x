// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
@testable import SightUI
import Testing

/// The Agents section's route in the window's state (views.md §14.0): the list, and one session's page, with a back
/// button, Escape and the resets. The section is not built yet, so every state here is made over sections that include
/// it; a state made as the app makes it offers nothing of Agents.
extension MainWindowStateTests {
    private static let session = SessionID(rawValue: UUID())
    private static let other = SessionID(rawValue: UUID())

    /// A state that may select Agents and System, as the plan's A0 names, on `section`.
    private static func agentsAndSystem(_ section: MainSection = .agents) -> MainWindowState {
        MainWindowState(section: section, sections: [.agents, .system])
    }

    // MARK: Starting and moving

    @Test func `the Agents section opens on its list`() {
        let state = Self.agentsAndSystem()
        #expect(state.section == .agents)
        #expect(state.agentsRoute == .list)
        #expect(state.title == "Agents")
        #expect(state.backPage == nil)
        #expect(state.backTitle == nil)
    }

    @Test func `showing a session opens its page in Agents`() {
        let state = Self.agentsAndSystem()
        state.showAgentSession(Self.session)
        #expect(state.section == .agents)
        #expect(state.agentsRoute == .session(Self.session))
    }

    @Test func `showing a session from another section selects Agents`() {
        let state = Self.agentsAndSystem(.system)
        state.showAgentSession(Self.session)
        #expect(state.section == .agents)
        #expect(state.agentsRoute == .session(Self.session))
    }

    @Test func `showing another session replaces the page`() {
        let state = Self.agentsAndSystem()
        state.showAgentSession(Self.session)
        state.showAgentSession(Self.other)
        #expect(state.agentsRoute == .session(Self.other))
        state.goBack()
        #expect(state.agentsRoute == .list)
    }

    // MARK: Back, Escape and the title

    /// The title stays the section's, as the frame's heading; the back button is the frame's "Back to all agents"
    /// (the lead's ruling Q21).
    @Test func `a session's page keeps the title Agents and has a back button to all agents`() {
        let state = Self.agentsAndSystem()
        state.showAgentSession(Self.session)
        #expect(state.title == "Agents")
        #expect(state.backPage == "all agents")
        #expect(state.backTitle == "Back to all agents")
        #expect(WindowSpoken.back(to: state.backPage ?? "") == SpokenElement(label: "Back to all agents"))
        state.goBack()
        #expect(state.agentsRoute == .list)
        #expect(state.title == "Agents")
        #expect(state.backTitle == nil)
    }

    @Test func `going back from the list changes nothing`() {
        let state = Self.agentsAndSystem()
        state.goBack()
        #expect(state.agentsRoute == .list)
        #expect(state.section == .agents)
    }

    @Test func `the Escape key goes back from a session's page, and says it did`() {
        let state = Self.agentsAndSystem()
        state.showAgentSession(Self.session)
        #expect(state.goBackOnEscape())
        #expect(state.agentsRoute == .list)
        #expect(!state.goBackOnEscape(), "on the list the key is left alone")
        #expect(state.section == .agents)
    }

    /// Escape on the list, or in another section, changes nothing, even with a session's page held back.
    @Test func `the Escape key in another section leaves Agents' route alone`() {
        let state = Self.agentsAndSystem(.system)
        #expect(!state.goBackOnEscape())
        state.showAgentSession(Self.session)
        state.select(.system)
        #expect(!state.goBackOnEscape())
        #expect(state.section == .system)
        #expect(state.systemRoute == .overview)
    }

    @Test func `going back in System leaves Agents' route and the other way round`() {
        let state = Self.agentsAndSystem(.system)
        state.showCPUDetail()
        state.goBack()
        #expect(state.agentsRoute == .list)
        state.showAgentSession(Self.session)
        state.goBack()
        #expect(state.systemRoute == .overview)
        #expect(state.agentsRoute == .list)
    }

    // MARK: Resets

    @Test func `a session's page never lasts past leaving Agents`() {
        let state = Self.agentsAndSystem()
        state.showAgentSession(Self.session)
        state.select(.system)
        #expect(state.agentsRoute == .list)
        state.select(.agents)
        #expect(state.agentsRoute == .list)
    }

    @Test func `the CPU detail and an entry point leave Agents on its list`() {
        let state = Self.agentsAndSystem()
        state.showAgentSession(Self.session)
        state.showCPUDetail()
        #expect(state.section == .system)
        #expect(state.agentsRoute == .list)
        state.select(.agents)
        state.showAgentSession(Self.session)
        state.open(.system(.overview))
        #expect(state.section == .system)
        #expect(state.agentsRoute == .list)
    }

    /// "Open 16x Sight" leaves the window where it is, a session's page included.
    @Test func `the app's own entry leaves a session's page where it is`() {
        let state = Self.agentsAndSystem()
        state.showAgentSession(Self.session)
        state.open(.app)
        #expect(state.section == .agents)
        #expect(state.agentsRoute == .session(Self.session))
    }

    /// Choosing the sidebar's row again opens the list (the plan's Verify); System's row is left as it was.
    @Test func `choosing Agents again opens its list`() {
        let state = Self.agentsAndSystem()
        state.showAgentSession(Self.session)
        state.select(.agents)
        #expect(state.agentsRoute == .list)
        state.showCPUDetail()
        state.select(.system)
        #expect(state.systemRoute == .cpu, "System's row chosen again is left as it is")
    }

    @Test func `the window opening again opens Agents on its list`() {
        let state = Self.agentsAndSystem()
        state.showAgentSession(Self.session)
        state.prepareForOpening()
        #expect(state.section == .agents)
        #expect(state.agentsRoute == .list)
        #expect(state.backTitle == nil)
    }

    /// Nothing about a session's page is kept between runs: the app keeps the section's name alone, and Agents, not
    /// built, is not restored from it; the state has no way to be made on a session's page.
    @Test func `a section kept as Agents opens on the list, and a damaged one on the opening section`() {
        for stored in ["agents", "agents/12345", "agents.session", "Agents", "", "9"] {
            let section = MainSection.restored(stored)
            #expect(section == MainSection.opening, "\(stored)")
            #expect(MainWindowState(section: section).agentsRoute == .list, "\(stored)")
        }
        let state = MainWindowState(section: MainSection.restored("agents"), sections: MainSection.allCases)
        #expect(state.agentsRoute == .list)
    }

    // MARK: Depth

    @Test func `the list and a session's page share Agents' depth`() {
        let state = Self.agentsAndSystem()
        state.setDepth(.detail)
        state.showAgentSession(Self.session)
        #expect(state.depth == .detail)
        state.deepen()
        #expect(state.depth == .inspect)
        state.goBack()
        #expect(state.depth == .inspect)
        state.shallow()
        state.showAgentSession(Self.other)
        #expect(state.depth == .detail)
        #expect(state.depth(of: .system) == .glance)
    }

    // MARK: Not built

    /// Nothing about Agents is offered while it is not built: a state made as the app makes it cannot select it, show
    /// a session or go back inside it.
    @Test func `with Agents not built, nothing of it is offered`() {
        #expect(!MainSection.agents.isBuilt)
        let state = MainWindowState()
        state.showAgentSession(Self.session)
        #expect(state.section == .system)
        #expect(state.agentsRoute == .list)
        state.select(.agents)
        #expect(state.section == .system)
        #expect(state.agentsRoute == .list)
        #expect(!state.goBackOnEscape())
        #expect(state.title == "System")
        #expect(state.backTitle == nil)
    }

    // MARK: Other sections stay as they were

    @Test func `the selection in Activity and the route of System are unchanged by the route of Agents`() {
        let state = MainWindowState(section: .activity, sections: [.activity, .agents, .system])
        state.activitySelection = ActivityLine.Identity(12)
        state.showAgentSession(Self.session)
        #expect(state.activitySelection == nil, "Activity was left")
        #expect(state.systemRoute == .overview)
        state.showCPUDetail()
        #expect(state.systemRoute == .cpu)
        #expect(state.title == "CPU")
        #expect(state.backTitle == "Back to System")
    }
}
