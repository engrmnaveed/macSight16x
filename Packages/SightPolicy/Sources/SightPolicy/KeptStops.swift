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
/// It only ever stops, and only what the person said to keep stopped: the same subject and target. It lives in the hold
/// queue, never in the decision table, and is gone when the filter restarts. Two things end an entry: the person
/// allowing that destination, and its horizon, which is the session's end or, for a program with no session, an hour
/// from the answer. A pause, or the end of one, does not.
struct KeptStops: Sendable, Equatable {
    /// The most answers remembered. Past it the oldest is forgotten, so the person is asked about that one again.
    static let most = 256

    /// How long an answer about a program with no session lasts, in microseconds: one hour, as the one-hour grant. So
    /// does one about what a session left running when it ended, whose end is past.
    static let withoutSession: Int64 = 60 * 60 * PolicyTime.microsecondsPerSecond

    /// The most ended sessions known. An answer about what an older one left running lasts until it is the oldest of
    /// `most`.
    static let mostEnded = 64

    /// One answer.
    private struct Entry: Equatable {
        /// The hold answered.
        let hold: HoldID
        /// What an allowing answer for it would name.
        let reach: HoldReach
        /// The steady reading it ends at, or `nil` for a session, whose end ends it.
        let until: Int64?
        /// Where it stands in the order the answers were given.
        let order: UInt64
    }

    private var entries: [RetryKey: Entry] = [:]
    private var given: UInt64 = 0

    /// The sessions that ended last, the last one last.
    private var ended: [SessionRoot] = []

    /// How many answers are remembered.
    var count: Int {
        entries.count
    }

    /// Whether nothing is remembered.
    var isEmpty: Bool {
        entries.isEmpty
    }

    /// The hold whose answer covers a flow with this key at a steady reading, or `nil` if none does.
    func hold(for key: RetryKey, at steady: Int64) -> HoldID? {
        guard let entry = entries[key], Self.isLive(entry, at: steady) else { return nil }
        return entry.hold
    }

    /// Remembers that a hold was kept stopped. A key no other flow could have is not remembered. Of two holds with one
    /// key the later one stands, as it does on their review item.
    mutating func remember(_ waiting: WaitingHold, at moment: HoldMoment) {
        let key = waiting.key.retry
        guard key.subject.canRepeat else { return }
        entries[key] = nil
        if entries.count >= Self.most, let oldest = entries.min(by: { $0.value.order < $1.value.order }) {
            entries[oldest.key] = nil
        }
        let reach = waiting.first.reach
        entries[key] = Entry(
            hold: waiting.id,
            reach: reach,
            until: hasEndToWaitFor(reach.session) ? nil : Self.hour(from: moment.steady),
            order: given
        )
        given &+= 1
    }

    /// Forgets the answers whose hour is over.
    mutating func expire(at steady: Int64) {
        guard entries.contains(where: { !Self.isLive($0.value, at: steady) }) else { return }
        entries = entries.filter { Self.isLive($0.value, at: steady) }
    }

    /// Forgets the answers about flows that `test` accepts: those the person now allows.
    mutating func forget(where test: (HoldReach) -> Bool) {
        entries = entries.filter { !test($0.value.reach) }
    }

    /// Forgets the answers about a session that ended.
    mutating func sessionEnded(_ root: SessionRoot) {
        forget { $0.session?.root == root }
        ended.removeAll { $0 == root }
        ended.append(root)
        if ended.count > Self.mostEnded {
            ended.removeFirst()
        }
    }

    /// Whether an answer can last until a session ends: there is one, and it has not ended.
    private func hasEndToWaitFor(_ session: FlowSession?) -> Bool {
        session.map { !ended.contains($0.root) } ?? false
    }

    private static func hour(from steady: Int64) -> Int64 {
        let hour = steady.addingReportingOverflow(withoutSession)
        return hour.overflow ? .max : hour.partialValue
    }

    private static func isLive(_ entry: Entry, at steady: Int64) -> Bool {
        entry.until.map { steady < $0 } ?? true
    }
}

extension ReasonCode {
    /// Whether a flow let through for this reason goes through whatever the person kept stopped before. It does where
    /// it was let through by their standing word: their rule or scope entry, or putting Sight in Watch. The score and
    /// the settings are not their word on one destination, and a grant is their word on its own destination only.
    var isPersonsWord: Bool {
        switch self {
        case .rule, .inScope, .watch: true
        // Another person's flow is not this person's to stop (`docs/decisions.md` #62 a).
        case .otherAccount: true
        // `destinationNotKnown` lets a flow through by a scope's setting for something new, in one that reaches
        // anywhere, so it is no word on this destination.
        case .grant, .scored, .noScope, .inScopeNew, .onNewFloor, .outerSession, .destinationNotKnown: false
        // None of these lets a flow through, so there is nothing to stop.
        case .pausedActor, .pausedAllAgents, .alwaysAsk, .never, .lockdown: true
        }
    }
}
