// SPDX-License-Identifier: Apache-2.0

import SightPolicy

/// The evaluator's signals as the sentences take them.
public extension DecisionSignal {
    /// Every signal the evaluator gives, in policy-engine §4's order, each with the points the policy gives its kind.
    /// It refuses only a value no sentence can say (`DecisionRefusal`), such as an amount the formatter cannot write.
    static func signals(_ signals: FlowSignals) throws(DecisionRefusal) -> [DecisionSignal] {
        var all: [DecisionSignal] = []
        for kind in SignalKind.allCases {
            if let fact = Fact(kind, in: signals) {
                try all.append(DecisionSignal(fact, points: kind.points))
            }
        }
        return all
    }
}

public extension DecisionFacts.History {
    /// How whole the history was that the evaluator's signals rest on.
    init(_ signals: FlowSignals) {
        self = signals.historyIsWhole ? .whole : .notWhole
    }
}

private extension DecisionSignal.Fact {
    /// What the evaluator noticed of one kind, or `nil` if that signal was not there. A kind added later fails to
    /// compile here until its fact is given.
    init?(_ kind: SignalKind, in signals: FlowSignals) { // swiftlint:disable:this cyclomatic_complexity
        guard signals.has(kind) else { return nil }
        let fact: DecisionSignal.Fact? = switch kind {
        case .autonomousActor: signals.autonomy.map(DecisionSignal.Fact.autonomousActor)
        case .newForActor: .newForActor(historyComplete: signals.historyIsWhole)
        case .newForMac: .newForMac(historyComplete: signals.historyIsWhole)
        case .movesDataOut: .movesDataOut
        case .bareAddress: signals.bareAddress.map { $0 == .noName ? .bareAddress : .onlyClaimedName }
        case .notRecognized: signals.unrecognized.map { $0 == .noService ? .notRecognized : .ownerNotCertain }
        case .largeUpload: signals.upload.map { .upload($0, in: signals) }
        // The evaluator sees no file read before M5, so it never gives one, and what was read is not its to say.
        case .sensitiveRead: nil
        case .unusualPort: signals.unusualPort.map(DecisionSignal.Fact.unusualPort)
        case .manyLocalDevices: signals.localDevices.map(DecisionSignal.Fact.manyLocalDevices)
        case .away: .away
        case .lowersScore: signals.lowering.map(DecisionSignal.Fact.lowersScore)
        }
        guard let fact else { return nil }
        self = fact
    }

    /// An upload is compared with the usual only where that is known and exceeded, and its destination is called new
    /// only where the evaluator found it new for the actor, by a history that is whole.
    static func upload(_ upload: LargeUpload, in signals: FlowSignals) -> DecisionSignal.Fact {
        let destination: DecisionSignal.DestinationNewness = switch (signals.newForActor, signals.historyIsWhole) {
        case (.new, true): .new
        case (.new, false): .mayBeNew
        case (.notNew, _), (.notKnown, _): .notSaid
        }
        return .upload(
            upload.bytes,
            upload.isOverKnownUsual ? .moreThanKnownUsual : .notCompared,
            destination,
            overSizeLimit: upload.isOverSizeLimit
        )
    }
}
