// SPDX-License-Identifier: Apache-2.0

import SightCore
@testable import SightUI
import Testing

/// What the main window holds while the app runs (views.md §7): the section, one depth per section, System's range
/// and System's route. Each launch starts at 1× and 1 h (PRD §2: every view opens in plain language); System always
/// opens on its overview (B16), never inside the CPU detail (B17).
@MainActor
struct MainWindowStateTests {
    /// A state that may select every section, built or not, so depth per section can be checked before a second
    /// section is built.
    static func everySection(_ section: MainSection = .system) -> MainWindowState {
        MainWindowState(section: section, sections: MainSection.allCases)
    }

    // MARK: Starting

    /// A new state opens on System, though Now is built and comes first in the frames' order: Now and Activity have no
    /// live source of connections yet (the lead's ruling on M2-11's review).
    @Test func `a new state is System's overview at 1× and 1 h`() {
        let state = MainWindowState()
        #expect(state.section == .system)
        #expect(state.depth == .glance)
        #expect(state.systemRange == .hour)
        #expect(state.systemRoute == .overview)
        #expect(state.sections == [.now, .activity, .agents, .network, .system])
        #expect(state.title == "System")
        #expect(state.backTitle == nil)
    }

    @Test func `a kept section is used only when it is built`() {
        #expect(MainWindowState(section: .system).section == .system)
        #expect(MainWindowState(section: .now).section == .now)
        #expect(MainWindowState(section: .activity).section == .activity)
        #expect(MainWindowState(section: .agents).section == .agents)
        #expect(MainWindowState(section: .network).section == .network)
        #expect(MainWindowState(section: .access).section == .system)
        #expect(MainWindowState(section: .access, sections: MainSection.allCases).section == .access)
    }

    // MARK: Sections

    /// The sidebar offers only built sections, and the state refuses any other, so nothing reaches one that is not
    /// there.
    @Test func `a section that is not built cannot be selected`() {
        let state = MainWindowState()
        for section in MainSection.allCases where !section.isBuilt {
            state.select(section)
            #expect(state.section == .system, "\(section)")
        }
        state.select(.activity)
        #expect(state.section == .activity)
    }

    // MARK: Depth

    @Test func `deepen and shallow step through the depths and stop at the ends`() {
        let state = MainWindowState()
        state.deepen()
        #expect(state.depth == .detail)
        state.deepen()
        #expect(state.depth == .inspect)
        state.deepen()
        #expect(state.depth == .inspect)
        state.shallow()
        #expect(state.depth == .detail)
        state.shallow()
        state.shallow()
        #expect(state.depth == .glance)
    }

    /// The View menu's items are enabled by these: deeper at 1× and 4×, shallower at 4× and 16×, in every section
    /// that offers all three depths.
    @Test func `the menu's items are enabled except at the ends, in every section`() {
        for section in MainSection.allCases where section.depths == Depth.allCases {
            let state = Self.everySection(section)
            state.setDepth(.glance)
            #expect(state.canDeepen)
            #expect(!state.canShallow)
            state.setDepth(.detail)
            #expect(state.canDeepen)
            #expect(state.canShallow)
            state.setDepth(.inspect)
            #expect(!state.canDeepen)
            #expect(state.canShallow)
        }
    }

    @Test func `a new state can only go deeper`() {
        let state = MainWindowState()
        #expect(state.canDeepen)
        #expect(!state.canShallow)
    }

    /// A section's own depth decides: moving to another section changes what the items offer.
    @Test func `the items follow the section shown`() {
        let state = Self.everySection(.system)
        state.setDepth(.inspect)
        state.select(.access)
        #expect(state.canDeepen)
        #expect(!state.canShallow)
        for section in [MainSection.now, .agents, .network] {
            state.select(section)
            #expect(!state.canDeepen, "\(section) offers 1× alone")
            #expect(!state.canShallow)
        }
        state.select(.system)
        #expect(!state.canDeepen)
        #expect(state.canShallow)
    }

    /// Activity offers 1× and 4× until its 16× is built: Show More Detail and Show Less Detail move between them, each
    /// dimmed at its end, and nothing reaches 16×.
    @Test func `in Activity the depth moves between 1× and 4×`() {
        let state = MainWindowState(section: .activity)
        #expect(state.canDeepen && !state.canShallow)
        #expect(DepthCommand.deeper.isEnabled(in: state))
        #expect(!DepthCommand.shallower.isEnabled(in: state))
        DepthCommand.deeper.perform(in: state)
        #expect(state.depth == .detail)
        #expect(!state.canDeepen && state.canShallow)
        #expect(!DepthCommand.deeper.isEnabled(in: state))
        #expect(DepthCommand.shallower.isEnabled(in: state))
        state.deepen()
        #expect(state.depth == .detail, "nothing past 4×")
        state.setDepth(.inspect)
        #expect(state.depth == .detail, "16× is brought to 4×")
        DepthCommand.shallower.perform(in: state)
        #expect(state.depth == .glance)
        state.setDepth(.detail)
        #expect(state.depth(of: .activity) == .detail)
        state.select(.system)
        #expect(state.depth == .glance, "each section keeps its own depth")
    }

    /// The commands act on every section and stop where the items are disabled.
    @Test func `the depth commands step the current section and stop at the ends`() {
        for section in MainSection.allCases where section.depths == Depth.allCases {
            let state = Self.everySection(section)
            DepthCommand.shallower.perform(in: state)
            #expect(state.depth == .glance)
            DepthCommand.deeper.perform(in: state)
            DepthCommand.deeper.perform(in: state)
            DepthCommand.deeper.perform(in: state)
            #expect(state.depth == .inspect)
            #expect(!DepthCommand.deeper.isEnabled(in: state))
            #expect(DepthCommand.shallower.isEnabled(in: state))
            DepthCommand.shallower.perform(in: state)
            #expect(state.depth == .detail)
            #expect(DepthCommand.deeper.isEnabled(in: state))
        }
    }

    @Test func `the dial sets the depth directly`() {
        let state = MainWindowState()
        state.setDepth(.inspect)
        #expect(state.depth == .inspect)
        state.setDepth(.glance)
        #expect(state.depth == .glance)
    }

    /// Each section keeps its own depth: turning the dial in one leaves the others where they were, and coming back
    /// finds it where it was left.
    @Test func `each section keeps its own depth`() {
        let state = Self.everySection(.system)
        state.setDepth(.inspect)
        state.select(.access)
        #expect(state.depth == .glance)
        state.deepen()
        #expect(state.depth == .detail)
        state.select(.system)
        #expect(state.depth == .inspect)
        #expect(state.depth(of: .access) == .detail)
        #expect(state.depth(of: .scopes) == .glance)
    }

    /// B16 and B17 share System's depth: the frames show 4× on B16 and 16× on B17 as one dial.
    @Test func `the overview and the CPU detail share System's depth`() {
        let state = MainWindowState()
        state.setDepth(.detail)
        state.showCPUDetail()
        #expect(state.depth == .detail)
        state.deepen()
        state.goBack()
        #expect(state.depth == .inspect)
    }

    // MARK: Range

    /// One range control for every chart in System: B16 and B17 share it (the ticket's "Done when").
    @Test func `the overview and the CPU detail share one range`() {
        let state = MainWindowState()
        state.systemRange = .week
        state.showCPUDetail()
        #expect(state.systemRange == .week)
        state.systemRange = .month
        state.goBack()
        #expect(state.systemRange == .month)
    }

    @Test func `the range lasts while the app runs, through closing and opening the window`() {
        let state = MainWindowState()
        state.systemRange = .day
        state.setDepth(.detail)
        state.prepareForOpening()
        #expect(state.systemRange == .day)
        #expect(state.depth == .detail)
    }

    // MARK: Route

    @Test func `the CPU detail has a back button to System and the title CPU`() {
        let state = MainWindowState()
        state.showCPUDetail()
        #expect(state.systemRoute == .cpu)
        #expect(state.title == "CPU")
        #expect(state.backTitle == "Back to System")
        state.goBack()
        #expect(state.systemRoute == .overview)
        #expect(state.title == "System")
        #expect(state.backTitle == nil)
    }

    @Test func `going back from the overview changes nothing`() {
        let state = MainWindowState()
        state.goBack()
        #expect(state.systemRoute == .overview)
        #expect(state.section == .system)
    }

    /// Escape is the window's: it goes back from a detail page whatever holds the keyboard's focus (views.md §11.6).
    @Test func `the Escape key goes back from the CPU detail, and says it did`() {
        let state = MainWindowState()
        state.showCPUDetail()
        #expect(state.goBackOnEscape())
        #expect(state.systemRoute == .overview)
        #expect(state.title == "System")
    }

    @Test func `the Escape key on the overview changes nothing, and says so`() {
        let state = MainWindowState()
        #expect(!state.goBackOnEscape())
        #expect(state.systemRoute == .overview)
        #expect(state.section == .system)
    }

    /// A section with no detail page leaves the key alone, even while System's own route is the CPU detail.
    @Test func `the Escape key in another section changes nothing, and says so`() {
        let state = Self.everySection(.system)
        state.showCPUDetail()
        state.select(.agents)
        #expect(!state.goBackOnEscape())
        #expect(state.section == .agents)
        #expect(state.systemRoute == .cpu)
    }

    /// The CPU panel and Glance's "Open System" lead to the CPU detail from anywhere in the window.
    @Test func `showing the CPU detail selects System`() {
        let state = Self.everySection(.agents)
        state.showCPUDetail()
        #expect(state.section == .system)
        #expect(state.systemRoute == .cpu)
    }

    @Test func `the System section always opens on its overview`() {
        let state = MainWindowState()
        state.showCPUDetail()
        state.prepareForOpening()
        #expect(state.systemRoute == .overview)
        #expect(state.section == .system)
    }

    /// Choosing a section in the sidebar goes to its first page, as System Settings does; a section that is already
    /// selected is left as it is.
    @Test func `choosing System again from another section opens its overview`() {
        let state = Self.everySection(.system)
        state.showCPUDetail()
        state.select(.system)
        #expect(state.systemRoute == .cpu)
        state.select(.network)
        state.select(.system)
        #expect(state.systemRoute == .overview)
    }

    /// Another section's title is its own, with no back button, whatever System's route.
    @Test func `another section's title is its name`() {
        let state = Self.everySection(.system)
        state.showCPUDetail()
        state.select(.agents)
        #expect(state.title == "Agents")
        #expect(state.backTitle == nil)
    }
}
