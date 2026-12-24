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
/// It only ever stops, and only what the person said to keep stopped: the same subject and target. A flow has a second
/// target where the program gave a server name other than the flow's own (`HoldTarget.all(_:)`), and either will do,
/// on the flow kept stopped and on its retry. A retry is looked for under the address it goes to as well
/// (`HoldTarget.sought(_:)`). It lives in the hold queue, never in the decision table, and is gone when the filter
/// restarts. Two things end an entry: the person allowing that destination, and its horizon, which is the session's end
/// or, for a program with no session, an hour from the answer. A pause, or the end of one, does not.
struct KeptStops: Sendable, Equatable {
    /// The most holds whose answer is remembered for what the prompt named: one for each program or session and each
    /// destination. Past it the oldest is forgotten, so the person is asked about that one again. What the flows of
    /// those holds have besides, at most one target each, is remembered for as many holds and counted by itself, so
    /// that a program cannot push an answer out by how many flows it has waiting.
    static let most = 256

    /// How long an answer about a program with no session lasts, in microseconds: one hour, as the one-hour grant. So
    /// does one about what a session left running when it ended, whose end is past.
    static let withoutSession: Int64 = 60 * 60 * PolicyTime.microsecondsPerSecond

    /// The most ended sessions known. An answer about what an older one left running lasts until it is the oldest of
    /// `most`.
    static let mostEnded = 64

    /// What one answer says of one target.
    private struct Entry: Equatable {
        /// The hold answered.
        let hold: HoldID
        /// What an allowing answer for this target would name.
        let reach: HoldReach
        /// What one for the target the prompt named would. The same, but where a flow has a second target.
        let named: HoldReach
        /// The steady reading it ends at, or `nil` for a session, whose end ends it.
        let until: Int64?
        /// Where its hold stands in the order they were answered.
        let order: UInt64

        /// Whether it is for what the prompt named, and not for what a flow has besides.
        var isNamed: Bool {
            reach.target == named.target
        }
    }

    private var entries: [RetryKey: Entry] = [:]
    private var given: UInt64 = 0

    /// The sessions that ended last, the last one last.
    private var ended: [SessionRoot] = []

    /// How many holds are remembered for what the prompt named, at most `most`.
    var count: Int {
        entries.values.count(where: \.isNamed)
    }

    /// Whether nothing is remembered.
    var isEmpty: Bool {
        entries.isEmpty
    }

    /// The hold whose answer covers a flow at a steady reading, or `nil` if none does. `isGranted` says that a grant
    /// lets the flow through: an answer for the address it goes to does not cover it then, or the person could allow a
    /// host there and it would still be stopped.
    func hold(for flow: HeldFlow, at steady: Int64, isGranted: Bool = false) -> HoldID? {
        let keys = isGranted ? RetryKey.all(flow) : RetryKey.sought(flow)
        return keys.lazy.compactMap { entries[$0] }.first { Self.isLive($0, at: steady) }?.hold
    }

    /// Remembers that a hold was kept stopped by the answer to a prompt that named `named`, for those of its flows'
    /// targets that the answer covers. A key no other flow could have is not remembered.
    ///
    /// Of two holds with one key the later one stands, as it does on their review item. But what the person kept
    /// stopped before under a name stays as that answer left it, when a prompt that named something else covers it too:
    /// allowing what the later prompt named must not end what the earlier one said.
    mutating func remember(
        _ hold: WaitingHold, named: HoldTarget, covering targets: Set<HoldTarget>, at moment: HoldMoment
    ) {
        let actor = hold.first.key.actor
        let shown = HoldReach(actor: actor, target: named, reason: hold.first.reason)
        for key in hold.retryKeys where key.subject.canRepeat && targets.contains(key.target) {
            if key.target != named, let earlier = entries[key], earlier.named.target != named {
                continue
            }
            entries[key] = Entry(
                hold: hold.id,
                reach: HoldReach(actor: actor, target: key.target, reason: hold.first.reason),
                named: shown,
                until: hasEndToWaitFor(shown.session) ? nil : Self.hour(from: moment.steady),
                order: given
            )
        }
        given &+= 1
        trim { $0.isNamed }
        trim { !$0.isNamed }
    }

    /// Forgets the oldest hold of the entries that `kind` accepts, if they are of more than `most` holds.
    private mutating func trim(_ kind: (Entry) -> Bool) {
        let orders = Set(entries.values.filter(kind).map(\.order))
        guard orders.count > Self.most, let oldest = orders.min() else { return }
        entries = entries.filter { !kind($0.value) || $0.value.order != oldest }
    }

    /// Forgets the answers whose hour is over.
    mutating func expire(at steady: Int64) {
        guard entries.contains(where: { !Self.isLive($0.value, at: steady) }) else { return }
        entries = entries.filter { Self.isLive($0.value, at: steady) }
    }

    /// Forgets the answers about flows that `test` accepts: those the person now allows. Allowing what the prompt named
    /// ends all that its answer covers.
    mutating func forget(where test: (HoldReach) -> Bool) {
        entries = entries.filter { !test($0.value.reach) && !test($0.value.named) }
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
    /// Whether a flow that a sure answer lets through for this reason goes through whatever the person kept stopped
    /// before. It does where that answer is their standing word: their rule or scope entry, or putting Sight in Watch.
    /// The score and the settings are not their word on one destination, and a grant is their word on its own
    /// destination only.
    ///
    /// The evaluator asks it of the answer, before a rule that only may fit can give the decision its reason. So it
    /// is not to be asked of a decision's reason (`Decision.outweighsKeepStopped`).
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
