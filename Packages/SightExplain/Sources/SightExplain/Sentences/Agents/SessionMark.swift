// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore

/// Something that stood out in a session's connections, for the Network lane of its page (B7): a first contact, a hold
/// or a stop, with when it was and what the timeline says of it.
///
/// It is made as the timeline's own lines are (`BurstGrouper`, `ConnectionForm`, `ConnectionTimeline`), so a mark says
/// what Activity's line of the same connections says, at the same time.
public struct SessionMark: Sendable, Hashable {
    /// Which of the three.
    public let notice: ConnectionLine.Notice

    /// When it was: the time its line in the timeline shows.
    public let time: Date

    /// What happened: "Claude Code was held sending 1.2 MB to an address Sight doesn't recognize."
    public let sentence: Sentence

    /// The marks of a session, oldest first, from the inputs its ledger's day was made from, in any order.
    ///
    /// One from before the time the page draws is left out: it was another day's. With `isLastRead` the page stands as
    /// it was last read, and a hold that waited then is not said to wait now: how it ended is not known.
    ///
    /// **A first contact is one only on a day that can know names and amounts.** With no name only an address is new,
    /// and a service has many. With no amount the line's "contacted" would say that the session opened the connection,
    /// which a look does not see.
    public static func all(
        in inputs: [BurstGrouper.Input],
        of day: LedgerDay,
        knowing knowledge: DayKnowledge,
        isLastRead: Bool,
        context: SentenceContext
    ) -> [SessionMark] {
        // A burst is one subject's, so nobody else's connections can change the session's.
        let ids = SessionConnection.ids(in: inputs, of: day)
        let own = inputs.filter { input in
            guard case let .connection(record) = input else { return true }
            return ids.contains(record.id)
        }
        let watermark = own.compactMap(\.watermark).last ?? Watermark(
            connections: .unknown(.notReported),
            processes: .unknown(.notReported),
            now: day.coverage.moment
        )
        return BurstGrouper.group(own)
            .filter { day.scope.holds(BurstKey.Subject($0.subject)) }
            .compactMap { burst -> SessionMark? in
                guard let form = ConnectionForm(burst, at: watermark, formatter: context.formatter),
                      let notice = ConnectionTimeline.notice(form),
                      notice != .new || knowledge.names && knowledge.amounts
                else { return nil }
                return SessionMark(
                    notice: notice,
                    time: ConnectionTimeline.time(of: burst, form),
                    sentence: ConnectionWording(burst: burst, context: context, verb: knowledge.verb)
                        .sentence(isLastRead ? form.asLastRead : form, depth: .glance)
                )
            }
            .filter { $0.time >= day.coverage.time.from }
            .sorted { $0.time < $1.time }
    }
}

private extension ConnectionForm {
    /// The form on a page that stands as it was last read: a hold that waited then may have been answered since.
    var asLastRead: ConnectionForm {
        guard case let .held(held) = self, held.outcome == .waiting else { return self }
        return .held(Held(amount: held.amount, outcome: .notKnown, nothingSent: held.nothingSent))
    }
}

private extension BurstGrouper.Input {
    var watermark: Watermark? {
        guard case let .watermark(mark) = self else { return nil }
        return mark
    }
}

extension SessionMark: PlaceholderPrinting {
    /// A fixed placeholder. The sentence is never printed.
    public static let placeholder = "<session mark>"
}
