// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
@testable import SightExplain
import SightNet
import SightPolicy
import Testing

/// What the tests of the destinations list's words build from: a day's entries made by the ledger from records, or one
/// entry made of parts, to reach a case no records give.
enum LedgerWords {
    static let context = AgentsWords.context

    static let agent = ActorID()
    static let session = SessionID()

    /// A coding agent, as the registry names it.
    static func claudeCode() throws -> Subject {
        try Actors.agent(agent, session: session)
    }

    /// The one entry a day of these records has.
    static func entry(_ records: [Record], and others: [BurstGrouper.Input] = []) throws -> LedgerEntry {
        try Ledgers.only(Ledgers.day(of: records, and: others))
    }

    /// The row of the one place these records reached.
    static func row(_ records: [Record], and others: [BurstGrouper.Input] = []) throws -> DestinationRow {
        try DestinationRow(entry(records, and: others), context: context)
    }

    static func summary(
        _ records: [Record],
        and others: [BurstGrouper.Input] = [],
        limits: DestinationLedger.Limits = .standard,
        source: Coverage? = nil
    ) throws -> LedgerSummary {
        let day = try Ledgers.day(of: records, and: others, limits: limits)
        return try #require(LedgerSummary(day, source: source, beganAtErase: false, context: context))
    }

    /// The summary of a day that began at `start`, when the person erased the activity.
    static func summarySinceErase(
        at start: Double,
        _ records: [Record],
        and others: [BurstGrouper.Input] = [],
        source: Coverage? = .exact
    ) throws -> LedgerSummary {
        let day = try Ledgers.day(of: records, and: others, start: start)
        return try #require(LedgerSummary(day, source: source, beganAtErase: true, context: context))
    }

    /// A service as the knowledge base gives it, with its owner.
    static func service(_ key: String, _ name: String, owner: String?, category: CategoryKey) throws -> Destination {
        try Destination(
            naming: .service(
                ServiceKey(key),
                name: ServiceName(validated: ObservedString(name)),
                host: .unknown(.notReported)
            ),
            claim: nil,
            category: category,
            owner: owner.map { try ServiceOwner(validated: ObservedString($0), of: ServiceKey(key)) }
        )
    }

    /// Addresses of the documentation range, one for each number.
    static func address(_ number: UInt8, _ reason: UnknownReason = .notReported) throws -> Destination {
        try Places.address(.ipv4(203, 0, 113, number), reason)
    }

    /// A gap in the connection stream.
    static func gap(_ from: Double, _ to: Double, _ reason: GapReason = .notRunning) throws -> BurstGrouper.Input {
        try Marks.gap(from, to, reason)
    }
}

extension DestinationRow {
    /// The Service column as one text, in a reading: the title, and what goes with it.
    func service(_ kind: SentenceReading.Kind = .plain) -> String {
        [title, detail].compactMap { $0?.sentence.reading(kind).text }.joined(separator: " / ")
    }
}
