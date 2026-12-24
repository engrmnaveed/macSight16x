// SPDX-License-Identifier: Apache-2.0

import SightCore
import SightExplain
import SightVitals
import Testing

/// Glance's status lines and the menu bar item's spoken label, word for word from the copy guide (§4, §5) and the
/// A5 frame.
struct GlanceStatusTextTests {
    @Test func `the first-run sentence is the copy guide's`() {
        #expect(GlanceStatusText.sentence == "Vitals are live.")
    }

    @Test func `the second line says the Mac is offline only when connectivity reads not connected`() {
        #expect(GlanceStatusText.detail(connectivity: .notConnected) == "This Mac is offline.")
        #expect(GlanceStatusText.detail(connectivity: .connected) == nil)
        // A path that a connection may set up, as a VPN on demand, is not offline.
        #expect(GlanceStatusText.detail(connectivity: .needsConnection) == nil)
        // Not read yet, or no reading: nothing is claimed.
        #expect(GlanceStatusText.detail(connectivity: nil) == nil)
    }

    @Test func `every connectivity has its second line decided`() {
        let offline = NetworkConnectivity.allCases.filter { GlanceStatusText.detail(connectivity: $0) != nil }
        #expect(offline == [.notConnected])
    }

    /// The A5 frame's label, and the copy guide's for demo mode. Neither claims a value (a lead's ruling on M1-10).
    @Test func `the menu bar item is read as the product, vitals only, or demo mode`() {
        #expect(GlanceStatusText.statusItemLabel(isDemo: false) == "\(SightProduct.name), vitals only")
        #expect(GlanceStatusText.statusItemLabel(isDemo: true) == "\(SightProduct.name), demo mode")
        // With a source of connections it is more than vitals. Demo mode says so whatever it has.
        #expect(GlanceStatusText.statusItemLabel(isDemo: false, readsConnections: true) == SightProduct.name)
        #expect(GlanceStatusText.statusItemLabel(isDemo: true, readsConnections: true)
            == "\(SightProduct.name), demo mode")
    }

    static func label(_ running: Observed<RunningAgents>?, isDemo: Bool = false) -> String {
        GlanceStatusText.statusItemLabel(isDemo: isDemo, running: running, formatter: Formats.formatter)
    }

    /// Proposals, for the copy guide: every one that runs is counted, where the meter's row has four cells. None is
    /// what Sight finds, not a claim that none runs.
    @Test(arguments: [
        (1, 0, "1 agent running"), (2, 0, "2 agents running"), (0, 1, "1 bot running"), (0, 3, "3 bots running"),
        (1, 1, "1 agent and 1 bot running"), (2, 1, "2 agents and 1 bot running"),
        (12, 34, "12 agents and 34 bots running"), (1200, 0, "1,200 agents running"), (0, 0, "no agents found"),
        (-1, -1, "no agents found"),
    ])
    func `the menu bar item says how many agents and bots run`(agents: Int, bots: Int, words: String) {
        let running = Observed.known(RunningAgents(agents: agents, bots: bots))
        #expect(Self.label(running) == "\(SightProduct.name), \(words)")
        #expect(Self.label(running, isDemo: true) == "\(SightProduct.name), demo mode, \(words)")
    }

    @Test func `the menu bar item says when it can't tell which agents run, and nothing where none are counted`() {
        #expect(Self.label(.unknown(.notCovered)) == "\(SightProduct.name), can't tell which agents are running")
        #expect(Self.label(.unknown(.notReported), isDemo: true)
            == "\(SightProduct.name), demo mode, can't tell which agents are running")
        #expect(Self.label(nil) == GlanceStatusText.statusItemLabel(isDemo: false))
        #expect(Self.label(nil, isDemo: true) == GlanceStatusText.statusItemLabel(isDemo: true))
        // With a source of connections it is more than vitals, also where the agents are not counted.
        #expect(GlanceStatusText.statusItemLabel(
            isDemo: false, readsConnections: true, running: nil, formatter: Formats.formatter
        ) == SightProduct.name)
    }
}
