// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
@testable import SightUI
import Testing

/// The status sentence (copy guide §4), the meter picture (A1) and the model's window.
struct GlanceModelTests {
    typealias Fix = VitalsFixture

    @Test func `first run says vitals are live, with no second line`() {
        let status = GlanceStatus(.firstRun)
        #expect(status.title == "Vitals are live.")
        #expect(status.detail == nil)
    }

    @Test func `calm says all quiet, then how many agents are working`() {
        #expect(GlanceStatus(.calm(agentsWorking: 2)).title == "All quiet.")
        #expect(GlanceStatus(.calm(agentsWorking: 2)).detail == "2 agents working.")
        #expect(GlanceStatus(.calm(agentsWorking: 1)).detail == "1 agent working.")
        #expect(GlanceStatus(.calm(agentsWorking: 0)).detail == nil)
    }

    @Test func `offline is said once, as the second line`() {
        #expect(GlanceStatus(.calm(agentsWorking: 2), isOffline: true).detail == "This Mac is offline.")
        #expect(GlanceStatus(.firstRun, isOffline: true).detail == "This Mac is offline.")
    }

    @Test func `the footer and the first-run block use the frame's words and the product's name`() {
        #expect(GlanceText.openApp == "Open \(SightProduct.name)")
        #expect(GlanceText.pauseAgents == "Pause agents")
        #expect(GlanceText.turnOn == "Turn on")
        #expect(GlanceText.networkVisibilityTitle == "See who your Mac is talking to")
        #expect(GlanceText.networkVisibilityExplanation == """
        Sight can show which apps and agents are online, and where they connect. It needs your permission first.
        """)
    }

    @Test func `the calm meter of every mock-up lights one, two, two and three cells`() {
        let picture = MeterPicture(cpu: 1, memory: 2, network: 2, agents: 3)
        let lit = (0 ..< 4).map { row in (0 ..< 4).filter { picture.isLit(row: row, column: $0) } }
        #expect(lit == [[0], [0, 1], [0, 1], [0, 1, 2]])
    }

    @Test func `levels outside 0 to 4 are taken to the nearest end`() {
        #expect(MeterPicture(cpu: -2, memory: 9, network: 0, agents: 4).rows == [0, 4, 0, 4])
        #expect(!MeterPicture(cpu: 4, memory: 4, network: 4, agents: 4).isLit(row: 4, column: 0))
        #expect(!MeterPicture(cpu: 4, memory: 4, network: 4, agents: 4).isLit(row: 0, column: -1))
    }

    @Test func `the strip's window is the minute before now, and it draws at most four tiles`() {
        let tile = { (kind: GlanceVitalsTile.Kind) in
            GlanceVitalsTile(kind: kind, content: .single(Fix.metric(.fraction, Fix.flat(0.5))))
        }
        let model = GlanceVitalsModel(
            status: GlanceStatus(.firstRun),
            meter: MeterPicture(cpu: 1, memory: 2, network: 2, agents: 0),
            tiles: [tile(.cpu), tile(.memory), tile(.network), tile(.battery), tile(.disk)],
            now: Fix.now
        )
        #expect(model.window == Fix.window)
        #expect(model.tiles.map(\.kind) == [.cpu, .memory, .network, .battery])
    }
}
