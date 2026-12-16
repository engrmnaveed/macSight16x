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
    @Test func `only Activity and System are built`() {
        #expect(MainSection.allCases.filter(\.isBuilt) == [.activity, .system])
        #expect(MainSection.built == [.activity, .system])
    }

    /// The built sections keep the frames' order, so a section built later takes its own place in the sidebar.
    @Test func `the built sections keep the frames' order`() {
        let order = MainSection.allCases
        let positions = MainSection.built.compactMap { order.firstIndex(of: $0) }
        #expect(positions == positions.sorted())
    }

    /// The window opens on System when none was kept, though Activity comes first in the frames' order: Activity has
    /// no live source of connections yet (the lead's ruling on M2-11's review).
    @Test func `the window opens on System`() {
        #expect(MainSection.opening == .system)
    }

    /// The section kept in the user's defaults comes back only if it is a section that is built; anything else, a
    /// section not built in this version or a value that is no section, opens the one the window opens on.
    @Test(arguments: [
        ("system", MainSection.system),
        ("activity", .activity),
        ("now", .system),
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

    /// Activity offers 1× alone until its 4× and 16× are built (the lead's ruling on M2-11's review); every other
    /// section offers all three depths (System: a lead's ruling on M1-13, where 16× adds the PID).
    @Test func `the Activity section offers 1× alone, and every other section all three depths`() {
        #expect(MainSection.activity.depths == [.glance])
        for section in MainSection.allCases where section != .activity {
            #expect(section.depths == Depth.allCases, "\(section)")
        }
    }

    /// The toolbar shows the depth dial only where the section offers more than one depth: not in Activity while it
    /// offers 1× alone (the lead's ruling on M2-11's review), in every other section.
    @Test func `the depth dial is shown in every section but Activity`() {
        #expect(!MainSection.activity.showsDepthDial)
        for section in MainSection.allCases where section != .activity {
            #expect(section.showsDepthDial, "\(section)")
        }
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
