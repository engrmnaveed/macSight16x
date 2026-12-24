// SPDX-License-Identifier: Apache-2.0

import Foundation

/// The words of a session summary (copy guide §3, Session summary): the sentence, and each of its parts, which the
/// sentence lists with `JoinPhrase` (`WordsKey` says how they are looked up).
///
/// Words from the guide say so; the singulars are proposals, listed in `docs/engineering/views.md` §12.7.
enum SummaryKey: WordsKey {
    /// "In this session Claude Code talked to 14 services (2 new), sent 3.4 MB, …" (§3).
    case inThisSession
    /// "Today in this session Claude Code talked to 14 services (2 new), sent 3.4 MB, …": of a session older than the
    /// day, whose figures count from the day's start. Proposal, listed in `docs/engineering/views.md` §14.9.
    case today
    /// "talked to 14 services (2 new)" (§3), "talked to 2 addresses". Without a new one, "talked to 14 services" is a
    /// proposal, listed in `docs/engineering/views.md` §12.7.
    case talkedTo
    /// "was connected to at least 15 addresses": where no source counts what a connection carries. Never "connected
    /// to" alone, which would say who opened it. Proposal, listed in §14.9.
    case connectedTo
    /// "14 services (2 new)", after "talked to" (§3).
    case servicesWithNew
    /// "1 service (1 new)". Proposal.
    case serviceWithNew
    /// "had 8 connections": of a session with no place kept. Proposal, listed in §14.9.
    case had
    /// "sent 3.4 MB" (§3).
    case sent
    /// "received 61 MB" (§3).
    case received
    /// "ran 212 commands" (§3).
    case commands
    /// "ran 1 command". Proposal.
    case command

    // swiftlint:disable:next cyclomatic_complexity function_body_length
    func resource(_ first: String, _ second: String, _: String, _: String) -> LocalizedStringResource {
        switch self {
        case .inThisSession:
            LocalizedStringResource(
                "In this session \(first) \(second).",
                comment: "What an agent did in one session. Args: the agent, then the list of what it did."
            )
        case .today:
            LocalizedStringResource(
                "Today in this session \(first) \(second).",
                comment: "What an agent did today in one session that began before. Args: the agent, then the list."
            )
        case .talkedTo:
            LocalizedStringResource(
                "talked to \(first)",
                comment: "Part of a session's summary. The argument is such as '14 services (2 new)' or '2 addresses'."
            )
        case .connectedTo:
            LocalizedStringResource(
                "was connected to \(first)",
                comment: "Part of a session's summary, where Sight can't tell talk. The argument is as '2 addresses'."
            )
        case .servicesWithNew:
            LocalizedStringResource(
                "\(first) services (\(second) new)",
                comment: "What a session talked to. Args: how many services, how many of them new."
            )
        case .serviceWithNew:
            LocalizedStringResource(
                "\(first) service (\(second) new)",
                comment: "What a session talked to: one service, and it was new. Args: 1, and 1."
            )
        case .had:
            LocalizedStringResource(
                "had \(first)",
                comment: "Part of a session's summary. The argument is such as '8 connections'."
            )
        case .sent:
            LocalizedStringResource("sent \(first)", comment: "Part of a session's summary. The argument is a size.")
        case .received:
            LocalizedStringResource(
                "received \(first)",
                comment: "Part of a session's summary. The argument is a size."
            )
        case .commands:
            LocalizedStringResource(
                "ran \(first) commands",
                comment: "Part of a session's summary. The argument is how many commands."
            )
        case .command:
            LocalizedStringResource(
                "ran \(first) command",
                comment: "Part of a session's summary: one command. The argument is 1."
            )
        }
    }
}
