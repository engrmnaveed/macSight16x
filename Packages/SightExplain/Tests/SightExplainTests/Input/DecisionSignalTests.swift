// SPDX-License-Identifier: Apache-2.0

import Foundation
@testable import SightExplain
import Testing

/// The signals of policy-engine §4 as the sentences take them: one kind each, what each carries, and what refuses.
struct DecisionSignalTests {
    // swiftlint:disable cyclomatic_complexity
    /// A signal of each kind, built by an exhaustive switch, so that a kind added later fails to compile here until a
    /// sample is given, and then fails the tests that read every kind's sentence.
    static func sample(_ kind: DecisionSignal.Kind) throws -> DecisionSignal {
        switch kind {
        case .autonomousActor: try DecisionSignal(.autonomousActor(.agent), points: 2)
        case .newForActor: try DecisionSignal(.newForActor(historyComplete: true), points: 2)
        case .newForMac: try DecisionSignal(.newForMac(historyComplete: true), points: 1)
        case .movesDataOut: try DecisionSignal(.movesDataOut, points: 3)
        case .bareAddress: try DecisionSignal(.bareAddress, points: 2)
        case .notRecognized: try DecisionSignal(.notRecognized, points: 1)
        case .largeUpload: try DecisionSignal(.largeUpload(bytes: 1_200_000, basis: .moreThanUsual), points: 3)
        case .sensitiveRead: try DecisionSignal(.sensitiveRead(.awsCredentials, before: .seconds(12)), points: 4)
        case .unusualPort: try DecisionSignal(.unusualPort(8787), points: 1)
        case .manyLocalDevices: try DecisionSignal(.manyLocalDevices(14), points: 2)
        case .away: try DecisionSignal(.away, points: 1)
        case .lowersScore: try DecisionSignal(.lowersScore(.packageRegistry), points: -2)
        }
    }

    // swiftlint:enable cyclomatic_complexity

    @Test func `every row of policy-engine's table is one kind`() {
        #expect(DecisionSignal.Kind.allCases.count == 12)
    }

    @Test(arguments: DecisionSignal.Kind.allCases)
    func `a sample of each kind says its own kind`(_ kind: DecisionSignal.Kind) throws {
        #expect(try Self.sample(kind).kind == kind)
        #expect(try Self.sample(kind).fact.kind == kind)
    }

    /// Policy-engine §4: the actor being an agent or a bot is "context, not shown alone", and the category that
    /// lowers the score is "(reduces score)"; every other row adds points and has its sentence.
    @Test func `each kind has the role the policy gives its row`() {
        for kind in DecisionSignal.Kind.allCases {
            switch kind {
            case .autonomousActor: #expect(kind.role == .context)
            case .lowersScore: #expect(kind.role == .lowers)
            case .newForActor, .newForMac, .movesDataOut, .bareAddress, .notRecognized, .largeUpload,
                 .sensitiveRead, .unusualPort, .manyLocalDevices, .away:
                #expect(kind.role == .adds)
            }
        }
    }

    // MARK: Strength (decisions #6 b and #50 f)

    @Test(arguments: [
        (1, DecisionSignal.Strength.light), (2, .medium), (3, .medium), (4, .strong), (5, .strong), (13, .strong),
    ])
    func `strong is 4 points or more, medium 2 or 3, light 1`(_ points: Int, _ strength: DecisionSignal.Strength) {
        #expect(DecisionSignal.Strength(points: points) == strength)
    }

    @Test(arguments: [0, -1, -2, Int.min])
    func `a signal that adds nothing has no strength`(_ points: Int) {
        #expect(DecisionSignal.Strength(points: points) == nil)
    }

    @Test func `strength orders from light to strong`() {
        #expect(DecisionSignal.Strength.light < .medium)
        #expect(DecisionSignal.Strength.medium < .strong)
        #expect(DecisionSignal.Strength.allCases.sorted() == [.light, .medium, .strong])
    }

    @Test func `only a signal that adds has a strength, and it is the word of its points`() throws {
        #expect(try DecisionSignal(.away, points: 1).strength == .light)
        #expect(try DecisionSignal(.bareAddress, points: 2).strength == .medium)
        #expect(try DecisionSignal(.sensitiveRead(.sshKey, before: .seconds(3)), points: 4).strength == .strong)
        // Context and a signal that lowers the score are never ranked among the reasons.
        #expect(try DecisionSignal(.autonomousActor(.bot), points: 2).strength == nil)
        #expect(try DecisionSignal(.lowersScore(.codeHosting), points: -2).strength == nil)
    }

    @Test func `the points stay out of what the type shows`() throws {
        let signal = try Self.sample(.sensitiveRead)
        #expect(String(describing: signal) == "<signal>")
        #expect(String(reflecting: signal) == "<signal>")
        #expect(Mirror(reflecting: signal).children.isEmpty)
    }

    // MARK: What is refused

    @Test(arguments: [0, -1, -4])
    func `a signal that adds, or gives context, with no points is refused`(_ points: Int) {
        #expect(throws: DecisionRefusal.pointsDisagreeWithKind) { try DecisionSignal(.away, points: points) }
        #expect(throws: DecisionRefusal.pointsDisagreeWithKind) {
            try DecisionSignal(.autonomousActor(.agent), points: points)
        }
    }

    @Test(arguments: [0, 1, 2])
    func `a signal that lowers the score with points that do not lower it is refused`(_ points: Int) {
        #expect(throws: DecisionRefusal.pointsDisagreeWithKind) {
            try DecisionSignal(.lowersScore(.modelProvider), points: points)
        }
    }

    @Test func `an upload too large for the formatter, a negative time and a port of zero are refused`() {
        #expect(throws: DecisionRefusal.amountTooLargeToShow) {
            try DecisionSignal(.largeUpload(bytes: UInt64(Int64.max) + 1, basis: .moreThanUsual), points: 3)
        }
        #expect(throws: DecisionRefusal.durationNegative) {
            try DecisionSignal(.sensitiveRead(.npmToken, before: .seconds(-1)), points: 4)
        }
        #expect(throws: DecisionRefusal.portNotValid) { try DecisionSignal(.unusualPort(0), points: 1) }
    }

    @Test func `a count of devices below one is refused, since nothing was contacted`() {
        #expect(throws: DecisionRefusal.countNotPositive) { try DecisionSignal(.manyLocalDevices(0), points: 2) }
        #expect(throws: DecisionRefusal.countNotPositive) { try DecisionSignal(.manyLocalDevices(-3), points: 2) }
        #expect(throws: Never.self) { try DecisionSignal(.manyLocalDevices(1), points: 2) }
    }

    @Test func `the largest amount the formatter takes is accepted`() throws {
        _ = try DecisionSignal(.largeUpload(bytes: UInt64(Int64.max), basis: .largeAlone), points: 3)
    }
}
