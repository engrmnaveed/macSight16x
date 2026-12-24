// SPDX-License-Identifier: Apache-2.0

@testable import SightFlows
import Testing

/// A made-up world comes again from its seed: a failure that names one can be brought back, and what one run counts the
/// next counts too.
///
/// A `Set` and a `Dictionary` have an order of their own in every instance, and another in the next launch. So two
/// makings in one launch show an order that is taken from one as well as two launches would. Forty worlds are enough:
/// where such an order decided anything, nearly every world showed it.
struct WorldReplayTests {
    @Test(arguments: FlowWorldTests.seeds.prefix(40))
    func `a world made again from its seed is the same, row for row`(seed: UInt64) {
        func made() -> FlowWorld {
            var world = FlowWorld(seed: seed)
            world.run()
            world.settle()
            return world
        }
        let (one, other) = (made(), made())
        expectSame(one.bench, other.bench)
        #expect(one.happened == other.happened)
        #expect(one.random == other.random, "as many draws")
    }

    @Test(arguments: SeamWorldTests.seeds.prefix(40))
    func `a world with the session seam made again from its seed is the same, row for row`(seed: UInt64) throws {
        func made() throws -> SeamWorld {
            var world = try SeamWorld(seed: seed)
            try world.run()
            try world.settle()
            return world
        }
        let (one, other) = try (made(), made())
        expectSame(one.bench, other.bench)
        #expect(one.random == other.random, "as many draws")
    }

    /// Everything the store was given, in the order it was given it, all it has in the end, and all that was counted.
    private func expectSame(
        _ one: CoreBench,
        _ other: CoreBench,
        _ location: SourceLocation = #_sourceLocation
    ) {
        let (batches, others) = (one.sink.batches, other.sink.batches)
        #expect(batches.count == others.count, sourceLocation: location)
        let firstApart = zip(batches.indices, others.indices).first { batches[$0] != others[$1] }?.0
        #expect(firstApart == nil, "the first batch that is not the same", sourceLocation: location)
        #expect(one.sink.steps == other.sink.steps, sourceLocation: location)
        #expect(one.sink.rows == other.sink.rows, sourceLocation: location)
        #expect(one.sink.sessions == other.sink.sessions, sourceLocation: location)
        #expect(one.sink.exits == other.sink.exits, sourceLocation: location)
        #expect(one.sink.gaps == other.sink.gaps, sourceLocation: location)
        #expect(one.sink.coverage == other.sink.coverage, sourceLocation: location)
        #expect(one.sink.progress == other.sink.progress, sourceLocation: location)
        #expect(one.core.counts == other.core.counts, sourceLocation: location)
    }
}
