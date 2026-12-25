// SPDX-License-Identifier: Apache-2.0

import SightCore
@testable import SightUI
import Testing

/// The main window's sections (screen-spec B; the frames' sidebar): all seven in the frames' order, and only the
/// built ones offered, so the sidebar never lists a section that does nothing (decision 43 e; a lead's ruling on
/// M1-13).
struct MainSectionTests {
    @Test func `the sections are the frames' seven, in the frames' order`() {
        #expect(MainSection.allCases == [.now, .activity, .agents, .network, .access, .scopes, .system])
        #expect(MainSection.allCases.map(\.title) == [
            "Now", "Activity", "Agents", "Network", "Access", "Scopes", "System",
        ])
    }

    /// M1-13 builds System; each later ticket flips its own section (Now M2-14, Activity M2-11, Agents M2-12,
    /// Network M2-13, Scopes M3, Access M5).
    @Test func `only Now, Activity, Agents, Network and System are built`() {
        #expect(MainSection.allCases.filter(\.isBuilt) == [.now, .activity, .agents, .network, .system])
        #expect(MainSection.built == [.now, .activity, .agents, .network, .system])
    }

    /// The built sections keep the frames' order, so a section built later takes its own place in the sidebar.
    @Test func `the built sections keep the frames' order`() {
        let order = MainSection.allCases
        let positions = MainSection.built.compactMap { order.firstIndex(of: $0) }
        #expect(positions == positions.sorted())
    }

    /// The window opens on System when none was kept, though Now comes first in the frames' order: neither Now nor
    /// Activity has a live source of connections yet (the lead's ruling on M2-11's review).
    @Test func `the window opens on System`() {
        #expect(MainSection.opening == .system)
    }

    /// The section kept in the user's defaults comes back only if it is a section that is built; anything else, a
    /// section not built in this version or a value that is no section, opens the one the window opens on.
    @Test(arguments: [
        ("system", MainSection.system),
        ("now", .now),
        ("activity", .activity),
        ("agents", .agents),
        ("network", .network),
        ("access", .system),
        ("scopes", .system),
        ("System", .system),
        ("", .system),
        ("cpu", .system),
    ])
    func `a kept section comes back only if it is built`(stored: String, expected: MainSection) {
        #expect(MainSection.restored(stored) == expected)
    }

    @Test func `no kept section opens System`() {
        #expect(MainSection.restored(nil) == .system)
    }

    /// What is kept is the case's own name, so a stored value survives a change of the section's title.
    @Test func `the value kept is the case's name`() {
        #expect(MainSection.allCases.map(\.rawValue) == [
            "now", "activity", "agents", "network", "access", "scopes", "system",
        ])
    }

    /// The depths that are built, which the sample day offers. A live day offers fewer (`LiveDayDepthTests`).
    ///
    /// Activity offers 1× and 4× until its 16× is built (the lead's ruling on M2-11's review), and Agents 1× alone,
    /// since its list reads the same at every depth (ruling Q18 on M2-12), until a session's page is built at 4×; so
    /// do Network (the lead's ruling on M2-13) and Now, until what stands deeper is built; every other section offers
    /// all three depths (System: a lead's ruling on M1-13, where 16× adds the PID).
    @Test func `the Activity section offers 1× and 4×, Now, Agents and Network 1×, and every other all three`() {
        #expect(MainSection.activity.depths == [.glance, .detail])
        #expect(Self.help(in: .activity) == ActivityText.depthNotYet)
        #expect(MainSection.now.depths == [.glance])
        #expect(Self.help(in: .now) == WindowText.depthNotYet(in: "Now"))
        #expect(MainSection.agents.depths == [.glance])
        #expect(Self.help(in: .agents) == WindowText.depthNotYetAgents)
        #expect(MainSection.network.depths == [.glance])
        #expect(Self.help(in: .network) == WindowText.depthNotYetNetwork)
        for section in MainSection.allCases where ![.now, .activity, .agents, .network].contains(section) {
            #expect(section.depths == Depth.allCases, "\(section)")
            #expect(Self.help(in: section) == nil, "\(section)")
        }
    }

    /// The dial's help for a depth that is not built in the section, on the sample day.
    private static func help(in section: MainSection) -> String? {
        section.depthNotOffered(offering: section.depths)
    }

    /// Every section's built state and depths, pinned one section a line, so that a section's own ticket flips its own
    /// line and a reshaping of the switches changes no value (M2-12's S0).
    @Test(arguments: [
        (MainSection.now, true, [Depth.glance]),
        (.activity, true, [.glance, .detail]),
        (.agents, true, [.glance]),
        (.network, true, [.glance]),
        (.access, false, Depth.allCases),
        (.scopes, false, Depth.allCases),
        (.system, true, Depth.allCases),
    ])
    func `each section's built state and depths`(section: MainSection, isBuilt: Bool, depths: [Depth]) {
        #expect(section.isBuilt == isBuilt)
        #expect(section.depths == depths)
    }

    /// The dial's help for a depth a section does not offer names the section itself, never another (Agents and
    /// Network once spoke of Activity). Activity's words are unchanged.
    @Test(arguments: MainSection.allCases)
    func `the help of a depth a section does not offer names the section`(section: MainSection) throws {
        let words = try #require(section.depthNotOffered(offering: [.glance, .detail]))
        #expect(words == "Not available in \(section.title) yet")
        #expect(section.depthNotOffered(offering: Depth.allCases) == nil)
        #expect(section.depthNotOffered(offering: [.glance]) == words)
    }

    @Test func `each section's own words for a depth it does not offer`() {
        #expect(MainSection.activity.depthNotOffered(offering: [.glance, .detail]) == "Not available in Activity yet")
        #expect(MainSection.activity.depthNotOffered(offering: [.glance, .detail]) == ActivityText.depthNotYet)
        #expect(WindowText.depthNotYetAgents == "Not available in Agents yet")
        #expect(WindowText.depthNotYetNetwork == "Not available in Network yet")
        #expect(MainSection.agents.depthNotOffered(offering: [.glance]) == WindowText.depthNotYetAgents)
        #expect(MainSection.network.depthNotOffered(offering: [.glance]) == WindowText.depthNotYetNetwork)
    }

    /// A section that is not built is still not selectable: the window's state refuses it, and a kept one opens
    /// the window on its opening section.
    @Test func `a section that is not built is still not selectable`() {
        for section in MainSection.allCases where !section.isBuilt {
            #expect(!MainSection.built.contains(section), "\(section)")
            #expect(MainSection.restored(section.rawValue) == MainSection.opening, "\(section)")
        }
        #expect(MainSection.built == [.now, .activity, .agents, .network, .system])
    }

    /// The toolbar shows the depth dial wherever the section offers more than one depth: on the sample day in every
    /// section but Now, Agents and Network, which offer 1× alone. A live day's is in `LiveDayDepthTests`.
    @MainActor
    @Test func `the sample day has the depth dial in every section but Now, Agents and Network`() {
        for section in MainSection.allCases {
            let state = MainWindowState(section: section, sections: MainSection.allCases)
            #expect(state.showsDepthDial == ![.now, .agents, .network].contains(section), "\(section)")
        }
    }

    /// A section that offers one depth shows no dial (the lead's ruling on M2-11's review; the review's U12).
    @Test func `a section with one depth shows no dial`() {
        #expect(!MainSection.showsDepthDial(offering: [.glance]))
        #expect(!MainSection.showsDepthDial(offering: [.detail]))
        #expect(MainSection.showsDepthDial(offering: [.glance, .detail]))
        #expect(MainSection.showsDepthDial(offering: Depth.allCases))
    }

    /// The dial's 16× segment in Activity is disabled with its reason, never a segment that ignores a click; its 1×
    /// and 4× are the dial's own. In System every segment is enabled.
    @Test func `the dial dims the depth Activity does not offer`() {
        let section = MainSection.activity
        let activity = SegmentSpoken.segments(
            Depth.allCases, selection: .detail, name: \.name,
            help: { DepthDial.help($0, offered: section.depths, notOffered: Self.help(in: section)) },
            isEnabled: { DepthDial.isEnabled($0, offered: section.depths) }
        )
        #expect(activity.map(\.isEnabled) == [true, true, false])
        #expect(activity.map(\.element.hint) == [Depth.glance.help, Depth.detail.help, ActivityText.depthNotYet])
    }

    /// Each section has a symbol; the symbols are SF Symbols, checked to draw in `WindowFillTests`.
    @Test func `each section has its own symbol`() {
        let symbols = MainSection.allCases.map(\.symbol)
        #expect(Set(symbols).count == symbols.count)
        #expect(MainSection.system.symbol == "cpu")
    }

    /// Only System has a range in its toolbar now; M2's sections bring their own "Today" menu.
    @Test func `only System has the range control`() {
        #expect(MainSection.allCases.filter(\.hasSystemRange) == [.system])
    }
}
