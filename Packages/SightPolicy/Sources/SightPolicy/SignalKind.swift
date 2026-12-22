// SPDX-License-Identifier: Apache-2.0

/// One row of policy-engine §4's table: something noticed about a flow that counts in its score.
///
/// This is the one place the table's points are written. The kind is also the key a signal's sentence is found by
/// (`DecisionSignal` in `SightExplain`). The numbers are stored and sent, so they are stable: a kind keeps its number
/// for good, and a number is never given to another kind. Zero is never a kind.
public enum SignalKind: UInt8, Sendable, Codable, Hashable, CaseIterable {
    /// "Actor is an agent or bot": context, not shown alone.
    case autonomousActor = 1
    /// "Destination is new for this actor".
    case newForActor = 2
    /// "Destination is new for this Mac": no app other than a browser has reached it before.
    case newForMac = 3
    /// "Destination category: file drop, paste site, tunnel, dynamic DNS".
    case movesDataOut = 4
    /// "Destination is a bare address with no name".
    case bareAddress = 5
    /// "Destination unrecognized".
    case notRecognized = 6
    /// "Upload larger than five times this actor's usual to a new destination, or over 10 MB".
    case largeUpload = 7
    /// "Sensitive file read by the same session in the last two minutes". It waits for M5, which sees file reads: until
    /// then it is never evaluated, so it contributes nothing.
    case sensitiveRead = 8
    /// "Non-standard port".
    case unusualPort = 9
    /// "Many hosts on the local network within a minute".
    case manyLocalDevices = 10
    /// "Nobody at the Mac (screen locked or idle over ten minutes)".
    case away = 11
    /// "Destination category is model provider, code hosting or package registry": it lowers the score.
    case lowersScore = 12

    /// The points it adds to the score, or takes from it. Internal to the policy, its tests and replay: no person is
    /// ever shown them (decision #6 b).
    public var points: Int {
        switch self {
        case .autonomousActor: 2
        case .newForActor: 2
        case .newForMac: 1
        case .movesDataOut: 3
        case .bareAddress: 2
        case .notRecognized: 1
        case .largeUpload: 3
        case .sensitiveRead: 4
        case .unusualPort: 1
        case .manyLocalDevices: 2
        case .away: 1
        case .lowersScore: -2
        }
    }

    /// What it does among the others.
    public var role: SignalRole {
        switch self {
        case .autonomousActor: .context
        case .lowersScore: .lowers
        case .newForActor, .newForMac, .movesDataOut, .bareAddress, .notRecognized, .largeUpload, .sensitiveRead,
             .unusualPort, .manyLocalDevices, .away:
            .adds
        }
    }

    /// Its strength as a word, for a signal that adds; `nil` for context and for a signal that lowers the score.
    public var strength: SignalStrength? {
        role == .adds ? SignalStrength(points: points) : nil
    }

    /// The highest score there can be: the sum of the points that add. It bounds the thresholds (`PolicySettings`),
    /// since a threshold above it could never be reached.
    static let highestScore = allCases.reduce(0) { $0 + max(0, $1.points) }
}
