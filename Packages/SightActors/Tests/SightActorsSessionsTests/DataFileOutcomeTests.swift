// SPDX-License-Identifier: Apache-2.0

import SightActorsCore
@testable import SightActorsSessions
import SightCore
import Testing

typealias AgentsOutcome = DataFileOutcome<RegistryRefusal>

// One branch for each case is the point of the switch below, so the complexity rule does not fit it.
// swiftlint:disable cyclomatic_complexity

/// Each case of an outcome, numbered, written as a switch so that the compiler refuses this file when a case is added
/// and not numbered here. A reader refusal's own case does not count: those are listed by the reader.
func caseNumber(_ outcome: AgentsOutcome) -> Int {
    switch outcome {
    case .bundled: 0
    case .refreshedTooLarge: 1
    case .refreshedNoKey: 2
    case .refreshedNotVerified: 3
    case .refreshedInvalid: 4
    case .refreshedOlderThanBundled: 5
    case .refreshedSameSequenceAsBundled: 6
    case .refreshedOlderThanAccepted: 7
    case .refreshedSameSequenceAsAccepted: 8
    case .refreshed: 9
    case .bundledTooLarge: 10
    case .bundledDigestMismatch: 11
    case .bundledInvalid: 12
    }
}

// swiftlint:enable cyclomatic_complexity

@Suite("The outcomes of choosing a data file")
struct DataFileOutcomeTests {
    @Test func `the list of outcomes holds every case once, with every rule of the reader`() {
        let all = AgentsOutcome.allCases

        #expect(Set(all).count == all.count)
        #expect(Set(all.map(caseNumber)) == Set(0 ... 12))
        #expect(all.count == 11 + 2 * RegistryRefusal.allCases.count)
        for refusal in RegistryRefusal.allCases {
            #expect(all.contains(.refreshedInvalid(refusal)))
            #expect(all.contains(.bundledInvalid(refusal)))
        }
    }

    @Test func `each outcome says which copy is in use`() {
        for outcome in AgentsOutcome.allCases {
            let expected: DataFileCopy? = switch caseNumber(outcome) {
            case 9: .refreshed
            case 10 ... 12: nil
            default: .bundled
            }
            #expect(outcome.copyInUse == expected, "\(outcome)")
        }
    }

    @Test func `an outcome is logged as an error when no copy is in use, and as a notice otherwise`() {
        for outcome in AgentsOutcome.allCases {
            let expected: DataFileLogLevel = (10 ... 12).contains(caseNumber(outcome)) ? .error : .notice
            #expect(outcome.logLevel == expected, "\(outcome)")
        }
        #expect(AgentsOutcome.bundledDigestMismatch.logLevel == .error)
        #expect(AgentsOutcome.refreshedNotVerified.logLevel == .notice)
    }

    @Test func `each outcome's text is its case, in ASCII, and no two are alike`() {
        let texts = AgentsOutcome.allCases.map(String.init(describing:))
        let allowed = Set("abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789()".utf8)

        #expect(Set(texts).count == texts.count)
        #expect(texts.allSatisfy { $0.utf8.allSatisfy(allowed.contains) })
        #expect(String(describing: AgentsOutcome.refreshedNotVerified) == "refreshedNotVerified")
        #expect(String(describing: AgentsOutcome.refreshedInvalid(.duplicateKey)) == "refreshedInvalid(duplicateKey)")
        #expect(String(describing: AgentsOutcome.bundledDigestMismatch) == "bundledDigestMismatch")
        #expect(String(describing: DataFileKind.agents) == "agents")
    }

    @Test func `an outcome carries nothing from either file`() {
        let key = ThrowawayKey()
        let marker = "Zebra Marker"
        let bundled = AgentsFile.bundled(AgentsFile.bytes(sequence: 3, name: marker))
        let offers = [
            key.refreshed(AgentsFile.bytes(sequence: 4, name: marker + " Four")),
            key.refreshed(AgentsFile.bytes(sequence: 4, name: marker, team: "VERIFY")),
            RefreshedDataFile(bytes: AgentsFile.bytes(sequence: 4, name: marker), signature: Array(marker.utf8)),
            key.refreshed(AgentsFile.bytes(sequence: 2, name: marker)),
        ]

        for offer in offers {
            let choice = chooseAgents(bundled: bundled, refreshed: offer, keys: key.keys)
            #expect(!String(describing: choice.outcome).contains("Zebra"))
            #expect(!String(describing: choice.outcome).contains("EXAMPLETM"))
            // The one log line: written here once, to show that writing it does not fail.
            choice.log()
        }
    }
}

/// What the chooser is given.
struct ChooserInputs {
    var bundled: BundledDataFile
    var refreshed: RefreshedDataFile?
    var accepted: AcceptedDataFiles
}

/// The chooser against a reference written from the rules as architecture §11 states them, over random inputs: which
/// copies are offered, their sequences, whether the bytes repeat a file, whether the signature is good and whether the
/// file reads.
@Suite("The chooser against the stated rules")
struct DataFileChooserPropertyTests {
    /// One random situation and the outcome the rules give it.
    struct Situation {
        var bundledSequence: Int
        var bundledDigestMatches: Bool
        var offered: Bool
        var refreshedSequence: Int
        var refreshedIsBundled: Bool
        var signature: Int // 0 good, 1 by another key, 2 for another kind, 3 cut short
        var reads: Bool
        var newestSequence: Int? // the newest used before, if any
        var wantsSameAsNewest: Bool

        init(using random: inout SeededGenerator) {
            bundledSequence = 1 + random.below(6)
            bundledDigestMatches = random.below(10) != 0
            offered = random.below(8) != 0
            refreshedSequence = 1 + random.below(9)
            refreshedIsBundled = random.below(4) == 0
            signature = random.below(3) == 0 ? 1 + random.below(3) : 0
            reads = random.below(6) != 0
            newestSequence = random.below(3) == 0 ? nil : 1 + random.below(9)
            wantsSameAsNewest = random.below(2) == 0
        }

        /// Whether the newest file used before is the refreshed copy itself, byte for byte.
        var refreshedIsNewest: Bool {
            wantsSameAsNewest && newestSequence == refreshedSequence && !refreshedIsBundled
        }

        /// The outcome, as the rules in architecture §11 give it, in their order.
        var expected: AgentsOutcome {
            guard bundledDigestMatches else { return .bundledDigestMismatch }
            guard offered else { return .bundled }
            guard signature == 0 else { return .refreshedNotVerified }
            let sequence = refreshedIsBundled ? bundledSequence : refreshedSequence
            guard refreshedIsBundled || reads else { return .refreshedInvalid(.placeholder) }
            if sequence < bundledSequence {
                return .refreshedOlderThanBundled
            }
            if sequence == bundledSequence {
                return refreshedIsBundled ? .bundled : .refreshedSameSequenceAsBundled
            }
            if let newestSequence {
                if sequence < newestSequence {
                    return .refreshedOlderThanAccepted
                }
                if sequence == newestSequence, !refreshedIsNewest {
                    return .refreshedSameSequenceAsAccepted
                }
            }
            return .refreshed
        }

        /// The chooser's inputs for this situation, with files and a signature made by this key.
        func inputs(signedBy key: ThrowawayKey) -> ChooserInputs {
            let bundledBytes = AgentsFile.bytes(sequence: bundledSequence)
            let bundledDigest = bundledDigestMatches
                ? RegistryDigest.sha256(of: bundledBytes)!
                : RegistryDigest.sha256(of: [0x7B])!
            let refreshedBytes = refreshedIsBundled ? bundledBytes : AgentsFile.bytes(
                sequence: refreshedSequence,
                name: "Example Agent Refreshed",
                team: reads ? "EXAMPLETM1" : "VERIFY"
            )
            let signature = switch signature {
            case 1: ThrowawayKey().sign(refreshedBytes)
            case 2: key.sign(refreshedBytes, as: DataFileKind("destinations"))
            case 3: Array(key.sign(refreshedBytes).dropLast())
            default: key.sign(refreshedBytes)
            }
            var accepted = AcceptedDataFiles()
            if let newestSequence {
                let bytes = refreshedIsNewest
                    ? refreshedBytes : AgentsFile.bytes(sequence: newestSequence, name: "Example Agent Before")
                accepted = AcceptedDataFiles(newest: [.agents: AgentsFile.identity(bytes, sequence: newestSequence)])
            }
            return ChooserInputs(
                bundled: BundledDataFile(bytes: bundledBytes, digest: bundledDigest),
                refreshed: offered ? RefreshedDataFile(bytes: refreshedBytes, signature: signature) : nil,
                accepted: accepted
            )
        }
    }

    @Test func `the chooser gives the outcome the rules give, and keeps the newest used`() {
        var mismatches: [String] = []
        var seen: Set<Int> = []

        for seed in UInt64(0) ..< 3000 {
            var random = SeededGenerator(state: seed)
            let situation = Situation(using: &random)
            let key = ThrowawayKey()
            let inputs = situation.inputs(signedBy: key)
            let accepted = inputs.accepted
            let expected = situation.expected

            let choice = chooseAgents(
                bundled: inputs.bundled,
                refreshed: inputs.refreshed,
                accepted: accepted,
                keys: key.keys
            )
            seen.insert(caseNumber(choice.outcome))

            if choice.outcome != expected {
                mismatches.append("seed \(seed): \(choice.outcome), not \(expected)")
            }
            // The newest used: what came in, raised to the copy now in use if that is newer; unchanged if none is.
            var newest = accepted[.agents]
            if let inUse = choice.inUse, inUse.identity.sequence > newest?.sequence ?? 0 {
                newest = inUse.identity
            }
            if choice.accepted[.agents] != newest {
                mismatches.append("seed \(seed): the newest used is not the newer of the two")
            }
            if let inUse = choice.inUse, inUse.identity != choice.matcher.identity {
                mismatches.append("seed \(seed): the matcher is not the copy in use")
            }
        }

        #expect(mismatches.isEmpty, "\(mismatches.prefix(5))")
        // Every outcome these inputs can reach was reached: all but the size limits, no key and a bundled copy the
        // reader refuses, which have tests of their own.
        #expect(seen == Set(0 ... 12).subtracting([1, 2, 10, 12]))
    }
}
