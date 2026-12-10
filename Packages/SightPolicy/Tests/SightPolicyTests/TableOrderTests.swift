// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsCore
import SightCore
@testable import SightPolicy
import Testing

/// The one order of a section's records: a signed number becomes a word that orders the same way, so records keyed on
/// a negative pid or start time are held in the order of their numbers.
@Suite("Table order")
struct TableOrderTests {
    @Test func `a signed number orders as a word the way it orders as a number`() {
        let small: [Int32] = [.min, -2, -1, 0, 1, 2, .max]
        let smallWords = small.map(TableOrder.word)
        #expect(smallWords == smallWords.sorted() && Set(smallWords).count == small.count)
        let large: [Int64] = [.min, -1_000_000, -1, 0, 1, 1_000_000, .max]
        let largeWords = large.map(TableOrder.word)
        #expect(largeWords == largeWords.sorted() && Set(largeWords).count == large.count)
    }

    @Test func `sessions with negative pids and start times are held in the order of their numbers`() throws {
        let keys: [(Int32, Int64)] = [(-5, -2), (-5, 3), (-1, 0), (0, -9), (0, 0), (3, -1), (3, 1)]
        let sessions = try keys.reversed().map { pid, start in
            try FlowSession(
                root: SessionRoot(
                    process: ProcessKey(pid: pid, startMicroseconds: start),
                    agent: Fixture.agent,
                    rule: .codeSignature
                ),
                kind: .agent,
                chain: .none,
                project: .unknown(.notReported)
            )
        }
        let table = try TableFixture.compiler.compile(CompileCase.policy(), sessions: sessions)
        let held = table.sessions.map { ($0.root.process.pid, $0.root.process.startMicroseconds) }
        #expect(held.map(\.0) == keys.map(\.0) && held.map(\.1) == keys.map(\.1))
        #expect(try TableDecoder.decode(TableEncoder.encode(table)) == table)
    }
}
