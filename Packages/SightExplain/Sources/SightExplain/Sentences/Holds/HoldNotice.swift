// SPDX-License-Identifier: Apache-2.0

/// What the hold prompt says when an answer did not do what its control said.
public enum HoldNotice: Sendable, Hashable, CaseIterable {
    /// The person allowed it, once or for longer, and the hold had already ended by Stop with nobody's answer. Said of
    /// no Keep stopped: that is what it asked for.
    case alreadyStopped
    /// The person kept it stopped or allowed it for longer, and the hold had already ended by Pass with nobody's
    /// answer. Said of no Allow once: that is what it asked for.
    case alreadyWentThrough
    /// The change to the policy that the answer needs was refused, so nothing changed and the hold still waits.
    case changeRefused
    /// The same, for a hold whose flows have all closed: there is nothing left to allow once.
    case changeRefusedNothingWaits

    /// Its words.
    public var sentence: Sentence {
        let key: HoldNoticeKey = switch self {
        case .alreadyStopped: .alreadyStopped
        case .alreadyWentThrough: .alreadyWentThrough
        case .changeRefused: .changeRefused
        case .changeRefusedNothingWaits: .changeRefusedNothingWaits
        }
        return Sentence(body: key.text())
    }
}
