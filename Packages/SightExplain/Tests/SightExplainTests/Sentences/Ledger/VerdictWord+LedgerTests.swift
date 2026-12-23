// SPDX-License-Identifier: Apache-2.0

import SightCore
@testable import SightExplain
import SightNet
import SightPolicy
import Testing

/// The word of a place's Status column: the strictest any of its connections earns, by the timeline's own rules.
struct LedgerVerdictWordTests {
    /// What was decided for one connection of a place.
    struct Decided: Sendable {
        var verdict: Verdict?
        var reason: ReasonCode?
        var hold: HoldFacts.Outcome?
        var isNew = false
        var isOpen = false

        static let inScope = Decided(verdict: .pass, reason: .inScope)
        static let noScope = Decided(verdict: .pass, reason: .noScope)
        static let nothing = Decided()
        static let noted = Decided(verdict: .note, reason: .inScopeNew)
        static let new = Decided(verdict: .note, reason: .inScopeNew, isNew: true)
        /// A first contact the policy only let through.
        static let newInScope = Decided(verdict: .pass, reason: .inScope, isNew: true)
        static let stopped = Decided(verdict: .stop, reason: .never)
        static let waiting = Decided(verdict: .hold, reason: .scored, hold: .waiting, isOpen: true)
        static let closedUnanswered = Decided(verdict: .hold, reason: .scored, hold: .waiting)
        static let keptStopped = Decided(verdict: .stop, reason: .scored, hold: .keptStoppedByYou)
        static let timedOut = Decided(verdict: .stop, reason: .scored, hold: .stoppedAtTimeout)
        static let allowedOnce = Decided(verdict: .pass, reason: .scored, hold: .allowedOnce)
        /// Let through by the person, and stopped since.
        static let stoppedSince = Decided(verdict: .stop, reason: .pausedActor, hold: .allowedOnce)

        func record(_ subject: Subject, _ destination: Destination) throws -> Record {
            let record = try Record(subject, destination).with {
                $0.verdict = verdict
                $0.reason = reason
                $0.hold = hold.map { HoldFacts(id: HoldID(), attempted: .known(1_200_000), outcome: $0) }
                if isNew {
                    $0.firstContact = try Record.contact(forActor: .known(true), forMac: .known(true))
                }
            }
            return isOpen ? record.open(at: 20) : record
        }
    }

    struct Case: Sendable, CustomTestStringConvertible {
        let testDescription: String
        let decided: [Decided]
        let word: VerdictWord
    }

    static let cases = [
        Case(testDescription: "in scope", decided: [.inScope, .inScope], word: .inScope),
        Case(testDescription: "one passed with no scope", decided: [.inScope, .noScope], word: .allowed),
        Case(testDescription: "nothing decided on one", decided: [.inScope, .noScope, .nothing], word: .notDecided),
        Case(testDescription: "one noted", decided: [.inScope, .nothing, .noted], word: .noted),
        Case(testDescription: "a noted first contact", decided: [.inScope, .noted, .new], word: .new),
        Case(testDescription: "a first contact with no note", decided: [.newInScope], word: .inScope),
        Case(
            testDescription: "a first contact with no note, beside a note",
            decided: [.newInScope, .noted],
            word: .noted
        ),
        Case(testDescription: "one stopped among many", decided: [.inScope, .inScope, .new, .stopped], word: .stopped),
        Case(testDescription: "one waiting", decided: [.inScope, .new, .waiting], word: .held),
        Case(
            testDescription: "one that ended unanswered",
            decided: [.inScope, .closedUnanswered],
            word: .heldAnswerNotKnown
        ),
        Case(
            testDescription: "one waiting, one that ended unanswered",
            decided: [.waiting, .closedUnanswered],
            word: .held
        ),
        Case(testDescription: "one kept stopped", decided: [.inScope, .keptStopped], word: .stoppedByYou),
        Case(testDescription: "one kept stopped, one waiting", decided: [.keptStopped, .waiting], word: .stoppedByYou),
        Case(
            testDescription: "one kept stopped, one stopped by a rule",
            decided: [.keptStopped, .stopped],
            word: .stopped
        ),
        Case(testDescription: "one nobody answered", decided: [.allowedOnce, .timedOut], word: .stopped),
        Case(testDescription: "one the person let through", decided: [.inScope, .allowedOnce], word: .allowed),
        Case(testDescription: "one let through and stopped since", decided: [.stoppedSince], word: .stopped),
    ]

    @Test(arguments: cases)
    func `a place takes the strictest word its connections earn, in any order`(_ given: Case) throws {
        let (agent, place) = try (LedgerWords.claudeCode(), Places.host("files.drop.example"))
        let records = try given.decided.map { try $0.record(agent, place) }
        for records in [records, records.reversed()] {
            #expect(try LedgerWords.row(records).status == given.word)
        }
    }

    /// A place with one connection reads as that connection's line of the timeline does, so that the two sections
    /// never say different things of it.
    @Test(arguments: cases.flatMap(\.decided))
    func `a place with one connection has the word of its line in the timeline`(_ decided: Decided) throws {
        let (agent, place) = try (LedgerWords.claudeCode(), Places.host("files.drop.example"))
        let record = try decided.record(agent, place)
        var grouper = BurstGrouper()
        // Far enough on that the line of a connection that ended has closed.
        let closed = try grouper.apply([record.input, Marks.watermark(100_000)])
        let burst = try #require(closed.last ?? grouper.bursts.last)
        #expect(try LedgerWords.row([record]).status == VerdictWord(burst))
    }

    @Test func `every word has its place in the order, and only the passes are not worth a look`() {
        #expect(VerdictWord.byStrictness.count == VerdictWord.allCases.count)
        #expect(Set(VerdictWord.byStrictness) == Set(VerdictWord.allCases))
        #expect(VerdictWord.allCases.filter { !$0.isWorthALook } == [.inScope, .allowed, .notAConnection, .notDecided])
        #expect(VerdictWord.strictest(of: []) == .notDecided)
    }
}
