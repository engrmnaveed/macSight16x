// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightExplain
import SightPolicy
import Testing

/// The evaluator's signals as the sentences take them: each one there gives one signal of its kind, with the policy's
/// points, and says no more than the evaluator found.
struct DecisionSignalEvaluatorTests {
    /// The evaluator's signals from their coded form, which is public: only the evaluator makes them.
    static func flowSignals(_ values: [String: Any] = [:]) throws -> FlowSignals {
        var coded: [String: Any] = [
            "newForActor": "notNew", "newForMac": "notNew", "historyIsWhole": true, "movesDataOut": false,
            "isNotRecognized": false, "sentBytes": ["known": 0], "isAway": false,
        ]
        coded.merge(values) { $1 }
        return try JSONDecoder().decode(FlowSignals.self, from: JSONSerialization.data(withJSONObject: coded))
    }

    static func upload(_ bytes: UInt64, overUsual: Bool, overSize: Bool) -> [String: Any] {
        ["bytes": bytes, "isOverKnownUsual": overUsual, "isOverSizeLimit": overSize]
    }

    static func facts(_ values: [String: Any]) throws -> [DecisionSignal.Fact] {
        try DecisionSignal.signals(flowSignals(values)).map(\.fact)
    }

    /// Everything the evaluator can see before M5.
    static var everything: [String: Any] {
        [
            "autonomy": "bot", "newForActor": "new", "newForMac": "new", "movesDataOut": true, "bareAddress": "noName",
            "isNotRecognized": true, "upload": upload(1_200_000, overUsual: true, overSize: false),
            "unusualPort": 8787, "localDevices": 14, "isAway": true, "lowering": "codeHosting",
        ]
    }

    /// Everything but one kind: what makes that signal, and what it is where the signal is not there.
    static func everything(but kind: SignalKind) throws -> [String: Any] {
        let absent: [SignalKind: (key: String, value: Any?)] = [
            .autonomousActor: ("autonomy", nil), .newForActor: ("newForActor", "notKnown"),
            .newForMac: ("newForMac", "notNew"), .movesDataOut: ("movesDataOut", false),
            .bareAddress: ("bareAddress", nil), .notRecognized: ("isNotRecognized", false),
            .largeUpload: ("upload", nil), .unusualPort: ("unusualPort", nil),
            .manyLocalDevices: ("localDevices", nil), .away: ("isAway", false), .lowersScore: ("lowering", nil),
        ]
        let change = try #require(absent[kind])
        var values = everything
        values[change.key] = change.value
        // Compared with the usual, an upload needs a destination said to be new, which the evaluator always gives.
        if kind == .newForActor {
            values["upload"] = upload(12_000_000, overUsual: false, overSize: true)
        }
        return values
    }

    @Test func `every signal the evaluator gives is one signal of its kind, with the policy's points`() throws {
        let signals = try Self.flowSignals(Self.everything)
        let given = try DecisionSignal.signals(signals)
        #expect(given.map(\.kind) == signals.kinds)
        #expect(Set(given.map(\.kind)) == Set(SignalKind.allCases).subtracting([.sensitiveRead]))
        #expect(given.map(\.fact) == [
            .autonomousActor(.bot), .newForActor(historyComplete: true), .newForMac(historyComplete: true),
            .movesDataOut, .bareAddress, .notRecognized, .upload(1_200_000, .moreThanKnownUsual, .new),
            .unusualPort(8787), .manyLocalDevices(14), .away, .lowersScore(.codeHosting),
        ])
        for signal in given {
            #expect(signal.strength == signal.kind.strength, "\(signal.kind)")
            #expect(try signal == DecisionSignal(signal.fact, points: signal.kind.points), "\(signal.kind)")
        }
    }

    @Test func `a signal that was not there is not given`() throws {
        #expect(try Self.facts([:]) == [])
        // What the evaluator could not tell is no signal either.
        #expect(try Self.facts(["newForActor": "notKnown", "newForMac": "notKnown"]) == [])
        for kind in SignalKind.allCases where kind != .sensitiveRead {
            let kinds = try DecisionSignal.signals(Self.flowSignals(Self.everything(but: kind))).map(\.kind)
            #expect(kinds == SignalKind.allCases.filter { $0 != kind && $0 != .sensitiveRead }, "\(kind)")
        }
    }

    @Test func `a history cut to fit is said once, and nothing then claims a whole one`() throws {
        var values = Self.everything
        values["historyIsWhole"] = false
        let signals = try Self.flowSignals(values)
        #expect(DecisionFacts.History(signals) == .cutToFit)
        #expect(try DecisionFacts.History(Self.flowSignals(Self.everything)) == .whole)
        let facts = try DecisionSignal.signals(signals).map(\.fact)
        #expect(facts.contains(.newForActor(historyComplete: false)))
        #expect(facts.contains(.newForMac(historyComplete: false)))
        #expect(facts.contains(.upload(1_200_000, .moreThanKnownUsual, .notInKeptHistory)))
        // The two agree, so a decision can be made from them.
        _ = try DecisionFacts(
            verdict: .hold,
            reason: .scored,
            outer: nil,
            actor: .bot,
            onNew: nil,
            history: DecisionFacts.History(signals),
            signals: DecisionSignal.signals(signals),
            hold: nil,
            canEnforce: .known(true)
        )
    }

    @Test(arguments: [
        ("new", true, false, DecisionSignal.UploadComparison.moreThanKnownUsual, DecisionSignal.DestinationNewness.new),
        ("new", true, true, .moreThanKnownUsual, .new), ("new", false, true, .notCompared, .new),
        ("new", false, false, .notCompared, .new), ("notNew", false, true, .notCompared, .notSaid),
        ("notKnown", false, true, .notCompared, .notSaid),
    ])
    func `an upload says what the evaluator compared it with, and whether it went somewhere new`(
        _ newness: String,
        _ overUsual: Bool,
        _ overSize: Bool,
        _ comparison: DecisionSignal.UploadComparison,
        _ destination: DecisionSignal.DestinationNewness
    ) throws {
        let facts = try Self.facts([
            "newForActor": newness, "upload": Self.upload(12_000_000, overUsual: overUsual, overSize: overSize),
        ])
        #expect(facts.last == .upload(12_000_000, comparison, destination, overSizeLimit: overSize))
    }

    @Test func `an address whose only names are claimed is never said to have no name`() throws {
        #expect(try Self.facts(["bareAddress": "noName"]) == [.bareAddress])
        #expect(try Self.facts(["bareAddress": "onlyClaimedNames"]) == [.onlyClaimedName])
    }

    @Test func `each lowering category and each kind of autonomy is given as it is`() throws {
        for category in LoweringCategory.allCases {
            #expect(try Self.facts(["lowering": category.rawValue]) == [.lowersScore(category)])
        }
        for kind in FlowActor.AgentKind.allCases {
            #expect(try Self.facts(["autonomy": kind.rawValue]) == [.autonomousActor(kind)])
        }
    }

    @Test func `an amount no sentence can write is refused, not changed`() {
        #expect(throws: DecisionRefusal.amountTooLargeToShow) {
            try DecisionSignal.signals(Self.flowSignals([
                "upload": Self.upload(UInt64(Int64.max) + 1, overUsual: false, overSize: true),
            ]))
        }
    }
}
