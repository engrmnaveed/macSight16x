// SPDX-License-Identifier: Apache-2.0

/// The words of a flowing line whose destination is not kept (`../decisions.md` #98): what moved, and no place. Leaving
/// the destination out says no more than Sight has, where a phrase in its slot would have to say something of it, and
/// the connections of one line may have gone to several places. The forms that cannot stand without a destination
/// ("is talking to", "talked to") take "an address" in the usual words, as a held or a stopped line does.
extension ConnectionWording {
    /// The sentence at 1× and 16×, or `nil` where the usual words serve: a destination that is kept, or a form that
    /// needs one.
    func notKeptBody(_ flowing: ConnectionForm.Flowing, actor: String) -> String? {
        guard burst.destination.naming == .notKept else { return nil }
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
        guard burst.destination.naming == .notKept else { return nil }
        return switch flowing {
        case .sent: NotKeptKey.sentRow.text()
        case .received, .downloaded: NotKeptKey.receivedRow.text()
        case .sentAndReceived: NotKeptKey.exchangedRow.text()
        case .nothing: NotKeptKey.nothingRow.text(count.phrase)
        case .new, .talking, .lastSeen, .talked: nil
        }
    }
}
