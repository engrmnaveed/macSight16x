// SPDX-License-Identifier: Apache-2.0

import SightCore

/// What was noticed about one flow (policy-engine §4), with the facts its sentences need and nothing that names the
/// destination. Made by `PolicyEvaluator.signals(for:facts:)`.
///
/// Each signal is held once, as the fact that makes it, so no two parts can disagree about whether it was there.
public struct FlowSignals: Sendable, Codable, Hashable {
    /// Why a destination known only as an address has no name to go by.
    public enum BareAddress: String, Sendable, Codable, Hashable, CaseIterable {
        /// No name was given for it.
        case noName
        /// Every name given for it is one the program itself supplied, which is no evidence of where the flow goes.
        case onlyClaimedNames
    }

    /// Whether an agent or a bot made the flow, or `nil` for any other actor.
    public let autonomy: FlowActor.AgentKind?

    /// Whether the destination is new for the flow's actor.
    public let newForActor: Newness

    /// Whether the destination is new for this Mac. The Mac's history holds nothing a browser reached.
    public let newForMac: Newness

    /// Whether the table holds all the history it was given. Where it does not, a destination that looks new may have
    /// been reached, and no sentence may call it new.
    public let historyIsWhole: Bool

    /// Whether the destination is a kind of service often used to move data out.
    public let movesDataOut: Bool

    /// Set when the destination is an address with no name bound to it.
    public let bareAddress: BareAddress?

    /// Whether the destination is known and the knowledge base recognizes no service in it.
    public let isNotRecognized: Bool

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
        case .notRecognized: isNotRecognized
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
