// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
@testable import SightExplain
import SightNet
import SightPolicy
import Testing

/// What the tests of a session's page build from: the ledger of one session, made from records, and its rows. Times
/// are seconds from the day's start.
enum Sessions {
    static let context = LedgerWords.context

    /// Claude Code's session, which every record here is of unless a test says otherwise.
    static func claudeCode() throws -> Subject {
        try LedgerWords.claudeCode()
    }

    /// The ledger of Claude Code's session, begun at `start`, over the records given.
    static func day(
        _ records: [Record],
        and others: [BurstGrouper.Input] = [],
        start: AgentRun.Start = .began(Clock.at(0)),
        dayStart: Double = 0,
        limits: DestinationLedger.Limits = .standard
    ) throws -> LedgerDay {
        try Ledgers.day(
            of: records,
            and: others,
            start: dayStart,
            scope: LedgerScope(claudeCode(), life: LedgerScope.Life(start: start)),
            limits: limits
        )
    }

    /// The row of the one place these records reached.
    static func row(_ records: [Record], and others: [BurstGrouper.Input] = []) throws -> SessionPlaceRow {
        try SessionPlaceRow(Ledgers.only(day(records, and: others)), context: context)
    }

    /// A connection of the session to a place, passed by its scope, that carried so many bytes.
    static func record(_ place: Destination, sent: UInt64 = 100, received: UInt64 = 200) throws -> Record {
        try Record(claudeCode(), place).with {
            $0.bytes = Record.carrying(sent, received)
            $0.verdict = .pass
            $0.reason = .inScope
        }
    }

    /// A connection of the session as the sampling provider tells of it: seen at looks for five seconds and then found
    /// gone, with no count and no decision.
    static func sampled(_ place: Destination, from start: Double) throws -> Record {
        try Record(claudeCode(), place).with {
            $0.firstSeen = start
            $0.firstSeenIsStart = false
            $0.lastSeen = start + 5
            $0.end = start + 10
            $0.endIsExact = false
            $0.bytes = .unknown(.notCovered)
            $0.coverage = ProviderCapabilities.sampling.coverage
            $0.interval = ProviderCapabilities.sampling.interval
        }
    }

    /// A service of the code hosting category that so many bytes were received from.
    static func service(_ name: String, received: UInt64 = 200) throws -> Record {
        try record(
            LedgerWords.service(name.lowercased(), name, owner: "Owner", category: .codeHosting),
            received: received
        )
    }

    /// The session's summary over the records given, on a day whose sources can know everything unless a test says
    /// otherwise.
    static func summary(
        _ records: [Record],
        and others: [BurstGrouper.Input] = [],
        start: AgentRun.Start = .began(Clock.at(0)),
        dayStart: Double = 0,
        limits: DestinationLedger.Limits = .standard,
        commands: Figure<Int> = Figure(notKnown: .notCovered),
        knowing knowledge: DayKnowledge = .everything
    ) throws -> SessionSummary {
        let day = try day(records, and: others, start: start, dayStart: dayStart, limits: limits)
        return try SessionSummary(day, of: claudeCode(), commands: commands, knowing: knowledge)
    }
}

extension DayKnowledge {
    /// A day with a source that names, counts and decides, whatever else looked at it.
    static let everything = DayKnowledge(names: true, amounts: true, decisions: true)

    /// A day only looked at, as the first release sees every one: no name, no amount, no decision.
    static let looks = DayKnowledge(names: false, amounts: false, decisions: false)
}

extension SessionPlaceRow {
    /// The row as it reads: its group, its name and what goes with it, its status and its amount.
    var words: [String] {
        [group.title, title.sentence.text, detail?.sentence.text ?? "", status.text, amount.text]
    }
}
