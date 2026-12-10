// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
import Testing

/// The differential test of the move (M2-09): over many generated inputs, the strict reader with the registry's
/// limits gives exactly what the registry's structural pass gave before it moved (`FrozenStructuralPass`): the same
/// value, or the refusal of the same name.
///
/// The registry's reader is that pass followed by its typed checks, which the move did not change, and the registry
/// puts each structural refusal as its case of the same name (`RegistryRefusal.init(_:)` in SightActorsCore, whose
/// own tests read every refusal through it). So where the two passes agree, the registry reads every input as it did
/// before.
///
/// Each input is made from its own seed, the first seed plus its place in the run, so a failure names the one seed
/// that makes it. `SIGHT_FUZZ_SEED` sets the first seed and `SIGHT_FUZZ_COUNT` the number of inputs; to repeat one
/// input, set the seed a failure names and a count of 1.
@Suite("The strict reader against the registry's pass before the move")
struct DataFileReaderDifferentialTests {
    static let defaultCount = 12000

    @Test func `every generated input reads to the same value or the same refusal as before the move`() {
        let environment = ProcessInfo.processInfo.environment
        let firstSeed = environment["SIGHT_FUZZ_SEED"].flatMap { UInt64($0) } ?? 0
        let count = environment["SIGHT_FUZZ_COUNT"].flatMap { Int($0) } ?? Self.defaultCount
        var outcomes: [String: Int] = [:]
        var kinds: [String: Int] = [:]
        var problems: [String] = []
        let clock = ContinuousClock()
        let took = clock.measure {
            for index in 0 ..< count {
                let seed = firstSeed &+ UInt64(index)
                let input = DifferentialInput.make(seed: seed)
                let now = Outcome.now(input.bytes)
                let before = Outcome.before(input.bytes)
                outcomes[now.name, default: 0] += 1
                kinds[input.kind, default: 0] += 1
                if now != before, problems.count < 5 {
                    problems.append("seed \(seed) (\(input.kind)): now \(now.name), before \(before.name)")
                }
            }
        }
        print("""
        Differential: \(count) inputs from seed \(firstSeed) in \(took)
        Inputs: \(kinds.sorted { $0.key < $1.key }.map { "\($0.key) \($0.value)" }.joined(separator: ", "))
        Outcomes: \(outcomes.sorted { $0.key < $1.key }.map { "\($0.key) \($0.value)" }.joined(separator: ", "))
        """)

        #expect(problems.isEmpty, "\(problems)")
        if count >= Self.defaultCount {
            for name in ["read"] + DataFileRefusal.allCases.map({ "\($0)" }) {
                #expect(outcomes[name, default: 0] > count / 400, "too few inputs were \(name)")
            }
            #expect(outcomes["read", default: 0] > count / 5, "too few inputs read, so too few values were compared")
        }
    }

    @Test func `the frozen reference names its refusals as the reader does`() {
        #expect(FrozenRefusal.allCases.map { "\($0)" } == DataFileRefusal.allCases.map { "\($0)" })
    }
}

/// What one reader gave for one input.
enum Outcome: Equatable {
    case read(DataFileNode)
    case refused(String)

    var name: String {
        switch self {
        case .read: "read"
        case let .refused(name): name
        }
    }

    /// The strict reader in `SightCore`, with the registry's limits.
    static func now(_ bytes: [UInt8]) -> Outcome {
        do {
            return try .read(DataFileReader.read(bytes, limits: FrozenRegistryLimits.asDataFileLimits))
        } catch {
            return .refused("\(error)")
        }
    }

    /// The registry's structural pass as it was before the move.
    static func before(_ bytes: [UInt8]) -> Outcome {
        do {
            return try .read(FrozenStructuralPass.read(bytes))
        } catch {
            return .refused("\(error)")
        }
    }
}
