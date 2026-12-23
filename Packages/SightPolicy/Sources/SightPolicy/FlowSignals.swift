// SPDX-License-Identifier: Apache-2.0

import SightCore

/// What was noticed about one flow (policy-engine §4), with the facts its sentences need and nothing that names the
/// destination. Made by `PolicyEvaluator.signals(for:facts:)`.
///
/// Each signal is held once, as the fact that makes it, so no two parts can disagree about whether it was there. What
/// is decoded is checked for the rest (`init(from:)`).
public struct FlowSignals: Sendable, Hashable {
    /// Why a destination known only as an address has no name to go by.
    public enum BareAddress: String, Sendable, Codable, Hashable, CaseIterable {
        /// No name was given for it.
        case noName
        /// Names were given for it, and none is tied to the address (`NameBinding.claimed`): the program's own word, or
        /// a DNS answer. They are no evidence of where the flow goes.
        case onlyClaimedNames
    }

    /// Whether an agent or a bot made the flow, or `nil` for any other actor.
    public let autonomy: FlowActor.AgentKind?

    /// Whether the destination is new for the flow's actor.
    public let newForActor: Newness

    /// Whether the destination is new for this Mac. The Mac's history holds nothing a browser reached, so for a
    /// browser's own flow this is never known.
    public let newForMac: Newness

    /// Whether the table holds all the history it was given, and all of it can be read for this flow. A destination
    /// that looks new may have been reached, and no sentence may call it new, where some history was left out to fit,
    /// where the public suffix list is not known, so that the records of services and domains are not read, where the
    /// actor is only taken to be macOS, so that macOS's own history is not read for it, and where the host has more
    /// labels than a record can hold (`HostName.maximumListedLabels`).
    public let historyIsWhole: Bool

    /// Whether the destination is a kind of service often used to move data out.
    public let movesDataOut: Bool

    /// Set when the destination is an address with no name bound to it.
    public let bareAddress: BareAddress?

    /// Set when the destination is known and no service of the knowledge base can be said to be its owner.
    public let unrecognized: Unrecognized?

    /// How many bytes the flow had sent when it was asked about, whether or not they count as an upload. Another
    /// actor's usual upload can then be compared with the same flow: that of an agent whose session it was started in.
    public let sentBytes: Observed<UInt64>

    /// The upload, if it counts.
    public let upload: LargeUpload?

    /// The remote port, if it is not a standard one.
    public let unusualPort: UInt16?

    /// How many devices on the local network the actor contacted within a minute, if they are many.
    public let localDevices: Int?

    /// Whether nobody was at the Mac.
    public let isAway: Bool

    /// The category that lowers the score, if the destination is in one.
    public let lowering: LoweringCategory?

    /// Whether a signal was there.
    public func has(_ kind: SignalKind) -> Bool { // swiftlint:disable:this cyclomatic_complexity
        switch kind {
        case .autonomousActor: autonomy != nil
        case .newForActor: newForActor == .new
        case .newForMac: newForMac == .new
        case .movesDataOut: movesDataOut
        case .bareAddress: bareAddress != nil
        case .notRecognized: unrecognized != nil
        case .largeUpload: upload != nil
        // Nothing sees file reads before M5.
        case .sensitiveRead: false
        case .unusualPort: unusualPort != nil
        case .manyLocalDevices: localDevices != nil
        case .away: isAway
        case .lowersScore: lowering != nil
        }
    }

    /// The signals that were there, in the order of policy-engine §4's table.
    public var kinds: [SignalKind] {
        SignalKind.allCases.filter(has)
    }

    /// The sum of the points of the signals that were there. Never shown to anyone, at any depth (decision #50 f).
    var score: Int {
        SignalKind.allCases.reduce(0) { has($1) ? $0 + $1.points : $0 }
    }
}

extension FlowSignals: Codable {
    /// Decodes signals, refusing ones that contradict each other or §4's limits (`isPossible`).
    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        try self.init(
            autonomy: container.decodeIfPresent(FlowActor.AgentKind.self, forKey: .autonomy),
            newForActor: container.decode(Newness.self, forKey: .newForActor),
            newForMac: container.decode(Newness.self, forKey: .newForMac),
            historyIsWhole: container.decode(Bool.self, forKey: .historyIsWhole),
            movesDataOut: container.decode(Bool.self, forKey: .movesDataOut),
            bareAddress: container.decodeIfPresent(BareAddress.self, forKey: .bareAddress),
            unrecognized: container.decodeIfPresent(Unrecognized.self, forKey: .unrecognized),
            sentBytes: container.decode(Observed<UInt64>.self, forKey: .sentBytes),
            upload: container.decodeIfPresent(LargeUpload.self, forKey: .upload),
            unusualPort: container.decodeIfPresent(UInt16.self, forKey: .unusualPort),
            localDevices: container.decodeIfPresent(Int.self, forKey: .localDevices),
            isAway: container.decode(Bool.self, forKey: .isAway),
            lowering: container.decodeIfPresent(LoweringCategory.self, forKey: .lowering)
        )
        guard isPossible else {
            throw DecodingError.dataCorrupted(DecodingError.Context(
                codingPath: decoder.codingPath,
                debugDescription: "These signals contradict each other or policy-engine §4."
            ))
        }
    }

    /// Whether these signals agree with each other and with the limits of policy-engine §4. Stored ones are said to a
    /// person as facts, so a contradiction is not believed. Not every set that passes is one the evaluator can give.
    private var isPossible: Bool {
        // What the actor reached, an app on this Mac reached.
        (newForActor != .notNew || newForMac == .notNew)
            && isUploadPossible
            && unusualPort.map { ![0, 80, 443].contains($0) } ?? true
            && localDevices.map { $0 >= SignalLimits.localDevices } ?? true
            // Only a service that is the destination's own lowers the score.
            && (lowering == nil || unrecognized == nil)
    }

    /// An upload counts over the size limit, and is then always there; under it, only to a destination new for the
    /// actor, with which alone it is compared with the usual.
    private var isUploadPossible: Bool {
        guard case let .known(bytes) = sentBytes else { return upload == nil }
        let isOverSizeLimit = bytes > SignalLimits.uploadBytes
        guard let upload else { return !isOverSizeLimit }
        return upload.bytes == bytes && upload.isOverSizeLimit == isOverSizeLimit
            && (newForActor == .new ? bytes > 0 : isOverSizeLimit && !upload.isOverKnownUsual)
    }
}
