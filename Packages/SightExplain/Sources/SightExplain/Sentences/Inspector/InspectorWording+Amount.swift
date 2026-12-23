// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore

/// The facts of How much (B10) that need no capture: what was sent and received, and how long Sight held it.
extension InspectorWording {
    /// The fields of How much. Held for is there only for a connection that was held, and never for another account's,
    /// whose line says of no decision that it was made (`ConnectionActivity.isDecidedForPerson`).
    var amount: [InspectorField] {
        let received = AmountCell.received(burst, formatter: context.formatter)
        let hold = connection.isDecidedForPerson ? inspection.hold : nil
        return [InspectorField(.sent, sent), InspectorField(.received, line(received))]
            + [hold.map { InspectorField(.heldFor, held($0)) }].compactMap(\.self)
    }

    /// What was sent, and for a held connection how much it tried to send, as the summary says it: exactly, "at least"
    /// or not known (`ConnectionForm.Amount`). "0 bytes of 1.2 MB" is said only where the summary says "Nothing was
    /// sent.", the hold ended in a stop and the connection tried to send something; otherwise the two amounts are two
    /// facts, since what a connection sent may count what went out before it was held or after it was let through.
    ///
    /// It begins with the count alone, never with the row's cell, which may name the held amount itself.
    private var sent: InspectorField.Line {
        let cell = AmountCell.sentCount(burst, formatter: context.formatter)
        guard case let .held(held) = ConnectionForm(burst, at: watermark, formatter: context.formatter) else {
            return line(cell)
        }
        switch held.amount {
        case .unknown:
            return line(cell, note: InspectorKey.triedToSendNotKnown.text())
        case let .atLeast(size):
            return line(cell, note: InspectorKey.triedToSend.text(ConnectionPhrase.atLeast.text(size)))
        case let .exact(size):
            guard held.nothingSent, held.outcome.isStopped, connection.hold?.attempted != .known(0) else {
                return line(cell, note: InspectorKey.triedToSend.text(size))
            }
            return .init(AgentStatusKey.shownOf.text(cell.text, size), note: InspectorKey.neverLeft.text())
        }
    }

    private func line(_ cell: AmountCell, note: String? = nil) -> InspectorField.Line {
        .init(cell.text, note: note, isKnown: cell.bytes != nil)
    }

    /// How long Sight held the connection, or has held it so far while it waits. A hold whose connection is over with
    /// no answer known has no known length.
    private func held(_ span: ConnectionInspection.HoldSpan) -> InspectorField.Line {
        guard case let .known(start) = span.start else { return .notKnown() }
        guard let end = span.end else {
            guard VerdictWord(burst) == .held, connection.end == nil, let length = length(from: start, to: now) else {
                return .notKnown()
            }
            return .init(InspectorKey.heldSoFar.text(length))
        }
        guard case let .known(end) = end, let length = length(from: start, to: end) else { return .notKnown() }
        return .init(length)
    }

    /// A length of time in words, never "0 seconds" (copy guide §7), or `nil` for one that cannot be right.
    private func length(from start: Date, to end: Date) -> String? {
        let seconds = end.timeIntervalSince(start)
        // Past this a `Duration` could not hold it; written so that a time that is not a number is refused as well.
        guard seconds >= 0, seconds < Double(Int32.max) else { return nil }
        guard seconds >= 1 else { return InspectorKey.lessThanASecond.text() }
        let text = context.formatter.duration(.seconds(seconds))
        return text == SightFormatter.placeholder ? nil : text
    }
}

extension ConnectionForm.Outcome {
    /// Whether the hold ended with the connection stopped.
    var isStopped: Bool {
        switch self {
        case .keptStopped, .stoppedAtTimeout: true
        case .waiting, .allowedOnce, .allowedForSession, .addedToScope, .notKnown: false
        }
    }
}
