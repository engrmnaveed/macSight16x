// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsCore
@testable import SightActorsSessions
import SightCore
import Testing

/// The rule for possible agents over seeded random activities, held to the plain reference and to what must hold
/// whatever both say. A failure names the seed that makes it. `SIGHT_FUZZ_SEED` sets the first seed and
/// `SIGHT_FUZZ_COUNT` the number of activities.
@Suite("Possible agents on random activities")
struct PossibleAgentPropertyTests {
    static let defaultCount = 20000

    static let activities: [(seed: UInt64, activity: ProgramActivity)] = {
        let environment = ProcessInfo.processInfo.environment
        let first = environment["SIGHT_FUZZ_SEED"].flatMap { UInt64($0) } ?? 0
        let count = environment["SIGHT_FUZZ_COUNT"].flatMap { Int($0) } ?? defaultCount
        return (first ..< first + UInt64(max(0, count))).map { seed in
            var world = PossibleAgentWorld(seed: seed)
            return (seed, world.activity())
        }
    }()

    /// The seeds of the activities a property fails for.
    static func seeds(failing holds: (UInt64, ProgramActivity) -> Bool) -> [UInt64] {
        activities.filter { !holds($0.seed, $0.activity) }.map(\.seed)
    }

    @Test func `the rule answers as the plain reference does, and every answer is common`() {
        var reached: [PossibleAgentReference.Answer: Int] = [:]
        let failing = Self.seeds { _, activity in
            let expected = PossibleAgentReference.answer(for: activity)
            reached[expected, default: 0] += 1
            return PossibleAgentReference.Answer(PossibleAgentRule.finding(for: activity)) == expected
        }
        #expect(failing.isEmpty, "seeds \(failing.prefix(5))")
        guard Self.activities.count >= Self.defaultCount else { return }
        let answers = PossibleAgentFinding.NotProposed.allCases.map(PossibleAgentReference.Answer.notProposed)
            + PossibleAgentFinding.MissingFact.allCases.map(PossibleAgentReference.Answer.notKnown) + [.proposed]
        for answer in answers {
            #expect(reached[answer, default: 0] >= 50, "\(answer): \(reached[answer, default: 0])")
        }
        let proposed = reached[.proposed, default: 0]
        #expect(proposed >= Self.activities.count / 10, "\(proposed) proposed")
    }

    /// A scene the activities must hold often enough to tell a wrong rule from a right one.
    enum Scene: CaseIterable {
        case unprovedClaimProposed, appsInterpreterMadeTheOnlyContact, everythingBelowEnded, nobodyAndACutWalk

        func isIn(_ activity: ProgramActivity) -> Bool {
            let finding = PossibleAgentRule.finding(for: activity)
            let isProposed = PossibleAgentReference.Answer(finding) == .proposed
            switch self {
            case .unprovedClaimProposed:
                guard case let .known(signing) = activity.candidate.signing else { return false }
                return isProposed && signing.isPlatformBinary
            case .appsInterpreterMadeTheOnlyContact:
                guard case .app = OwnProgram.actor(of: activity.candidate),
                      case let .known(contacts) = activity.contacts
                else { return false }
                let interpreters = activity.below.filter { $0.executablePath == EngineProgram.inChat("node").path }
                return finding == .notProposed(.noProviderSeen)
                    && contacts.contains { contact in interpreters.contains { $0.key == contact.process } }
            case .everythingBelowEnded:
                return isProposed && activity.below.allSatisfy { $0.exit != nil }
            case .nobodyAndACutWalk:
                return activity.attribution
                    == PossibleAgentFixture.answer(.notKnown(.notReported), walkEnd: .parentGone)
            }
        }
    }

    @Test(arguments: Scene.allCases)
    func `the activities hold the scenes that tell the rule from one that is wrong`(_ scene: Scene) {
        guard Self.activities.count >= Self.defaultCount else { return }
        let count = Self.activities.count { scene.isIn($0.activity) }
        #expect(count >= 50, "\(count)")
    }

    @Test func `a proposal lists the candidate's own contacts and tools and nothing else, each once`() {
        let failing = Self.seeds { _, activity in
            guard let proposal = PossibleAgentFixture.proposal(activity) else { return true }
            let providers = proposal.providers.map(\.key)
            let tools = proposal.tools.map(\.path.untrusted)
            return Set(providers) == Set(PossibleAgentReference.ownContacts(activity).map(\.provider))
                && Set(tools) == Set(PossibleAgentReference.starts(activity).map(\.path))
                && Set(providers).count == providers.count && Set(tools).count == tools.count
                && !providers.isEmpty && !tools.isEmpty && proposal.toolsLeftOut == 0
        }
        #expect(failing.isEmpty, "seeds \(failing.prefix(5))")
    }

    @Test func `the order the evidence is given in changes nothing`() {
        let failing = Self.seeds { seed, activity in
            var random = SeededGenerator(state: seed &+ 1)
            var shuffled = activity
            shuffled.below.shuffle(using: &random)
            shuffled.contacts = activity.contacts.map { $0.shuffled(using: &random) }
            return PossibleAgentRule.finding(for: shuffled) == PossibleAgentRule.finding(for: activity)
        }
        #expect(failing.isEmpty, "seeds \(failing.prefix(5))")
    }

    @Test func `moving every time by the same length changes nothing`() {
        let failing = Self.seeds { _, activity in
            var moved = activity
            moved.runsProgramSince += 86400
            moved.below = activity.below.map { process in
                var process = process
                process.firstSeen += 86400
                process.lastSeen += 86400
                return process
            }
            moved.contacts = activity.contacts.map { contacts in
                contacts.map { contact in
                    ModelProviderContact(
                        process: contact.process, provider: contact.provider, basis: contact.basis,
                        firstSeen: contact.firstSeen + 86400, lastSeen: contact.lastSeen + 86400
                    )
                }
            }
            return PossibleAgentRule.finding(for: moved) == PossibleAgentRule.finding(for: activity)
        }
        #expect(failing.isEmpty, "seeds \(failing.prefix(5))")
    }

    @Test func `more evidence never withdraws a proposal`() {
        let failing = Self.seeds { seed, activity in
            guard PossibleAgentFixture.proposal(activity) != nil else { return true }
            var random = PossibleAgentWorld(seed: seed &+ 7)
            var more = activity
            let program = PossibleAgentWorld.programs[random.random.below(PossibleAgentWorld.programs.count)]
            more.below.append(PossibleAgentFixture.process(300, program, at: random.moment()))
            more.contacts = activity.contacts.map {
                $0 + [
                    PossibleAgentFixture.contact(of: 300, from: random.moment()),
                    PossibleAgentFixture.contact(from: random.moment()),
                ]
            }
            return PossibleAgentFixture.proposal(more) != nil
        }
        #expect(failing.isEmpty, "seeds \(failing.prefix(5))")
    }

    @Test func `what is never judged, or not known, is never proposed whatever the evidence`() {
        let failing = Self.seeds { _, activity in
            (PossibleAgentRuleTests.exclusions + PossibleAgentRuleTests.missing).allSatisfy { row in
                var changed = activity
                row.change(&changed)
                return PossibleAgentFixture.proposal(changed) == nil
            }
        }
        #expect(failing.isEmpty, "seeds \(failing.prefix(5))")
    }
}
