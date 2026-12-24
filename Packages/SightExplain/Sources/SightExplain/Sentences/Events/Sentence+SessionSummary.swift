// SPDX-License-Identifier: Apache-2.0

import SightCore

public extension Sentence {
    /// What an agent did in one session, counted (copy guide §3, Session summary): "In this session Claude Code talked
    /// to 14 services (2 new), sent 3.4 MB, received 61 MB, and ran 212 commands.", the same at every depth (a
    /// proposal: no frame draws it as a row), or `nil` when no figure is known. Of a session older than the day it
    /// says "Today in this session Claude Code …", since its figures count from the day's start
    /// (`SessionSummary.Period`) and are of that session alone.
    ///
    /// A figure is said as it is only when it is known and exact. The least there may have been is said with "at
    /// least", each figure for itself, as the Agents list says it (`Figure.said`): "talked to at least 13 services (2
    /// new)". One that is not known or was worked out from other facts, and a lower bound of zero, is left out, never
    /// shown as zero or as a guess, and the rest are still listed ("… talked to 14 services (2 new) and sent 3.4 MB.").
    /// "(0 new)" and "ran 0 commands" are left out, the second being the lane's to say (`sessionCommands`), and so are
    /// more new services than services: both exact, they are refused as input
    /// (`InputRefusal.moreNewServicesThanServices`). Addresses with no name are counted beside the services: "talked
    /// to 3 services (1 new) and 2 addresses". A size above `Int64.max` bytes, which the formatter cannot take, is too
    /// large to word and is left out as one not known. "Received 0 bytes" is said only beside what was sent: alone it
    /// would read as if nothing had moved. Counts and sizes come only from the formatter, and each part's plural from
    /// `Plural`. The agent is named as the session's (`Subject.agentPhrase`), whether or not its root still
    /// runs. Of a session with no place kept, such as one Sight treats as a browser's, its connections stand where its
    /// services would: "In this session Example Browser had 8 connections, sent 3.4 MB, …", or nothing would say that
    /// it connected at all.
    ///
    /// The verb goes by what the day's sources can know and never by a figure (`SessionSummary.knowsAmounts`): where
    /// none counts data Sight saw that connections were open, and neither talk nor who opened them, so it says "was
    /// connected to at least 15 addresses".
    static func sessionSummary(_ summary: SessionSummary, depth _: Depth, context: SentenceContext) -> Sentence? {
        let formatter = context.formatter
        var parts = [talkedTo(summary, formatter)].compactMap(\.self) + carried(summary, formatter)
        if let commands = summary.commands.said, commands.number > 0 {
            parts.append(Plural.key(for: commands.number, one: SummaryKey.command, other: .commands)
                .text(part(formatter.count(commands.number), isWhole: commands.isWhole, leading: false)))
        }
        guard let list = JoinPhrase.list(parts) else { return nil }
        let agent = summary.subject.agentPhrase(atStart: false, context: context)
        let key: SummaryKey = switch summary.period {
        case .session: .inThisSession
        case .today: .today
        }
        return Sentence(body: key.text(agent, list))
    }

    /// "sent 3.4 MB" and "received 61 MB", each where there is a size to say, and nothing one way only where the other
    /// way is said too.
    private static func carried(_ summary: SessionSummary, _ formatter: SightFormatter) -> [String] {
        let sizes = [(SummaryKey.sent, summary.sent), (.received, summary.received)].compactMap { key, size in
            size.said.flatMap { said in
                Int64(exactly: said.number).map { (key: key, bytes: $0, isWhole: said.isWhole) }
            }
        }
        return sizes.filter { $0.bytes > 0 || sizes.count == 2 }.map { size in
            size.key.text(part(formatter.byteSize(size.bytes), isWhole: size.isWhole, leading: false))
        }
    }

    /// "talked to 14 services (2 new)", "talked to at least 3 services and 2 addresses", "talked to 2 addresses", or
    /// `nil` when no count is known. Where no source counts data, "was connected to at least 15 addresses", and where
    /// no place is kept, "had 8 connections".
    private static func talkedTo(_ summary: SessionSummary, _ formatter: SightFormatter) -> String? {
        if let connections = summary.connections {
            return connectionsPart(connections, leading: false, formatter).map { SummaryKey.had.text($0) }
        }
        func number(_ count: (number: Int, isWhole: Bool)) -> String {
            part(formatter.count(count.number), isWhole: count.isWhole, leading: false)
        }
        let addresses = summary.addresses.said.flatMap { $0.number > 0 ? $0 : nil }.map { addresses in
            Plural.key(for: addresses.number, one: AgentRowKey.address, other: .addresses).text(number(addresses))
        }
        let verb: SummaryKey = summary.knowsAmounts ? .talkedTo : .connectedTo
        // With addresses, "0 services" would claim that none of them is one.
        guard let services = summary.services.said, services.number > 0 || addresses == nil else {
            return addresses.map { verb.text($0) }
        }
        let new = summary.newServices.said.flatMap { $0.number > 0 && $0.number <= services.number ? $0 : nil }
        let named = if let new {
            Plural.key(for: services.number, one: SummaryKey.serviceWithNew, other: .servicesWithNew)
                .text(number(services), number(new))
        } else {
            Plural.key(for: services.number, one: AgentRowKey.service, other: .services).text(number(services))
        }
        return verb.text(addresses.map { JoinPhrase.twoNames.text(named, $0) } ?? named)
    }
}

extension Figure {
    /// The number when it is known and its coverage is exact, or `nil`.
    var exact: Value? {
        guard coverage == .exact, case let .known(value) = value else { return nil }
        return value
    }
}
