// SPDX-License-Identifier: Apache-2.0

import SightCore

public extension Sentence {
    /// What an agent did in one session, counted (copy guide §3, Session summary): "In this session Claude Code talked
    /// to 14 services (2 new), sent 3.4 MB, received 61 MB, and ran 212 commands.", the same at every depth (a
    /// proposal: no frame draws it as a row), or `nil` when no figure is known.
    ///
    /// A figure is said only when it is known and its coverage is exact: one that is not known, a lower bound from
    /// sampling, or one worked out from other facts is left out, never shown as zero or as a guess, and the rest are
    /// still listed ("… talked to 14 services (2 new) and sent 3.4 MB."). "(0 new)" is left out; more new services
    /// than services, both exact, is refused as input (`InputRefusal.moreNewServicesThanServices`). A size above
    /// `Int64.max` bytes, which the formatter cannot take, is too large to word and is left out as one not known.
    /// Counts and sizes come only from the formatter, and each part's plural from `Plural`. The agent is named as the
    /// session's (`Subject.agentPhrase`), whether or not its root still runs.
    static func sessionSummary(_ summary: SessionSummary, depth _: Depth, context: SentenceContext) -> Sentence? {
        let formatter = context.formatter
        var parts: [String] = []
        if let services = summary.services.exact {
            let new = summary.newServices.exact.flatMap { $0 > 0 ? $0 : nil }
            if let new {
                let key = Plural.key(for: services, one: SummaryKey.serviceWithNew, other: .servicesWithNew)
                parts.append(key.text(formatter.count(services), formatter.count(new)))
            } else {
                parts.append(Plural.key(for: services, one: SummaryKey.service, other: .services)
                    .text(formatter.count(services)))
            }
        }
        if let sent = summary.sent.exact.flatMap(Int64.init(exactly:)) {
            parts.append(SummaryKey.sent.text(formatter.byteSize(sent)))
        }
        if let received = summary.received.exact.flatMap(Int64.init(exactly:)) {
            parts.append(SummaryKey.received.text(formatter.byteSize(received)))
        }
        if let commands = summary.commands.exact {
            parts.append(Plural.key(for: commands, one: SummaryKey.command, other: .commands)
                .text(formatter.count(commands)))
        }
        guard let list = JoinPhrase.list(parts) else { return nil }
        return Sentence(body: SummaryKey.inThisSession.text(
            summary.subject.agentPhrase(atStart: false, context: context),
            list
        ))
    }
}

extension Figure {
    /// The number when it is known and its coverage is exact, or `nil`.
    var exact: Value? {
        guard coverage == .exact, case let .known(value) = value else { return nil }
        return value
    }
}
