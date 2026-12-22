// SPDX-License-Identifier: Apache-2.0

import SightPolicy

/// The words of a line whose destination is not kept (`../decisions.md` #98): what moved or was tried, and no place.
/// Leaving the destination out says no more than Sight has, where a phrase in its slot would have to say something of
/// it, and the connections of one line may have gone to several places: so neither a count of them nor an amount is
/// ever said to be with or for "an address".
///
/// The forms that cannot stand without a destination ("is talking to", "talked to", "tried to reach") take "an address"
/// in the usual words. They say that there was one, not that there was only one.
extension ConnectionWording {
    /// Whether where the line's connections went is not kept.
    var isNotKept: Bool {
        burst.destination.naming == .notKept
    }

    /// The sentence at 1× and 16×, or `nil` where the usual words serve: a destination that is kept, or a form that
    /// needs one.
    func notKeptBody(_ flowing: ConnectionForm.Flowing, actor: String) -> String? {
        guard isNotKept else { return nil }
        return switch flowing {
        case let .sent(size): NotKeptKey.sent.text(actor, size)
        case let .received(size), let .downloaded(size): NotKeptKey.received.text(actor, size)
        case let .sentAndReceived(sent, received): NotKeptKey.sentAndReceived.text(actor, sent, received)
        case .nothing: NotKeptKey.nothing.text(actor, count.phrase)
        case .new, .talking, .lastSeen, .talked: nil
        }
    }

    /// The row's phrase at 4×, whose Destination column says "Not kept", or `nil` where the usual words serve.
    func notKeptRow(_ flowing: ConnectionForm.Flowing) -> String? {
        guard isNotKept else { return nil }
        return switch flowing {
        case .sent: NotKeptKey.sentRow.text()
        case .received, .downloaded: NotKeptKey.receivedRow.text()
        case .sentAndReceived: NotKeptKey.exchangedRow.text()
        case .nothing: NotKeptKey.nothingRow.text(count.phrase)
        case .new, .talking, .lastSeen, .talked: nil
        }
    }

    /// The first sentence of a held line at 1× and 16×, or `nil` where its destination is kept.
    func notKeptHeld(actor: String, amount: String) -> String? {
        guard isNotKept else { return nil }
        guard isNeutral else { return NotKeptHeldKey.triedToSend.text(actor, amount) }
        return NotKeptHeldKey.hadAndTriedToSend.text(actor, count.phrase, amount)
    }

    /// The answer that added a held line's destination to a scope, which the line has not named, or `nil` where its
    /// destination is kept.
    var notKeptAddedToScope: String? {
        guard isNotKept else { return nil }
        return scopeOwner.map { NotKeptHeldKey.addedToScope.text($0) } ?? NotKeptHeldKey.addedToItsScope.text()
    }

    /// The whole of a stopped line at 1× and 16× in the neutral family, or `nil` where the usual words serve: a
    /// destination that is kept, or "tried to reach an address".
    func notKeptStopped(_ reason: ReasonCode?, actor: String) -> String? {
        guard isNotKept, isNeutral else { return nil }
        let key: NotKeptHeldKey = reason == .lockdown ? .hadOutsideScope : .had
        return key.text(actor, count.phrase)
    }

    /// The row's phrase of a stopped line at 4× in the neutral family, or `nil` where the usual words serve.
    func notKeptStoppedRow(_ reason: ReasonCode?) -> String? {
        guard isNotKept, isNeutral else { return nil }
        let key: NotKeptHeldKey = reason == .lockdown ? .hadOutsideScopeRow : .hadRow
        return key.text(count.phrase)
    }
}
