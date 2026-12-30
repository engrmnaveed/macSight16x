// SPDX-License-Identifier: Apache-2.0

import SightSampling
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
        { $0.farEndsLost = 1 }, { $0.serverEndsUnseen = 1 },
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
        for (hold, atOnce) in [(20, 1), (100, 1), (300, 1), (100, 8)] {
            for (seen, isWatched, holds) in [(90, true, true), (89, true, false), (0, false, true)] {
                var found = Self.good
                let kind = Findings.ChildKind(hold: hold, atOnce: atOnce, isWatched: isWatched)
                found.children[kind] = Findings.Children(made: 100, seen: seen)
                #expect(LabRules(holdsShares: true).broken(found).isEmpty == holds)
            }
        }
        #expect(LabRules.floor(of: Findings.ChildKind(hold: 100, atOnce: 32, isWatched: true)) == nil)
    }

    /// A load above the cores, at the start or at the end, or one that is not known, leaves the shares unjudged.
    @Test(arguments: [
        ([15, 15], true), ([15.1, 3], false), ([3, 15.1], false), ([nil, 3], false), ([3, nil], false),
    ] as [([Double?], Bool)])
    func `shares are judged on a Mac that is not busy`(loads: [Double?], canBeJudged: Bool) {
        #expect(LabRules.canJudgeShares(loads: loads, cores: 15) == canBeJudged)
    }

    @Test func `a check on a busy Mac says that it did not judge the shares, and why`() {
        func text(leftUnjudged: Bool, _ broken: [String] = []) -> String {
            LabCheck.all[0].lines(LabCheck.Outcome(
                findings: Self.good, broken: broken, untilKnown: [], memoryEvictions: 0, forkWatch: ForkWatchCounts(),
                loads: [31.44, nil], leftSharesUnjudged: leftUnjudged
            )).joined(separator: "\n")
        }
        #expect(text(leftUnjudged: true).contains("Load: 31.4 at the start, not known at the end, on "))
        #expect(text(leftUnjudged: true).contains(LabCheck.unjudged))
        #expect(text(leftUnjudged: true).hasSuffix("Holds, but for the shares, which were not judged."))
        #expect(!text(leftUnjudged: false).contains(LabCheck.unjudged))
        #expect(text(leftUnjudged: false).hasSuffix("\nHolds."))
        #expect(text(leftUnjudged: true, ["one"]).hasSuffix("DOES NOT HOLD:\n  - one"))
    }

    // MARK: The exit status of a check

    /// What the first check comes to with findings, on a Mac of 15 cores whose load is given and not read.
    private static func outcome(_ findings: Findings, loads: [Double?]) -> LabCheck.Outcome {
        let judged = LabCheck.all[0].judge(findings, loads: loads, cores: 15)
        return LabCheck.Outcome(
            findings: findings, broken: judged.broken, untilKnown: [], memoryEvictions: 0,
            forkWatch: ForkWatchCounts(), loads: loads, leftSharesUnjudged: judged.leftSharesUnjudged
        )
    }

    private static let quiet: [Double?] = [3, 15]
    private static let busy: [Double?] = [3, 91.2]

    /// Only a check that held and judged everything ends with 0. The shares are of no account on a busy Mac, and every
    /// other rule is.
    @Test(arguments: [
        ([quiet, quiet], 0), ([busy, quiet], 4), ([quiet, busy], 4), ([busy, busy], 4), ([quiet, [nil, 3]], 4),
    ] as [([[Double?]], Int32)])
    func `a check that did not judge the shares has a status of its own`(parts: [[Double?]], status: Int32) {
        func found(_ findings: Findings) -> Int32 {
            LabCheck.conclusion(of: parts.map { Self.outcome(findings, loads: $0) }, cores: 15).status
        }
        #expect(found(Self.good) == status)
        var missesChildren = Self.good
        missesChildren.children[Findings.ChildKind(hold: 20, atOnce: 1, isWatched: true)]?.seen = 10
        #expect(found(missesChildren) == (parts.contains(Self.quiet) ? 1 : 4))
        var isWrong = Self.good
        isWrong.wrong[.first] = 1
        #expect(found(isWrong) == 1)
    }

    /// The first part's reason is in the last line too, though the second part held and was judged.
    @Test func `the last line of a check says why it did not judge`() {
        func line(_ loads: [[Double?]]) -> String {
            LabCheck.conclusion(of: loads.map { Self.outcome(Self.good, loads: $0) }, cores: 15).line
        }
        let one = line([Self.busy, Self.quiet])
        #expect(one.contains("the shares were not judged in 1 of 2 parts"))
        #expect(one.contains("no higher than the 15 cores"))
        #expect(one.hasSuffix("it went from 3.0 to 91.2."))
        #expect(line([Self.busy, [nil, 3]]).hasSuffix("it went from 3.0 to 91.2, and from not known to 3.0."))
        #expect(line([Self.quiet, Self.quiet]) == "Holds in all, and all of it was judged.")
    }

    // MARK: What ends a run early

    /// What Sight failed to do is a finding, and not the lab's own fault.
    @Test func `a session that Sight does not come to know does not hold`() {
        let told = LabFailure.told(LabFailure.sightDidNot("come to know a session"))
        #expect(told.status == 1)
        #expect(told.lines == ["DOES NOT HOLD:", "  - Sight did not come to know a session, in 120.0 s"])
        #expect(LabFailure.told(LabFailure.notMade("it")).status == 3)
    }

    /// The system's text of this error names the file, in a person's folder.
    @Test func `an error of the system's is told without a path`() async {
        var said: [String] = []
        let status = await LabCommand.run(arguments: ["check"], program: "/Users/example/no-such-program") {
            said.append($0)
        }
        #expect(status == 3)
        #expect(said == ["The lab could not run: NSCocoaErrorDomain, error 260."])
    }

    // MARK: The report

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
