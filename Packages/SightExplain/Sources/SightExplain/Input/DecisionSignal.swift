// SPDX-License-Identifier: Apache-2.0

/// One signal of policy-engine §4's table as the sentences take it: what was noticed about a connection, and how many
/// points it adds to what Sight makes of it.
///
/// The evaluator (M3-02) works out the signals and their points; this is the part of them the words need. A signal that
/// cannot be evaluated contributes nothing and is never given here, so no signal holds a value that is not known
/// (policy-engine §4, "Never guess"). The points are internal, as the policy keeps them: people see a signal's sentence
/// and its strength as a word (`Strength`, decisions #6 b and #50 f), never a number. A signal's role comes from its
/// kind, and its points must agree with it, or `init` refuses (`DecisionRefusal`).
///
/// It is not `Codable`: it is made again from the evaluator's own records. Printing it gives a placeholder, so that a
/// log line or a failed test never shows the points.
public struct DecisionSignal: Sendable, Equatable {
    /// The row of the table it is, one case for each: the key a test reads every sentence by.
    public enum Kind: Sendable, Hashable, CaseIterable {
        /// "Actor is an agent or bot": context, not shown alone.
        case autonomousActor
        /// "Destination is new for this actor".
        case newForActor
        /// "Destination is new for this Mac".
        case newForMac
        /// "Destination category: file drop, paste site, tunnel, dynamic DNS".
        case movesDataOut
        /// "Destination is a bare address with no name".
        case bareAddress
        /// "Destination unrecognized".
        case notRecognized
        /// "Upload larger than five times this actor's usual to a new destination, or over 10 MB".
        case largeUpload
        /// "Sensitive file read by the same session in the last two minutes".
        case sensitiveRead
        /// "Non-standard port".
        case unusualPort
        /// "Many hosts on the local network within a minute".
        case manyLocalDevices
        /// "Nobody at the Mac".
        case away
        /// "Destination category is model provider, code hosting or package registry": it reduces the score.
        case lowersScore

        /// What the signal does among the others.
        public var role: Role {
            switch self {
            case .autonomousActor: .context
            case .lowersScore: .lowers
            case .newForActor, .newForMac, .movesDataOut, .bareAddress, .notRecognized, .largeUpload, .sensitiveRead,
                 .unusualPort, .manyLocalDevices, .away:
                .adds
            }
        }
    }

    /// What a signal does among the others.
    public enum Role: Sendable, Hashable, CaseIterable {
        /// It adds points, and is one of the reasons a connection is held or noted, with a strength.
        case adds
        /// It is context and is "not shown alone" (policy-engine §4): it adds points, and no strength is said of it.
        case context
        /// It lowers the score, so it is no reason to hold anything.
        case lowers
    }

    /// How strong a signal that adds is, as a word: Strong is 4 points or more, Medium 2 or 3, Light 1 (decision #50).
    public enum Strength: Sendable, Hashable, CaseIterable, Comparable {
        /// A signal of 1 point.
        case light
        /// A signal of 2 or 3 points.
        case medium
        /// A signal of 4 points or more.
        case strong

        /// The strength of a signal of this many points, or `nil` for one that adds nothing.
        public init?(points: Int) {
            switch points {
            case ...0: return nil
            case 1: self = .light
            case 2, 3: self = .medium
            default: self = .strong
            }
        }

        /// The word, "Strong", "Medium" or "Light" (copy guide §5).
        public var word: String {
            StrengthKey(self).text()
        }
    }

    /// What kind of actor made the connection, where the table says "agent or bot".
    public enum Autonomy: Sendable, Hashable, CaseIterable {
        /// An agent made it.
        case agent
        /// A bot made it.
        case bot
    }

    /// The categories that lower the score (policy-engine §4).
    public enum Lowering: Sendable, Hashable, CaseIterable {
        /// A model provider.
        case modelProvider
        /// Code hosting.
        case codeHosting
        /// A package registry.
        case packageRegistry
    }

    /// Whether an upload was compared with what the actor usually sends, and found more than five times it.
    public enum UploadComparison: Sendable, Hashable, CaseIterable {
        /// The usual is known, and the upload is more than five times it: it is more than the actor usually sends.
        case moreThanKnownUsual
        /// No comparison is said: the usual is not known (policy-engine §8.2: an actor with none "counts as usually
        /// uploading nothing", which any upload exceeds), or only the size limit was met.
        case notCompared
    }

    /// What is said of how new the destination of an upload is, which rests on the history Sight keeps.
    public enum DestinationNewness: Sendable, Hashable, CaseIterable {
        /// It is new, by a history that was kept whole: "a new service".
        case new
        /// It is not in the history Sight keeps, which was cut to fit (policy-engine §8.2, header bit 2): "a service
        /// Sight hasn't seen it use", never "new".
        case notInKeptHistory
        /// The evaluator did not say it is new, so nothing is said of the destination.
        case notSaid
    }

    /// What was noticed, with the values its sentence says.
    public enum Fact: Sendable, Equatable {
        /// An agent or a bot made the connection.
        case autonomousActor(Autonomy)
        /// The actor has not contacted the destination before, as far as the history Sight keeps shows. With
        /// `historyComplete` false the history was cut to fit (policy-engine §8.2), and the words claim no more than
        /// that.
        case newForActor(historyComplete: Bool)
        /// No app on this Mac has contacted it before, with `historyComplete` as for `newForActor`.
        case newForMac(historyComplete: Bool)
        /// The destination is a kind of service often used to move data out.
        case movesDataOut
        /// The destination is an address with no name.
        case bareAddress
        /// Sight does not recognize the destination.
        case notRecognized
        /// An upload of this many bytes, with what it was compared with (`UploadComparison`), whether it is over the
        /// size limit, which applies to any destination (policy-engine §4: "or over 10 MB"; §8.2 calls it "its 10 MB
        /// part"), and what is said of how new its destination is (`DestinationNewness`).
        case upload(UInt64, UploadComparison, DestinationNewness, overSizeLimit: Bool = false)
        /// The session read this kind of thing this long before the connection.
        case sensitiveRead(SensitiveThing, before: Duration)
        /// The port is not a standard one.
        case unusualPort(UInt16)
        /// The actor contacted this many devices on the local network within a minute.
        case manyLocalDevices(Int)
        /// Nobody was at the Mac.
        case away
        /// The destination is in a category that lowers the score.
        case lowersScore(Lowering)

        /// Which row of the table it is.
        public var kind: Kind {
            switch self {
            case .autonomousActor: .autonomousActor
            case .newForActor: .newForActor
            case .newForMac: .newForMac
            case .movesDataOut: .movesDataOut
            case .bareAddress: .bareAddress
            case .notRecognized: .notRecognized
            case .upload: .largeUpload
            case .sensitiveRead: .sensitiveRead
            case .unusualPort: .unusualPort
            case .manyLocalDevices: .manyLocalDevices
            case .away: .away
            case .lowersScore: .lowersScore
            }
        }
    }

    /// What was noticed.
    public let fact: Fact

    /// The points the evaluator gave it: positive for a signal that adds or gives context, negative for one that lowers
    /// the score. Internal: no sentence and no value a view draws carries a number.
    let points: Int

    /// Which row of the table it is.
    public var kind: Kind {
        fact.kind
    }

    /// What it does among the others.
    public var role: Role {
        kind.role
    }

    /// Its strength as a word, for a signal that adds; `nil` for context and for a signal that lowers the score.
    public var strength: Strength? {
        role == .adds ? Strength(points: points) : nil
    }

    /// Makes a signal, or refuses a fact and points that contradict each other or hold a value no sentence can say.
    public init(_ fact: Fact, points: Int) throws(DecisionRefusal) {
        switch fact.kind.role {
        case .adds, .context:
            guard points > 0 else { throw .pointsDisagreeWithKind }
        case .lowers:
            guard points < 0 else { throw .pointsDisagreeWithKind }
        }
        try Self.checkValues(of: fact)
        self.fact = fact
        self.points = points
    }

    /// The time before a connection that a sensitive read counts as a signal: "in the last two minutes" (policy-engine
    /// §4).
    public static let readWindow = Duration.seconds(120)

    /// Refuses a value no sentence can say: an upload of nothing or past the formatter, one that meets no limit; a time
    /// below zero or before the window; a port of zero; no device.
    private static func checkValues(of fact: Fact) throws(DecisionRefusal) {
        switch fact {
        case let .upload(bytes, comparison, destination, overSizeLimit):
            try checkUpload(bytes, comparison, destination, overSizeLimit: overSizeLimit)
        case let .sensitiveRead(_, before):
            guard before >= .zero else { throw .durationNegative }
            guard before <= readWindow else { throw .readBeforeTheWindow }
        case let .unusualPort(port):
            guard port != 0 else { throw .portNotValid }
        case let .manyLocalDevices(count):
            guard count >= 1 else { throw .countNotPositive }
        case .autonomousActor, .newForActor, .newForMac, .movesDataOut, .bareAddress, .notRecognized, .away,
             .lowersScore:
            break
        }
    }

    /// An upload is some bytes the formatter can write. Compared with the usual, it went to a destination said to be
    /// new (§4: "to a new destination"); under the size limit and not compared, it must still have gone to one.
    private static func checkUpload(
        _ bytes: UInt64,
        _ comparison: UploadComparison,
        _ destination: DestinationNewness,
        overSizeLimit: Bool
    ) throws(DecisionRefusal) {
        guard bytes > 0 else { throw .uploadIsEmpty }
        guard bytes <= UInt64(Int64.max) else { throw .amountTooLargeToShow }
        guard destination != .notSaid || comparison == .notCompared else { throw .uploadNeedsNewDestination }
        guard destination != .notSaid || overSizeLimit else { throw .uploadMeetsNoLimit }
    }
}

extension DecisionSignal: PlaceholderPrinting {
    /// A fixed placeholder. The points are never printed.
    public static let placeholder = "<signal>"
}
