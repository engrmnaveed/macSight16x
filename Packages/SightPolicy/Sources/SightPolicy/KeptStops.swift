// SPDX-License-Identifier: Apache-2.0

import SightActorsCore
import SightCore
import SightNet

/// A flow stopped at once because the person had answered Keep stopped to the same program and destination. It is
/// counted on the review item that answer left. It names no destination, so it may be journaled.
public struct KeptStop: Sendable, Hashable, Codable {
    /// The hold whose answer stopped it.
    public let hold: HoldID

    /// The flow.
    public let flow: ConnectionID

    /// When it was stopped.
    public let stopped: HoldMoment
}

/// What the person answered Keep stopped to, so that the program's retries are stopped and not asked about again.
///
/// It only ever stops, and only what the person said to keep stopped: the same subject, account and target. It lives
/// in the hold queue, never in the decision table, and is gone when the filter restarts. Two things end an entry: the
/// person allowing that destination, and its horizon, which is the session's end or, for a program with no session, an
/// hour from the answer. A pause, or the end of one, does not.
struct KeptStops: Sendable, Equatable {
    /// The most answers remembered. Past it the oldest is forgotten, so the person is asked about that one again.
    static let most = 256

    /// How long an answer about a program with no session lasts, in microseconds: one hour, as the one-hour grant.
    static let withoutSession: Int64 = 60 * 60 * PolicyTime.microsecondsPerSecond

    /// One answer.
    private struct Entry: Equatable {
        /// The hold answered.
        let hold: HoldID
        /// What an allowing answer for it would name on the prompt and, where the record keeps less, in review.
        let reaches: [HoldReach]
        /// The steady reading it ends at, or `nil` for a session, whose end ends it.
        let until: Int64?
        /// Where it stands in the order the answers were given.
        let order: UInt64
    }

    private var entries: [HoldKey: Entry] = [:]
    private var given: UInt64 = 0

    /// How many answers are remembered.
    var count: Int {
        entries.count
    }

    /// Whether nothing is remembered.
    var isEmpty: Bool {
        entries.isEmpty
    }

    /// The hold whose answer covers a flow with this key at a steady reading, or `nil` if none does.
    func hold(for key: HoldKey, at steady: Int64) -> HoldID? {
        guard let entry = entries[key], Self.isLive(entry, at: steady) else { return nil }
        return entry.hold
    }

    /// Remembers that a hold was kept stopped. A key no other flow could have is not remembered.
    mutating func remember(_ waiting: WaitingHold, at moment: HoldMoment) {
        guard waiting.key.canRepeat, entries[waiting.key] == nil else { return }
        if entries.count >= Self.most, let oldest = entries.min(by: { $0.value.order < $1.value.order }) {
            entries[oldest.key] = nil
        }
        let hour = moment.steady.addingReportingOverflow(Self.withoutSession)
        let until = hour.overflow ? Int64.max : hour.partialValue
        let reach = waiting.first.reach
        let recorded = HoldRecord(waiting.first).reach.flatMap { $0 == reach ? nil : $0 }
        entries[waiting.key] = Entry(
            hold: waiting.id,
            reaches: [reach] + (recorded.map { [$0] } ?? []),
            until: reach.session == nil ? until : nil,
            order: given
        )
        given &+= 1
    }

    /// Forgets the answers whose hour is over.
    mutating func expire(at steady: Int64) {
        guard entries.contains(where: { !Self.isLive($0.value, at: steady) }) else { return }
        entries = entries.filter { Self.isLive($0.value, at: steady) }
    }

    /// Forgets the answers about flows that `test` accepts: those of a session that ended, or that the person now
    /// allows.
    mutating func forget(where test: (HoldReach) -> Bool) {
        entries = entries.filter { !$0.value.reaches.contains(where: test) }
    }

    private static func isLive(_ entry: Entry, at steady: Int64) -> Bool {
        entry.until.map { steady < $0 } ?? true
    }
}
