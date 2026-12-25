// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsCore
@testable import SightActorsSessions
import SightCore
import Testing

/// A signature read late, over seeded streams (`LateReadingHistory`): once nothing above a process is still to be read,
/// the engine's answer for it is the one it gives when every signature was known at once (actors-and-agents §4,
/// "Members").
///
/// A failure names the seed that makes it: `SIGHT_FUZZ_SEED` and `SIGHT_FUZZ_COUNT` choose the streams, as for
/// `SessionEnginePropertyTests`.
@Suite("Session engine: a program read after it started others, on random streams")
struct SessionLateReadingStreamTests {
    static let defaultCount = 300

    /// Streams that found a fault, some of them the only one in thousands, and so are always asked.
    private static let telling: [UInt64] = [
        604, 800_019, 800_035, 800_574, 800_645, 800_658, 801_677, 803_686, 803_698, 805_044, 901_293, 902_029, 902_992,
        903_614, 911_120, 916_066, 920_959, 926_190, 932_375, 1_030_135, 1_030_306, 1_030_452, 1_032_230, 1_032_826,
        1_072_028,
    ]

    static let seeds: [UInt64] = {
        let environment = ProcessInfo.processInfo.environment
        let count = environment["SIGHT_FUZZ_COUNT"].flatMap { UInt64($0) } ?? UInt64(defaultCount)
        guard let first = environment["SIGHT_FUZZ_SEED"].flatMap({ UInt64($0) }) else {
            return telling + Array(0 ..< count)
        }
        return Array(first ..< first + count)
    }()

    @Test func `every generated stream keeps the contract, and so does its twin`() {
        var broken: [String] = []
        for seed in Self.seeds {
            let history = LateReadingHistory(seed: seed)
            for events in [history.steps.compactMap(\.event), history.steps.compactMap(\.atOnce)] {
                let found = ProcessStreamAudit.violations(
                    in: events, capabilities: .demo, personUserID: 501, finished: true
                )
                if let first = found.first {
                    broken.append("seed \(seed): \(first.rule) at \(first.index)")
                }
            }
        }
        #expect(broken.isEmpty, "\(broken.count): \(broken.prefix(5))")
    }

    /// Also with a new registry file on the way, which knows an agent that the one before did not: at a settle that the
    /// seed draws, and at one where such an agent runs or ran below a program still to be read.
    @Test(arguments: LateReadingHistory.NewFile.allCases)
    func `a signature read late gives the answers it gives when it is known at once`(
        newFile: LateReadingHistory.NewFile
    ) async {
        var differences: [LateReadingJudge.Kind: [String]] = [:]
        var streams: [LateReadingJudge.Kind: Set<UInt64>] = [:]
        var compared = 0
        var processes = 0
        var allowed: [LateReadingJudge.Allowed: Int] = [:]
        for seed in Self.seeds {
            await Task.yield()
            var judge = LateReadingJudge(LateReadingHistory(seed: seed), newFile: newFile)
            judge.run()
            for (kind, found) in judge.differences {
                differences[kind, default: []] += found.map { "seed \(seed), \($0)" }
                streams[kind, default: []].insert(seed)
            }
            compared += judge.compared
            processes += judge.processes.count
            allowed.merge(judge.allowed.mapValues(\.count), uniquingKeysWith: +)
        }
        print(
            "Answers compared with their twins', new file on the way: \(newFile):",
            "\(compared), of \(processes) processes; that differ:",
            differences.mapValues(\.count), "in streams:", streams.mapValues(\.count), "; allowed:", allowed
        )
        #expect(differences.isEmpty, "\(differences.mapValues { $0.prefix(3) })")
    }
}
