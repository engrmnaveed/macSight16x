// SPDX-License-Identifier: Apache-2.0

import Testing
@testable import TrafficLab

struct LabRulesTests {
    /// Findings of a run in which everything held.
    private static let good = {
        var found = Findings()
        found.made = 100
        found.looks = 60
        found.lives[500] = Findings.Life(made: 60, missed: 31, expected: 30)
        found.children[Findings.ChildKind(hold: 20, atOnce: 1, isWatched: true)] = Findings.Children(made: 40, seen: 38)
        return found
    }()

    @Test func `a run in which everything held breaks nothing`() {
        #expect(LabRules(holdsShares: true).broken(Self.good).isEmpty)
        #expect(LabRules(holdsShares: true).broken(Findings()) == ["nothing was compared"])
    }

    /// Everything that must not happen, once each.
    @Test(arguments: [
        { $0.wrong[.first] = 1 }, { $0.serverEndsUnderASession = 1 }, { $0.openAcrossALookUnseen = 1 },
        { $0.openAcrossALookUnderNone = 1 }, { $0.longUnseenOutsideGaps = 1 }, { $0.spansWithoutAGap = 1 },
        { $0.unmatched = 1 }, { $0.neverEnded = 1 }, { $0.refused = 1 }, { $0.browserFarEnds = 1 },
        { $0.farEndsLost = 1 },
    ] as [@Sendable (inout Findings) -> Void])
    func `each fault breaks a rule`(plant: @Sendable (inout Findings) -> Void) {
        var found = Self.good
        plant(&found)
        for holdsShares in [false, true] {
            #expect(LabRules(holdsShares: holdsShares).broken(found).count == 1)
        }
    }

    @Test func `the share missed stays within five points of the rule`() {
        for (missed, holds) in [(26, false), (28, true), (32, true), (34, false)] {
            var found = Self.good
            found.lives[500]?.missed = missed
            #expect(LabRules(holdsShares: true).broken(found).isEmpty == holds)
            #expect(LabRules(holdsShares: false).broken(found).isEmpty)
        }
        var few = Self.good
        few.lives[500] = Findings.Life(made: 10, missed: 0, expected: 5)
        #expect(LabRules(holdsShares: true).broken(few).isEmpty, "too few to say anything")
    }

    @Test func `the floor holds for the watched sessions' short children`() {
        for (hold, atOnce, floor) in [(20, 1, 80), (100, 1, 90), (300, 1, 90), (100, 8, 90)] {
            for (seen, isWatched, holds) in [(floor, true, true), (floor - 1, true, false), (0, false, true)] {
                var found = Self.good
                let kind = Findings.ChildKind(hold: hold, atOnce: atOnce, isWatched: isWatched)
                found.children[kind] = Findings.Children(made: 100, seen: seen)
                #expect(LabRules(holdsShares: true).broken(found).isEmpty == holds)
            }
        }
        #expect(LabRules.floor(of: Findings.ChildKind(hold: 100, atOnce: 32, isWatched: true)) == nil)
    }

    @Test func `the report names counts and owners`() {
        var found = Self.good
        found.wrong = [.deep: 2, .first: 1]
        let text = LabReport.lines(found).joined(separator: "\n")
        #expect(text.contains("3 under a wrong session"))
        #expect(text.contains("Under a wrong session: deep 2, first 1."))
        #expect(text.contains("| 500 ms | 60 | 51.7% | 50.0% |"))
        #expect(text.contains("| 20 ms | 1 | yes | 40 | 38 | 95.0% |"))
        #expect(LabReport.verdict([]) == ["Holds."])
        #expect(LabReport.verdict(["one"]) == ["DOES NOT HOLD:", "  - one"])
    }

    @Test func `memory that goes on growing after the third minute breaks the soak`() {
        let megabyte: UInt64 = 1_048_576
        #expect(LabSoak.growth([]).isEmpty)
        #expect(LabSoak.growth([1, 9, 10, 13, 14].map { $0 * megabyte }).isEmpty)
        #expect(LabSoak.growth([1, 9, 10, 13, 15].map { $0 * megabyte }).count == 1)
        #expect(LabSoak.growth([1, 9, 100, 109].map { $0 * megabyte }).isEmpty)
        #expect(LabSoak.growth([1, 9, 100, 111].map { $0 * megabyte }).count == 1)
    }
}
