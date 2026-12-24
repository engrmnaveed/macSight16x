// SPDX-License-Identifier: Apache-2.0

@testable import SightActorsCore
import SightCore
import Testing

// When a memory sets its storage aside: all of it when it is made, or as it fills. The choice changes what it costs,
// never what it remembers.

@Suite("When the memory sets its storage aside")
struct AttributionMemoryReservationTests {
    /// As much room as the session engine asks for.
    static let capacity = 24572

    @Test func `a memory reserves for its whole capacity when it is made, unless told to reserve as it fills`() {
        let upFront = AttributionMemory(capacity: Self.capacity, began: Tree.memoryBegan)
        let asNeeded = AttributionMemory(capacity: Self.capacity, began: Tree.memoryBegan, reserving: .asNeeded)

        #expect(upFront.reservation == .whenMade)
        #expect(asNeeded.reservation == .asNeeded)
        #expect(upFront.room.slots >= Self.capacity)
        #expect(upFront.room.index >= Self.capacity)
        #expect(upFront.room.chains >= 2 * Self.capacity)
        #expect(asNeeded.room.slots < 64)
        #expect(asNeeded.room.index < 64)
        #expect(asNeeded.room.chains < 64)
    }

    @Test func `a memory that reserves as it fills grows to what it holds, and keeps its capacity`() {
        var filled = FilledMemory(capacity: 1000, children: 0)
        filled.memory = AttributionMemory(capacity: 1000, began: Tree.memoryBegan, reserving: .asNeeded)
        for index in 0 ..< 1200 {
            let key = filled.tree.add(Int32(2000 + index), at: Int64(100 + index), parent: filled.agent, .curl)
            _ = filled.resolve(key)
        }

        #expect(filled.memory.count == 1000)
        #expect(filled.memory.evictions == 201)
        #expect(filled.memory.room.slots >= 1000)
        #expect(filled.memory.room.index >= 1000)
    }

    @Test(arguments: 0 ..< 20)
    func `reserving as it fills changes nothing it remembers`(seed: Int) {
        var random = SeededGenerator(state: UInt64(seed))
        let capacity = 1 + random.below(40)
        var upFront = AttributionMemory(capacity: capacity, began: Tree.memoryBegan)
        var asNeeded = AttributionMemory(capacity: capacity, began: Tree.memoryBegan, reserving: .asNeeded)
        let roots = (0 ..< 6).map { pid in
            SessionRoot(
                process: Tree.key(Int32(100 + pid), at: 20),
                agent: FixtureRecognizer.exampleAgent,
                rule: .codeSignature
            )
        }
        for step in 0 ..< 400 {
            // Roots are remembered too, so chains are kept for them.
            let pid = Int32(random.below(60))
            let key = random.chance(20) ? roots[Int(pid) % roots.count].process : Tree.key(pid, at: 30)
            switch random.below(10) {
            case 0 ..< 6:
                let root = roots[random.below(roots.count)]
                let chain = SessionChain(
                    sessions: Array(roots.prefix(random.below(3))),
                    leftOut: 0,
                    isComplete: step % 2 == 0
                )
                upFront.remember(root, chain: chain, for: key)
                asNeeded.remember(root, chain: chain, for: key)
            case 6 ..< 8:
                #expect(upFront.recall(key) == asNeeded.recall(key))
            case 8:
                upFront.forget(key)
                asNeeded.forget(key)
            default:
                let root = roots[random.below(roots.count)].process
                upFront.forget(root)
                asNeeded.forget(root)
            }
        }

        #expect(upFront.entries == asNeeded.entries)
        #expect(upFront.chains == asNeeded.chains)
        #expect(upFront.evictions == asNeeded.evictions)
        #expect(upFront.mayHaveLostSessions == asNeeded.mayHaveLostSessions)
    }
}
