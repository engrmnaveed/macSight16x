// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore

/// The facts of How much (B10) that need no capture: what was sent and received, and how long Sight held it.
extension InspectorWording {
    /// The fields of How much. Held for is there only for a connection that was held.
    var amount: [InspectorField] {
        let received = AmountCell.received(burst, formatter: context.formatter)
        return [InspectorField(.sent, sent), InspectorField(.received, line(received))]
            + [inspection.hold.map { InspectorField(.heldFor, held($0)) }].compactMap(\.self)
    }

    /// What was sent, and for a held connection how much it tried to send. "0 bytes of 1.2 MB" is said only when it is
    /// known that nothing was sent and the hold ended in a stop; otherwise the two amounts are two facts, since what a
    /// connection sent may count what went out before it was held or after it was let through.
    private var sent: InspectorField.Line {
        let cell = AmountCell.sent(burst, formatter: context.formatter)
        guard let hold = connection.hold else { return line(cell) }
        guard case let .known(attempted) = hold.attempted,
              let size = ConnectionForm.size(attempted, context.formatter)
        else { return line(cell, note: InspectorKey.triedToSendNotKnown.text()) }
        guard cell.kind == .exact, cell.bytes == 0, attempted > 0, hold.outcome.isStopped else {
            return line(cell, note: InspectorKey.triedToSend.text(size))
        }
        return .init(AgentStatusKey.shownOf.text(cell.text, size), note: InspectorKey.neverLeft.text())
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

extension HoldFacts.Outcome {
    /// Whether the hold ended with the connection stopped.
    var isStopped: Bool {
        switch self {
        case .keptStoppedByYou, .stoppedAtTimeout: true
        case .waiting, .allowedOnce, .allowedForSession, .addedToScope: false
        }
    }
}
