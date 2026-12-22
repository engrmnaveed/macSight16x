// SPDX-License-Identifier: Apache-2.0

import SightCore
@testable import SightPresentation
import SightVitals
import Testing

/// What each dropdown takes on the attention board while it shows, and gives back (docs/engineering/views.md §6.7):
/// its own sources, the strip's fourth tile's kept beside them, and the per-process sampler watched only where the
/// dropdown lists top users.
extension GlanceAttentionTests {
    /// Each dropdown's sources, and whether it lists processes.
    static let claims: [DropdownKind: AttentionBoard.Claim] = [
        .cpu: AttentionBoard.Claim(sources: [CPUFacts.source], processes: true),
        .memory: AttentionBoard.Claim(sources: [MemoryFacts.source], processes: true),
        .network: AttentionBoard.Claim(sources: [NetworkMetrics.source], processes: false),
        .disk: AttentionBoard.Claim(sources: [DiskIOMetrics.source, DiskSpaceMetrics.source], processes: true),
        .battery: AttentionBoard.Claim(sources: [BatteryMetric.source], processes: true),
    ]

    @Test func `every dropdown names what it takes`() {
        #expect(Set(Self.claims.keys) == Set(DropdownKind.allCases))
        for (kind, claim) in Self.claims {
            #expect(kind.sources == claim.sources)
            #expect((kind.topUsersMeasure != nil) == claim.processes)
            #expect(kind.claim(keeping: []) == claim)
            #expect(kind.claim(keeping: [BatteryMetric.source]) == AttentionBoard.Claim(
                sources: claim.sources.union([BatteryMetric.source]),
                processes: claim.processes
            ))
        }
    }

    /// Shown, a dropdown adds exactly what it needs to the meter's sources and the battery the strip keeps; back on
    /// the strip, all of it is given back.
    @Test(arguments: DropdownKind.allCases)
    func `a dropdown takes exactly what it needs and gives it back on return`(kind: DropdownKind) async throws {
        let claim = try #require(Self.claims[kind])
        let wired = await Self.wired()
        await wired.glance.open()
        await wired.board.settle()
        let strip = wired.board.applied
        #expect(strip == AttentionBoard.Attention(vitals: VitalsAttention(watched: Self.withBattery)))
        await wired.glance.show(kind)
        await wired.board.settle()
        #expect(wired.board.applied == AttentionBoard.Attention(
            vitals: VitalsAttention(watched: Self.withBattery.union(claim.sources)),
            processes: claim.processes
        ))
        await wired.glance.back()
        await wired.board.settle()
        #expect(wired.board.applied == strip)
        #expect(await wired.processes.watched == (claim.processes ? [true, false] : []))
    }

    @Test(arguments: DropdownKind.allCases)
    func `closing on a dropdown gives back what it took`(kind: DropdownKind) async {
        let wired = await Self.wired()
        await wired.glance.open()
        await wired.glance.show(kind)
        await wired.board.settle()
        wired.glance.close()
        await wired.board.settle()
        #expect(wired.board.applied == AttentionBoard.Attention(vitals: VitalsAttention(watched: Self.meter)))
        #expect(await wired.processes.watched.last != true)
    }

    /// On a Mac without a battery the strip keeps the disk space's source, which the disk dropdown reads too: showing
    /// it adds the drives' activity alone, and going back lets go of that and not of the space.
    @Test func `the disk dropdown shares the strip's source on a Mac without a battery`() async {
        var table = DropdownFeedTests.table
        table[BatteryMetric.source] = .unavailable(.hardwareAbsent)
        let wired = await Self.wired(table: table)
        let strip = VitalsAttention(watched: Self.meter.union([DiskSpaceMetrics.source]))
        await wired.glance.open()
        await wired.board.settle()
        let since = wired.board.watchedSince(DiskSpaceMetrics.source)
        await wired.glance.show(.disk)
        await wired.board.settle()
        #expect(wired.board.applied?.vitals == VitalsAttention(watched: strip.watched.union([DiskIOMetrics.source])))
        // Its watch goes on, so its last reading is not judged anew.
        #expect(since != nil && wired.board.watchedSince(DiskSpaceMetrics.source) == since)
        await wired.glance.back()
        await wired.board.settle()
        #expect(wired.board.applied?.vitals == strip)
    }

    /// From a dropdown with a list to the network's: the per-process sampler goes back to its background rate at once.
    @Test func `going to the network dropdown lets the process list go`() async {
        let wired = await Self.wired()
        await wired.glance.open()
        await wired.glance.show(.disk)
        await wired.board.settle()
        await wired.glance.show(.network)
        await wired.board.settle()
        #expect(wired.board.applied?.vitals == VitalsAttention(watched: Self.withBattery))
        #expect(await wired.processes.watched == [true, false])
    }
}
