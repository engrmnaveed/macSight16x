// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
@testable import SightExplain
import SightPolicy
import Testing

/// What a decision's detail never says: an unknown as a value, a hold or a stop where nothing could hold or stop, a
/// length of time as zero. Swept over every verdict, every provider state, every way a hold ends and every state of
/// the two times it may say.
struct DecisionDetailUnknownTests {
    static let context = CopyGuideTimelineTests.context

    static let enforcement: [Observed<Bool>] = [
        .known(true), .known(false), .unknown(.notReported), .unknown(.notCovered),
    ]
    static let outcomes: [HoldFacts.Outcome?] = [nil] + HoldFacts.Outcome.allCases
    static let endings: [Observed<Date>] = [
        .known(SampleTime.at(9, 40, 31)), .unknown(.notReported), .unknown(.notCovered),
        // A date no formatter can write (copy guide §7: outside the years 1970 to 2999).
        .known(Date(timeIntervalSince1970: 1e13)), .known(Date(timeIntervalSince1970: -1e12)),
    ]
    static let lengths: [Observed<Duration>] = [
        .known(.seconds(24)), .known(.zero), .known(.milliseconds(400)), .known(.seconds(1)), .known(.seconds(7200)),
        .unknown(.notReported), .unknown(.notCovered),
    ]

    /// A decision, or a refusal for parts that contradict each other.
    static func facts(
        _ verdict: Verdict,
        _ canEnforce: Observed<Bool>,
        _ outcome: HoldFacts.Outcome?,
        _ endedAt: Observed<Date>,
        _ heldFor: Observed<Duration>
    ) throws -> DecisionFacts {
        let answer = try outcome.map { try HoldAnswer(outcome: $0, endedAt: endedAt, heldFor: heldFor) }
        return try DecisionFacts(
            verdict: verdict,
            reason: .rule,
            isConfirmed: true,
            outer: nil,
            actor: .agent,
            onNew: nil,
            history: .whole,
            signals: [],
            hold: answer,
            canEnforce: canEnforce
        )
    }

    /// Every decision the facts allow, with the detail it gives.
    static func sweep() -> [(facts: DecisionFacts, detail: DecisionDetail)] {
        var all: [(DecisionFacts, DecisionDetail)] = []
        for verdict in Verdict.allCases {
            for canEnforce in enforcement {
                for outcome in outcomes {
                    for endedAt in endings {
                        for heldFor in lengths {
                            let made = try? facts(verdict, canEnforce, outcome, endedAt, heldFor)
                            guard let made else { continue }
                            all.append((made, DecisionDetail(made, context: context)))
                        }
                    }
                }
            }
        }
        return all
    }

    @Test func `the sweep reaches every verdict, every provider state and every way a hold ends`() {
        let all = Self.sweep()
        #expect(Set(all.map(\.facts.verdict)) == Set(Verdict.allCases))
        #expect(Set(all.compactMap(\.facts.hold?.outcome)) == Set(HoldFacts.Outcome.allCases))
        #expect(all.contains { $0.facts.canEnforce == .known(false) })
        #expect(all.contains { $0.facts.canEnforce == .unknown(.notReported) })
        #expect(all.count > 500)
    }

    @Test func `no length of time is ever said as zero, and no value that cannot be right is said at all`() {
        for (_, detail) in Self.sweep() {
            let text = detail.verdict.text
            #expect(!text.contains("0 seconds"), "\(text)")
            #expect(!text.contains("0 s "), "\(text)")
            #expect(!text.contains(SightFormatter.placeholder), "\(text)")
            #expect(!text.lowercased().contains("nan"), "\(text)")
            #expect(!text.contains("1970") && !text.contains("2999"), "\(text)")
        }
    }

    /// "Held" and "Stopped" are said only where a filter held or stopped: a hold that was answered, or a provider that
    /// could. Otherwise the words are "Would have been …", with a note that claims no act.
    @Test func `held and stopped are said only where something could hold or stop`() {
        for (facts, detail) in Self.sweep() {
            let word = detail.verdict.word.text
            let proven = facts.hold != nil || facts.canEnforce == .known(true)
            if facts.verdict == .hold || facts.verdict == .stop {
                if proven {
                    #expect(["Held", "Stopped", "Allowed"].contains(word), "\(word)")
                    #expect(detail.note == nil)
                } else {
                    #expect(["Would have been held", "Would have been stopped"].contains(word), "\(word)")
                    #expect(detail.note != nil)
                    #expect(detail.verdict.how == nil)
                }
            } else {
                #expect(["Allowed", "Noted"].contains(word), "\(word)")
                #expect(detail.note == nil)
            }
        }
    }

    @Test func `the note says nothing was done where it is known, and only that it is not known where it is not`() {
        for (facts, detail) in Self.sweep() {
            guard let note = detail.note else { continue }
            switch facts.canEnforce {
            case .known(false):
                #expect(note.text == "Sight could only watch, so nothing was held or stopped.")
            case .unknown:
                #expect(note.text == "Sight doesn't know whether it could hold or stop connections then.")
            case .known(true):
                Issue.record("a note for a filter that could hold and stop")
            }
        }
    }

    /// The two times the line may say are said when they are known and can be written, and each is left out otherwise.
    @Test func `the time and the length are said exactly when they are known, can be written and mean something`() {
        for (facts, detail) in Self.sweep() {
            guard let answer = facts.hold, answer.outcome != .waiting else { continue }
            let text = detail.verdict.text
            var timeKnown = false
            if case let .known(date) = answer.endedAt {
                timeKnown = Self.context.formatter.clockTimeWithSeconds(date) != SightFormatter.placeholder
            }
            var lengthKnown = false
            if case let .known(length) = answer.heldFor {
                lengthKnown = length >= .seconds(1)
            }
            #expect(text.contains(" at ") == timeKnown, "\(text)")
            #expect(text.contains("after Sight held it for") == lengthKnown, "\(text)")
        }
    }

    @Test func `a hold that waits says no time and no length, whatever it was given`() {
        for (facts, detail) in Self.sweep() where facts.hold?.outcome == .waiting {
            #expect(detail.verdict.text == "Held, waiting for you")
        }
    }

    @Test func `a decision with no reason and no signals gives a detail that says only the verdict`() throws {
        let facts = try DecisionFacts(
            verdict: .pass,
            reason: nil,
            isConfirmed: true,
            outer: nil,
            actor: .notKnown,
            onNew: nil,
            history: .whole,
            signals: [],
            hold: nil,
            canEnforce: .unknown(.notReported)
        )
        let detail = DecisionDetail(facts, context: Self.context)
        #expect(detail.reason == nil)
        #expect(detail.signals.isEmpty)
        #expect(detail.note == nil)
        #expect(detail.strongestWhy == nil)
        #expect(detail.verdict.text == "Allowed")
    }
}
