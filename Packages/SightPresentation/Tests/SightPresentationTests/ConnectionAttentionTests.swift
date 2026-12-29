// SPDX-License-Identifier: Apache-2.0

import SightCore
@testable import SightPresentation
import SightUI
import SightVitals
import Testing

/// What a listener for connections was told, in order. It can be held at a gate, as one that does not answer is.
actor ToldOfConnections {
    private(set) var told: [Bool] = []
    private let gate: Gate?

    init(heldAt gate: Gate? = nil) {
        self.gate = gate
    }

    func take(_ isWatched: Bool) async {
        told.append(isWatched)
        await gate?.pass()
    }
}

/// Whether connections are looked at often (docs/engineering/views.md §11.1): while a page of the main window that
/// shows them can be seen, and never for Glance, the menu bar or System; told apart from the vitals, which never wait.
@Suite(.hangCeiling)
@MainActor
struct ConnectionAttentionTests {
    typealias Claim = AttentionBoard.Claim

    static let connections = Claim(connections: true)

    // MARK: - Which pages

    @Test func `only Activity, Agents and Network look often`() {
        let looking = MainSection.allCases.filter { section in
            SystemPresence(windowIsOpen: true, section: section).connectionsClaim == Self.connections
        }
        #expect(looking == [.activity, .agents, .network])
        for section in MainSection.allCases where !looking.contains(section) {
            #expect(SystemPresence(windowIsOpen: true, section: section).connectionsClaim == .none)
        }
    }

    @Test(arguments: SystemPresenceTests.Hider.allCases)
    func `a page that cannot be seen does not look, and does again once it can`(hider: SystemPresenceTests.Hider) {
        var presence = SystemPresence(windowIsOpen: true, section: .network)
        hider.apply(true, to: &presence)
        #expect(presence.connectionsClaim == .none)
        hider.apply(false, to: &presence)
        #expect(presence.connectionsClaim == Self.connections)
    }

    /// Glance reads its actors when it opens and then each minute, and System shows processes: neither is a reason
    /// to look at connections every second.
    @Test func `nothing Glance, the menu bar or System claims asks for connections`() {
        #expect(DropdownKind.allCases.allSatisfy { !$0.claim(keeping: [BatteryMetric.source]).connections })
        for depth in Depth.allCases {
            #expect([SystemRoute.overview, .cpu, nil].allSatisfy {
                !SystemPresence.claim(for: $0, at: depth).connections
            })
        }
        #expect(!Claim(sources: MeterSources.all, processes: true).connections)
    }

    @Test func `opening Glance and each of its dropdowns leaves connections unwatched`() async {
        let wired = await GlanceAttentionTests.wired()
        let listener = ToldOfConnections()
        wired.board.tellConnections { await listener.take($0) }
        await wired.glance.open()
        #expect(!wired.board.wantsConnections)
        for kind in DropdownKind.allCases {
            await wired.glance.show(kind)
            #expect(!wired.board.wantsConnections)
            await wired.glance.back()
        }
        wired.glance.close()
        await wired.board.settleConnections()
        #expect(await listener.told.isEmpty)
    }

    // MARK: - Telling

    @Test func `a page that comes and goes is told once each`() async {
        let board = await AttentionBoardTests.board().board
        let listener = ToldOfConnections()
        board.tellConnections { await listener.take($0) }
        board.claim(Self.connections, for: .connections)
        await board.settleConnections()
        board.claim(Self.connections, for: .connections)
        await board.settleConnections()
        #expect(await listener.told == [true])
        board.withdraw(.connections)
        await board.settleConnections()
        #expect(await listener.told == [true, false])
    }

    /// The System section takes its own claim back whenever none of its pages can be seen, which is so on every page
    /// that shows connections.
    @Test func `the pages' claim stays when System takes its own back`() async {
        let fixture = await AttentionBoardTests.board()
        fixture.board.claim(AttentionBoardTests.overview, for: .window)
        fixture.board.claim(Self.connections, for: .connections)
        fixture.board.withdraw(.window)
        await fixture.board.settle()
        #expect(fixture.board.wantsConnections)
        #expect(await fixture.provider.attentions.last == AttentionBoardTests.watched(MeterSources.all))
    }

    @Test func `the vitals are told nothing of connections`() async {
        let fixture = await AttentionBoardTests.board()
        fixture.board.claim(Self.connections, for: .connections)
        await fixture.board.settle()
        fixture.board.withdraw(.connections)
        await fixture.board.settle()
        #expect(await fixture.provider.attentions.count == 1)
        #expect(await fixture.processes.watched.isEmpty)
    }

    @Test func `connections are not watched while the displays sleep, and are again after`() async {
        let board = await AttentionBoardTests.board().board
        let listener = ToldOfConnections()
        board.tellConnections { await listener.take($0) }
        board.claim(Self.connections, for: .connections)
        await board.settleConnections()
        board.setVisibility(MeterVisibility(screensAreAwake: false))
        await board.settleConnections()
        board.setVisibility(MeterVisibility())
        await board.settleConnections()
        #expect(await listener.told == [true, false, true])
    }

    @Test func `a page that comes and goes before anybody is told tells nothing`() async {
        let board = await AttentionBoardTests.board().board
        let listener = ToldOfConnections()
        board.tellConnections { await listener.take($0) }
        board.claim(Self.connections, for: .connections)
        board.withdraw(.connections)
        await board.settleConnections()
        #expect(await listener.told.isEmpty)
    }

    // MARK: - The listener

    /// The sampler of connections starts after the window may have opened, and is made anew when the record is
    /// deleted.
    @Test func `a listener that comes late, or in place of another, is told of a page already open`() async {
        let board = await AttentionBoardTests.board().board
        board.claim(Self.connections, for: .connections)
        let first = ToldOfConnections()
        board.tellConnections { await first.take($0) }
        await board.settleConnections()
        #expect(await first.told == [true])
        let second = ToldOfConnections()
        board.tellConnections { await second.take($0) }
        await board.settleConnections()
        board.withdraw(.connections)
        await board.settleConnections()
        #expect(await second.told == [true, false])
        #expect(await first.told == [true])
    }

    @Test func `a listener is told nothing while no page is open, and one taken away nothing more`() async {
        let board = await AttentionBoardTests.board().board
        let listener = ToldOfConnections()
        board.tellConnections { await listener.take($0) }
        await board.settleConnections()
        #expect(await listener.told.isEmpty)
        board.tellConnections(to: nil)
        board.claim(Self.connections, for: .connections)
        await board.settleConnections()
        #expect(await listener.told.isEmpty)
    }

    /// While it is being told, only the latest of what changed is told next.
    @Test func `a slow listener is told one change at a time, the latest`() async {
        let board = await AttentionBoardTests.board().board
        let gate = Gate()
        let listener = ToldOfConnections(heldAt: gate)
        board.tellConnections { await listener.take($0) }
        board.claim(Self.connections, for: .connections)
        await gate.waitForArrivals(1)
        board.withdraw(.connections)
        board.claim(Self.connections, for: .connections)
        board.withdraw(.connections)
        #expect(await listener.told == [true])
        await gate.letOneThrough()
        await gate.waitForArrivals(2)
        await gate.letOneThrough()
        await board.settleConnections()
        #expect(await listener.told == [true, false])
    }

    @Test func `a listener that does not answer holds up neither the vitals nor the next`() async {
        let fixture = await AttentionBoardTests.board()
        let board = fixture.board
        let gate = Gate()
        let stuck = ToldOfConnections(heldAt: gate)
        board.tellConnections { await stuck.take($0) }
        board.claim(Self.connections, for: .connections)
        await gate.waitForArrivals(1)
        board.claim(AttentionBoardTests.overview, for: .window)
        await board.settle()
        #expect(await fixture.provider.attentions.last
            == AttentionBoardTests.watched(AttentionBoardTests.overview.sources))
        #expect(await fixture.processes.watched == [true])
        let next = ToldOfConnections()
        board.tellConnections { await next.take($0) }
        await board.settleConnections()
        #expect(await next.told == [true])
        board.withdraw(.connections)
        await board.settleConnections()
        // The first one answers at last, that it knows of a page open: the next one, told otherwise since, is still
        // told of the page that opens then.
        await gate.letOneThrough()
        for _ in 0 ..< 1000 {
            await Task.yield()
        }
        board.claim(Self.connections, for: .connections)
        await board.settleConnections()
        #expect(await next.told == [true, false, true])
        #expect(await stuck.told == [true])
    }
}
