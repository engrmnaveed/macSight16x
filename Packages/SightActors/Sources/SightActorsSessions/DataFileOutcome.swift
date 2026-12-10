// SPDX-License-Identifier: Apache-2.0

import SightCore

/// A copy of a data file.
public enum DataFileCopy: Sendable, Hashable, PubliclyLoggable {
    /// The copy bundled with the app.
    case bundled
    /// A copy refreshed after the app was built.
    case refreshed
}

/// Which copy of a data file is in use, and why (architecture §11). One of a fixed list that carries nothing from
/// either copy: no text, no path, no key and no signature. A reader's refusal is a case of the reader's own fixed list.
///
/// Its text is the name of its case, for the log. What a person is told is not here: those words belong to the copy
/// guide.
public enum DataFileOutcome<Refusal: Sendable & Hashable & CaseIterable & PubliclyLoggable>: Sendable, Hashable,
    PubliclyLoggable
{
    // The bundled copy is in use.

    /// No refreshed copy was offered, or the copy offered is the bundled copy itself, byte for byte.
    case bundled
    /// The refreshed copy is larger than its kind of file may be. Checked before its signature.
    case refreshedTooLarge
    /// This build has no usable public key, so it uses no refreshed copy.
    case refreshedNoKey
    /// The refreshed copy's signature is not one of this build's keys over its bytes as its kind of file.
    case refreshedNotVerified
    /// The refreshed copy's signature verified, and the reader refused it for this reason.
    case refreshedInvalid(Refusal)
    /// The refreshed copy's sequence is lower than the bundled copy's.
    case refreshedOlderThanBundled
    /// The refreshed copy has the bundled copy's sequence and other bytes.
    case refreshedSameSequenceAsBundled
    /// The refreshed copy's sequence is lower than that of the newest file of its kind used before.
    case refreshedOlderThanAccepted
    /// The refreshed copy has the sequence of the newest file of its kind used before, and other bytes.
    case refreshedSameSequenceAsAccepted

    // A refreshed copy is in use.

    /// The refreshed copy verified, read whole, is newer than the bundled copy and is not older than the newest file
    /// of its kind used before (or is that file itself).
    case refreshed

    // No copy is in use: for the agent registry, nothing is recognized.

    /// The bundled copy is larger than its kind of file may be.
    case bundledTooLarge
    /// The bundled copy's bytes do not have the digest compiled into the app.
    case bundledDigestMismatch
    /// The bundled copy has the compiled digest, and the reader refused it for this reason.
    case bundledInvalid(Refusal)

    /// The copy in use, or `nil` when none is.
    public var copyInUse: DataFileCopy? {
        switch self {
        case .refreshed: .refreshed
        case .bundledTooLarge, .bundledDigestMismatch, .bundledInvalid: nil
        default: .bundled
        }
    }
}

extension DataFileOutcome: CaseIterable {
    /// Every outcome, with every refusal of the reader.
    public static var allCases: [DataFileOutcome] {
        [.bundled, .refreshedTooLarge, .refreshedNoKey, .refreshedNotVerified]
            + Refusal.allCases.map(DataFileOutcome.refreshedInvalid)
            + [
                .refreshedOlderThanBundled, .refreshedSameSequenceAsBundled, .refreshedOlderThanAccepted,
                .refreshedSameSequenceAsAccepted, .refreshed, .bundledTooLarge, .bundledDigestMismatch,
            ]
            + Refusal.allCases.map(DataFileOutcome.bundledInvalid)
    }
}

extension DataFileOutcome: CustomStringConvertible {
    /// The name of the case, and the reader's refusal by the name of its case: fixed text only.
    public var description: String {
        switch self {
        case .bundled: "bundled"
        case .refreshedTooLarge: "refreshedTooLarge"
        case .refreshedNoKey: "refreshedNoKey"
        case .refreshedNotVerified: "refreshedNotVerified"
        case let .refreshedInvalid(refusal): "refreshedInvalid(\(refusal))"
        case .refreshedOlderThanBundled: "refreshedOlderThanBundled"
        case .refreshedSameSequenceAsBundled: "refreshedSameSequenceAsBundled"
        case .refreshedOlderThanAccepted: "refreshedOlderThanAccepted"
        case .refreshedSameSequenceAsAccepted: "refreshedSameSequenceAsAccepted"
        case .refreshed: "refreshed"
        case .bundledTooLarge: "bundledTooLarge"
        case .bundledDigestMismatch: "bundledDigestMismatch"
        case let .bundledInvalid(refusal): "bundledInvalid(\(refusal))"
        }
    }
}
