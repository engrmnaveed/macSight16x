// SPDX-License-Identifier: Apache-2.0

import SightCore

public extension Sentence {
    /// What was noticed about a connection, as the short line a list of reasons shows (policy-engine §4; C1's "Why it
    /// was held", B10's Decision section): "12 seconds earlier it read your AWS credentials file", with no final stop.
    ///
    /// Every signal has its words: a test fails for one that has none. Those of the copy guide's sample hold (§8) and
    /// policy-engine §4's table are theirs, character for character; the rest are proposals
    /// (`docs/engineering/views.md` §12.9).
    ///
    /// - `actor` is what the connection's actor is, for the words that name its kind ("New for this agent").
    /// - A signal holds no name, so none has a span: the host, the program and the project stand in the connection's
    ///   own line, and what an actor read is named by its kind, never by a file's name or a path (hard rule 5).
    /// - Numbers come only from the formatter, and a port as its digits, never grouped: "Unusual port (8787)".
    static func signal(_ signal: DecisionSignal, actor: Subject.Kind, context: SentenceContext) -> Sentence {
        Sentence(body: signalBody(signal.fact, actor: actor, formatter: context.formatter))
    }
}

// swiftlint:disable cyclomatic_complexity
/// The words of a signal, with no final stop.
func signalBody(_ fact: DecisionSignal.Fact, actor: Subject.Kind, formatter: SightFormatter) -> String {
    let noun = NounKey.words(for: actor)
    switch fact {
    case let .autonomousActor(autonomy):
        return autonomy == .agent ? SignalKey.agentMadeIt.text() : SignalKey.botMadeIt.text()
    case let .newForActor(historyComplete):
        return (historyComplete ? SignalKey.newForActor : SignalKey.mayBeNewForActor).text(noun)
    case let .newForMac(historyComplete):
        return (historyComplete ? SignalKey.newForMac : SignalKey.mayBeNewForMac).text()
    case .movesDataOut:
        return SignalKey.movesDataOut.text()
    case .bareAddress:
        return SignalKey.bareAddress.text()
    case .onlyClaimedName:
        return SignalKey.onlyClaimedName.text()
    case .notRecognized:
        return SignalKey.notRecognized.text()
    case .ownerNotCertain:
        return SignalKey.ownerNotCertain.text()
    case let .upload(bytes, comparison, destination, overSizeLimit):
        // `DecisionSignal.init` refused an amount past `Int64.max`, so this never clamps.
        let amount = formatter.byteSize(Int64(clamping: bytes))
        return SignalKey.upload(comparison, destination, overSizeLimit: overSizeLimit).text(amount, noun)
    case let .sensitiveRead(thing, before):
        return readWords(thing, before: before, formatter: formatter)
    case let .unusualPort(port):
        return SignalKey.unusualPort.text(String(port))
    case let .manyLocalDevices(count):
        return Plural.key(for: count, one: SignalKey.oneDevice, other: .manyDevices).text(formatter.count(count))
    case .away:
        return SignalKey.away.text()
    case let .lowersScore(category):
        return SignalKey.lowering(category).text()
    }
}

// swiftlint:enable cyclomatic_complexity

/// What was read, and how long before: "12 seconds earlier it read your AWS credentials file". Under a second is never
/// "0 seconds" (copy guide §7).
private func readWords(_ thing: SensitiveThing, before: Duration, formatter: SightFormatter) -> String {
    let phrase = SensitivePhrase(thing).text()
    guard before >= .seconds(1) else { return SignalKey.readJustBefore.text(phrase) }
    return SignalKey.readEarlier.text(formatter.duration(before), phrase)
}

extension SignalKey {
    /// The words for an upload, by what it was compared with, how new its destination is said to be and whether it is
    /// over the size limit: the comparison with "usually" only where the usual is known and exceeded, "a new service"
    /// only with a whole history, "a service that may be new to it" where it is not whole, and nothing of the
    /// destination where it is not said to be new.
    static func upload(
        _ comparison: DecisionSignal.UploadComparison,
        _ destination: DecisionSignal.DestinationNewness,
        overSizeLimit: Bool
    ) -> SignalKey {
        switch (comparison, destination, overSizeLimit) {
        case (.moreThanKnownUsual, .new, _): .uploadMoreThanUsual
        case (.moreThanKnownUsual, _, _): .uploadMoreThanUsualUnseen
        case (.notCompared, .new, true): .uploadLarge
        case (.notCompared, .mayBeNew, true): .uploadLargeUnseen
        case (.notCompared, .notSaid, true): .uploadLargeAnywhere
        case (.notCompared, .new, false): .uploadToNew
        case (.notCompared, _, false): .uploadToUnseen
        }
    }

    /// The words for a category that lowers the score.
    static func lowering(_ category: DecisionSignal.Lowering) -> SignalKey {
        switch category {
        case .modelProvider: .lowersModelProvider
        case .codeHosting: .lowersCodeHosting
        case .packageRegistry: .lowersPackageRegistry
        }
    }
}
