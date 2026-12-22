// SPDX-License-Identifier: Apache-2.0

import SightActorsCore
import SightCore
import SightNet
@testable import SightPolicy
import Testing

/// The signals of a flow together: the score is the sum of their points, and a score maps to a verdict in Guard as
/// policy-engine §4 states.
@Suite("Flow score")
struct FlowScoreTests {
    typealias Case = SignalCase

    /// Everything that can add, but for the sensitive read, which waits for M5.
    static let everything = FlowSignals(
        autonomy: .agent,
        newForActor: .new,
        newForMac: .new,
        historyIsWhole: true,
        movesDataOut: true,
        bareAddress: .noName,
        unrecognized: .noService,
        sentBytes: .known(1),
        upload: LargeUpload(bytes: 1, isOverKnownUsual: true, isOverSizeLimit: false),
        unusualPort: 8443,
        localDevices: 10,
        isAway: true,
        lowering: nil
    )

    @Test func `a flow of which nothing is known has no signal but its actor`() {
        let nowhere = Fixture.destination(address: nil, direction: .unknown(.notReported))
        let signals = Case.signals(nowhere, facts: Case.nothingKnown)
        #expect(signals.kinds == [.autonomousActor] && signals.score == 2)
        #expect(signals.newForActor == .notKnown && signals.newForMac == .notKnown)
        let unattributed = Case.signals(nowhere, from: .notKnown, facts: Case.nothingKnown)
        #expect(unattributed.kinds == [] && unattributed.score == 0)
    }

    @Test func `the score is the sum of the points of the signals there`() {
        #expect(Self.everything.kinds == SignalKind.allCases.filter { $0 != .sensitiveRead && $0 != .lowersScore })
        #expect(Self.everything.score == 18)
        // An agent's first use of an address nothing on this Mac has reached.
        let first = Case.signals(Fixture.at(Case.elsewhere))
        #expect(first.kinds == [.autonomousActor, .newForActor, .newForMac, .bareAddress, .notRecognized])
        #expect(first.score == 8)
        let provider = Case.signals(Fixture.named("api.model.example"))
        #expect(provider.kinds == [.autonomousActor, .newForActor, .newForMac, .lowersScore])
        #expect(provider.score == 3)
    }

    @Test func `hiding the name of a new site at an address already reached gives the address's score`() {
        // The limit policy-engine §2 states: the name is new, and the address is not. Not to be made worse.
        let table = Case.table(agent: [.address(Case.elsewhere)], mac: [.address(Case.elsewhere)])
        func scored(_ names: [ObservedHostName]) -> (score: Int, verdict: Verdict) {
            let score = Case.signals(Fixture.destination(names, address: Case.elsewhere), in: table).score
            return (score, PolicySettings.standard.verdict(forScore: score))
        }
        #expect(scored([Fixture.name("evil.example")]) == (6, .hold))
        #expect(scored([]) == (5, .note))
        #expect(scored([Fixture.name("evil.example", .tlsClientHello)]) == (5, .note))
        #expect(scored([Fixture.name("evil.example", .dnsAnswer)]) == (5, .note))
    }

    @Test func `signals code and decode as themselves`() throws {
        let bare = Case.signals(Fixture.at(Case.elsewhere))
        let all = [Self.everything, bare, Case.signals(Fixture.named("code.example"))]
        #expect(try Coding.throughJSON(all) == all)
        #expect(try Coding.throughPropertyList(all) == all)
        #expect(try Coding.throughJSON([Case.quiet, Case.nothingKnown]) == [Case.quiet, Case.nothingKnown])
    }

    @Test func `a score of 2 or less passes, 3 to 5 is noted, 6 or more is held, and none stops`() throws {
        #expect((-2 ... 8).map(PolicySettings.standard.verdict(forScore:))
            == [.pass, .pass, .pass, .pass, .pass, .note, .note, .note, .hold, .hold, .hold])
        #expect(PolicySettings.standard.verdict(forScore: SignalKind.highestScore) == .hold)
        // The thresholds come from the settings; where they are equal nothing is noted.
        let equal = try PolicySettingsTests.settings(noteFrom: 4, holdFrom: 4)
        #expect((3 ... 4).map(equal.verdict(forScore:)) == [.pass, .hold])
        let widest = try PolicySettingsTests.settings(noteFrom: 1, holdFrom: 22)
        #expect([0, 1, 21, 22].map(widest.verdict(forScore:)) == [.pass, .note, .note, .hold])
    }
}
