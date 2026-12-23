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
            "sentBytes": ["known": 0], "isAway": false,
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

    /// An upload of the bytes that were sent: the two always agree (`FlowSignals.init(from:)`).
    static func sent(_ bytes: UInt64, overUsual: Bool, overSize: Bool) -> [String: Any] {
        ["sentBytes": ["known": bytes], "upload": upload(bytes, overUsual: overUsual, overSize: overSize)]
    }

    /// Everything the evaluator can see before M5 that adds to the score or says who made the connection. What lowers
    /// it is never there with a destination nobody recognizes.
    static var everything: [String: Any] {
        [
            "autonomy": "bot", "newForActor": "new", "newForMac": "new", "movesDataOut": true, "bareAddress": "noName",
            "unrecognized": "noService", "unusualPort": 8787, "localDevices": 14, "isAway": true,
        ].merging(sent(1_200_000, overUsual: true, overSize: false)) { $1 }
    }

    /// The kinds of `everything`.
    static let everyKind = SignalKind.allCases.filter { $0 != .sensitiveRead && $0 != .lowersScore }

    /// Everything but one kind: what makes that signal, and what it is where the signal is not there.
    static func everything(but kind: SignalKind) throws -> [String: Any] {
        let absent: [SignalKind: (key: String, value: Any?)] = [
            .autonomousActor: ("autonomy", nil), .newForActor: ("newForActor", "notKnown"),
            .newForMac: ("newForMac", "notNew"), .movesDataOut: ("movesDataOut", false),
            .bareAddress: ("bareAddress", nil), .notRecognized: ("unrecognized", nil),
            .largeUpload: ("upload", nil), .unusualPort: ("unusualPort", nil),
            .manyLocalDevices: ("localDevices", nil), .away: ("isAway", false),
        ]
        let change = try #require(absent[kind])
        var values = everything
        values[change.key] = change.value
        // Compared with the usual, an upload needs a destination said to be new, which the evaluator always gives.
        if kind == .newForActor {
            values.merge(sent(12_000_000, overUsual: false, overSize: true)) { $1 }
        }
        return values
    }

    @Test func `every signal the evaluator gives is one signal of its kind, with the policy's points`() throws {
        let signals = try Self.flowSignals(Self.everything)
        let given = try DecisionSignal.signals(signals)
        #expect(given.map(\.kind) == signals.kinds)
        #expect(given.map(\.kind) == Self.everyKind)
        #expect(given.map(\.fact) == [
            .autonomousActor(.bot), .newForActor(historyComplete: true), .newForMac(historyComplete: true),
            .movesDataOut, .bareAddress, .notRecognized, .upload(1_200_000, .moreThanKnownUsual, .new),
            .unusualPort(8787), .manyLocalDevices(14), .away,
        ])
        let lowering = try DecisionSignal.signals(Self.flowSignals(["lowering": "codeHosting"]))
        #expect(lowering.map(\.fact) == [.lowersScore(.codeHosting)])
        for signal in given + lowering {
            #expect(signal.strength == signal.kind.strength, "\(signal.kind)")
            #expect(try signal == DecisionSignal(signal.fact, points: signal.kind.points), "\(signal.kind)")
        }
    }

    @Test func `a signal that was not there is not given`() throws {
        #expect(try Self.facts([:]) == [])
        // What the evaluator could not tell is no signal either.
        #expect(try Self.facts(["newForActor": "notKnown", "newForMac": "notKnown"]) == [])
        for kind in Self.everyKind {
            let kinds = try DecisionSignal.signals(Self.flowSignals(Self.everything(but: kind))).map(\.kind)
            #expect(kinds == Self.everyKind.filter { $0 != kind }, "\(kind)")
        }
    }

    @Test func `a history that is not whole is said once, and nothing then claims a whole one`() throws {
        var values = Self.everything
        values["historyIsWhole"] = false
        let signals = try Self.flowSignals(values)
        #expect(DecisionFacts.History(signals) == .notWhole)
        #expect(try DecisionFacts.History(Self.flowSignals(Self.everything)) == .whole)
        let facts = try DecisionSignal.signals(signals).map(\.fact)
        #expect(facts.contains(.newForActor(historyComplete: false)))
        #expect(facts.contains(.newForMac(historyComplete: false)))
        #expect(facts.contains(.upload(1_200_000, .moreThanKnownUsual, .mayBeNew)))
        // The two agree, so a decision can be made from them.
        _ = try DecisionFacts(
            verdict: .hold,
            reason: .scored,
            isConfirmed: true,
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
        let bytes: UInt64 = overSize ? 12_000_000 : 1_200_000
        let upload = Self.sent(bytes, overUsual: overUsual, overSize: overSize)
        let facts = try Self.facts(upload.merging(["newForActor": newness]) { $1 })
        #expect(facts.last == .upload(bytes, comparison, destination, overSizeLimit: overSize))
    }

    @Test func `an address whose only names are claimed is never said to have no name`() throws {
        #expect(try Self.facts(["bareAddress": "noName"]) == [.bareAddress])
        #expect(try Self.facts(["bareAddress": "onlyClaimedNames"]) == [.onlyClaimedName])
    }

    @Test func `a destination Sight names a service for is never said to be one it doesn't recognize`() throws {
        #expect(try Self.facts(["unrecognized": "noService"]) == [.notRecognized])
        #expect(try Self.facts(["unrecognized": "ownerNotCertain"]) == [.ownerNotCertain])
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
            try DecisionSignal.signals(Self.flowSignals(
                Self.sent(UInt64(Int64.max) + 1, overUsual: false, overSize: true)
            ))
        }
    }
}
