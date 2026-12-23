// SPDX-License-Identifier: Apache-2.0

import SightCore
@testable import SightExplain
import SightPolicy
import Testing

/// What a decision refuses beyond the pairs of reasons and verdicts (`ReasonVerdictTests`): parts that would make a
/// sentence read as false.
struct DecisionFactsRefusalTests {
    // MARK: Signals

    @Test func `two signals of one kind are refused, whatever they carry`() throws {
        let away = try DecisionSignal(.away, points: 1)
        #expect(throws: DecisionRefusal.signalGivenTwice) { try DecisionFactsTests.facts(signals: [away, away]) }
        let ports = try [DecisionSignal(.unusualPort(8787), points: 1), DecisionSignal(.unusualPort(9000), points: 1)]
        #expect(throws: DecisionRefusal.signalGivenTwice) { try DecisionFactsTests.facts(signals: ports) }
        let uploads = try [
            DecisionSignal(.upload(1_200_000, .moreThanKnownUsual, .new), points: 3),
            DecisionSignal(.upload(12_000_000, .notCompared, .new, overSizeLimit: true), points: 3),
        ]
        #expect(throws: DecisionRefusal.signalGivenTwice) { try DecisionFactsTests.facts(signals: uploads) }
    }

    @Test func `one signal of each kind is accepted`() throws {
        let all = try DecisionSignal.Kind.allCases.map { kind in
            // An agent made it: the sample is an agent's, and the actor of the decision is the same.
            try DecisionSignalTests.sample(kind)
        }
        #expect(throws: Never.self) { try DecisionFactsTests.facts(signals: all) }
    }

    @Test(arguments: [Subject.Kind.bot, .app, .system, .possibleAgent, .program, .notKnown])
    func `a signal that an agent made is refused for any other actor`(_ actor: Subject.Kind) throws {
        let signal = try DecisionSignal(.autonomousActor(.agent), points: 2)
        #expect(throws: DecisionRefusal.signalDisagreesWithActor) {
            try DecisionFactsTests.facts(actor: actor, signals: [signal])
        }
    }

    @Test(arguments: [Subject.Kind.agent, .app, .system, .possibleAgent, .program, .notKnown])
    func `a signal that a bot made is refused for any other actor`(_ actor: Subject.Kind) throws {
        let signal = try DecisionSignal(.autonomousActor(.bot), points: 2)
        #expect(throws: DecisionRefusal.signalDisagreesWithActor) {
            try DecisionFactsTests.facts(actor: actor, signals: [signal])
        }
    }

    @Test func `a signal that says who made it is accepted for that actor`() throws {
        let agent = try DecisionSignal(.autonomousActor(.agent), points: 2)
        let bot = try DecisionSignal(.autonomousActor(.bot), points: 2)
        #expect(throws: Never.self) { try DecisionFactsTests.facts(actor: .agent, signals: [agent]) }
        #expect(throws: Never.self) { try DecisionFactsTests.facts(actor: .bot, signals: [bot]) }
    }

    // MARK: How whole the history is, stated once

    /// The history is stated by the facts and again by the signals that read it. A decision whose history is not whole
    /// cannot carry a signal that says its history is whole, or its destination new: the detail would say "New for
    /// this agent" and "to a new service" for it.
    static func wholeClaims() throws -> [DecisionSignal] {
        try [
            DecisionSignal(.newForActor(historyComplete: true), points: 2),
            DecisionSignal(.newForMac(historyComplete: true), points: 1),
            DecisionSignal(.upload(1_200_000, .moreThanKnownUsual, .new), points: 3),
            DecisionSignal(.upload(12_000_000, .notCompared, .new, overSizeLimit: true), points: 3),
            DecisionSignal(.upload(1_200_000, .notCompared, .new), points: 3),
        ]
    }

    static func cutClaims() throws -> [DecisionSignal] {
        try [
            DecisionSignal(.newForActor(historyComplete: false), points: 2),
            DecisionSignal(.newForMac(historyComplete: false), points: 1),
            DecisionSignal(.upload(1_200_000, .moreThanKnownUsual, .mayBeNew), points: 3),
            DecisionSignal(.upload(12_000_000, .notCompared, .notSaid, overSizeLimit: true), points: 3),
        ]
    }

    @Test func `a history not whole refuses each signal that says its history is whole or its destination new`()
        throws
    {
        for signal in try Self.wholeClaims() {
            #expect(throws: DecisionRefusal.signalClaimsWholeHistory) {
                try DecisionFactsTests.facts(history: .notWhole, signals: [signal])
            }
        }
    }

    @Test func `a history not whole accepts the signals that claim no more than it holds`() throws {
        for signal in try Self.cutClaims() {
            #expect(throws: Never.self) { try DecisionFactsTests.facts(history: .notWhole, signals: [signal]) }
        }
        let others = try DecisionSignal.Kind.allCases.compactMap { kind -> DecisionSignal? in
            switch kind {
            case .newForActor, .newForMac, .largeUpload: nil
            default: try DecisionSignalTests.sample(kind)
            }
        }
        #expect(throws: Never.self) { try DecisionFactsTests.facts(history: .notWhole, signals: others) }
    }

    @Test func `a whole history accepts both, since a signal may claim less than the history holds`() throws {
        for signal in try Self.wholeClaims() + Self.cutClaims() {
            #expect(throws: Never.self) { try DecisionFactsTests.facts(history: .whole, signals: [signal]) }
        }
    }

    // MARK: A pause

    /// `Policy.Paused.actors` holds an `ActorRef`, which may be an app by its signature or the system, and
    /// policy-engine §2 step 1 and SCP-9 stop one actor's network: a pause of any kind of actor is a real decision.
    @Test(arguments: Subject.Kind.allCases)
    func `an actor of any kind can be the one that is paused, and any is paused with all agents`(
        _ actor: Subject.Kind
    ) {
        #expect(throws: Never.self) { try DecisionFactsTests.facts(reason: .pausedActor, actor: actor) }
        #expect(throws: Never.self) { try DecisionFactsTests.facts(reason: .pausedAllAgents, actor: actor) }
    }

    // MARK: A rule or an entry that only may cover it

    /// `MatchUse`: one that would pass counts only where it is certain, and nothing but a rule or a list's entry can
    /// be one that only may cover the connection. "It's within its scope." would be false beside it.
    @Test(arguments: ReasonCode.allCases)
    func `only a rule or an entry that lets nothing through can be one that may cover it`(_ reason: ReasonCode) {
        for verdict in reason.possibleVerdicts {
            let setting = OnNew.allCases.first { DecisionFacts.floor(of: $0).contains(verdict) }
            let make = {
                try DecisionFactsTests.facts(
                    verdict: verdict,
                    reason: reason,
                    isConfirmed: false,
                    onNew: reason == .onNewFloor ? setting : nil
                )
            }
            if [.rule, .alwaysAsk, .never, .outerSession].contains(reason), verdict != .pass {
                #expect(throws: Never.self, "\(verdict)") { try make() }
            } else {
                #expect(throws: DecisionRefusal.nothingToConfirm, "\(verdict)") { try make() }
            }
        }
    }

    // MARK: The scope's setting for something new

    @Test func `the floor of a scope's setting needs the setting`() {
        #expect(throws: DecisionRefusal.onNewFloorWithoutSetting) {
            try DecisionFactsTests.facts(verdict: .hold, reason: .onNewFloor, onNew: nil)
        }
    }

    /// `OnNew` and policy-engine §2, step 6: the setting "can raise the floor to Hold or Stop", `note` notes what is
    /// new for the actor, and `scored` is "at least Note", so the score's own Hold can stand beside it.
    @Test(arguments: [
        (OnNew.note, Verdict.note, true), (.note, .hold, false), (.note, .stop, false),
        (.scored, .note, true), (.scored, .hold, true), (.scored, .stop, false),
        (.hold, .note, false), (.hold, .hold, true), (.hold, .stop, false),
        (.stop, .note, false), (.stop, .hold, false), (.stop, .stop, true),
    ])
    func `a setting and a verdict that cannot go together are refused`(
        _ setting: OnNew,
        _ verdict: Verdict,
        _ goes: Bool
    ) {
        if goes {
            #expect(throws: Never.self) {
                try DecisionFactsTests.facts(verdict: verdict, reason: .onNewFloor, onNew: setting)
            }
        } else {
            #expect(throws: DecisionRefusal.settingDisagreesWithVerdict) {
                try DecisionFactsTests.facts(verdict: verdict, reason: .onNewFloor, onNew: setting)
            }
        }
    }

    @Test func `a setting given with another reason is read by none, and is accepted`() {
        #expect(throws: Never.self) { try DecisionFactsTests.facts(verdict: .pass, reason: .inScope, onNew: .stop) }
        #expect(throws: Never.self) { try DecisionFactsTests.facts(verdict: .hold, reason: .scored, onNew: .scored) }
    }
}
